import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'app_state.dart';
import 'mqtt_client_factory.dart';

enum SourceStatus { disconnected, connecting, connected }

/// FORMAT DATA DARI ESP32
/// Satu objek JSON per pembacaan, contoh:
/// {
///   "type": 1, "rpm": 4250, "speed": 72, "tps": 35, "afr": 13.2,
///   "battery": 13.8, "iat": 32, "ect": 82, "ignition": 18,
///   "baseMap": 1
/// }
/// "type" = isi kolom type motor di database (opsional, untuk pengecekan).
/// "baseMap" boleh angka (1) atau teks ("Map 1").
/// Kunci lain yang tidak dikirim dibaca sebagai 0.
/// Format yang sama dipakai di WebSocket maupun MQTT.
TelemetrySample parseTelemetryJson(Map<String, dynamic> j) {
  double d(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse('$v') ?? 0;
  }

  final map = j['baseMap'];
  final typeRaw = j['type'];

  return TelemetrySample(
    rpm: d(j['rpm']).round(),
    speed: d(j['speed']),
    tps: d(j['tps']),
    afr: d(j['afr']),
    battery: d(j['battery'] ?? j['bat']), // DIUBAH: ESP32 mengirim "bat"
    iat: d(j['iat']),
    ect: d(j['ect']),
    ignition: d(j['ignition']),
    baseMap: map == null
        ? '-'
        : (map is num ? 'Map ${map.toInt()}' : map.toString()),
    motorType: typeRaw == null ? null : d(typeRaw).round(),
  );
}

/// Sumber data telemetri. Dashboard hanya berhubungan dengan kelas ini.
abstract class TelemetrySource {
  String get label;

  final ValueNotifier<SourceStatus> status =
      ValueNotifier(SourceStatus.disconnected);

  final StreamController<TelemetrySample> _controller =
      StreamController<TelemetrySample>.broadcast();

  /// Pembacaan terakhir dan kapan diterimanya.
  TelemetrySample? latest;
  DateTime? lastAt;

  Stream<TelemetrySample> get stream => _controller.stream;

  /// Kosongkan pembacaan terakhir (dipakai saat ganti motor).
  void clear() {
    latest = null;
    lastAt = null;
  }

  void connect();
  void disconnect();

  /// Dipanggil oleh sumber data setiap ada pembacaan baru.
  @protected
  void push(TelemetrySample sample) {
    latest = sample;
    lastAt = DateTime.now();
    _controller.add(sample);
  }
}

/// Terhubung ke ESP32 lewat WebSocket, otomatis menyambung ulang.
class WebSocketTelemetrySource extends TelemetrySource {
  final String url;
  WebSocketTelemetrySource(this.url);

  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  Timer? _retry;
  bool _want = false;

  @override
  String get label => 'ESP32';

  @override
  void connect() {
    if (_want) return;
    _want = true;
    _open();
  }

  void _open() {
    status.value = SourceStatus.connecting;
    try {
      final ch = WebSocketChannel.connect(Uri.parse(url));
      _ch = ch;
      ch.ready.then((_) {
        if (_ch == ch) status.value = SourceStatus.connected;
      }).catchError((_) => _scheduleRetry());
      _sub = ch.stream.listen(
        _onMessage,
        onDone: _scheduleRetry,
        onError: (_) => _scheduleRetry(),
      );
    } catch (_) {
      _scheduleRetry();
    }
  }

  void _onMessage(dynamic m) {
    try {
      final j = jsonDecode(m as String);
      if (j is Map<String, dynamic>) push(parseTelemetryJson(j));
    } catch (_) {
      // abaikan pesan yang bukan JSON valid
    }
  }

  void _scheduleRetry() {
    if (!_want || (_retry?.isActive ?? false)) return;
    _sub?.cancel();
    _ch?.sink.close();
    status.value = SourceStatus.disconnected;
    _retry = Timer(const Duration(seconds: 3), () {
      _retry = null;
      if (_want) _open();
    });
  }

  @override
  void disconnect() {
    _want = false;
    _retry?.cancel();
    _sub?.cancel();
    _ch?.sink.close();
    status.value = SourceStatus.disconnected;
  }
}

/// Terhubung ke broker MQTT dan subscribe ke topic telemetri motor.
/// Di HP/desktop memakai TLS (port 8883). Di Chrome memakai MQTT over
/// WebSocket TLS (port 8084).
class MqttTelemetrySource extends TelemetrySource {
  final String host;
  final int port;
  final String motorId;
  final String? username;
  final String? password;
  final String? customTopic; // DITAMBAH: topic bebas

  MqttTelemetrySource({
    required this.host,
    required this.motorId,
    int? port,
    this.username,
    this.password,
    this.customTopic, // DITAMBAH
  }) : port = port ?? (kIsWeb ? 8084 : 8883); // DIUBAH: port TLS EMQX

  MqttClient? _client;
  StreamSubscription? _sub;
  Timer? _retry;
  bool _want = false;

  // DIUBAH: pakai customTopic kalau diisi
  String get topic => customTopic ?? 'juken5/$motorId/telemetry';

  @override
  String get label => 'MQTT';

  @override
  void connect() {
    if (_want) return;
    _want = true;
    _open();
  }

  Future<void> _open() async {
    status.value = SourceStatus.connecting;
    final c = createMqttClient(
        host, 'app_${DateTime.now().millisecondsSinceEpoch}', port)
      ..keepAlivePeriod = 20
      ..autoReconnect = true
      ..logging(on: false);
    c.onConnected = () => status.value = SourceStatus.connected;
    c.onAutoReconnect = () => status.value = SourceStatus.connecting;
    c.onAutoReconnected = () {
      c.subscribe(topic, MqttQos.atMostOnce); // subscribe ulang
      status.value = SourceStatus.connected;
    };
    c.onDisconnected = () {
      if (_want) status.value = SourceStatus.disconnected;
    };
    _client = c;

    try {
      await c.connect(username, password);
    } catch (_) {
      c.disconnect();
      _scheduleRetry();
      return;
    }
    if (!_want) {
      c.disconnect();
      return;
    }

    c.subscribe(topic, MqttQos.atMostOnce);
    _sub = c.updates?.listen((events) {
      final msg = events.first.payload as MqttPublishMessage;
      final text =
          MqttPublishPayload.bytesToStringAsString(msg.payload.message);
      try {
        final j = jsonDecode(text);
        if (j is Map<String, dynamic>) push(parseTelemetryJson(j));
      } catch (_) {
        // abaikan pesan yang bukan JSON valid
      }
    });
  }

  void _scheduleRetry() {
    if (!_want || (_retry?.isActive ?? false)) return;
    status.value = SourceStatus.disconnected;
    _retry = Timer(const Duration(seconds: 5), () {
      _retry = null;
      if (_want) _open();
    });
  }

  @override
  void disconnect() {
    _want = false;
    _retry?.cancel();
    _sub?.cancel();
    _client?.disconnect();
    status.value = SourceStatus.disconnected;
  }
}

/// Coba WebSocket dulu. Kalau belum tersambung dalam [wsTimeout],
/// pindah ke MQTT. Dashboard tetap hanya melihat satu sumber.
class AutoTelemetrySource extends TelemetrySource {
  final WebSocketTelemetrySource ws;
  final MqttTelemetrySource mqtt;
  final Duration wsTimeout;

  AutoTelemetrySource({
    required this.ws,
    required this.mqtt,
    this.wsTimeout = const Duration(seconds: 4),
  });

  TelemetrySource? _active;
  StreamSubscription? _dataSub;
  VoidCallback? _statusListener;
  Timer? _timer;

  /// Menampilkan jalur yang sedang dipakai: "ESP32" (WebSocket) atau "MQTT".
  @override
  String get label => _active?.label ?? 'Auto';

  void _detach() {
    _dataSub?.cancel();
    _dataSub = null;
    final l = _statusListener;
    if (l != null) _active?.status.removeListener(l);
    _statusListener = null;
  }

  void _use(TelemetrySource s) {
    _detach();
    _active = s;
    _dataSub = s.stream.listen(push);
    void l() => status.value = s.status.value;
    _statusListener = l;
    s.status.addListener(l);
    status.value = s.status.value;
  }

  @override
  void connect() {
    if (_active != null) return;
    _use(ws);
    ws.connect();
    _timer = Timer(wsTimeout, () {
      if (ws.status.value != SourceStatus.connected) {
        ws.disconnect(); // hentikan retry WebSocket
        _use(mqtt);
        mqtt.connect();
      }
    });
  }

  @override
  void disconnect() {
    _timer?.cancel();
    _detach();
    ws.disconnect();
    mqtt.disconnect();
    _active = null;
    status.value = SourceStatus.disconnected;
  }
}

/// Data simulasi (hanya untuk uji coba tanpa ESP32).
class SimulatedTelemetrySource extends TelemetrySource {
  Timer? _timer;
  final _clock = Stopwatch();
  final _rand = Random();

  @override
  String get label => 'Simulasi';

  @override
  void connect() {
    if (_timer != null) return;

    status.value = SourceStatus.connected;
    _clock.start();
    _timer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => push(_next()),
    );
  }

  @override
  void disconnect() {
    _timer?.cancel();
    _timer = null;
    _clock.stop();
    status.value = SourceStatus.disconnected;
  }

  double _noise(double amount) => (_rand.nextDouble() - 0.5) * 2 * amount;

  TelemetrySample _next() {
    final t = _clock.elapsedMilliseconds / 1000.0;

    final rpm = (4500 + 3000 * sin(t / 3) + _noise(80)).clamp(1200, 9500);
    final load = rpm / 9500;

    return TelemetrySample(
      rpm: rpm.round(),
      speed: (load * 110).clamp(0, 140),
      tps: (50 + 45 * sin(t / 3 + 0.5) + _noise(1)).clamp(0, 100),
      afr: 13.0 + 0.8 * sin(t / 2) + _noise(0.05),
      battery: 13.8 + 0.2 * sin(t / 5) + _noise(0.02),
      iat: 32 + 2 * sin(t / 20),
      ect: 82 + 4 * sin(t / 15),
      ignition: 10 + 20 * load,
      baseMap: 'Map 1',
    );
  }
}

/// Sumber data yang dipakai aplikasi.
/// Pilih SALAH SATU. Ganti IP/host sesuai ESP32 dan broker Anda.

//1) Fake ESP di laptop
// final TelemetrySource telemetrySource =
//     WebSocketTelemetrySource('ws://localhost:81');

// 2) ESP32 asli lewat WebSocket saja
// final TelemetrySource telemetrySource =
//     WebSocketTelemetrySource('ws://192.168.4.1:81');

// 3) WebSocket + MQTT (otomatis pilih jalur)
// final TelemetrySource telemetrySource = AutoTelemetrySource(
//   ws: WebSocketTelemetrySource('ws://192.168.4.1:81'),
//   mqtt: MqttTelemetrySource(
//     host: '192.168.1.10',
//     motorId: '1',
//     username: 'juken5',
//     password: 'GANTI_PASSWORD',
//   ),
// );

// 4) AKTIF: ESP32 -> EMQX Cloud -> aplikasi
final TelemetrySource telemetrySource = MqttTelemetrySource(
  host: 'f17d1f7a.ala.asia-southeast1.emqxsl.com',
  motorId: '1',
  customTopic: 'motor/juken5/live',
  username: 'telemetri_juken',
  password: '00000000',
);