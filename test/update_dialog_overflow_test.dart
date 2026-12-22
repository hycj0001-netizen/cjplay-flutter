// 版本更新弹框的长说明必须留在卡片内滚动，不能撑破外壳出现黄黑溢出条纹。
// 回归：迁到 LcbDialogShell 后 child 默认不在 Flexible 里，SingleChildScrollView
// 拿到无界高度取了全文高度，把标题/按钮挤出 Dialog。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/app_update.dart';
import 'package:lai_cui_ba/ui/widgets/update_dialog.dart';

void main() {
  final longNotes = List.generate(
    80,
    (i) => '## 第 $i 段\n'
        '这是一段很长的更新说明文字，用来证明发布说明再长也不会把弹框撑出屏幕。'
        '原版 CHANGELOG 会原样进入更新日志，因此必须保证它能在卡片内部滚动。',
  ).join('\n\n');

  final result = UpdateCheckResult.upToDate(
    AppRelease(
      tag: 'v0.4.0',
      notes: longNotes,
      pageUrl: 'https://example.com/release',
      assets: const [],
    ),
  );

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('打开版本弹框'));
    await tester.pumpAndSettle();
  }

  testWidgets('desktop dialog bounds long notes inside the card', (tester) async {
    tester.view.physicalSize = const Size(1100, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showUpdateDialog(
              context,
              result,
              skippedVersion: '',
              onSkip: (_) async {},
            ),
            child: const Text('打开版本弹框'),
          ),
        ),
      ),
    ));
    await open(tester);

    expect(find.text('已是最新版本'), findsOneWidget);
    final notes = find.byType(SingleChildScrollView);
    expect(notes, findsOneWidget);
    final size = tester.getSize(notes);
    expect(
      size.height,
      lessThan(600),
      reason: '长说明必须受外壳剩余高度约束；修复前这里是全文高度（数千像素），会溢出弹框',
    );
    expect(size.height, greaterThan(100));
    // 关闭按钮仍在内容之后，不能被长说明挤出可视区。
    expect(find.text('关闭'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact dialog also caps long notes', (tester) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showUpdateDialog(
              context,
              result,
              skippedVersion: '',
              onSkip: (_) async {},
            ),
            child: const Text('打开版本弹框'),
          ),
        ),
      ),
    ));
    await open(tester);

    final notes = find.byType(SingleChildScrollView);
    expect(notes, findsOneWidget);
    expect(
      tester.getSize(notes).height,
      lessThanOrEqualTo(320),
      reason: '手机端仍沿用原来的 320px 说明区上限',
    );
    expect(tester.takeException(), isNull);
  });
}
