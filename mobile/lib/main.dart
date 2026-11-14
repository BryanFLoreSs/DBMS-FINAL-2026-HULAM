import 'package:flutter/material.dart';

import 'resident_sign_in.dart';
import 'resident_theme.dart';

void main() => runApp(const HulamApp());

class HulamApp extends StatelessWidget {
  const HulamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HULAM',
      debugShowCheckedModeBanner: false,
      theme: residentTheme(),
      home: const ResidentSignIn(),
    );
  }
}
