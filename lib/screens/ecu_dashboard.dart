import 'package:flutter/material.dart';

/// Jenis meter mini di dalam kotak sensor.
enum EcuMeter {
  /// Bar terisi (mis. TPS).
  fill,

  /// Bar zona berwarna + penanda posisi (mis. AFR: rich - ideal - lean).
  zones,

  /// Ikon baterai terisi (mis. tegangan aki).
  battery,
}

/// Data satu kotak sensor.
class EcuTile {
  final String label;
  final String value;
  final String unit;
  final Color? color; // warna angka (null = belum ada data)
  final String? status; // teks status kecil di pojok kanan atas
  final double? fraction; // posisi nilai di skala, 0..1
  final EcuMeter meter;

  /// Warna & titik berhenti gradasi bar (untuk fill / zones).
  final List<Color>? barColors;
  final List<double>? barStops;

  /// Keterangan kecil di bawah bar, mis. ['Rich', 'Ideal', 'Lean'].
  final List<String>? captions;

  const EcuTile(
    this.label,
    this.value, {
    this.unit = '',
    this.color,
    this.status,
    this.fraction,
    this.meter = EcuMeter.fill,
    this.barColors,
    this.barStops,
    this.captions,
  });
}

/// Warna bar/angka RPM menurut posisi di skala (0..1).
Color rpmColor(double t, double redline) {
  if (t >= redline) return Colors.redAccent;
  if (t < 0.5) {
    return Color.lerp(Colors.cyanAccent, Colors.greenAccent, t / 0.5)!;
  }
  return Color.lerp(
    Colors.greenAccent,
    Colors.orange,
    (t - 0.5) / (redline - 0.5),
  )!;
}

/// Di mode terang warna dipekatkan supaya tetap terbaca di latar putih.
Color _adapt(Color c, bool isDark) {
  if (isDark) return c;
  return HSLColor.fromColor(c).withLightness(0.36).toColor();
}

/// Satu kartu dashboard gaya layar ECU: bar RPM bertingkat berwarna
/// dan kotak sensor dengan meter sesuai fungsinya. Mengikuti tema.
class EcuDashboard extends StatelessWidget {
  final double? rpm;
  final double maxRpm;
  final double redline; // 0..1
  final List<EcuTile> tiles;
  final bool dim;

  const EcuDashboard({
    super.key,
    required this.rpm,
    required this.tiles,
    this.maxRpm = 16000,
    this.redline = 0.875,
    this.dim = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bg = isDark
        ? (dim ? const Color(0xFF2A2A2E) : const Color(0xFF1B1B3A))
        : (dim ? const Color(0xFFEDEDED) : const Color(0xFFF1F2FA));
    final border = isDark ? Colors.white12 : Colors.black12;
    final subText = isDark ? Colors.white54 : Colors.black54;

    final fraction = rpm == null ? 0.0 : (rpm! / maxRpm).clamp(0.0, 1.0);
    final rpmTextColor = (dim || rpm == null)
        ? Colors.grey
        : _adapt(rpmColor(fraction, redline), isDark);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: rpm == null ? '--' : rpm!.toStringAsFixed(0),
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    color: rpmTextColor,
                  ),
                ),
                TextSpan(
                  text: ' RPM',
                  style: TextStyle(color: subText, fontSize: 12),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 110,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: fraction),
              duration: const Duration(milliseconds: 250),
              builder: (context, f, _) => CustomPaint(
                size: Size.infinite,
                painter: _RpmBarsPainter(
                  fraction: f,
                  redline: redline,
                  maxRpm: maxRpm,
                  dim: dim,
                  isDark: isDark,
                  labelColor: subText,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, c) {
            const gap = 8.0;
            final cols = c.maxWidth >= 560 ? 5 : 3;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final t in tiles)
                  SizedBox(
                    width: w,
                    child: _Tile(t, dim: dim, isDark: isDark),
                  ),
              ],
            );
          }),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final EcuTile tile;
  final bool dim;
  final bool isDark;
  const _Tile(this.tile, {required this.dim, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final raw = (dim || tile.color == null) ? Colors.grey : tile.color!;
    final c = _adapt(raw, isDark);
    final subText = isDark ? Colors.white70 : Colors.black54;
    final captionColor = isDark ? Colors.white38 : Colors.black45;

    // Warna bar: abu-abu kalau data tidak valid
    List<Color>? barColors = tile.barColors
        ?.map((e) => dim ? Colors.grey : _adapt(e, isDark))
        .toList();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: c.withAlpha(isDark ? 35 : 28),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.withAlpha(140), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tile.label,
                  style: TextStyle(
                    color: subText,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (tile.status != null)
                Text(
                  tile.status!,
                  style: TextStyle(
                    color: c,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: tile.value,
                  style: TextStyle(
                    color: c,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                if (tile.unit.isNotEmpty)
                  TextSpan(
                    text: ' ${tile.unit}',
                    style: TextStyle(
                      color: isDark ? Colors.white54 : Colors.black45,
                      fontSize: 12,
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          // Area meter dengan tinggi tetap supaya semua kotak sama tinggi
          SizedBox(
            height: 42,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: tile.fraction?.clamp(0.0, 1.0).toDouble() ?? 0),
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) {
                if (tile.meter == EcuMeter.battery) {
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: 64,
                      height: 26,
                      child: CustomPaint(
                        painter: _BatteryPainter(fraction: v, color: c),
                      ),
                    ),
                  );
                }

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 20,
                      child: CustomPaint(
                        painter: _BarPainter(
                          fraction: v,
                          hasValue: tile.fraction != null,
                          zones: tile.meter == EcuMeter.zones,
                          colors: barColors ?? [c, c],
                          stops: tile.barStops,
                          markerColor: c,
                          trackColor: c.withAlpha(50),
                        ),
                      ),
                    ),
                    if (tile.captions != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            for (final t in tile.captions!)
                              Text(
                                t,
                                style: TextStyle(
                                  color: captionColor,
                                  fontSize: 9.5,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Bar meter: mode "fill" (terisi sebagian) atau "zones" (zona warna
/// tetap + penanda posisi).
class _BarPainter extends CustomPainter {
  final double fraction;
  final bool hasValue;
  final bool zones;
  final List<Color> colors;
  final List<double>? stops;
  final Color markerColor;
  final Color trackColor;

  _BarPainter({
    required this.fraction,
    required this.hasValue,
    required this.zones,
    required this.colors,
    required this.stops,
    required this.markerColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const h = 10.0;
    final top = (size.height - h) / 2;
    const r = Radius.circular(h / 2);
    final track = Rect.fromLTWH(0, top, size.width, h);

    final shader = LinearGradient(
      colors: colors.length >= 2 ? colors : [colors.first, colors.first],
      stops: (stops != null && stops!.length == colors.length) ? stops : null,
    ).createShader(track);

    if (zones) {
      // Zona warna penuh + penanda
      canvas.drawRRect(
        RRect.fromRectAndRadius(track, r),
        Paint()..shader = shader,
      );

      if (hasValue) {
        final x = (size.width * fraction).clamp(8.0, size.width - 8.0).toDouble();
        final center = Offset(x, size.height / 2);
        canvas.drawCircle(
          center.translate(0, 1.5),
          8,
          Paint()..color = Colors.black.withAlpha(60),
        );
        canvas.drawCircle(center, 8, Paint()..color = Colors.white);
        canvas.drawCircle(
          center,
          6,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = markerColor,
        );
      }
    } else {
      // Bar terisi
      canvas.drawRRect(
        RRect.fromRectAndRadius(track, r),
        Paint()..color = trackColor,
      );
      if (hasValue && fraction > 0) {
        final w = (size.width * fraction).clamp(h, size.width).toDouble();
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(0, top, w, h), r),
          Paint()..shader = shader,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BarPainter old) => true;
}

/// Ikon baterai yang terisi sesuai fraksi.
class _BatteryPainter extends CustomPainter {
  final double fraction;
  final Color color;

  _BatteryPainter({required this.fraction, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const terminal = 4.0;
    final body = Rect.fromLTWH(1, 1, size.width - terminal - 2, size.height - 2);

    canvas.drawRRect(
      RRect.fromRectAndRadius(body, const Radius.circular(6)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withAlpha(200),
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          size.width - terminal,
          size.height * 0.3,
          terminal,
          size.height * 0.4,
        ),
        const Radius.circular(1.5),
      ),
      Paint()..color = color.withAlpha(200),
    );

    final inner = body.deflate(4);
    final w = inner.width * fraction;
    if (w > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(inner.left, inner.top, w, inner.height),
          const Radius.circular(3),
        ),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BatteryPainter old) =>
      old.fraction != fraction || old.color != color;
}

/// Bar RPM bertingkat: makin ke kanan makin tinggi, warna bergradasi
/// biru -> hijau -> oranye -> merah.
class _RpmBarsPainter extends CustomPainter {
  final double fraction;
  final double redline;
  final double maxRpm;
  final bool dim;
  final bool isDark;
  final Color labelColor;

  _RpmBarsPainter({
    required this.fraction,
    required this.redline,
    required this.maxRpm,
    required this.dim,
    required this.isDark,
    required this.labelColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const n = 40;
    const labelH = 14.0;
    final h = size.height - labelH;
    final slot = size.width / n;
    final barW = slot * 0.68;

    for (var i = 0; i < n; i++) {
      final t = (i + 1) / n;
      final barH = h * (0.22 + 0.78 * t);
      final lit = t <= fraction + 1e-6;
      final base = dim ? Colors.grey : _adapt(rpmColor(t, redline), isDark);

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * slot, h - barH, barW, barH),
          const Radius.circular(1.5),
        ),
        Paint()..color = lit ? base : base.withAlpha(isDark ? 38 : 45),
      );
    }

    // Label skala (x1000)
    final steps = (maxRpm / 2000).round();
    for (var i = 0; i <= steps; i++) {
      final tp = TextPainter(
        text: TextSpan(
          text: (i * 2).toString(),
          style: TextStyle(
            color: labelColor,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = (size.width - tp.width) * i / steps;
      tp.paint(canvas, Offset(x, h + 2));
    }
  }

  @override
  bool shouldRepaint(covariant _RpmBarsPainter old) => true;
}