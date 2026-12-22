import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/remote_nav_focus.dart';

/// 还原 shell 侧栏的真实结构：CallbackShortcuts 在最外，内部 5 个导航项。
/// `wrapped=true` 时用 RemoteNavFocus.wrap 把 GestureDetector 包成可聚焦项；
/// `wrapped=false` 还原修复前的裸 GestureDetector —— 用来反证。
class _RailHarness extends StatefulWidget {
  const _RailHarness({
    required this.wrapped,
    required this.onSelect,
    this.focusOnTap = false,
    this.showRing = true,
  });

  final bool wrapped;
  final ValueChanged<int> onSelect;

  /// Tests run on Windows where the ring is off by default; pass true to
  /// exercise the TV rendering path explicitly.
  final bool showRing;

  /// Mirrors Shell._select: tapping an item also moves the physical focus.
  /// Defaults off so the original keyboard tests keep exercising raw focus.
  final bool focusOnTap;

  @override
  State<_RailHarness> createState() => _RailHarnessState();
}

class _RailHarnessState extends State<_RailHarness> {
  late final RemoteNavFocus _focus;

  @override
  void initState() {
    super.initState();
    _focus = RemoteNavFocus(length: 5, onActivate: widget.onSelect);
    if (widget.wrapped) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focus.focusFirst());
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: CallbackShortcuts(
          bindings: widget.wrapped ? _focus.bindings : const {},
          child: Focus(
            autofocus: true,
            child: Column(
              children: [
                for (var i = 0; i < 5; i++)
                  if (widget.wrapped)
                    _focus.wrap(
                      i,
                      GestureDetector(
                        onTap: () {
                          if (widget.focusOnTap) _focus.focusIndex(i);
                          widget.onSelect(i);
                        },
                        child: SizedBox(height: 40, child: Text('项$i')),
                      ),
                      showRing: widget.showRing,
                    )
                  else
                    GestureDetector(
                      onTap: () => widget.onSelect(i),
                      child: SizedBox(height: 40, child: Text('项$i')),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void main() {
  testWidgets('反证：裸 GestureDetector 时方向键不移动焦点也不激活', (tester) async {
    final selected = <int>[];
    await tester.pumpWidget(_RailHarness(wrapped: false, onSelect: selected.add));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(selected, isEmpty,
        reason: '修复前没有可聚焦节点，方向键/确认键应全部落空');
  });

  testWidgets('接入后方向键把焦点移到下一项，确认键激活该项', (tester) async {
    final selected = <int>[];
    await tester.pumpWidget(_RailHarness(wrapped: true, onSelect: selected.add));
    await tester.pumpAndSettle();

    expect(FocusManager.instance.primaryFocus?.debugLabel, 'LcbNavItem0');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'LcbNavItem1');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'LcbNavItem2');

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(selected, [2], reason: '确认键应激活当前焦点项（第 2 项）');
  });

  testWidgets('向上/向左回退，两端停住不回绕', (tester) async {
    await tester.pumpWidget(_RailHarness(wrapped: true, onSelect: (_) {}));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'LcbNavItem0',
        reason: '首项向上应停住');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'LcbNavItem1');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'LcbNavItem0');
  });

  testWidgets('焦点框可见：当前项带 2px 边框', (tester) async {
    await tester.pumpWidget(_RailHarness(wrapped: true, onSelect: (_) {}));
    await tester.pumpAndSettle();

    final decorated = find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is Focus && w.debugLabel == 'LcbNavItem0',
      ),
      matching: find.byWidgetPredicate(
        (w) => w is Container && w.decoration is BoxDecoration,
      ),
    );
    expect(decorated, findsWidgets, reason: '焦点项应画出可见焦点框');
  });

  /// 还原用户看到的现象：当前页是「资源」(第 1 项)，但「首页」(第 0 项) 还画着紫色焦点框。
  bool hasFocusBorder(WidgetTester tester, int index) {
    final decorated = find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is Focus && w.debugLabel == 'LcbNavItem$index',
      ),
      matching: find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).border != null,
      ),
    );
    return decorated.evaluate().isNotEmpty;
  }

  testWidgets('反证：切页只同步索引不移动焦点，旧项仍画着焦点框', (tester) async {
    await tester.pumpWidget(
      _RailHarness(wrapped: true, focusOnTap: false, onSelect: (_) {}),
    );
    await tester.pumpAndSettle();

    // 模拟点「资源」但 _select 只用 select(index)、没有移焦点（修复前）。
    final focus = FocusManager.instance.primaryFocus;
    expect(focus?.debugLabel, 'LcbNavItem0');

    await tester.tap(find.text('项1'));
    await tester.pump();

    // 旧项（首页）仍持有焦点、仍画框 —— 这正是截图里的「首页莫名高亮」。
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'LcbNavItem0');
    expect(hasFocusBorder(tester, 0), isTrue);
  });

  testWidgets('点导航项后焦点落到新项，旧项不再画焦点框', (tester) async {
    await tester.pumpWidget(
      _RailHarness(wrapped: true, focusOnTap: true, onSelect: (_) {}),
    );
    await tester.pumpAndSettle();

    expect(hasFocusBorder(tester, 0), isTrue);

    await tester.tap(find.text('项1'));
    await tester.pump();

    expect(FocusManager.instance.primaryFocus?.debugLabel, 'LcbNavItem1');
    expect(hasFocusBorder(tester, 1), isTrue);
    expect(hasFocusBorder(tester, 0), isFalse,
        reason: '旧项不能再留着焦点框，否则和新页选中态变成两个高亮');
  });

  testWidgets('桌面端不画焦点框，但方向键焦点照常工作', (tester) async {
    final selected = <int>[];
    await tester.pumpWidget(
      _RailHarness(
        wrapped: true,
        showRing: false,
        focusOnTap: true,
        onSelect: selected.add,
      ),
    );
    await tester.pumpAndSettle();

    // 焦点功能本身没被去掉，只是不画框。
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'LcbNavItem0');
    expect(hasFocusBorder(tester, 0), isFalse,
        reason: '桌面端不该出现紫色焦点框');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'LcbNavItem1');
    expect(hasFocusBorder(tester, 1), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(selected, [1]);
  });
}
