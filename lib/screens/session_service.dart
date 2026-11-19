import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../data/app_state.dart';
import 'auth_service.dart';

/// Satu mekanik untuk dropdown filter riwayat (khusus owner).
class MechanicOption {
  final String id;
  final String name;

  const MechanicOption(this.id, this.name);
}

/// Semua fungsi mengembalikan null jika berhasil, atau pesan error.
class SessionService {
  final _auth = AuthService();
  final _app = AppState.instance;

  /// ID unik sesi (UUID v4) untuk kolom sessions.client_uuid.
  static String newUuid() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
    return '${h(0)}${h(1)}${h(2)}${h(3)}-${h(4)}${h(5)}-${h(6)}${h(7)}-'
        '${h(8)}${h(9)}-${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
  }

  // 'Map 1' -> 1 (kolom telemetry.base_map bertipe angka)
  int? _mapNumber(String baseMap) {
    final m = RegExp(r'\d+').firstMatch(baseMap);
    return m == null ? null : int.parse(m.group(0)!);
  }

  double _toDouble(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  Future<String?> _call(
    String method,
    String path, {
    Map<String, dynamic>? body,
    void Function(dynamic data)? onOk,
    Set<int> alsoOk = const {},
    void Function(Map<String, String> headers)? onHeaders,
    Duration timeout = const Duration(seconds: 10),
    String fallbackError = 'Terjadi kesalahan',
  }) async {
    try {
      final token = await _auth.getToken();
      if (token == null) return 'Sesi habis, silakan login ulang';

      final uri = Uri.parse('${_auth.baseUrl}$path');
      final headers = {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

      final Future<http.Response> req = switch (method) {
        'GET' => http.get(uri, headers: headers),
        'POST' => http.post(uri, headers: headers, body: jsonEncode(body)),
        'DELETE' => http.delete(uri, headers: headers),
        _ => throw ArgumentError('Method tidak didukung: $method'),
      };

      final res = await req.timeout(timeout);
      final data = jsonDecode(res.body);

      final ok = (res.statusCode >= 200 && res.statusCode < 300) ||
          alsoOk.contains(res.statusCode);
      if (ok) {
        onHeaders?.call(res.headers);
        onOk?.call(data);
        return null;
      }
      return (data is Map ? data['message'] : null) ?? fallbackError;
    } on TimeoutException {
      return 'Koneksi timeout, coba lagi';
    } on SocketException {
      return 'Tidak dapat terhubung ke server';
    } catch (e) {
      return 'Error: $e';
    }
  }

  /// Kirim satu sesi rekaman ke server.
  /// Aman dikirim ulang: server tidak menyimpan dobel untuk clientUuid yang sama.
  Future<String?> uploadSession({
    required String clientUuid,
    required String motorId,
    required DateTime startedAt,
    required DateTime endedAt,
    required int elapsedSeconds,
    required List<TelemetrySample> samples,
    List<int>? timesMs, // waktu tiap sampel (ms sejak mulai rekam)
  }) {
    return _call(
      'POST',
      '/api/sessions',
      timeout: const Duration(seconds: 30),
      fallbackError: 'Gagal menyimpan sesi',
      body: {
        'clientUuid': clientUuid,
        'motorId': int.tryParse(motorId) ?? motorId,
        'startedAt': startedAt.toUtc().toIso8601String(),
        'endedAt': endedAt.toUtc().toIso8601String(),
        'elapsedSeconds': elapsedSeconds,
        'samples': [
          for (var i = 0; i < samples.length; i++)
            {
              'timeMs': (timesMs != null && i < timesMs.length)
                  ? timesMs[i]
                  : (i + 1) * 1000,
              'rpm': samples[i].rpm,
              'speed': samples[i].speed,
              'tps': samples[i].tps,
              'afr': samples[i].afr,
              'batteryVoltage': samples[i].battery,
              'iat': samples[i].iat,
              'ect': samples[i].ect,
              'ignitionAngle': samples[i].ignition,
              'baseMap': _mapNumber(samples[i].baseMap),
            },
        ],
      },
    );
  }

  /// Total sesi di server yang cocok dengan filter pada pemanggilan terakhir.
  int totalSessions = 0;

  /// Jumlah sesi yang diterima pada pemanggilan fetchSessions terakhir.
  int lastReceived = 0;

  /// Daftar mekanik untuk filter (diisi oleh fetchMechanics, khusus owner).
  List<MechanicOption> mechanics = [];

  /// Ambil satu halaman riwayat (maksimal 5 sesi per panggilan).
  /// offset = 0 : muat ulang dari awal, daftar diganti.
  /// offset > 0 : tambahkan halaman berikutnya ke daftar yang sudah ada.
  /// from/to memakai waktu lokal: from ikut, to tidak ikut.
  Future<String?> fetchSessions({
    int offset = 0,
    String? motorId,
    String? mechanicId,
    DateTime? from,
    DateTime? to,
  }) {
    final query = <String, String>{
      'limit': '5',
      'offset': '$offset',
      if (motorId != null) 'motorId': motorId,
      if (mechanicId != null) 'userId': mechanicId,
      if (from != null) 'from': from.toUtc().toIso8601String(),
      if (to != null) 'to': to.toUtc().toIso8601String(),
    };
    final path =
        Uri(path: '/api/sessions', queryParameters: query).toString();

    int? headerTotal;

    return _call(
      'GET',
      path,
      timeout: const Duration(seconds: 20),
      fallbackError: 'Gagal memuat riwayat sesi',
      onHeaders: (headers) {
        headerTotal = int.tryParse(headers['x-total-count'] ?? '');
      },
      onOk: (data) {
        final list = (data as List).map((r) {
          return SessionRecord(
            id: r['clientUuid'].toString(),
            motorName: (r['motorName'] ?? '-').toString(),
            plate: '',
            mechanic: (r['mechanicName'] ?? '-').toString(),
            date: DateTime.parse(r['endedAt'].toString()).toLocal(),
            durationSeconds: _toDouble(r['elapsedSeconds']).round(),
            maxRpm: _toDouble(r['maxRpm']).round(),
            avgRpm: _toDouble(r['avgRpm']),
            maxSpeed: _toDouble(r['maxSpeed']),
            avgAfr: _toDouble(r['avgAfr']),
            maxEct: _toDouble(r['maxEct']),
            minBattery: _toDouble(r['minBattery']),
            synced: true,
          );
        }).toList();

        lastReceived = list.length;
        // Kalau header total tidak terbaca, perkirakan: halaman penuh
        // berarti kemungkinan masih ada sesi berikutnya.
        totalSessions =
            headerTotal ?? (offset + list.length + (list.length >= 5 ? 1 : 0));

        if (offset == 0) {
          _app.setSessions(list);
        } else {
          final merged = [..._app.sessions];
          final ids = merged.map((s) => s.id).toSet();
          for (final s in list) {
            if (ids.add(s.id)) merged.add(s);
          }
          _app.setSessions(merged);
        }
      },
    );
  }

  /// Ambil daftar mekanik untuk dropdown filter (hanya owner yang boleh).
  Future<String?> fetchMechanics() {
    return _call(
      'GET',
      '/api/accounts',
      fallbackError: 'Gagal memuat daftar mekanik',
      onOk: (data) {
        mechanics = [
          for (final r in (data as List))
            MechanicOption(
              r['id'].toString(),
              (r['name'] ?? r['username'] ?? '-').toString(),
            ),
        ];
      },
    );
  }

  /// Hapus sesi. Sesi yang belum pernah terkirim ke server cukup dihapus lokal.
  Future<String?> deleteSession(SessionRecord session) async {
    if (!session.synced) {
      _app.deleteSession(session.id);
      return null;
    }

    return _call(
      'DELETE',
      '/api/sessions/${session.id}',
      alsoOk: const {404}, // sudah tidak ada di server -> anggap berhasil
      fallbackError: 'Gagal menghapus sesi',
      onOk: (_) => _app.deleteSession(session.id),
    );
  }
}