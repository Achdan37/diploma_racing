import 'dart:math' as math;

import 'package:flutter/material.dart';

// ---------------------------------------------------------------------------
// Bagian dasar
// ---------------------------------------------------------------------------

BoxDecoration _cardDecoration(Color c, Color surface) {
  return BoxDecoration(
    color: surface,
    borderRadius: BorderRadius.circular(14),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [c.withAlpha(45), c.withAlpha(8)],
    ),
    border: Border.all(color: c.withAlpha(80)),
  );
}

class _Chip extends StatelessWidget {
  final String text;
  final Color color;

  const _Chip(this.text, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(45),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

class _IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;

  const _IconBadge(this.icon, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: color.withAlpha(45),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 18, color: color),
    );
  }
}

class _SensorShell extends StatelessWidget {
  final IconData icon;
  final String title;
  final Color accent;
  final String? status;
  final Color? statusColor;
  final bool dim;
  final Widget child;

  const _SensorShell({
    required this.icon,
    required this.title,
    required this.accent,
    required this.dim,
    required this.child,
    this.status,
    this.statusColor,
  });

  @override
  Widget build(BuildContext context) {
    final c = dim ? Colors.grey : accent;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(c, Theme.of(context).colorScheme.surface),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _IconBadge(icon, c),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (status != null)
                _Chip(status!, dim ? Colors.grey : (statusColor ?? c)),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _BigValue extends StatelessWidget {
  final String value;
  final String unit;
  final bool dim;

  const _BigValue(this.value, this.unit, this.dim);

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: value,
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.bold,
              color: dim ? Colors.grey : null,
            ),
          ),
          if (unit.isNotEmpty)
            TextSpan(
              text: ' $unit',
              style: const TextStyle(fontSize: 14, color: Colors.grey),
            ),
        ],
      ),
    );
  }
}

String _fmtVal(double? v, int decimals) =>
    v == null ? '--' : v.toStringAsFixed(decimals);

// ---------------------------------------------------------------------------
// Bar meter (gradasi) dengan animasi halus
// ---------------------------------------------------------------------------

class _BarMeter extends StatelessWidget {
  final double? fraction;
  final List<Color> colors;
  final List<double>? stops;
  final bool dim;
  final bool filled; // true: bar terisi, false: penanda (marker) di track
  final Color markerColor;

  const _BarMeter({
    required this.fraction,
    required this.colors,
    required this.dim,
    this.stops,
    this.filled = false,
    this.markerColor = Colors.blue,
  });

  @override
  Widget build(BuildContext context) {
    final f = (fraction ?? 0).clamp(0.0, 1.0);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: f),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        return SizedBox(
          height: 26,
          child: CustomPaint(
            size: Size.infinite,
            painter: _BarPainter(
              fraction: value,
              hasValue: fraction != null,
              colors: colors,
              stops: stops,
              dim: dim,
              filled: filled,
              markerColor: markerColor,
            ),
          ),
        );
      },
    );
  }
}

class _BarPainter extends CustomPainter {
  final double fraction;
  final bool hasValue;
  final List<Color> colors;
  final List<double>? stops;
  final bool dim;
  final bool filled;
  final Color markerColor;

  _BarPainter({
    required this.fraction,
    required this.hasValue,
    required this.colors,
    required this.stops,
    required this.dim,
    required this.filled,
    required this.markerColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const h = 10.0;
    final top = (size.height - h) / 2;
    final radius = const Radius.circular(h / 2);
    final trackRect = Rect.fromLTWH(0, top, size.width, h);

    final shader = LinearGradient(
      colors: dim ? colors.map((_) => Colors.grey).toList() : colors,
      stops: stops,
    ).createShader(trackRect);

    if (filled) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(trackRect, radius),
        Paint()..color = Colors.grey.withAlpha(50),
      );
      if (hasValue && fraction > 0) {
        final fillRect = Rect.fromLTWH(
          0,
          top,
          math.max(h, size.width * fraction),
          h,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(fillRect, radius),
          Paint()..shader = shader,
        );
      }
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(trackRect, radius),
        Paint()..shader = shader,
      );
      if (hasValue) {
        final x = (size.width * fraction).clamp(9.0, size.width - 9.0);
        final center = Offset(x, size.height / 2);
        canvas.drawCircle(
          center.translate(0, 1.5),
          9,
          Paint()..color = Colors.black.withAlpha(50),
        );
        canvas.drawCircle(center, 9, Paint()..color = Colors.white);
        canvas.drawCircle(
          center,
          7,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.5
            ..color = dim ? Colors.grey : markerColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BarPainter old) => true;
}

// ---------------------------------------------------------------------------
// Sparkline kecil
// ---------------------------------------------------------------------------

class MiniSpark extends StatelessWidget {
  final List<double> values;
  final Color color;
  final bool dim;
  final int window;

  const MiniSpark({
    super.key,
    required this.values,
    required this.color,
    this.dim = false,
    this.window = 60,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      width: double.infinity,
      child: CustomPaint(
        painter: _SparkPainter(
          values: values,
          color: dim ? Colors.grey : color,
          window: window,
        ),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  final List<double> values;
  final Color color;
  final int window;

  _SparkPainter({
    required this.values,
    required this.color,
    required this.window,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;

    var minV = values.reduce(math.min);
    var maxV = values.reduce(math.max);
    if ((maxV - minV).abs() < 1e-6) {
      minV -= 1;
      maxV += 1;
    }

    const pad = 4.0;
    final usable = size.height - pad * 2;
    final step = size.width / (window - 1);
    final n = values.length;

    final points = <Offset>[
      for (var i = 0; i < n; i++)
        Offset(
          size.width - (n - 1 - i) * step,
          size.height - pad - (values[i] - minV) / (maxV - minV) * usable,
        ),
    ];

    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      line.lineTo(p.dx, p.dy);
    }

    final fill = Path.from(line)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();

    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withAlpha(80), color.withAlpha(0)],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) => true;
}

// ---------------------------------------------------------------------------
// TPS: bar throttle terisi
// ---------------------------------------------------------------------------

class ThrottleCard extends StatelessWidget {
  final double? value;
  final List<double> history;
  final bool dim;

  const ThrottleCard({
    super.key,
    required this.value,
    required this.history,
    required this.dim,
  });

  @override
  Widget build(BuildContext context) {
    final v = value;

    String? status;
    Color statusColor = Colors.green;
    if (v != null) {
      if (v < 3) {
        status = 'Idle';
        statusColor = Colors.blueGrey;
      } else if (v <= 85) {
        status = 'Gas';
        statusColor = Colors.orange;
      } else {
        status = 'Full';
        statusColor = Colors.red;
      }
    }

    return _SensorShell(
      icon: Icons.speed,
      title: 'TPS (Throttle)',
      accent: Colors.purple,
      status: status,
      statusColor: statusColor,
      dim: dim,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _BigValue(_fmtVal(v, 0), '%', dim),
          const SizedBox(height: 8),
          _BarMeter(
            fraction: v == null ? null : v / 100,
            colors: const [Colors.green, Colors.amber, Colors.red],
            dim: dim,
            filled: true,
          ),
          const SizedBox(height: 4),
          MiniSpark(values: history, color: Colors.purple, dim: dim),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// AFR: skala kaya - ideal - miskin
// ---------------------------------------------------------------------------

class AfrCard extends StatelessWidget {
  static const double minAfr = 10;
  static const double maxAfr = 18;
  static const double idealMin = 12.5;
  static const double idealMax = 14.7;

  final double? value;
  final List<double> history;
  final bool dim;

  const AfrCard({
    super.key,
    required this.value,
    required this.history,
    required this.dim,
  });

  @override
  Widget build(BuildContext context) {
    final v = value;

    String? status;
    Color statusColor = Colors.green;
    if (v != null) {
      if (v < idealMin) {
        status = 'Rich';
        statusColor = Colors.orange;
      } else if (v <= idealMax) {
        status = 'Ideal';
        statusColor = Colors.green;
      } else {
        status = 'Lean';
        statusColor = Colors.lightBlue;
      }
    }

    return _SensorShell(
      icon: Icons.local_gas_station,
      title: 'AFR',
      accent: Colors.green,
      status: status,
      statusColor: statusColor,
      dim: dim,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _BigValue(_fmtVal(v, 1), '', dim),
          const SizedBox(height: 8),
          _BarMeter(
            fraction: v == null ? null : (v - minAfr) / (maxAfr - minAfr),
            colors: const [
              Colors.orange,
              Colors.orange,
              Colors.green,
              Colors.green,
              Colors.lightBlue,
              Colors.lightBlue,
            ],
            stops: const [0, 0.30, 0.33, 0.57, 0.60, 1],
            dim: dim,
            markerColor: statusColor,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Rich',
                    style: TextStyle(color: Colors.grey, fontSize: 11)),
                Text('Ideal',
                    style: TextStyle(color: Colors.grey, fontSize: 11)),
                Text('Lean',
                    style: TextStyle(color: Colors.grey, fontSize: 11)),
              ],
            ),
          ),
          const SizedBox(height: 4),
          MiniSpark(values: history, color: Colors.green, dim: dim),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// ECT: termometer dingin - normal - panas
// ---------------------------------------------------------------------------

class TempCard extends StatelessWidget {
  static const double minTemp = 40;
  static const double maxTemp = 130;

  final double? value;
  final List<double> history;
  final bool dim;

  const TempCard({
    super.key,
    required this.value,
    required this.history,
    required this.dim,
  });

  @override
  Widget build(BuildContext context) {
    final v = value;

    String? status;
    Color statusColor = Colors.green;
    if (v != null) {
      if (v < 60) {
        status = 'Dingin';
        statusColor = Colors.lightBlue;
      } else if (v <= 105) {
        status = 'Normal';
        statusColor = Colors.green;
      } else if (v <= 115) {
        status = 'Panas';
        statusColor = Colors.orange;
      } else {
        status = 'Overheat';
        statusColor = Colors.red;
      }
    }

    return _SensorShell(
      icon: Icons.thermostat,
      title: 'ECT (Suhu Mesin)',
      accent: Colors.deepOrange,
      status: status,
      statusColor: statusColor,
      dim: dim,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _BigValue(_fmtVal(v, 0), '°C', dim),
          const SizedBox(height: 8),
          _BarMeter(
            fraction: v == null ? null : (v - minTemp) / (maxTemp - minTemp),
            colors: const [
              Colors.lightBlue,
              Colors.green,
              Colors.amber,
              Colors.red,
            ],
            stops: const [0, 0.3, 0.7, 1],
            dim: dim,
            markerColor: statusColor,
          ),
          const SizedBox(height: 4),
          MiniSpark(values: history, color: Colors.deepOrange, dim: dim),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Aki: ikon baterai terisi
// ---------------------------------------------------------------------------

class BatteryCard extends StatelessWidget {
  static const double emptyVolt = 11;
  static const double fullVolt = 14.5;

  final double? value;
  final List<double> history;
  final bool dim;

  const BatteryCard({
    super.key,
    required this.value,
    required this.history,
    required this.dim,
  });

  @override
  Widget build(BuildContext context) {
    final v = value;

    String? status;
    Color statusColor = Colors.green;
    if (v != null) {
      if (v < 10.0) {
        status = 'Lemah';
        statusColor = Colors.red;
      } else if (v < 12.4) {
        status = 'Bagus';
        statusColor = Colors.orange;
      } else if (v <= 15.0) {
        status = 'Normal';
        statusColor = Colors.green;
      } else {
        status = 'Over Charge';
        statusColor = Colors.orange;
      }
    }

    final fraction = v == null
        ? 0.0
        : ((v - emptyVolt) / (fullVolt - emptyVolt)).clamp(0.0, 1.0);

    return _SensorShell(
      icon: Icons.battery_charging_full,
      title: 'Tegangan Aki',
      accent: Colors.amber.shade800,
      status: status,
      statusColor: statusColor,
      dim: dim,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: fraction),
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                builder: (context, f, _) {
                  return SizedBox(
                    width: 72,
                    height: 34,
                    child: CustomPaint(
                      painter: _BatteryPainter(
                        fraction: f,
                        color: dim ? Colors.grey : statusColor,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 14),
              _BigValue(_fmtVal(v, 1), 'V', dim),
            ],
          ),
          const SizedBox(height: 10),
          MiniSpark(
            values: history,
            color: Colors.amber.shade800,
            dim: dim,
          ),
        ],
      ),
    );
  }
}

class _BatteryPainter extends CustomPainter {
  final double fraction;
  final Color color;

  _BatteryPainter({required this.fraction, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const terminal = 5.0;
    final body = Rect.fromLTWH(1, 1, size.width - terminal - 2, size.height - 2);

    canvas.drawRRect(
      RRect.fromRectAndRadius(body, const Radius.circular(8)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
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
        const Radius.circular(2),
      ),
      Paint()..color = color.withAlpha(200),
    );

    final inner = body.deflate(5);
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

// ---------------------------------------------------------------------------
// Kartu mini satu baris: IAT
// ---------------------------------------------------------------------------

class MiniStatCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final String unit;
  final Color accent;
  final bool dim;

  const MiniStatCard({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.unit,
    required this.accent,
    required this.dim,
  });

  @override
  Widget build(BuildContext context) {
    final c = dim ? Colors.grey : accent;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: _cardDecoration(c, Theme.of(context).colorScheme.surface),
      child: Row(
        children: [
          _IconBadge(icon, c),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: dim ? Colors.grey : null,
                  ),
                ),
                if (unit.isNotEmpty)
                  TextSpan(
                    text: ' $unit',
                    style: const TextStyle(fontSize: 14, color: Colors.grey),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}