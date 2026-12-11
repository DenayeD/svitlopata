import 'package:flutter/material.dart';

abstract final class AppTheme {
  static const _background = Color(0xFF051635);
  static const _surface = Color(0xFF10264A);
  static const _blue = Color(0xFF1D65FF);

  static final dark = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: _background,
    colorScheme: const ColorScheme.dark(
      primary: _blue,
      secondary: Color(0xFFFFEE2F),
      surface: _surface,
      onSurface: Color(0xFFF4F6FC),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: Color(0xFFF4F6FC),
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: _surface.withValues(alpha: 0.88),
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
  );
}
