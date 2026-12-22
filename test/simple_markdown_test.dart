import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/simple_markdown.dart';

void main() {
  testWidgets('简介里的加粗与代码渲染成真 span，不改原文', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SimpleMarkdownText('这是一段**重点**与 `代码` 的简介'),
        ),
      ),
    );

    final rich = tester.widget<RichText>(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('重点'),
      ),
    );
    final spans = <TextSpan>[];
    void walk(InlineSpan span) {
      if (span is! TextSpan) return;
      spans.add(span);
      for (final child in span.children ?? const <InlineSpan>[]) {
        walk(child);
      }
    }
    walk(rich.text);

    expect(
      spans.any((s) => s.text == '重点' && s.style?.fontWeight == FontWeight.bold),
      isTrue,
    );
    expect(spans.any((s) => s.text == '代码'), isTrue);
    expect(rich.text.toPlainText(), isNot(contains('**')));
    expect(find.text('**重点**'), findsNothing);
  });

  testWidgets('没有 Markdown 标记的简介保持纯文本', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SimpleMarkdownText('普通简介文本')),
      ),
    );
    expect(find.text('普通简介文本'), findsOneWidget);
  });
}
