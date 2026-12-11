import 'package:flutter/material.dart';

class AppColors {
  static const bg = Color(0xFF101216);
  static const surface = Color(0xFF181B20);
  static const field = Color(0xFF202329);
  static const border = Color(0xFF2A2E35);
  static const primary = Color(0xFFD32F2F);
  static const primaryLight = Color(0xFFFF5252);
  static const blue = Color(0xFF0087FF);
}

class AppTheme {
  /// Mode aktif; diubah lewat tombol di halaman riwayat.
  static final mode = ValueNotifier<ThemeMode>(ThemeMode.system);

  static ThemeData get dark => _build(Brightness.dark);
  static ThemeData get light => _build(Brightness.light);

  static ThemeData _build(Brightness b) {
    final isDark = b == Brightness.dark;
    final bg = isDark ? AppColors.bg : const Color(0xFFF2F3F5);
    final surface = isDark ? AppColors.surface : Colors.white;
    final field = isDark ? AppColors.field : Colors.white;
    final line = isDark ? AppColors.border : const Color(0xFFDDE0E5);
    final muted = isDark ? Colors.white54 : Colors.black54;

    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: b,
    ).copyWith(
      primary: AppColors.primary,
      onPrimary: Colors.white,
      surface: surface,
      outlineVariant: line,
    );

    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c, width: w),
        );
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: field,
        hintStyle: TextStyle(color: muted),
        prefixIconColor: muted,
        suffixIconColor: muted,
        border: border(line),
        enabledBorder: border(line),
        focusedBorder: border(AppColors.primaryLight, 1.5),
        disabledBorder: border(line),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: shape,
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          shape: shape,
        ),
      ),
      dividerTheme: DividerThemeData(color: line),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: shape,
      ),
    );
  }
}