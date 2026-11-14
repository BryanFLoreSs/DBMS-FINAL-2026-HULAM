import 'package:flutter/material.dart';

const forest = Color(0xff193e31);
const residentCanvas = Color(0xfff4f6f5);
const residentInk = Color(0xff22291f);
const residentMuted = Color(0xff555d51);
const residentLine = Color(0xffe0dfd4);
const residentSage = Color(0xffe7eddf);
const residentAccent = Color(0xffd8eadd);
const residentCardRadius = 20.0;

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
      displaySmall: const TextStyle(
        color: residentInk,
        fontSize: 32,
        height: 1.04,
        letterSpacing: -1.5,
        fontWeight: FontWeight.w800,
      ),
      headlineSmall: const TextStyle(
        color: residentInk,
        fontSize: 25,
        fontWeight: FontWeight.w800,
      ),
      titleLarge: const TextStyle(
        color: residentInk,
        fontSize: 20,
        fontWeight: FontWeight.w800,
      ),
      titleMedium: const TextStyle(
        color: residentInk,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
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
      indicatorColor: residentAccent,
      height: 72,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(color: residentInk, fontWeight: FontWeight.w600),
      ),
      iconTheme: WidgetStatePropertyAll(IconThemeData(color: forest)),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Colors.white,
      selectedColor: residentAccent,
      labelStyle: const TextStyle(
        color: residentInk,
        fontWeight: FontWeight.w600,
      ),
      secondaryLabelStyle: const TextStyle(
        color: forest,
        fontWeight: FontWeight.w700,
      ),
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
