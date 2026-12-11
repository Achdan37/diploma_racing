import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'telemetry_widgets.dart';

/// Gauge modern: busur gradasi + glow, skala tick, penanda puncak, sparkline.
class ArcGauge extends StatelessWidget {
  final String title;
  final IconData icon;
  final double? value;
  final double maxValue;
  final String unit;
  final int decimals;
  final bool dim;

  /// Riwayat nilai (untuk sparkline dan penanda puncak).
  final List<double> history;

  /// Jarak antar angka besar di skala, mis. 2000 untuk RPM.
  final double majorStep;

  /// Pembagi label skala, mis. 1000 supaya 12000 tampil "12".
  final double labelDivisor;
  final String? scaleNote;

  /// Mulai zona merah (0..1 dari skala).
  final double redline;

  const ArcGauge({
    super.key,
    required this.title,
    required this.value,
    required this.maxValue,
    required this.unit,
    required this.majorStep,
    this.icon = Icons.speed,
    this.decimals = 0,
    this.dim = false,
    this.history = const [],
    this.labelDivisor = 1,
    this.scaleNote,
    this.redline = 0.85,
  });

  static String _short(double v, int decimals) =>
      v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}k' : v.toStringAsFixed(decimals);

  Color _colorFor(double f, Color base) {
    final a = redline - 0.25;
    final b = redline - 0.1;
    if (f <= a) return base;
    if (f <= b) return Color.lerp(base, Colors.orange, (f - a) / (b - a))!;
    if (f <= redline) {
      return Color.lerp(Colors.orange, Colors.red, (f - b) / (redline - b))!;
    }
    return Colors.red;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.primary;
    final accent = dim ? Colors.grey : base;

    final v = value;
    final target = v == null ? 0.0 : (v / maxValue).clamp(0.0, 1.0);

    final peak = history.isEmpty ? null : history.reduce(math.max);
    final peakFraction =
        peak == null ? null : (peak / maxValue).clamp(0.0, 1.0);

    final majors = (maxValue / majorStep).round();
    final labels = [
      for (var i = 0; i <= majors; i++)
        (i * majorStep / labelDivisor).toStringAsFixed(0),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [accent.withAlpha(45), accent.withAlpha(8)],
        ),
        border: Border.all(color: accent.withAlpha(80)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: accent.withAlpha(45),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 18, color: accent),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (scaleNote != null) ...[
                const SizedBox(width: 6),
                Text(
                  scaleNote!,
                  style: const TextStyle(color: Colors.grey, fontSize: 11),
                ),
              ],
            ],
          ),
          SizedBox(
            height: 200,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: target),
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
              builder: (context, f, _) {
                final color = dim ? Colors.grey : _colorFor(f, base);

                return Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _GaugePainter(
                          fraction: f,
                          hasValue: v != null,
                          peakFraction: dim ? null : peakFraction,
                          color: color,
                          baseColor: base,
                          dim: dim,
                          redline: redline,
                          majors: majors,
                          labels: labels,
                          textColor: scheme.onSurface,
                        ),
                      ),
                    ),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 30),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                v == null ? '--' : v.toStringAsFixed(decimals),
                                style: TextStyle(
                                  fontSize: 34,
                                  height: 1.05,
                                  fontWeight: FontWeight.bold,
                                  color: dim ? Colors.grey : null,
                                ),
                              ),
                              Text(
                                unit,
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                              if (peak != null && !dim) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'puncak ${_short(peak, decimals)}',
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          MiniSpark(values: history, color: base, dim: dim),
        ],
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double fraction;
  final bool hasValue;
  final double? peakFraction;
  final Color color;
  final Color baseColor;
  final bool dim;
  final double redline;
  final int majors;
  final List<String> labels;
  final Color textColor;

  _GaugePainter({
    required this.fraction,
    required this.hasValue,
    required this.peakFraction,
    required this.color,
    required this.baseColor,
    required this.dim,
    required this.redline,
    required this.majors,
    required this.labels,
    required this.textColor,
  });

  static const _stroke = 14.0;
  static const _start = 3 * math.pi / 4;
  static const _sweep = 3 * math.pi / 2;

  Offset _polar(Offset c, double r, double angle) =>
      Offset(c.dx + r * math.cos(angle), c.dy + r * math.sin(angle));

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final showLabels = side >= 180;
    final radius = side / 2 - (showLabels ? 36.0 : 16.0);
    final center = size.center(Offset.zero);
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Track
    canvas.drawArc(
      rect,
      _start,
      _sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..strokeCap = StrokeCap.round
        ..color = Colors.grey.withAlpha(50),
    );

    // Zona merah di track
    if (!dim) {
      canvas.drawArc(
        rect,
        _start + _sweep * redline,
        _sweep * (1 - redline),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke
          ..strokeCap = StrokeCap.butt
          ..color = Colors.red.withAlpha(70),
      );
    }

    // Tick & label skala
    final tickInner = radius + _stroke / 2 + 4;
    const perMajor = 5;
    final totalTicks = majors * perMajor;
    for (var i = 0; i <= totalTicks; i++) {
      final t = i / totalTicks;
      final angle = _start + _sweep * t;
      final isMajor = i % perMajor == 0;
      final len = isMajor ? 8.0 : 4.0;
      final inRed = !dim && t >= redline;

      canvas.drawLine(
        _polar(center, tickInner, angle),
        _polar(center, tickInner + len, angle),
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = isMajor ? 2.2 : 1.2
          ..color = inRed
              ? Colors.red.withAlpha(200)
              : Colors.grey.withAlpha(isMajor ? 170 : 110),
      );
    }

    if (showLabels) {
      for (var i = 0; i <= majors; i++) {
        final angle = _start + _sweep * i / majors;
        final pos = _polar(center, tickInner + 8 + 11, angle);
        final tp = TextPainter(
          text: TextSpan(
            text: labels[i],
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: (!dim && i / majors >= redline)
                  ? Colors.red
                  : Colors.grey,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
      }
    }

    // Busur nilai
    if (hasValue && fraction > 0) {
      if (!dim) {
        canvas.drawArc(
          rect,
          _start,
          _sweep * fraction,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = _stroke + 6
            ..strokeCap = StrokeCap.round
            ..color = color.withAlpha(110)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
        );
      }

      final a = redline - 0.25;
      final b = redline - 0.1;
      final shader = SweepGradient(
        startAngle: 0,
        endAngle: _sweep,
        colors: dim
            ? const [Colors.grey, Colors.grey]
            : [baseColor, baseColor, Colors.orange, Colors.red, Colors.red],
        stops: dim ? null : [0, a, b, redline, 1],
        transform: const GradientRotation(_start),
      ).createShader(rect);

      canvas.drawArc(
        rect,
        _start,
        _sweep * fraction,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke
          ..strokeCap = StrokeCap.round
          ..shader = shader,
      );

      // Titik di ujung busur
      final head = _polar(center, radius, _start + _sweep * fraction);
      canvas.drawCircle(head, 4.5, Paint()..color = Colors.white);
    }

    // Penanda puncak
    final pf = peakFraction;
    if (pf != null && pf > 0.01) {
      final angle = _start + _sweep * pf;
      canvas.drawLine(
        _polar(center, radius - _stroke / 2 - 3, angle),
        _polar(center, radius + _stroke / 2 + 3, angle),
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.5
          ..color = textColor.withAlpha(220),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GaugePainter old) => true;
}

/// Kartu grafik garis real-time (riwayat beberapa detik terakhir).
class LineChartCard extends StatelessWidget {
  final String title;
  final String unit;
  final List<double> values;
  final Color color;
  final int decimals;
  final bool dim;

  /// Jumlah titik yang ditampilkan di lebar grafik (jendela waktu).
  final int window;

  /// Pita area ideal (opsional), mis. AFR 12.5 - 14.7.
  final double? bandMin;
  final double? bandMax;

  const LineChartCard({
    super.key,
    required this.title,
    required this.unit,
    required this.values,
    required this.color,
    this.decimals = 0,
    this.dim = false,
    this.window = 60,
    this.bandMin,
    this.bandMax,
  });

  @override
  Widget build(BuildContext context) {
    final lineColor = dim ? Colors.grey : color;
    final current = values.isEmpty ? null : values.last;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: Colors.grey,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  current == null
                      ? '--'
                      : '${current.toStringAsFixed(decimals)} $unit'.trim(),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: dim ? Colors.grey : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 110,
              child: values.length < 2
                  ? const Center(
                      child: Text(
                        'Menunggu data...',
                        style: TextStyle(color: Colors.grey),
                      ),
                    )
                  : CustomPaint(
                      size: Size.infinite,
                      painter: _LinePainter(
                        values: values,
                        color: lineColor,
                        window: window,
                        decimals: decimals,
                        bandMin: bandMin,
                        bandMax: bandMax,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  final List<double> values;
  final Color color;
  final int window;
  final int decimals;
  final double? bandMin;
  final double? bandMax;

  _LinePainter({
    required this.values,
    required this.color,
    required this.window,
    required this.decimals,
    this.bandMin,
    this.bandMax,
  });

  void _label(Canvas canvas, String text, Offset offset) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(fontSize: 10, color: Colors.grey),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  @override
  void paint(Canvas canvas, Size size) {
    const labelWidth = 40.0;
    final area = Rect.fromLTWH(
      0,
      4,
      size.width - labelWidth,
      size.height - 8,
    );

    var minV = values.reduce(math.min);
    var maxV = values.reduce(math.max);
    if (bandMin != null && bandMax != null) {
      minV = math.min(minV, bandMin!);
      maxV = math.max(maxV, bandMax!);
    }
    if ((maxV - minV).abs() < 1e-6) {
      minV -= 1;
      maxV += 1;
    }
    final pad = (maxV - minV) * 0.1;
    minV -= pad;
    maxV += pad;

    double yOf(double v) =>
        area.bottom - (v - minV) / (maxV - minV) * area.height;

    // Garis bantu
    final gridPaint = Paint()
      ..color = Colors.grey.withAlpha(50)
      ..strokeWidth = 1;
    for (var i = 0; i <= 2; i++) {
      final y = area.top + area.height * i / 2;
      canvas.drawLine(Offset(area.left, y), Offset(area.right, y), gridPaint);
    }

    // Pita area ideal
    if (bandMin != null && bandMax != null) {
      final band = Rect.fromLTRB(
        area.left,
        yOf(bandMax!),
        area.right,
        yOf(bandMin!),
      );
      canvas.drawRect(band, Paint()..color = Colors.green.withAlpha(35));
    }

    // Label sumbu Y (maks & min)
    _label(canvas, maxV.toStringAsFixed(decimals),
        Offset(area.right + 4, area.top - 2));
    _label(canvas, minV.toStringAsFixed(decimals),
        Offset(area.right + 4, area.bottom - 10));

    // Titik-titik: data terbaru selalu di kanan, bergeser ke kiri
    final step = area.width / (window - 1);
    final n = values.length;
    final points = <Offset>[
      for (var i = 0; i < n; i++)
        Offset(area.right - (n - 1 - i) * step, yOf(values[i])),
    ];

    final linePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      linePath.lineTo(p.dx, p.dy);
    }

    final fillPath = Path.from(linePath)
      ..lineTo(points.last.dx, area.bottom)
      ..lineTo(points.first.dx, area.bottom)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withAlpha(90), color.withAlpha(0)],
        ).createShader(area),
    );

    canvas.drawPath(
      linePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );

    // Titik terakhir
    canvas.drawCircle(points.last, 4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _LinePainter old) => true;
}