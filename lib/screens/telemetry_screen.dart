import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../data/telemetry_source.dart';
import 'ecu_dashboard.dart';
import 'motor_service.dart';
import 'session_service.dart';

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

  // Batas atas bar RPM (sesuaikan dengan motor kamu)
  static const _maxRpm = 16000.0;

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

  @override
  void initState() {
    super.initState();
    loadMotors();

    // Sambungkan ke sumber data dan dengarkan pembacaan baru
    telemetrySource.connect();
    _sub = telemetrySource.stream.listen((_) {
      if (mounted) setState(() {});
    });

    // Tiap detik: segarkan status "terputus"
    _uiTimer = Timer.periodic(const Duration(seconds: 1), (_) {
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
                // Latar kartu selalu terang, jadi teks dipaksa gelap
                // supaya terbaca di mode gelap maupun terang.
                style: TextStyle(color: Colors.brown.shade900),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Status sumber data: teks + warna (dipakai pill di header dan kartu bawah)
  (String, Color) _statusInfo() {
    if (hasFreshData && typeMismatch) return ('Tipe tidak cocok', Colors.orange);
    if (hasFreshData) return ('Terhubung', Colors.green);
    if (dataAge == null) return ('Menunggu data', Colors.orange);
    return ('Data terputus', Colors.red);
  }

  // Pill status kecil di pojok kanan atas header
  Widget _buildStatusPill() {
    final (text, color) = _statusInfo();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w600,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }

  // Judul bagian dengan ikon bulat berwarna
  Widget _sectionTitle(IconData icon, String text) {
    final c = Theme.of(context).colorScheme.primary;

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: c.withOpacity(0.10),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: c),
        ),
        const SizedBox(width: 10),
        Text(
          text,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  // Kartu status sumber data (ESP32 / simulasi)
  Widget _buildSourceTile() {
    final age = dataAge;
    final (statusText, statusColor) = _statusInfo();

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

  // Ubah nilai sensor jadi fraksi 0..1 untuk meter mini
  double? _frac(num? v, double min, double max) {
    if (v == null) return null;
    return ((v - min) / (max - min)).clamp(0.0, 1.0).toDouble();
  }

  // Teks status singkat tiap sensor (tampil di pojok kotak)
  String? _tpsStatus(num? v) {
    if (v == null) return null;
    if (v < 3) return 'Idle';
    if (v <= 85) return 'Gas';
    return 'Full';
  }

  String? _iatStatus(num? v) {
    if (v == null) return null;
    if (v < 20) return 'Dingin';
    if (v <= 50) return 'Normal';
    return 'Panas';
  }

  String? _afrStatus(num? v) {
    if (v == null) return null;
    if (v < 12.5) return 'Rich';
    if (v <= 14.7) return 'Ideal';
    return 'Lean';
  }

  String? _ectStatus(num? v) {
    if (v == null) return null;
    if (v < 60) return 'Dingin';
    if (v <= 105) return 'Normal';
    if (v <= 115) return 'Panas';
    return 'Overheat';
  }

  String? _voltStatus(num? v) {
    if (v == null) return null;
    if (v < 10.0) return 'Lemah';
    if (v < 12.4) return 'Rendah';
    if (v <= 15.0) return 'Normal';
    return 'Over Charge';
  }

  // Warna tiap sensor menurut kondisinya (null = belum ada data)
  Color? _tpsColor(num? v) {
    if (v == null) return null;
    if (v < 3) return Colors.lightBlueAccent;
    if (v <= 85) return Colors.greenAccent;
    return Colors.redAccent;
  }

  Color? _iatColor(num? v) {
    if (v == null) return null;
    if (v < 20) return Colors.lightBlueAccent;
    if (v <= 50) return Colors.greenAccent;
    if (v <= 70) return Colors.orange;
    return Colors.redAccent;
  }

  Color? _afrColor(num? v) {
    if (v == null) return null;
    if (v < 12.5) return Colors.orange; // rich
    if (v <= 14.7) return Colors.greenAccent; // ideal
    return Colors.lightBlueAccent; // lean
  }

  Color? _ectColor(num? v) {
    if (v == null) return null;
    if (v < 60) return Colors.lightBlueAccent;
    if (v <= 105) return Colors.greenAccent;
    if (v <= 115) return Colors.orange;
    return Colors.redAccent;
  }

  Color? _voltColor(num? v) {
    if (v == null) return null;
    if (v < 10.0) return Colors.redAccent;
    if (v < 12.4) return Colors.orange;
    if (v <= 15.0) return Colors.greenAccent;
    return Colors.orange;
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
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                child: Center(
                  // Di layar lebar (Chrome) konten dibatasi dan diratakan tengah
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Header: judul + status koneksi
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Monitoring Telemetri',
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  SizedBox(height: 4),
                                  Text(
                                    'Data telemetri ECU Juken 5',
                                    style: TextStyle(color: Colors.grey),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            _buildStatusPill(),
                          ],
                        ),

                        const SizedBox(height: 20),

                        Card(
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                            side: BorderSide(
                              color: Colors.grey.withOpacity(0.25),
                            ),
                          ),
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
                                      onPressed:
                                          (isLoadingMotors || isRecording)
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

                        const SizedBox(height: 24),

                        _sectionTitle(Icons.speed, 'Data Telemetri'),

                        const SizedBox(height: 12),

                        // Satu kartu besar gaya layar ECU
                        EcuDashboard(
                          rpm: t?.rpm.toDouble(),
                          maxRpm: _maxRpm,
                          redline: 0.875, // zona merah mulai 14.000
                          dim: dim,
                          tiles: [
                            // TPS: bar terisi hijau -> kuning -> merah
                            EcuTile('TPS', _fmt(t?.tps),
                                unit: '%',
                                color: _tpsColor(t?.tps),
                                status: _tpsStatus(t?.tps),
                                fraction: _frac(t?.tps, 0, 100),
                                meter: EcuMeter.fill,
                                barColors: const [
                                  Colors.greenAccent,
                                  Colors.amber,
                                  Colors.redAccent,
                                ],
                                captions: const ['Idle', 'Full']),
                            // IAT: dingin - normal - panas
                            EcuTile('IAT', _fmt(t?.iat),
                                unit: '°C',
                                color: _iatColor(t?.iat),
                                status: _iatStatus(t?.iat),
                                fraction: _frac(t?.iat, 0, 80),
                                meter: EcuMeter.zones,
                                barColors: const [
                                  Colors.lightBlueAccent,
                                  Colors.lightBlueAccent,
                                  Colors.greenAccent,
                                  Colors.greenAccent,
                                  Colors.orange,
                                  Colors.orange,
                                  Colors.redAccent,
                                  Colors.redAccent,
                                ],
                                barStops: const [
                                  0, 0.24, 0.26, 0.61, 0.64, 0.86, 0.89, 1
                                ],
                                captions: const ['Dingin', 'Normal', 'Panas']),
                            // AFR: rich - ideal - lean
                            EcuTile('AFR', _fmt(t?.afr, decimals: 1),
                                color: _afrColor(t?.afr),
                                status: _afrStatus(t?.afr),
                                fraction: _frac(t?.afr, 10, 18),
                                meter: EcuMeter.zones,
                                barColors: const [
                                  Colors.orange,
                                  Colors.orange,
                                  Colors.greenAccent,
                                  Colors.greenAccent,
                                  Colors.lightBlueAccent,
                                  Colors.lightBlueAccent,
                                ],
                                barStops: const [0, 0.30, 0.33, 0.57, 0.60, 1],
                                captions: const ['Rich', 'Ideal', 'Lean']),
                            // ECT: dingin - normal - panas - overheat
                            EcuTile('ECT', _fmt(t?.ect),
                                unit: '°C',
                                color: _ectColor(t?.ect),
                                status: _ectStatus(t?.ect),
                                fraction: _frac(t?.ect, 40, 130),
                                meter: EcuMeter.zones,
                                barColors: const [
                                  Colors.lightBlueAccent,
                                  Colors.lightBlueAccent,
                                  Colors.greenAccent,
                                  Colors.greenAccent,
                                  Colors.orange,
                                  Colors.orange,
                                  Colors.redAccent,
                                  Colors.redAccent,
                                ],
                                barStops: const [
                                  0, 0.21, 0.23, 0.71, 0.73, 0.82, 0.84, 1
                                ],
                                captions: const ['Dingin', 'Normal', 'Panas']),
                            // Voltage: ikon baterai
                            EcuTile('Voltage', _fmt(t?.battery, decimals: 1),
                                unit: 'V',
                                color: _voltColor(t?.battery),
                                status: _voltStatus(t?.battery),
                                fraction: _frac(t?.battery, 11, 14.5),
                                meter: EcuMeter.battery),
                          ],
                        ),

                        const SizedBox(height: 24),

                        Card(
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                            side: BorderSide(
                              color: Colors.grey.withOpacity(0.25),
                            ),
                          ),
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