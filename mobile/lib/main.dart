import 'package:flutter/material.dart';

import 'resident_preview.dart';
import 'resident_sign_in.dart';

void main() => runApp(const HulamApp());

class HulamApp extends StatelessWidget {
  const HulamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HULAM',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: forest).copyWith(
          primary: forest,
          onSurface: const Color(0xff2b342b),
          surface: const Color(0xfff7faf4),
        ),
        scaffoldBackgroundColor: const Color(0xffeef4e9),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xfff7faf4),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      home: const ResidentSignIn(),
    );
  }
}
