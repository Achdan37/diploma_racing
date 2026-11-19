import 'package:flutter/material.dart';

import '../data/app_state.dart';
import 'motor_service.dart';
import 'session_service.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  static const _all = 'Semua';

  final app = AppState.instance;
  final _service = SessionService();
  final _motorService = MotorService();

  // Filter dikirim ke server (bukan disaring di HP), karena HP hanya
  // memegang beberapa sesi terbaru sekaligus.
  String selectedMotorId = _all;
  String selectedMechanicId = _all;
  DateTimeRange? selectedRange;

  // Status pemuatan riwayat dari server
  bool isLoading = true;
  bool isLoadingMore = false;
  String? loadError;

  // Jumlah sesi dari server yang sudah dimuat = offset halaman berikutnya
  int _loaded = 0;

  @override
  void initState() {
    super.initState();
    loadSessions();

    // Daftar kendaraan untuk dropdown filter (kalau belum pernah dimuat)
    if (app.motors.isEmpty) {
      _motorService.fetchMotors();
    }

    // Daftar mekanik untuk dropdown filter (khusus owner)
    if (isOwner) {
      _service.fetchMechanics().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  bool get isOwner => app.currentRole == 'Owner';

  // ---- Filter yang dikirim ke server --------------------------------------

  String? get _motorParam =>
      app.motors.any((m) => m.id == selectedMotorId) ? selectedMotorId : null;

  String? get _mechanicParam {
    if (!isOwner) return null;
    return _service.mechanics.any((m) => m.id == selectedMechanicId)
        ? selectedMechanicId
        : null;
  }

  // Batas hari memakai waktu lokal: dari 00.00 hari pertama sampai
  // 00.00 sehari setelah hari terakhir (batas akhir tidak ikut).
  DateTime? get _from {
    final r = selectedRange;
    if (r == null) return null;
    return DateTime(r.start.year, r.start.month, r.start.day);
  }

  DateTime? get _to {
    final r = selectedRange;
    if (r == null) return null;
    return DateTime(r.end.year, r.end.month, r.end.day + 1);
  }

  bool get hasActiveFilter =>
      _motorParam != null || _mechanicParam != null || selectedRange != null;

  bool get hasMore => _loaded < _service.totalSessions;

  // ---- Memuat data --------------------------------------------------------

  // Muat dari awal (5 sesi terbaru yang cocok dengan filter)
  Future<void> loadSessions() async {
    setState(() {
      isLoading = true;
      loadError = null;
    });

    final error = await _service.fetchSessions(
      motorId: _motorParam,
      mechanicId: _mechanicParam,
      from: _from,
      to: _to,
    );
    if (!mounted) return;

    setState(() {
      isLoading = false;
      loadError = error;
      _loaded = error == null ? _service.lastReceived : 0;
    });
  }

  // Tambah 5 sesi berikutnya ke bawah daftar
  Future<void> loadMore() async {
    if (isLoadingMore || isLoading) return;

    setState(() {
      isLoadingMore = true;
      loadError = null;
    });

    final error = await _service.fetchSessions(
      offset: _loaded,
      motorId: _motorParam,
      mechanicId: _mechanicParam,
      from: _from,
      to: _to,
    );
    if (!mounted) return;

    setState(() {
      isLoadingMore = false;
      loadError = error;
      if (error == null) {
        _loaded += _service.lastReceived;
        // Server tidak punya sesi lagi: hentikan tombol "muat lagi"
        if (_service.lastReceived == 0) {
          _service.totalSessions = _loaded;
        }
      }
    });
  }

  void resetFilters() {
    setState(() {
      selectedMotorId = _all;
      selectedMechanicId = _all;
      selectedRange = null;
    });
    loadSessions();
  }

  // ---- Tanggal ------------------------------------------------------------

  String formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.year} '
        '${date.hour.toString().padLeft(2, '0')}:'
        '${date.minute.toString().padLeft(2, '0')}';
  }

  String _shortDate(DateTime d) {
    return '${d.day.toString().padLeft(2, '0')}/'
        '${d.month.toString().padLeft(2, '0')}/'
        '${d.year}';
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String get rangeLabel {
    final r = selectedRange;
    if (r == null) return 'Pilih tanggal';
    if (_sameDay(r.start, r.end)) return _shortDate(r.start);
    return '${_shortDate(r.start)} - ${_shortDate(r.end)}';
  }

  // Rentang "N hari terakhir" termasuk hari ini
  DateTimeRange _recentRange(int days) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return DateTimeRange(
      start: today.subtract(Duration(days: days - 1)),
      end: today,
    );
  }

  Future<void> pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: selectedRange,
      helpText: 'Pilih rentang tanggal',
    );

    if (picked == null) return;

    setState(() {
      selectedRange = picked;
    });
    loadSessions();
  }

  Widget _recentChip(String label, int days) {
    final range = _recentRange(days);
    final current = selectedRange;
    final selected = current != null &&
        _sameDay(current.start, range.start) &&
        _sameDay(current.end, range.end);

    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (value) {
        setState(() {
          selectedRange = value ? range : null;
        });
        loadSessions();
      },
    );
  }

  // ---- Tampilan data ------------------------------------------------------

  String formatDuration(int seconds) {
    final minutes = seconds ~/ 60;
    final remaining = seconds % 60;

    return '$minutes menit $remaining detik';
  }

  // 0 berarti kecepatan tidak tercatat (mis. sesi lama sebelum kolom speed ada)
  String speedText(SessionRecord session) {
    return session.maxSpeed > 0
        ? '${session.maxSpeed.toStringAsFixed(0)} km/h'
        : '-';
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> deleteSession(SessionRecord session) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Hapus Riwayat?'),
          content: const Text(
            'Riwayat sesi akan dihapus permanen, '
            'termasuk data telemetrinya.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Hapus'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    final error = await _service.deleteSession(session);
    if (!mounted) return;

    if (error != null) {
      showMessage(error);
      return;
    }

    // Satu sesi di server berkurang: sesuaikan hitungan halaman
    if (session.synced) {
      setState(() {
        if (_loaded > 0) _loaded--;
        if (_service.totalSessions > 0) _service.totalSessions--;
      });
    }

    // Halaman jadi kosong padahal masih ada sesi lain di server
    if (app.sessions.isEmpty && _service.totalSessions > 0) {
      loadSessions();
    }
  }

  void showDetail(SessionRecord session) {
    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Detail Sesi'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _detail('Motor', session.motorName),
                _detail(
                  'Plat',
                  session.plate.isEmpty ? '-' : session.plate,
                ),
                _detail('Mekanik', session.mechanic),
                _detail('Tanggal', formatDate(session.date)),
                _detail(
                  'Durasi',
                  formatDuration(session.durationSeconds),
                ),
                _detail('RPM Maksimum', '${session.maxRpm} RPM'),
                _detail(
                  'RPM Rata-rata',
                  session.avgRpm.toStringAsFixed(0),
                ),
                _detail('Speed Maksimum', speedText(session)),
                _detail(
                  'AFR Rata-rata',
                  session.avgAfr.toStringAsFixed(1),
                ),
                _detail('ECT Maksimum', '${session.maxEct} °C'),
                _detail('Aki Minimum', '${session.minBattery} V'),
                _detail(
                  'Sinkronisasi',
                  session.synced ? 'Tersinkron' : 'Belum sinkron',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Tutup'),
            ),
          ],
        );
      },
    );
  }

  Widget _detail(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 8),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadMore() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: isLoadingMore
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            : OutlinedButton.icon(
                onPressed: loadMore,
                icon: const Icon(Icons.expand_more),
                label: const Text('Muat 5 lagi'),
              ),
      ),
    );
  }

  Widget _buildList(List<SessionRecord> sessions) {
    if (isLoading && sessions.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (sessions.isEmpty) {
      return RefreshIndicator(
        onRefresh: loadSessions,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 80),
            Center(
              child: Text(
                loadError != null
                    ? ''
                    : (hasActiveFilter
                        ? 'Tidak ada sesi untuk filter ini.'
                        : 'Belum ada riwayat sesi.'),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: loadSessions,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        itemCount: sessions.length + (hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == sessions.length) {
            return _buildLoadMore();
          }

          final session = sessions[index];

          return Card(
            child: ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.history),
              ),
              title: Text(
                session.motorName,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                '${formatDate(session.date)}\n'
                'RPM max: ${session.maxRpm}'
                '${session.maxSpeed > 0 ? ' • Speed max: ${speedText(session)}' : ''}'
                '${session.synced ? '' : '\nBelum sinkron'}',
              ),
              isThreeLine: true,
              trailing: PopupMenuButton(
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'detail',
                    child: Text('Detail'),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('Hapus'),
                  ),
                ],
                onSelected: (value) {
                  if (value == 'detail') {
                    showDetail(session);
                  } else {
                    deleteSession(session);
                  }
                },
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        // Server sudah menyaring (kendaraan, mekanik, tanggal) dan membatasi
        // jumlahnya, jadi daftar ditampilkan apa adanya.
        final sessions = app.sessions;

        final motorValue =
            app.motors.any((m) => m.id == selectedMotorId)
                ? selectedMotorId
                : _all;
        final mechanicValue =
            _service.mechanics.any((m) => m.id == selectedMechanicId)
                ? selectedMechanicId
                : _all;

        final shown = sessions.length;
        final total =
            _service.totalSessions > shown ? _service.totalSessions : shown;

        return Scaffold(
          appBar: AppBar(
            title: Text(isOwner ? 'Rekapitulasi Sesi' : 'Riwayat Sesi'),
            actions: [
              IconButton(
                tooltip: 'Muat ulang',
                onPressed: isLoading ? null : loadSessions,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: Column(
                  children: [
                    DropdownButtonFormField<String>(
                      value: motorValue,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Filter kendaraan',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: _all,
                          child: Text('Semua kendaraan'),
                        ),
                        ...app.motors.map(
                          (motor) => DropdownMenuItem(
                            value: motor.id,
                            child: Text(motor.name),
                          ),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() {
                          selectedMotorId = value;
                        });
                        loadSessions();
                      },
                    ),

                    if (isOwner) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        value: mechanicValue,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Filter mekanik',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: _all,
                            child: Text('Semua mekanik'),
                          ),
                          ..._service.mechanics.map(
                            (m) => DropdownMenuItem(
                              value: m.id,
                              child: Text(m.name),
                            ),
                          ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          setState(() {
                            selectedMechanicId = value;
                          });
                          loadSessions();
                        },
                      ),
                    ],

                    const SizedBox(height: 10),

                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: pickRange,
                            icon: const Icon(Icons.calendar_month),
                            label: Text(rangeLabel),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Reset filter',
                          onPressed: hasActiveFilter ? resetFilters : null,
                          icon: const Icon(Icons.clear),
                        ),
                      ],
                    ),

                    // Pintasan rentang tanggal yang sering dipakai
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: 8,
                        children: [
                          _recentChip('Hari ini', 1),
                          _recentChip('7 hari', 7),
                          _recentChip('30 hari', 30),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              if (isLoading) const LinearProgressIndicator(minHeight: 2),

              // Gagal memuat dari server
              if (loadError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      const Icon(Icons.cloud_off, color: Colors.grey),
                      const SizedBox(width: 8),
                      Expanded(child: Text(loadError!)),
                      TextButton(
                        onPressed: _loaded > 0 && hasMore
                            ? loadMore
                            : loadSessions,
                        child: const Text('Coba lagi'),
                      ),
                    ],
                  ),
                ),

              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Menampilkan $shown dari $total sesi'),
              ),

              const SizedBox(height: 8),

              Expanded(child: _buildList(sessions)),
            ],
          ),
        );
      },
    );
  }
}