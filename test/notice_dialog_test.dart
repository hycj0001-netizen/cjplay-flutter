import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/notice_dialog.dart';

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showLcbNoticeDialog(
                context: context,
                title: '猫源配置网页',
                message: '打开失败：连接超时',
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
  testWidgets('提示弹框共用 1.1.9 外壳与整条紫按钮', (tester) async {
    await _open(tester);

    expect(find.text('猫源配置网页'), findsOneWidget);
    expect(find.byKey(LcbNoticeDialog.messageKey), findsOneWidget);
    expect(find.text('打开失败：连接超时'), findsOneWidget);

    final confirm = find.byKey(LcbNoticeDialog.confirmKey);
    expect(confirm, findsOneWidget);
    expect(tester.getSize(confirm).height, 50);
    final button = tester.widget<ElevatedButton>(
      find.descendant(of: confirm, matching: find.byType(ElevatedButton)),
    );
    expect(
      button.style?.backgroundColor?.resolve({}),
      const Color(0xFF9186C2),
    );
    expect(find.byIcon(Icons.close), findsOneWidget);
  });

  testWidgets('点知道了关闭弹框', (tester) async {
    await _open(tester);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.byKey(LcbNoticeDialog.confirmKey), findsNothing);
  });
}
