// 添加资源弹窗在 TV 矮视口下的高度约束反证。
//
// 1080p 电视 density 320 => 逻辑视口 960x540。一级菜单是十行 Column，
// 原先 Dialog(insetPadding: zero) 里没有任何高度约束，必然 BOTTOM OVERFLOWED。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/add_source_menu.dart';
import 'package:lai_cui_ba/ui/widgets/remote_focusable.dart';

Widget _host(void Function(BuildContext) open) {
  return MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () => open(context),
          child: const Text('open'),
        ),
      ),
    ),
  );
}

void main() {
  setUp(() {
    RemoteFocusRegistry.dialogDepth = 0;
    RemoteFocusRegistry.focusSidebarCallback = null;
    RemoteFocusRegistry.unregisterSidebar();
  });

  testWidgets('TV 矮视口下添加资源弹窗不溢出，且可滚到最后一项', (tester) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_host((context) => showAddSourceMenu(context)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 修复前：RenderFlex BOTTOM OVERFLOWED BY ~459 PIXELS。
    expect(
      tester.takeException(),
      isNull,
      reason: '添加资源弹窗必须在矮视口内可滚动，而不是把末尾选项裁掉',
    );
    expect(find.text('添加资源'), findsOneWidget);
    expect(find.text('从 ZIP 本地包导入'), findsOneWidget);

    // 末尾选项必须能滚进视口。用 drag 模拟遥控器滚动前的可滚动性。
    final scroller = find.byType(SingleChildScrollView);
    expect(scroller, findsOneWidget, reason: '弹窗内容超高时应包一层可滚动容器');
    await tester.drag(scroller, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('TV 矮视口下二级表单（分组导入）也不溢出', (tester) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _host(
        (context) => showImportGroupForm(
          context,
          count: 8,
          existing: ['电影', '剧集', '纪录片', '综艺', '动漫'],
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(
      tester.takeException(),
      isNull,
      reason: '分组表单已有分组 chip 时内容变高，矮视口下必须可滚动',
    );
    expect(find.text('放进同一个分组'), findsOneWidget);
    expect(find.text('导入 8 个资源'), findsOneWidget);
  });
}
