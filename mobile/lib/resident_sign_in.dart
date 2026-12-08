import 'package:flutter/material.dart';

import 'resident_app_bar.dart';
import 'resident_preview.dart';
import 'resident_theme.dart';
import 'sample_catalog.dart';

class ResidentSignIn extends StatelessWidget {
  const ResidentSignIn({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const ResidentBrandMark(),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'HULAM',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(residentCardRadius),
                    child: AspectRatio(
                      aspectRatio: 4 / 3,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 2, child: _photo(catalog[0])),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: _photo(catalog[1])),
                                const SizedBox(height: 4),
                                Expanded(child: _photo(catalog[3])),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Barangay 10 · Malaybalay City',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text('Borrow or rent equipment', style: text.displaySmall),
                  const SizedBox(height: 12),
                  Text(
                    'Try finding tools and requesting dates with a sample resident account.',
                    style: text.bodyLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ResidentPreview(),
                      ),
                    ),
                    label: const Text('Enter resident preview'),
                    icon: const Icon(Icons.arrow_forward_rounded),
                    iconAlignment: IconAlignment.end,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _photo(SampleTool tool) =>
      Image.asset(tool.image!, fit: BoxFit.cover, excludeFromSemantics: true);
}
