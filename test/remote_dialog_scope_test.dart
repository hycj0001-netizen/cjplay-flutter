// 弹窗遥控器焦点：打开即有焦点、方向键移动、确认键激活、焦点不回弹到侧栏。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/remote_dialog_scope.dart';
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

  testWidgets('反证：裸 showDialog 打开时焦点停在 route scope，不在按钮上', (tester) async {
    await tester.pumpWidget(
      _host(
        (context) => showDialog<void>(
          context: context,
          builder: (_) => AlertDialog(
            actions: [
              TextButton(onPressed: () {}, child: const Text('cancel')),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(
      FocusManager.instance.primaryFocus,
      isA<FocusScopeNode>(),
      reason: '未包装的弹窗打开时没有落到具体按钮上',
    );
  });

  testWidgets('showRemoteDialog 打开即聚焦第一个按钮', (tester) async {
    await tester.pumpWidget(
      _host(
        (context) => showRemoteDialog<void>(
          context: context,
          builder: (_) => AlertDialog(
            actions: [
              TextButton(onPressed: () {}, child: const Text('cancel')),
              TextButton(onPressed: () {}, child: const Text('ok')),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final focused = FocusManager.instance.primaryFocus;
    expect(
      focused,
      isNot(isA<FocusScopeNode>()),
      reason: '弹窗打开后焦点应直接落在按钮上，而不是停在 route scope 上',
    );
    expect(RemoteFocusRegistry.dialogDepth, 1);
  });

  testWidgets('弹窗内方向键移动、确认键激活', (tester) async {
    final tapped = <String>[];
    await tester.pumpWidget(
      _host(
        (context) => showRemoteDialog<void>(
          context: context,
          builder: (_) => AlertDialog(
            actions: [
              TextButton(
                onPressed: () => tapped.add('cancel'),
                child: const Text('cancel'),
              ),
              TextButton(
                onPressed: () => tapped.add('ok'),
                child: const Text('ok'),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(tapped, ['ok'], reason: '右键应移到第二个按钮，确认键激活它');
  });

  testWidgets('弹窗里的自定义卡片聚焦后按左不会跳到侧栏', (tester) async {
    final sidebar = FocusNode(debugLabel: 'sidebar-behind-dialog');
    final card = FocusNode(debugLabel: 'dialog-card');
    addTearDown(() {
      sidebar.dispose();
      card.dispose();
      RemoteFocusRegistry.unregisterSidebar();
    });

    await tester.pumpWidget(
      _host(
        (context) => showRemoteDialog<void>(
          context: context,
          builder: (_) => RemoteFocusable(
            focusNode: card,
            debugLabel: 'dialog-card',
            onTap: () {},
            child: const SizedBox(height: 80, child: Text('dialog card')),
          ),
        ),
      ),
    );
    RemoteFocusRegistry.registerSidebar([sidebar]);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    card.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();

    expect(sidebar.hasFocus, isFalse, reason: '弹窗打开时侧栏被遮罩盖住，不能抢焦点');
    expect(card.hasFocus, isTrue);
  });
}
