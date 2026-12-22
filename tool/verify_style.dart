// Guards the design tokens. Rounding and type sizes must come from
// `lib/core/theme.dart`, not from literals typed at the call site.
//
// Why this exists: the UI was rebuilt screen by screen against the original
// 1.1.9 screenshots, and every screen tuned its own radius by hand. That left
// 22 distinct corner radii and 18 font sizes, with all the odd values (9, 11,
// 13, 15, 17) sitting exactly one pixel away from a standard one - a drift
// nobody chose. Those are now mapped onto `LcbRadius` / `LcbType`. This script
// makes sure the drift does not come back the next time a dialog gets nudged.
//
// Spacing is reported as a warning only: 4px grid is a guideline, not a rule,
// and a few layout-tuned values (3, 5, 7) are legitimate.
//
// Usage:  dart run tool/verify_style.dart
// Exit:   0 when no violations, 1 otherwise.

import 'dart:io';

/// Literal radii and where they should have landed.
const _radiusTargets = <String, String>{
  '1': 'LcbRadius.hairline',
  '2': 'LcbRadius.hairline',
  '4': 'LcbRadius.xs',
  '5': 'LcbRadius.chip',
  '6': 'LcbRadius.chip',
  '7': 'LcbRadius.sm',
  '8': 'LcbRadius.sm',
  '9': 'LcbRadius.control',
  '10': 'LcbRadius.control',
  '11': 'LcbRadius.control',
  '12': 'LcbRadius.card',
  '13': 'LcbRadius.field',
  '14': 'LcbRadius.panel',
  '15': 'LcbRadius.pill(30) - switch capsule',
  '16': 'LcbRadius.sheet',
  '17': 'LcbRadius.sheet',
  '18': 'LcbRadius.sheet',
  '21': 'LcbRadius.pill(height) - 42 high',
  '22': 'LcbRadius.sheet',
  '24': 'LcbRadius.pill(height) - 48 high',
  '25': 'LcbRadius.pill(height) - 50 high',
  '28': 'LcbRadius.sheetLarge',
};

/// Literal font sizes and where they should have landed.
const _fontTargets = <String, String>{
  '10': 'LcbType.micro',
  '11': 'LcbType.labelSmall',
  '11.5': 'LcbType.label',
  '12': 'LcbType.caption',
  '12.5': 'LcbType.body',
  '13': 'LcbType.bodyLarge',
  '14': 'LcbType.title',
  '15': 'LcbType.subtitle',
  '16': 'LcbType.section',
  '18': 'LcbType.heading',
  '20': 'LcbType.display',
  '28': 'LcbType.hero',
};

/// Files allowed to hold literals, with the reason. Keep this list empty
/// unless there is genuinely no token that fits.
const _allow = <String, String>{};

final _radiusLiteral = RegExp(r'BorderRadius\.circular\(\s*([0-9]+(?:\.[0-9]+)?)\s*\)');
final _radiusOnly = RegExp(r'(?<![A-Za-z])Radius\.circular\(\s*([0-9]+(?:\.[0-9]+)?)\s*\)');
final _fontLiteral = RegExp(r'fontSize:\s*([0-9]+(?:\.[0-9]+)?)');
final _spacingLiteral = RegExp(
  r'EdgeInsets\.(?:all|symmetric|only|fromLTRB)\(([^)]*)\)',
);

void main() {
  final root = Directory('lib/ui');
  if (!root.existsSync()) {
    stderr.writeln('lib/ui not found; run from the repository root.');
    exit(1);
  }

  final errors = <String>[];
  final warnings = <String>[];

  final files = root
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  for (final file in files) {
    final rel = file.path.replaceAll(r'\', '/');
    if (_allow.containsKey(rel)) continue;

    final lines = file.readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      final code = _stripComment(lines[i]);
      if (code.trim().isEmpty) continue;
      final where = '$rel:${i + 1}';

      for (final m in _radiusLiteral.allMatches(code)) {
        final v = m.group(1)!;
        final target = _radiusTargets[v];
        errors.add(target == null
            ? '$where  unknown radius $v - pick a LcbRadius token'
            : '$where  BorderRadius.circular($v) -> $target');
      }
      for (final m in _radiusOnly.allMatches(code)) {
        if (_radiusLiteral.hasMatch(code)) continue; // already reported
        final v = m.group(1)!;
        final target = _radiusTargets[v];
        errors.add(target == null
            ? '$where  unknown Radius.circular($v) - pick a LcbRadius token'
            : '$where  Radius.circular($v) -> $target');
      }
      for (final m in _fontLiteral.allMatches(code)) {
        final v = m.group(1)!;
        final target = _fontTargets[v];
        errors.add(target == null
            ? '$where  unknown fontSize $v - pick a LcbType token'
            : '$where  fontSize: $v -> $target');
      }
      for (final m in _spacingLiteral.allMatches(code)) {
        for (final n in RegExp(r'[0-9]+(?:\.[0-9]+)?').allMatches(m.group(1)!)) {
          final v = double.parse(n.group(0)!);
          if (v % 4 == 0 || v % 4 == 2 || v == 0) continue;
          warnings.add('$where  spacing $v is off the 4px grid');
        }
      }
    }
  }

  if (warnings.isNotEmpty) {
    stdout.writeln('${warnings.length} spacing warning(s):');
    for (final w in warnings.take(20)) {
      stdout.writeln('  $w');
    }
    if (warnings.length > 20) {
      stdout.writeln('  ... ${warnings.length - 20} more');
    }
    stdout.writeln('');
  }

  if (errors.isEmpty) {
    stdout.writeln('Style tokens: clean (${files.length} files checked).');
    exit(0);
  }

  stdout.writeln('${errors.length} style violation(s):');
  for (final e in errors) {
    stdout.writeln('  $e');
  }
  stdout.writeln('');
  stdout.writeln('Radii and font sizes belong to LcbRadius / LcbType in '
      'lib/core/theme.dart.');
  exit(1);
}

/// Drops a trailing `//` comment so prose never trips the patterns. Strings are
/// left alone: a URL like `https://` would otherwise cut the line short, and
/// there are no `fontSize:` literals inside string literals anyway.
String _stripComment(String line) {
  final idx = line.indexOf('//');
  if (idx < 0) return line;
  return line.substring(0, idx);
}
