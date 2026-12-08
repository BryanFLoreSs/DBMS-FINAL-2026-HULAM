// Renders the Privacy Policy and Terms from lib/legal/legal_content.dart into
// the public web pages (landing/<slug>.html) and Markdown review copies
// (docs/legal/<slug>.md), so the app, website, and docs never drift apart.
//
// Run from the mobile/ folder:  dart run tool/generate_legal_pages.dart
import 'dart:io';

import 'package:hulam/legal/legal_content.dart';

void main() {
  final root = Directory.current.parent.path;
  for (final document in legalDocuments) {
    _write('$root/landing/${document.slug}.html', _html(document));
    _write('$root/docs/legal/${document.slug}.md', _markdown(document));
  }
}

void _write(String path, String contents) {
  File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);
  stdout.writeln('Wrote $path');
}

const _generatedNote =
    'Generated from mobile/lib/legal/legal_content.dart by '
    'mobile/tool/generate_legal_pages.dart. Edit that file, not this one.';

String _markdown(LegalDocument document) {
  final out = StringBuffer()
    ..writeln('<!-- $_generatedNote -->')
    ..writeln()
    ..writeln('# HULAM ${document.title}')
    ..writeln()
    ..writeln('**Effective:** $legalEffectiveDate · **Version:** $legalVersion')
    ..writeln();
  for (final section in document.sections) {
    out
      ..writeln('## ${section.heading}')
      ..writeln();
    var inList = false;
    for (final line in section.lines) {
      final bullet = line.startsWith('- ');
      if (inList && !bullet) out.writeln();
      out.writeln(line);
      if (!bullet) out.writeln();
      inList = bullet;
    }
    if (inList) out.writeln();
  }
  return out.toString();
}

String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _html(LegalDocument document) {
  final body = StringBuffer();
  for (final section in document.sections) {
    body.writeln('      <h2>${_escape(section.heading)}</h2>');
    var inList = false;
    for (final line in section.lines) {
      final bullet = line.startsWith('- ');
      if (bullet && !inList) body.writeln('      <ul>');
      if (!bullet && inList) body.writeln('      </ul>');
      body.writeln(
        bullet
            ? '        <li>${_escape(line.substring(2))}</li>'
            : '      <p>${_escape(line)}</p>',
      );
      inList = bullet;
    }
    if (inList) body.writeln('      </ul>');
  }

  return '''<!doctype html>
<!-- $_generatedNote -->
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${document.title} · HULAM</title>
  <meta name="description" content="${_escape(document.summary)}">
  <meta name="theme-color" content="#193E31">
  <link rel="icon" href="assets/favicon.svg" type="image/svg+xml">
  <style>
    :root {
      --forest: #193E31; --bg: #F3F4F2; --surface: #FFFFFF;
      --ink: #141C18; --muted: #505E56; --border: #DDE3DE;
      color-scheme: light dark;
    }
    @media (prefers-color-scheme: dark) {
      :root { --forest: #8FD3A8; --bg: #0F1513; --surface: #17201C;
        --ink: #E9EFEB; --muted: #A6B4AC; --border: #2A3731; }
    }
    * { box-sizing: border-box; }
    body { margin: 0; background: var(--bg); color: var(--ink);
      font: 16px/1.6 system-ui, -apple-system, "Segoe UI", Roboto, Arial, sans-serif; }
    a { color: var(--forest); }
    header, main, footer { max-width: 760px; margin: 0 auto; padding: 0 20px; }
    header { display: flex; justify-content: space-between; align-items: center;
      gap: 16px; padding-top: 20px; padding-bottom: 20px; }
    header a { font-weight: 600; text-decoration: none; }
    main { background: var(--surface); border: 1px solid var(--border);
      border-radius: 18px; padding: 28px 24px 36px; }
    h1 { margin: 0 0 4px; font-size: clamp(28px, 5vw, 36px); line-height: 1.15; }
    h2 { margin: 32px 0 8px; font-size: 20px; }
    .meta { margin: 0; color: var(--muted); font-size: 14px; }
    ul { padding-left: 22px; }
    li { margin-bottom: 6px; }
    footer { display: flex; flex-wrap: wrap; gap: 8px 20px; padding-top: 20px;
      padding-bottom: 32px; color: var(--muted); font-size: 14px; }
  </style>
</head>
<body>
  <header>
    <a href="index.html">← HULAM</a>
  </header>
  <main>
    <h1>${document.title}</h1>
    <p class="meta">Effective $legalEffectiveDate · Version $legalVersion</p>
${body.toString().trimRight()}
  </main>
  <footer>
    <span>© 2026 HULAM · Barangay 10, Malaybalay City, Bukidnon</span>
    <a href="privacy.html">Privacy Policy</a>
    <a href="terms.html">Terms and Conditions</a>
    <a href="delete-account.html">Delete your account</a>
  </footer>
</body>
</html>
''';
}
