import 'package:flutter/material.dart';

class ControllerTheme {
  const ControllerTheme._();

  static const Color bgDeep = Color(0xFF08090B);
  static const Color bgSurface = Color(0xFF111318);
  static const Color bgElevated = Color(0xFF1A1D24);
  static const Color borderSubtle = Color(0xFF282D37);
  static const Color borderActive = Color(0xFFD6DCE5);

  static const Color textPrimary = Color(0xFFF2F4F7);
  static const Color textSecondary = Color(0xFF9AA3B2);
  static const Color textMuted = Color(0xFF636B78);

  static const Color accentBright = Color(0xFFF5F7FA);
  static const Color accentThrottle = Color(0xFFE6ECF5);
  static const Color accentBrake = Color(0xFFB8C2D1);
  static const Color statusOk = Color(0xFF6CE59A);
  static const Color statusWarn = Color(0xFFF5C15C);
  static const Color statusErr = Color(0xFFFF6B6B);

  static ThemeData build() {
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bgDeep,
      colorScheme: const ColorScheme.dark(
        surface: bgSurface,
        primary: accentBright,
        secondary: textSecondary,
        error: statusErr,
      ),
      fontFamily: 'Roboto',
      dividerColor: borderSubtle,
      useMaterial3: true,
    );
  }
}
