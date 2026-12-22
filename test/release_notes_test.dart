import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/ui/widgets/release_notes.dart';

void main() {
  group('parseReleaseNotes', () {
    test('splits headings, bullets and paragraphs, dropping blank lines', () {
      const body = '''
### Added
- 猫源配置页现在按原版流程
- Windows 走系统 shell

### Changed
移动端布局收紧
桌面端不变
''';
      expect(parseReleaseNotes(body), [
        const ReleaseNoteBlock(ReleaseNoteKind.heading, 'Added'),
        const ReleaseNoteBlock(ReleaseNoteKind.bullet, '猫源配置页现在按原版流程'),
        const ReleaseNoteBlock(ReleaseNoteKind.bullet, 'Windows 走系统 shell'),
        const ReleaseNoteBlock(ReleaseNoteKind.heading, 'Changed'),
        const ReleaseNoteBlock(ReleaseNoteKind.paragraph, '移动端布局收紧'),
        const ReleaseNoteBlock(ReleaseNoteKind.paragraph, '桌面端不变'),
      ]);
    });

    test('empty body yields no blocks', () {
      expect(parseReleaseNotes(''), isEmpty);
      expect(parseReleaseNotes('  \n\n  '), isEmpty);
    });

    test('handles # levels and star bullets', () {
      expect(parseReleaseNotes('# Title\n* item'), [
        const ReleaseNoteBlock(ReleaseNoteKind.heading, 'Title'),
        const ReleaseNoteBlock(ReleaseNoteKind.bullet, 'item'),
      ]);
    });
  });

  group('buildNoteSpans', () {
    const base = TextStyle(fontSize: 13);

    test('bold and code become styled spans, markers stripped', () {
      final spans = buildNoteSpans('修了 **bug** 用 `api` 调用', base)
          .cast<TextSpan>();
      expect(spans.map((s) => s.text).join(), '修了 bug 用 api 调用');
      expect(spans.any((s) => s.text == 'bug' && s.style?.fontWeight == FontWeight.w700),
          isTrue);
      expect(spans.any((s) => s.text == 'api' && s.style?.fontFamily == 'monospace'),
          isTrue);
    });

    test('links keep label and url without raw markdown', () {
      final spans = buildNoteSpans('见 [说明](https://example.com/x)', base)
          .cast<TextSpan>();
      expect(spans.map((s) => s.text).join(), '见 说明 (https://example.com/x)');
    });

    test('plain text passes through untouched', () {
      final spans = buildNoteSpans('普通一行', base).cast<TextSpan>();
      expect(spans.map((s) => s.text).join(), '普通一行');
    });
  });

  testWidgets('releaseNotesView renders no raw markdown markers',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildBclTheme(),
      home: Scaffold(
        body: releaseNotesView('### Added\n- **新** 功能\n- 用 `shell` 打开'),
      ),
    ));

    expect(find.textContaining('###'), findsNothing);
    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('`'), findsNothing);
    expect(find.text('Added'), findsOneWidget);
  });
}
