import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/zip_package.dart';
import 'package:lai_cui_ba/ui/widgets/lcb_dialog_shell.dart'
    show LcbDialogButton;
import 'package:lai_cui_ba/ui/widgets/zip_import_dialog.dart';

const configs = [
  ZipConfigEntry(
    path: 'tvbox/tvbox.json',
    label: 'tvbox · tvbox',
    siteCount: 144,
    spider: './custom_spider.jar',
    lives: [],
  ),
  ZipConfigEntry(
    path: 'tvbox/other.json',
    label: 'tvbox · other',
    siteCount: 8,
    spider: '',
    lives: [],
  ),
];

/// Pumps the app and opens the dialog. The selection is delivered to [result]
/// once a button is tapped; the helper itself returns after the dialog is up.
Future<void> open(
  WidgetTester tester,
  Completer<ZipImportSelection?> result,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showZipImportDialog(
                  context,
                  packageName: '小虎斑',
                  configs: configs,
                  dependencyCount: 40,
                ).then(result.complete);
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
}

void main() {
  testWidgets('默认全选、说明文案与按钮计数对齐原版', (tester) async {
    await open(tester, Completer());

    expect(find.byKey(ZipImportDialog.shellKey), findsOneWidget);
    expect(find.text('选择要导入的配置'), findsOneWidget);
    expect(find.text('小虎斑'), findsOneWidget);
    expect(find.text('找到 2 份配置。包内依赖文件会一起保存。'), findsOneWidget);
    expect(find.text('tvbox/tvbox.json · 144 个站点'), findsOneWidget);
    expect(find.text('取消全选'), findsOneWidget);
    expect(find.text('导入 2 份配置'), findsOneWidget);
    final boxes = find.byType(Checkbox);
    expect(boxes, findsNWidgets(2));
    expect(tester.widget<Checkbox>(boxes.at(0)).value, isTrue);
    expect(tester.widget<Checkbox>(boxes.at(1)).value, isTrue);
  });

  testWidgets('取消全选后按钮禁用，点配置行可勾选，返回所选路径', (tester) async {
    final result = Completer<ZipImportSelection?>();
    await open(tester, result);

    await tester.tap(find.text('取消全选'));
    await tester.pumpAndSettle();
    expect(find.text('导入 0 份配置'), findsOneWidget);
    final button = tester.widget<LcbDialogButton>(
      find.byKey(ZipImportDialog.importButtonKey),
    );
    expect(button.onPressed, isNull);

    await tester.tap(find.byKey(ZipImportDialog.configKey(1)));
    await tester.pumpAndSettle();
    expect(find.text('导入 1 份配置'), findsOneWidget);

    await tester.tap(find.byKey(ZipImportDialog.importButtonKey));
    await tester.pumpAndSettle();
    expect(await result.future, ['tvbox/other.json']);
  });

  testWidgets('包名 chip 的 × 一键清空；全选恢复', (tester) async {
    final result = Completer<ZipImportSelection?>();
    await open(tester, result);

    await tester.tap(find.byIcon(Icons.cancel));
    await tester.pumpAndSettle();
    expect(find.text('导入 0 份配置'), findsOneWidget);
    expect(find.text('全选'), findsOneWidget);

    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    expect(find.text('导入 2 份配置'), findsOneWidget);

    await tester.tap(find.byKey(ZipImportDialog.importButtonKey));
    await tester.pumpAndSettle();
    expect(await result.future, ['tvbox/tvbox.json', 'tvbox/other.json']);
  });
}
