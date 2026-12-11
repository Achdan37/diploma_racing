import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Logo J5: huruf "J" biru dan angka "5" merah tanpa latar.
/// Digambar lewat kode sehingga tajam di ukuran berapa pun.
class AppLogo extends StatelessWidget {
  final double size;

  const AppLogo({super.key, this.size = 120});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _J5Painter(),
    );
  }
}

class _J5Painter extends CustomPainter {
  static const Color _blue = Color(0xFF0087FF);
  static const Color _red = Color(0xFFE40002);

  @override
  void paint(Canvas canvas, Size size) {
    // Koordinat mengikuti gambar asli 1024x1024.
    // Huruf J5 berada di x 256..768 (lebar 512), titik tengah (512, 511.5).
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.shortestSide / 512);
    canvas.translate(-512, -511.5);

    Rect circle(double x, double y, double r) =>
        Rect.fromCircle(center: Offset(x, y), radius: r);

    // Huruf J
    final j = Path()
      ..moveTo(370, 325)
      ..lineTo(512, 325)
      ..lineTo(512, 570)
      ..arcTo(circle(384, 570, 128), 0, math.pi, false)
      ..lineTo(256, 563)
      ..lineTo(327, 563)
      ..lineTo(327, 570)
      ..arcTo(circle(384, 570, 57), math.pi, -math.pi, false)
      ..lineTo(441, 397)
      ..lineTo(328, 397)
      ..close();

    // Angka 5
    final five = Path()
      ..moveTo(537, 325)
      ..lineTo(768, 325)
      ..lineTo(725, 397)
      ..lineTo(604, 397)
      ..lineTo(604, 454)
      ..lineTo(633, 454)
      ..arcTo(circle(633, 576, 122), -math.pi / 2, math.pi, false)
      ..lineTo(469.6, 698)
      // lengkung celah yang mengikuti bentuk J
      ..arcTo(circle(384, 570, 154), 0.9813, -0.6090, false)
      ..lineTo(633, 626)
      ..arcTo(circle(633, 576, 50), math.pi / 2, -math.pi, false)
      ..lineTo(537, 526)
      ..close();

    canvas.drawPath(j, Paint()..color = _blue);
    canvas.drawPath(five, Paint()..color = _red);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}