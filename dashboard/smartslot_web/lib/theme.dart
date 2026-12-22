import 'package:flutter/material.dart';

/// SmartSlot colour palette: a dark "control room" look.
class P {
  static const bg = Color(0xFF0B1220);
  static const surface = Color(0xFF131C2E);
  static const surface2 = Color(0xFF1B2640);
  static const border = Color(0xFF26324F);
  static const text = Color(0xFFE6ECF5);
  static const muted = Color(0xFF8A97B0);
  static const free = Color(0xFF2DD4BF); // teal  = free bay
  static const busy = Color(0xFFFB7185); // coral = occupied bay
  static const accent = Color(0xFF818CF8); // indigo = guidance / brand
  static const warn = Color(0xFFFBBF24); // amber = warning / forecast
  static const info = Color(0xFF38BDF8); // sky   = info
  static const asphalt = Color(0xFF1A2030);
  static const oled = Color(0xFF9EF0FF); // colour of the OLED pixels
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: P.accent,
    brightness: Brightness.dark,
  ).copyWith(surface: P.surface, primary: P.accent);
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: P.bg,
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: P.surface2,
      contentTextStyle: TextStyle(color: P.text),
    ),
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(color: P.surface2, borderRadius: BorderRadius.all(Radius.circular(8))),
      textStyle: TextStyle(color: P.text, fontSize: 12),
    ),
  );
}
