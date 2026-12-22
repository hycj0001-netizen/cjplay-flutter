// 1.1.9「添加资源」二级表单的样式基线：白卡 558、灰底输入行 49px
// #EFEFF2/圆角13、整条按钮 50px #9186C2/圆角12，说明在按钮下方居中。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/ui/widgets/add_source_menu.dart';
import 'package:lai_cui_ba/ui/widgets/lcb_dialog_shell.dart';
import 'package:lai_cui_ba/ui/widgets/remote_focusable.dart';

Widget _host({required String label, required VoidCallback onTap}) => MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: onTap,
            child: Text(label),
          ),
        ),
      ),
    );

void main() {
  setUp(() {
    RemoteFocusRegistry.dialogDepth = 0;
    RemoteFocusRegistry.focusSidebarCallback = null;
    RemoteFocusRegistry.unregisterSidebar();
  });

  // Builder 的 context 必须从宿主里取，不能直接用 tester 之外的对象。
  BuildContext contextOf(WidgetTester tester) {
    return tester.element(find.byType(ElevatedButton));
  }

  Future<void> openMenu(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _host(label: 'open menu', onTap: () => showAddSourceMenu(contextOf(tester))),
    );
    await tester.tap(find.text('open menu'));
    await tester.pumpAndSettle();
  }

  Future<void> openSubDialog(WidgetTester tester, String entry) async {
    await openMenu(tester);
    await tester.tap(find.text(entry));
    await tester.pumpAndSettle();
  }

  void expectSharedFormChrome(WidgetTester tester, {bool noteBelow = true}) {
    final shell = tester.widget<LcbDialogShell>(find.byType(LcbDialogShell));
    expect(shell.width, 558, reason: '二级表单白卡应与一级菜单同为 558');

    final field = find.byType(LcbDialogField).first;
    expect(tester.widget<LcbDialogField>(field).height, 49);
    expect(tester.getRect(field).height, 49);
    final fieldBox = tester.widget<Container>(
      find.ancestor(
        of: find.descendant(
          of: field,
          matching: find.byType(TextField),
        ).first,
        matching: find.byType(Container),
      ).first,
    );
    final decoration = fieldBox.decoration! as BoxDecoration;
    expect(decoration.color, LcbColors.searchFill);
    expect(decoration.borderRadius, const BorderRadius.all(Radius.circular(13)));

    final button = tester.widget<LcbDialogButton>(find.byType(LcbDialogButton));
    expect(button.height, 50);
    expect(button.radius, 12);
    expect(button.fill, LcbColors.primaryDim);
    final buttonRect = tester.getRect(find.byType(LcbDialogButton));
    expect(buttonRect.height, 50);

    // 外壳 16 + 表单补 4 = 灰底行距白卡左右各 20；输入行与按钮同宽。
    expect(buttonRect.width, 518);
    expect(tester.getRect(field).left, buttonRect.left);
    expect(tester.getRect(field).right, buttonRect.right);

    if (noteBelow) {
      final note = find.byType(LcbDialogNote).first;
      expect(
        tester.getRect(note).top,
        greaterThan(tester.getRect(find.byType(LcbDialogButton)).bottom),
        reason: '说明文字必须在按钮下方',
      );
      expect(tester.widget<LcbDialogNote>(note).effectiveColor,
          LcbColors.settingsQuiet);
    }
  }

  testWidgets('Emby 服务器表单走 1.1.9 输入框与按钮基线', (tester) async {
    await openSubDialog(tester, 'Emby 服务器');
    expectSharedFormChrome(tester);
  });

  testWidgets('TVBox 影视源表单走同样的输入框与按钮基线', (tester) async {
    await openSubDialog(tester, 'TVBox 影视源');
    expectSharedFormChrome(tester);
  });

  testWidgets('批量导入分组表单走同样的输入框与按钮基线', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _host(
        label: 'open group',
        onTap: () => showImportGroupForm(
          contextOf(tester),
          count: 2,
          existing: const [],
        ),
      ),
    );
    await tester.tap(find.text('open group'));
    await tester.pumpAndSettle();

    expectSharedFormChrome(tester, noteBelow: false);
  });
}
