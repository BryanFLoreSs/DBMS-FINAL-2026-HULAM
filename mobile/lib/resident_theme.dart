import 'package:flutter/material.dart';

const forest = Color(0xff134635);
const residentCanvas = Color(0xfff6f5ef);
const residentInk = Color(0xff192c25);
const residentMuted = Color(0xff52655b);
const residentLine = Color(0xffdce3da);
const residentSage = Color(0xffe5efe6);
const residentCardRadius = 24.0;

ThemeData residentTheme() {
  final colors = ColorScheme.fromSeed(seedColor: forest).copyWith(
    primary: forest,
    onPrimary: Colors.white,
    primaryContainer: residentSage,
    onPrimaryContainer: forest,
    surface: Colors.white,
    onSurface: residentInk,
    onSurfaceVariant: residentMuted,
    outlineVariant: residentLine,
  );
  final base = ThemeData(colorScheme: colors);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  return base.copyWith(
    scaffoldBackgroundColor: residentCanvas,
    textTheme: base.textTheme.copyWith(
      headlineSmall: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
      titleLarge: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      titleMedium: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(residentCardRadius),
        side: const BorderSide(color: residentLine),
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      indicatorColor: residentSage,
      height: 68,
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Colors.white,
      selectedColor: residentSage,
      side: const BorderSide(color: residentLine),
      shape: const StadiumBorder(),
      showCheckmark: false,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        shape: shape,
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: residentLine),
      ),
    ),
  );
}
