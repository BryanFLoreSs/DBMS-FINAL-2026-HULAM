import 'package:flutter/material.dart';

import '../resident_app_bar.dart';
import '../resident_theme.dart';
import 'legal_content.dart';

/// Full-screen, offline reader for the Privacy Policy or Terms.
class LegalDocumentScreen extends StatelessWidget {
  const LegalDocumentScreen({super.key, required this.document});

  final LegalDocument document;

  /// Pushes the reader for [document] on top of the current route.
  static Future<void> open(BuildContext context, LegalDocument document) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LegalDocumentScreen(document: document),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: ResidentAppBar(title: document.title),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                HulamSpace.lg,
                HulamSpace.lg,
                HulamSpace.lg,
                HulamSpace.xxl,
              ),
              children: [
                Text(
                  'Effective $legalEffectiveDate · Version $legalVersion',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
                for (final section in document.sections)
                  _SectionView(section: section),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionView extends StatelessWidget {
  const _SectionView({required this.section});

  final LegalSection section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: HulamSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(section.heading, style: theme.textTheme.titleMedium),
          ),
          const SizedBox(height: HulamSpace.sm),
          for (final line in section.lines)
            line.startsWith('- ')
                ? _Bullet(text: line.substring(2))
                : Padding(
                    padding: const EdgeInsets.only(bottom: HulamSpace.sm),
                    child: Text(line, style: theme.textTheme.bodyMedium),
                  ),
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.only(
        left: HulamSpace.xs,
        bottom: HulamSpace.xs,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Text('•  ', style: style)),
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
  }
}
