import 'package:flutter/material.dart';

class AppLogo extends StatelessWidget {
  final double size;
  const AppLogo({super.key, this.size = 100});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ClipRect(
      child: Align(
        alignment: Alignment.center,
        heightFactor: 0.4,
        child: Image.asset(
          isDark ? 'assets/icon/icon_light1.png' : 'assets/icon/icon_mono1.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
        ),
      ),
    );
  }
}