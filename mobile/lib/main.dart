import 'package:flutter/material.dart';

void main() {
  runApp(const HulamApp());
}

class HulamApp extends StatelessWidget {
  const HulamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'HULAM',
      home: Scaffold(body: Center(child: Text('HULAM'))),
    );
  }
}
