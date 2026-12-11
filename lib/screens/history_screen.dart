import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../theme/app_theme.dart';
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

  // Filter dikirim ke server (bukan disaring di HP)
  String selectedMotorId = _all;
  String selectedMechanicId = _all;
  DateTimeRange? selectedRange;

  bool isLoading = true;
  bool isLoadingMore = false;
  String? loadError;
  int _loaded = 0; // offset halaman berikutnya

  @override
  void initState() {
    super.initState();
    loadSessions();
    if (app.motors.isEmpty) {
      _motorService.fetchMotors();
    }
    if (isOwner) {
      _service.fetchMechanics().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  bool get isOwner => app.currentRole == 'Owner';

  String? get _motorParam =>
      app.motors.any((m) => m.id == selectedMotorId) ? selectedMotorId : null;

  String? get _mechanicParam {
    if (!isOwner) return null;
    return _service.mechanics.any((m) => m.id == selectedMechanicId)
        ? selectedMechanicId
        : null;
  }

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

  String _two(int n) => n.toString().padLeft(2, '0');

  String _shortDate(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';

  String formatDate(DateTime d) => '${_two(d.day)}-${_two(d.month)}-${d.year} '
      '${_two(d.hour)}:${_two(d.minute)}';

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String get rangeLabel {
    final r = selectedRange;
    if (r == null) return 'Pilih tanggal';
    if (_sameDay(r.start, r.end)) return _shortDate(r.start);
    return '${_shortDate(r.start)} - ${_shortDate(r.end)}';
  }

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
    setState(() => selectedRange = picked);
    loadSessions();
  }

  String formatDuration(int seconds) =>
      '${seconds ~/ 60} menit ${seconds % 60} detik';

  String speedText(SessionRecord s) =>
      s.maxSpeed > 0 ? '${s.maxSpeed.toStringAsFixed(0)} km/h' : '-';

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // Bentuk dialog yang seragam dengan card
  ShapeBorder get _dialogShape => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      );

  Future<void> deleteSession(SessionRecord session) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: _dialogShape,
        title: const Text('Hapus Riwayat?'),
        content: const Text(
          'Riwayat sesi akan dihapus permanen, termasuk data telemetrinya.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(96, 44),
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final error = await _service.deleteSession(session);
    if (!mounted) return;
    if (error != null) {
      showMessage(error);
      return;
    }
    if (session.synced) {
      setState(() {
        if (_loaded > 0) _loaded--;
        if (_service.totalSessions > 0) _service.totalSessions--;
      });
    }
    if (app.sessions.isEmpty && _service.totalSessions > 0) {
      loadSessions();
    }
  }

  void showDetail(SessionRecord s) {
    final rows = {
      'Motor': s.motorName,
      'Plat': s.plate.isEmpty ? '-' : s.plate,
      'Mekanik': s.mechanic,
      'Tanggal': formatDate(s.date),
      'Durasi': formatDuration(s.durationSeconds),
      'RPM Maksimum': '${s.maxRpm} RPM',
      'RPM Rata-rata': s.avgRpm.toStringAsFixed(0),
      'Speed Maksimum': speedText(s),
      'AFR Rata-rata': s.avgAfr.toStringAsFixed(1),
      'ECT Maksimum': '${s.maxEct} °C',
      'Aki Minimum': '${s.minBattery} V',
      'Sinkronisasi': s.synced ? 'Tersinkron' : 'Belum sinkron',
    };

    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: _dialogShape,
        title: const Text('Detail Sesi'),
        content: SingleChildScrollView(
          child: Column(
            children: [
              for (final row in rows.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(row.key)),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          row.value,
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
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
      ),
    );
  }

  // ---- Tampilan -----------------------------------------------------------

  Widget _dropdown(String label, String value, Map<String, String> options,
      void Function(String) apply) {
    final scheme = Theme.of(context).colorScheme;

    OutlineInputBorder border(Color color, [double width = 1]) {
      return OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );
    }

    // Label diletakkan di atas kotak, bukan menumpang di garis tepinya
    final field = DropdownButtonFormField<String>(
      value: value,
      isExpanded: true,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: scheme.surface,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: border(scheme.outline),
        enabledBorder: border(scheme.outline),
        focusedBorder: border(scheme.primary, 2),
      ),
      items: [
        for (final e in {_all: 'Semua', ...options}.entries)
          DropdownMenuItem(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) {
        if (v == null) return;
        setState(() => apply(v));
        loadSessions();
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
        field,
      ],
    );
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
      showCheckmark: false,
      selectedColor: AppColors.primary,
      labelStyle: TextStyle(
        fontWeight: FontWeight.w700,
        color: selected ? Colors.white : null,
      ),
      onSelected: (value) {
        setState(() => selectedRange = value ? range : null);
        loadSessions();
      },
    );
  }

  Widget _stat(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            fontStyle: FontStyle.italic,
            color: color,
          ),
        ),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }

  Widget _card(SessionRecord session) {
    final colors = Theme.of(context).colorScheme;

    return Card(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Container(
        decoration: const BoxDecoration(
          border: Border(
            left: BorderSide(color: AppColors.primary, width: 5),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(14, 8, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    session.motorName.toUpperCase(),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  color: colors.surface,
                  surfaceTintColor: Colors.transparent,
                  elevation: 4,
                  position: PopupMenuPosition.under,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: colors.outlineVariant),
                  ),
                  itemBuilder: (context) => [
                    const PopupMenuItem(value: 'detail', child: Text('Detail')),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        'Hapus',
                        style: TextStyle(color: colors.error),
                      ),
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
              ],
            ),
            Text(formatDate(session.date),
                style: TextStyle(color: colors.onSurfaceVariant)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 28,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _stat('RPM max', '${session.maxRpm}', AppColors.primary),
                if (session.maxSpeed > 0)
                  _stat('Speed max', speedText(session), AppColors.blue),
                if (!session.synced)
                  const Chip(
                    avatar: Icon(Icons.cloud_off, size: 16),
                    label: Text('Belum sinkron'),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList(List<SessionRecord> sessions) {
    if (isLoading && sessions.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: loadSessions,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          if (sessions.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 80),
              child: Center(
                child: Text(
                  loadError != null
                      ? ''
                      : (hasActiveFilter
                          ? 'Tidak ada sesi untuk filter ini.'
                          : 'Belum ada riwayat sesi.'),
                ),
              ),
            ),
          for (final session in sessions) _card(session),
          if (sessions.isNotEmpty && hasMore)
            Center(
              child: isLoadingMore
                  ? const CircularProgressIndicator(strokeWidth: 2.5)
                  : OutlinedButton.icon(
                      onPressed: loadMore,
                      icon: const Icon(Icons.expand_more),
                      label: const Text('Muat 5 lagi'),
                    ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        final sessions = app.sessions;
        final motorValue = app.motors.any((m) => m.id == selectedMotorId)
            ? selectedMotorId
            : _all;
        final mechanicValue =
            _service.mechanics.any((m) => m.id == selectedMechanicId)
                ? selectedMechanicId
                : _all;
        final shown = sessions.length;
        final total =
            _service.totalSessions > shown ? _service.totalSessions : shown;
        final isDark = Theme.of(context).brightness == Brightness.dark;

        return Scaffold(
          appBar: AppBar(
            title: Text(
              isOwner ? 'REKAPITULASI SESI' : 'RIWAYAT SESI',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                fontStyle: FontStyle.italic,
              ),
            ),
            leading: IconButton(
              tooltip: isDark ? 'Mode terang' : 'Mode gelap',
              onPressed: () => AppTheme.mode.value =
                  isDark ? ThemeMode.light : ThemeMode.dark,
              icon: Icon(isDark ? Icons.light_mode : Icons.dark_mode),
            ),
            actions: [
              IconButton(
                tooltip: 'Muat ulang',
                onPressed: isLoading ? null : loadSessions,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _dropdown(
                                'Kendaraan',
                                motorValue,
                                {for (final m in app.motors) m.id: m.name},
                                (v) => selectedMotorId = v,
                              ),
                            ),
                            if (isOwner) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: _dropdown(
                                  'Mekanik',
                                  mechanicValue,
                                  {
                                    for (final m in _service.mechanics)
                                      m.id: m.name
                                  },
                                  (v) => selectedMechanicId = v,
                                ),
                              ),
                            ],
                          ],
                        ),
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
                              onPressed:
                                  hasActiveFilter ? resetFilters : null,
                              icon: const Icon(Icons.clear),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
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
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text('Menampilkan $shown dari $total sesi',
                        style: const TextStyle(fontSize: 12)),
                  ),
                  Expanded(child: _buildList(sessions)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}