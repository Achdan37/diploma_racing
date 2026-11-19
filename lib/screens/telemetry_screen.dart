import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../data/telemetry_source.dart';
import 'motor_service.dart';
import 'session_service.dart';
import 'telemetry_charts.dart';
import 'telemetry_widgets.dart';

class TelemetryScreen extends StatefulWidget {
  final bool showAppBar;

  const TelemetryScreen({
    super.key,
    this.showAppBar = true,
  });

  @override
  State<TelemetryScreen> createState() => _TelemetryScreenState();
}

class _TelemetryScreenState extends State<TelemetryScreen> {
  // Data dianggap terputus kalau tidak ada pembacaan baru selama ini
  static const _staleAfter = Duration(seconds: 3);

  // Riwayat untuk grafik: 1 titik per detik, simpan 60 detik terakhir
  static const _historyLength = 60;

  // Batas atas gauge (sesuaikan dengan motor kamu)
  static const _maxRpm = 12000.0;
  static const _maxSpeed = 160.0;

  final app = AppState.instance;
  final _motorService = MotorService();
  final _sessionService = SessionService();

  StreamSubscription<TelemetrySample>? _sub;
  Timer? _uiTimer;

  String? selectedMotorId;
  bool isRecording = false;

  // Status pemuatan daftar motor dari server
  bool isLoadingMotors = true;
  String? motorError;

  // Status pengiriman sesi ke server
  bool isUploading = false;
  String cloudStatus = 'Belum ada sesi';

  DateTime? startedAt;

  int elapsedSeconds = 0;
  int sampleCount = 0;
  int missedSeconds = 0;

  Timer? recordingTimer;
  final Stopwatch recordClock = Stopwatch();

  final List<TelemetrySample> samples = [];
  final List<int> sampleTimesMs = [];

  // Riwayat 60 detik terakhir untuk grafik
  final List<TelemetrySample> _history = [];

  @override
  void initState() {
    super.initState();
    loadMotors();

    // Sambungkan ke sumber data dan dengarkan pembacaan baru
    telemetrySource.connect();
    _sub = telemetrySource.stream.listen((_) {
      if (mounted) setState(() {});
    });

    // Tiap detik: catat titik grafik + segarkan status "terputus"
    _uiTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final sample = latest;
      if (sample != null && hasFreshData && !typeMismatch) {
        _history.add(sample);
        if (_history.length > _historyLength) {
          _history.removeAt(0);
        }
      }
      if (mounted) setState(() {});
    });
  }

  TelemetrySample? get latest => telemetrySource.latest;

  Duration? get dataAge {
    final at = telemetrySource.lastAt;
    return at == null ? null : DateTime.now().difference(at);
  }

  bool get hasFreshData {
    final age = dataAge;
    return age != null && age < _staleAfter;
  }

  // True kalau ESP32 mengirim "type" dan tidak sama dengan type motor
  // yang dipilih. Kalau ESP32 tidak mengirim "type", tidak ada pengecekan.
  bool get typeMismatch {
    final motor = selectedMotor;
    final sentType = latest?.motorType;
    if (motor == null || sentType == null || !hasFreshData) return false;
    return sentType != motor.type;
  }

  // Ambil daftar motor terbaru dari server
  Future<void> loadMotors() async {
    setState(() {
      isLoadingMotors = true;
      motorError = null;
    });

    final error = await _motorService.fetchMotors();
    if (!mounted) return;

    setState(() {
      isLoadingMotors = false;
      motorError = error;
    });
  }

  // Motor yang dipilih. Kalau pilihan sudah tidak ada (mis. motor dihapus
  // di tab Motor), otomatis pakai motor pertama.
  MotorItem? get selectedMotor {
    for (final motor in app.motors) {
      if (motor.id == selectedMotorId) {
        return motor;
      }
    }

    return app.motors.isNotEmpty ? app.motors.first : null;
  }

  String get durationText {
    final minutes = elapsedSeconds ~/ 60;
    final seconds = elapsedSeconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void startRecording() {
    final motor = selectedMotor;

    if (motor == null) {
      showMessage('Pilih motor terlebih dahulu.');
      return;
    }

    if (!hasFreshData) {
      showMessage(
        'Belum ada data dari ${telemetrySource.label}. '
        'Pastikan sumber data terhubung.',
      );
      return;
    }

    if (typeMismatch) {
      showMessage(
        'Data yang masuk bertipe ${latest?.motorType}, tidak cocok dengan '
        '${motor.name} (tipe ${motor.type}). Periksa motor yang dipilih.',
      );
      return;
    }

    startedAt = DateTime.now();
    recordClock
      ..reset()
      ..start();

    setState(() {
      isRecording = true;
      elapsedSeconds = 0;
      sampleCount = 0;
      missedSeconds = 0;
      samples.clear();
      sampleTimesMs.clear();
    });

    // Tiap detik ambil pembacaan terakhir. Kalau data terputus atau tipenya
    // tidak cocok, detik itu dilewati (tidak diisi data lama/salah).
    recordingTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) {
        final sample = latest;

        setState(() {
          elapsedSeconds++;

          if (sample != null && hasFreshData && !typeMismatch) {
            samples.add(sample);
            sampleTimesMs.add(recordClock.elapsedMilliseconds);
            sampleCount++;
          } else {
            missedSeconds++;
          }
        });
      },
    );
  }

  Future<void> stopRecording() async {
    recordingTimer?.cancel();
    recordingTimer = null;
    recordClock.stop();

    final motor = selectedMotor;

    if (samples.isEmpty || motor == null) {
      setState(() {
        isRecording = false;
      });

      showMessage('Tidak ada data yang terekam, sesi tidak disimpan.');
      return;
    }

    final recordedSamples = List<TelemetrySample>.from(samples);
    final recordedTimes = List<int>.from(sampleTimesMs);

    final rpmValues = recordedSamples.map((e) => e.rpm).toList();
    final speedValues = recordedSamples.map((e) => e.speed).toList();
    final afrValues = recordedSamples.map((e) => e.afr).toList();
    final ectValues = recordedSamples.map((e) => e.ect).toList();
    final batteryValues = recordedSamples.map((e) => e.battery).toList();

    final sessionId = SessionService.newUuid();
    final endedAt = DateTime.now();
    final started =
        startedAt ?? endedAt.subtract(Duration(seconds: elapsedSeconds));

    app.addSession(
      SessionRecord(
        id: sessionId,
        motorName: motor.name,
        plate: motor.plate,
        mechanic: app.currentName,
        date: endedAt,
        durationSeconds: elapsedSeconds,
        maxRpm: rpmValues.reduce((a, b) => a > b ? a : b),
        avgRpm: rpmValues.reduce((a, b) => a + b) / rpmValues.length,
        maxSpeed: speedValues.reduce((a, b) => a > b ? a : b),
        avgAfr: afrValues.reduce((a, b) => a + b) / afrValues.length,
        maxEct: ectValues.reduce((a, b) => a > b ? a : b),
        minBattery: batteryValues.reduce((a, b) => a < b ? a : b),
      ),
    );

    final duration = durationText;
    final count = sampleCount;
    final missed = missedSeconds;

    setState(() {
      isRecording = false;
      isUploading = true;
    });

    // Kirim sesi ke server
    final error = await _sessionService.uploadSession(
      clientUuid: sessionId,
      motorId: motor.id,
      startedAt: started,
      endedAt: endedAt,
      elapsedSeconds: elapsedSeconds,
      samples: recordedSamples,
      timesMs: recordedTimes,
    );

    if (error == null) app.markSessionSynced(sessionId);

    if (!mounted) return;

    setState(() {
      isUploading = false;
      cloudStatus = error == null ? 'Tersinkron' : 'Gagal tersinkron';
    });

    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(error == null ? 'Sesi Tersimpan' : 'Sesi Belum Terkirim'),
        content: Text(
          'Durasi: $duration\n'
          'Jumlah sampel: $count\n'
          '${missed > 0 ? 'Data terputus/tidak cocok: $missed detik tidak tercatat.\n' : ''}'
          '\n'
          '${error == null ? 'Sesi berhasil disimpan ke server.' : 'Sesi tersimpan di perangkat, tetapi gagal dikirim ke server:\n$error'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    recordingTimer?.cancel();
    _uiTimer?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  // Isi kartu "Pilih Motor": loading, error, kosong, atau dropdown
  Widget _buildMotorPicker() {
    if (isLoadingMotors && app.motors.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (motorError != null && app.motors.isEmpty) {
      return Row(
        children: [
          const Icon(Icons.cloud_off, color: Colors.grey),
          const SizedBox(width: 10),
          Expanded(child: Text(motorError!)),
          TextButton(
            onPressed: loadMotors,
            child: const Text('Coba lagi'),
          ),
        ],
      );
    }

    if (app.motors.isEmpty) {
      return const Text(
        'Belum ada motor. Tambahkan dulu di tab Motor.',
      );
    }

    return DropdownButtonFormField<String>(
      value: selectedMotor?.id,
      isExpanded: true,
      decoration: const InputDecoration(
        border: OutlineInputBorder(),
      ),
      items: app.motors.map((motor) {
        return DropdownMenuItem(
          value: motor.id,
          child: Text(
            motor.plate.isEmpty
                ? motor.name
                : '${motor.name} • ${motor.plate}',
          ),
        );
      }).toList(),
      onChanged: isRecording
          ? null
          : (value) {
              // Ganti motor: kosongkan data lama supaya dashboard kembali
              // "--" sampai data dari motor yang dipilih masuk.
              telemetrySource.clear();
              setState(() {
                _history.clear();
                selectedMotorId = value;
              });
            },
    );
  }

  // Peringatan kalau data dari ESP32 bukan untuk motor yang dipilih
  Widget _buildMismatchWarning() {
    final motor = selectedMotor;
    if (!typeMismatch || motor == null) return const SizedBox.shrink();

    return Card(
      color: Colors.orange.shade50,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const Icon(Icons.warning_amber, color: Colors.orange),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Data yang masuk bertipe ${latest?.motorType}, tidak cocok '
                'dengan ${motor.name} (tipe ${motor.type}). '
                'Pastikan ESP32 terpasang di motor yang dipilih.',
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Kartu status sumber data (ESP32 / simulasi)
  Widget _buildSourceTile() {
    final age = dataAge;

    String statusText;
    Color statusColor;

    if (hasFreshData && typeMismatch) {
      statusText = 'Tipe tidak cocok';
      statusColor = Colors.orange;
    } else if (hasFreshData) {
      statusText = 'Terhubung';
      statusColor = Colors.green;
    } else if (age == null) {
      statusText = 'Menunggu data';
      statusColor = Colors.orange;
    } else {
      statusText = 'Data terputus';
      statusColor = Colors.red;
    }

    return ListTile(
      leading: const Icon(Icons.memory),
      title: Text(telemetrySource.label),
      subtitle: Text(
        age == null
            ? 'Belum ada data masuk'
            : 'Data terakhir ${age.inSeconds} detik lalu',
      ),
      trailing: Text(
        statusText,
        style: TextStyle(
          color: statusColor,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  // Tombol rekam melayang (kanan bawah)
  Widget _buildFloatingRecord() {
    final color =
        isRecording ? Colors.red : Theme.of(context).colorScheme.primary;

    final Widget icon = isUploading
        ? const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: Colors.white,
            ),
          )
        : Icon(
            isRecording ? Icons.stop_rounded : Icons.fiber_manual_record,
            color: Colors.white,
          );

    final String label = isUploading
        ? 'Menyimpan...'
        : (isRecording ? durationText : 'Rekam');

    return Material(
      color: color,
      elevation: 6,
      borderRadius: BorderRadius.circular(32),
      child: InkWell(
        borderRadius: BorderRadius.circular(32),
        onTap: isUploading
            ? null
            : (isRecording ? stopRecording : startRecording),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                icon,
                const SizedBox(width: 10),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                if (isRecording) ...[
                  const SizedBox(width: 10),
                  Text(
                    '$sampleCount sampel',
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _fmt(num? value, {int decimals = 0}) {
    if (value == null) return '--';
    return value.toStringAsFixed(decimals);
  }

  List<double> _series(num Function(TelemetrySample) pick) =>
      _history.map((e) => pick(e).toDouble()).toList();

  // Panel sensor: kartu bergaya khusus per sensor + sparkline riwayat
  Widget _buildSensorPanel(bool dim, TelemetrySample? t) {
    final cards = <Widget>[
      ThrottleCard(
        value: t?.tps.toDouble(),
        history: _series((e) => e.tps),
        dim: dim,
      ),
      AfrCard(
        value: t?.afr.toDouble(),
        history: _series((e) => e.afr),
        dim: dim,
      ),
      TempCard(
        value: t?.ect.toDouble(),
        history: _series((e) => e.ect),
        dim: dim,
      ),
      BatteryCard(
        value: t?.battery.toDouble(),
        history: _series((e) => e.battery),
        dim: dim,
      ),
    ];

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 700 ? 2 : 1;
            final w = (c.maxWidth - (cols - 1) * 12) / cols;

            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final card in cards) SizedBox(width: w, child: card),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: MiniStatCard(
                  icon: Icons.air,
                  title: 'IAT',
                  value: _fmt(t?.iat),
                  unit: '°C',
                  accent: Colors.cyan,
                  dim: dim,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MiniStatCard(
                  icon: Icons.flash_on,
                  title: 'Ignition Angle',
                  value: _fmt(t?.ignition, decimals: 1),
                  unit: '°',
                  accent: Colors.amber,
                  dim: dim,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MiniStatCard(
                  icon: Icons.map_outlined,
                  title: 'Base Map',
                  value: t?.baseMap ?? '--',
                  unit: '',
                  accent: Colors.indigo,
                  dim: dim,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Dengarkan perubahan AppState supaya daftar motor ikut diperbarui
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        final t = latest;
        final dim = !hasFreshData || typeMismatch;

        final content = Stack(
          children: [
            Positioned.fill(
              child: SingleChildScrollView(
                // bawah dilebihkan supaya konten terakhir tidak tertutup tombol
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Monitoring Telemetri',
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 5),

                    const Text(
                      'Data telemetri ECU Juken 5',
                      style: TextStyle(color: Colors.grey),
                    ),

                    const SizedBox(height: 18),

                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Pilih Motor',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Muat ulang daftar motor',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: (isLoadingMotors || isRecording)
                                      ? null
                                      : loadMotors,
                                  icon: const Icon(Icons.refresh),
                                ),
                              ],
                            ),

                            const SizedBox(height: 4),

                            _buildMotorPicker(),
                          ],
                        ),
                      ),
                    ),

                    _buildMismatchWarning(),

                    const SizedBox(height: 12),

                    const Text(
                      'Data Telemetri',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 8),

                    // Dua gauge utama
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: ArcGauge(
                            title: 'RPM',
                            icon: Icons.speed,
                            value: t?.rpm.toDouble(),
                            maxValue: _maxRpm,
                            unit: 'RPM',
                            majorStep: 2000,
                            labelDivisor: 1000,
                            scaleNote: '×1000',
                            history: _series((e) => e.rpm),
                            dim: dim,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ArcGauge(
                            title: 'Kecepatan',
                            icon: Icons.two_wheeler,
                            value: t?.speed.toDouble(),
                            maxValue: _maxSpeed,
                            unit: 'km/h',
                            majorStep: 20,
                            history: _series((e) => e.speed),
                            dim: dim,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    const Text(
                      'Sensor Real-time',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 8),

                    _buildSensorPanel(dim, t),

                    const SizedBox(height: 16),

                    Card(
                      child: Column(
                        children: [
                          _buildSourceTile(),
                          const Divider(height: 1),
                          ListTile(
                            leading: const Icon(Icons.cloud),
                            title: const Text('Cloud'),
                            trailing: isUploading
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(cloudStatus),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Tombol rekam melayang di kanan bawah
            Positioned(
              right: 16,
              bottom: 16,
              child: _buildFloatingRecord(),
            ),
          ],
        );

        if (!widget.showAppBar) {
          return SafeArea(child: content);
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text('Dashboard Telemetri'),
          ),
          body: content,
        );
      },
    );
  }
}