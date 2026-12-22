import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/choice_dialog.dart';

Future<void> _open(WidgetTester tester, {double width = 558}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showLcbChoiceDialog<String>(
                context: context,
                title: '默认播放内核',
                width: width,
                options: const [
                  (value: 'mpv', label: 'MPV', hint: null),
                  (value: 'mdk', label: 'MDK', hint: null),
                ],
                isCurrent: (v) => v == 'mpv',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('单选弹框尺寸与配色按 1.1.9 截图固定', (tester) async {
    await _open(tester);

    final shell = find.byKey(LcbChoiceDialog.shellKey);
    final options = find.byKey(LcbChoiceDialog.optionsKey);
    final close = find.byKey(LcbChoiceDialog.closeKey);
    final divider = find.byKey(LcbChoiceDialog.dividerKey(0));

    expect(shell, findsOneWidget);
    expect(tester.getSize(shell), const Size(558, 195));
    expect(tester.getSize(options), const Size(526, 98));
    expect(tester.getSize(close), const Size(28, 28));
    expect(tester.getSize(divider), const Size(526, 1));

    final optionsBox = tester.widget<Container>(options).decoration
        as BoxDecoration;
    expect(optionsBox.color, const Color(0xFFF6F6F8));
    expect(optionsBox.borderRadius, BorderRadius.circular(16));
    final dividerWidget = tester.widget<Divider>(divider);
    expect(dividerWidget.color, const Color(0xFFEDEDF0));
    expect(dividerWidget.indent, 66);
    expect(dividerWidget.endIndent, 16);
    expect(tester.widget<Icon>(find.byIcon(Icons.check)).color,
        const Color(0xFF9186C2));

    final title = tester.widget<Text>(find.text('默认播放内核'));
    expect(title.style?.fontSize, 16);
    expect(title.style?.fontWeight, FontWeight.w600);
  });

  testWidgets('1.1.9 all choice rows are half-bold, including Language dialog', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showLcbChoiceDialog<String>(
                  context: context,
                  title: 'Language / 语言',
                  options: const [
                    (value: 'zh', label: '简体中文', hint: null),
                    (value: 'en', label: 'English', hint: null),
                  ],
                  isCurrent: (v) => v == 'zh',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    for (final label in ['简体中文', 'English']) {
      final row = tester.widget<Text>(find.text(label));
      expect(row.style?.fontWeight, FontWeight.w600,
          reason: '$label option row must be half-bold per 1.1.9');
    }
  });

  testWidgets('单选弹框选项可点并返回当前值之外的值', (tester) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  picked = await showLcbChoiceDialog<String>(
                    context: context,
                    title: '默认播放内核',
                    options: const [
                      (value: 'mpv', label: 'MPV', hint: null),
                      (value: 'mdk', label: 'MDK', hint: null),
                    ],
                    isCurrent: (v) => v == 'mpv',
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MDK'));
    await tester.pumpAndSettle();

    expect(picked, 'mdk');
    expect(find.byKey(LcbChoiceDialog.shellKey), findsNothing);
  });
}
