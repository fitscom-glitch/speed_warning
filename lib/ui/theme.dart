import 'package:flutter/material.dart';

class AppColors {
  static const bg = Color(0xFF0A0E13);
  static const surface = Color(0xFF131A22);
  static const surfaceHi = Color(0xFF1B2430);
  static const border = Color(0xFF263241);
  static const accent = Color(0xFF3DDCFF);
  static const ok = Color(0xFF3DDC84);
  static const warn = Color(0xFFFFB300);
  static const danger = Color(0xFFFF4D4F);
  static const textDim = Color(0xFF8A97A8);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.accent,
    brightness: Brightness.dark,
  ).copyWith(
    surface: AppColors.surface,
    primary: AppColors.accent,
    onPrimary: Colors.black,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
  );
}
