import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/manage_folders_sheet.dart'
    show folderNameInputKey;

Future<void> _openCreateFolderDialog(WidgetTester tester, AppStore store) async {
  tester.view.physicalSize = const Size(1344, 850);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
  await tester.tap(find.text('我的').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('收藏').last);
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(const ValueKey('favorites-create-folder-button')),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('新建收藏夹弹框按 1.1.9 输入弹框样式落地并真建夹', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await _openCreateFolderDialog(tester, store);

    final shellFinder = find.byKey(const ValueKey('create-folder-dialog'));
    expect(shellFinder, findsOneWidget);
    final shell = tester.widget<Container>(shellFinder);
    expect(shell.constraints?.maxWidth, 558);
    final shellBox = shell.decoration! as BoxDecoration;
    expect(shellBox.color, Colors.white);
    expect(shellBox.borderRadius, BorderRadius.circular(16));

    expect(find.text('新建收藏夹'), findsOneWidget);
    expect(find.byKey(const ValueKey('create-folder-close')), findsOneWidget);
    // 原版是整条紫色确定按钮，不是 Material 的 取消/确定 文字按钮。
    expect(find.text('取消'), findsNothing);

    final inputFinder = find.byKey(folderNameInputKey);
    final input = tester.widget<Container>(inputFinder);
    expect(input.constraints?.maxHeight, 48);
    final inputBox = input.decoration! as BoxDecoration;
    expect(inputBox.color, const Color(0xFFEFEFF2));
    expect(inputBox.borderRadius, BorderRadius.circular(10));
    expect(find.text('收藏夹名称'), findsOneWidget);

    final confirmFinder = find.byKey(const ValueKey('create-folder-confirm'));
    expect(tester.widget<SizedBox>(confirmFinder).height, 48);
    expect(
      find.descendant(
        of: confirmFinder,
        matching: find.byWidgetPredicate(
          (w) =>
              w is ElevatedButton &&
              w.style?.backgroundColor?.resolve(<WidgetState>{}) ==
                  const Color(0xFF9186C2),
        ),
      ),
      findsOneWidget,
    );
    expect(find.descendant(of: confirmFinder, matching: find.text('确定')),
        findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: inputFinder,
        matching: find.byType(TextField),
      ),
      '我的新夹',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: confirmFinder, matching: find.text('确定')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('create-folder-dialog')), findsNothing);
    expect(store.favoriteFolders.map((f) => f.name), contains('我的新夹'));
  });
}
