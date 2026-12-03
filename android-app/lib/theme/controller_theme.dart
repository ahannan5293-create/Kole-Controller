import 'package:flutter/material.dart';

class ControllerTheme {
  const ControllerTheme._();

  static const Color bgDeep = Color(0xFF06080A);
  static const Color bgAmbientTeal = Color(0xFF0E191D);
  static const Color bgSurface = Color(0xFF13171C);
  static const Color bgElevated = Color(0xFF1C2128);
  static const Color bgGlassTop = Color(0xFF272E37);
  static const Color bgGlassBottom = Color(0xFF101317);

  static const Color borderSubtle = Color(0xFF303844);
  static const Color borderMetallic = Color(0xFF4D5866);
  static const Color borderActive = Color(0xFF7AE4EA);

  static const Color textPrimary = Color(0xFFF2F5F8);
  static const Color textSecondary = Color(0xFF9AA4B2);
  static const Color textMuted = Color(0xFF626C7A);

  static const Color accentBright = Color(0xFFF4F7FA);
  static const Color accentGlow = Color(0xFF63DCE3);
  static const Color accentThrottle = Color(0xFF63DCE3);
  static const Color accentBrake = Color(0xFF8FB8CC);
  static const Color statusOk = Color(0xFF63E6AC);
  static const Color statusWarn = Color(0xFFF5C15C);
  static const Color statusErr = Color(0xFFFF6B6B);

  static BoxDecoration atmosphericBackground() {
    return const BoxDecoration(
      gradient: RadialGradient(
        center: Alignment(0.0, -0.35),
        radius: 1.35,
        colors: [
          bgAmbientTeal,
          bgDeep,
          Color(0xFF040506),
        ],
        stops: [0.0, 0.58, 1.0],
      ),
    );
  }

  static BoxDecoration gunmetalGlassDecoration({
    double radius = 14,
    bool active = false,
  }) {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: active
            ? const [Color(0xFF28323B), Color(0xFF141A20)]
            : const [Color(0xFF1E242B), Color(0xFF101317)],
      ),
      border: Border.all(
        color: active ? borderActive : borderSubtle,
        width: active ? 1.5 : 1.0,
      ),
      boxShadow: [
        if (active)
          BoxShadow(
            color: accentGlow.withValues(alpha: 0.24),
            blurRadius: 16,
            spreadRadius: 1,
          )
        else
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
      ],
    );
  }

  static ThemeData build() {
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bgDeep,
      colorScheme: const ColorScheme.dark(
        surface: bgSurface,
        primary: accentGlow,
        secondary: textSecondary,
        error: statusErr,
      ),
      fontFamily: 'Roboto',
      dividerColor: borderSubtle,
      useMaterial3: true,
    );
  }
}
