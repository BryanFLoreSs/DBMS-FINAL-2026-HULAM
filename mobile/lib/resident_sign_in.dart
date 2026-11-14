import 'package:flutter/material.dart';

import 'resident_preview.dart';
import 'resident_theme.dart';
import 'sample_catalog.dart';

class ResidentSignIn extends StatelessWidget {
  const ResidentSignIn({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(residentCardRadius),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Image.asset(
                        catalog.first.image!,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'HULAM',
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: forest,
                    ),
                  ),
                  const Text(
                    'Borrow and rent equipment in Barangay 10.',
                    style: TextStyle(color: residentMuted),
                  ),
                  const SizedBox(height: 22),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Resident sign-in',
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Account sign-in requires Supabase. Use the sample resident to try borrowing and lending.',
                          ),
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const ResidentPreview(),
                              ),
                            ),
                            child: const Text('Enter resident preview'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
