import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/page_scroll.dart';
import 'package:lai_cui_ba/ui/widgets/remote_focusable.dart'
    show RemoteFocusRegistry;

/// 还原 shell 的真实层级：外层 CallbackShortcuts 代表 DefaultTextEditingShortcuts，
/// 中间 Focus 代表 shell 的翻页监听，里面才是 autofocus 的页面焦点。
/// 外层绑定只用于验证「门控不过时按键继续冒泡」，不是应用里的真实绑定。
class _ScrollHarness extends StatefulWidget {
  const _ScrollHarness({
    this.withField = false,
    this.blocked = false,
    this.useGrid = false,
    this.passThrough,
  });

  final bool withField;
  final bool blocked;
  final bool useGrid;
  final ValueNotifier<int>? passThrough;

  @override
  State<_ScrollHarness> createState() => _ScrollHarnessState();
}

class _ScrollHarnessState extends State<_ScrollHarness> {
  final _area = GlobalKey();
  final _gridController = ScrollController();

  @override
  void dispose() {
    _gridController.dispose();
    super.dispose();
  }

  KeyEventResult _onPageScrollKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final down = event.logicalKey == LogicalKeyboardKey.pageDown;
    final up = event.logicalKey == LogicalKeyboardKey.pageUp;
    if (!down && !up) return KeyEventResult.ignored;
    final context = _area.currentContext;
    if (context == null || !pageScrollAllowed(blocked: widget.blocked)) {
      return KeyEventResult.ignored;
    }
    unawaited(scrollPageBy(context, down: down, blocked: false));
    return KeyEventResult.handled;
  }

  Widget get _content {
    if (widget.useGrid) {
      return GridView.builder(
        controller: _gridController,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
        ),
        itemCount: 100,
        itemBuilder: (_, i) => SizedBox(key: ValueKey(i), height: 120),
      );
    }
    return const SingleChildScrollView(child: SizedBox(height: 2000));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.pageDown): () =>
                widget.passThrough?.value++,
          },
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onPageScrollKey,
            child: Focus(
              autofocus: true,
              child: Column(
                children: [
                  if (widget.withField)
                    const TextField(autofocus: true, key: ValueKey('field')),
                  Expanded(key: _area, child: _content),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 输入框自己也会带一个 Scrollable，按页面容器限定范围，避免数错。
double _pixels(WidgetTester tester, Finder scope) {
  final finder = find.descendant(of: scope, matching: find.byType(Scrollable));
  return tester.state<ScrollableState>(finder).position.pixels;
}

void main() {
  setUp(() => RemoteFocusRegistry.dialogDepth = 0);
  tearDown(() => RemoteFocusRegistry.dialogDepth = 0);

  testWidgets('PageDown 向下翻约一屏，PageUp 回到顶部且不越界', (tester) async {
    final page = find.byType(SingleChildScrollView);
    final passThrough = ValueNotifier<int>(0);
    addTearDown(passThrough.dispose);
    await tester.pumpWidget(_ScrollHarness(passThrough: passThrough));

    expect(_pixels(tester, page), 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    final once = _pixels(tester, page);
    expect(once, greaterThan(0));
    expect(passThrough.value, 0, reason: '翻页键被 shell 消费，不该再冒泡');

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    final twice = _pixels(tester, page);
    expect(twice, greaterThan(once));

    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pumpAndSettle();
    expect(_pixels(tester, page), lessThan(twice));

    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pumpAndSettle();
    expect(_pixels(tester, page), 0);
  });

  testWidgets('自带 ScrollController 的网格页也能被翻页键滚动', (tester) async {
    final grid = find.byType(GridView);
    await tester.pumpWidget(const _ScrollHarness(useGrid: true));

    expect(_pixels(tester, grid), 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(_pixels(tester, grid), greaterThan(0));
  });

  testWidgets('焦点在输入框时翻页键继续冒泡给输入框，不滚背后的页面', (tester) async {
    final page = find.byType(SingleChildScrollView);
    final passThrough = ValueNotifier<int>(0);
    addTearDown(passThrough.dispose);
    await tester.pumpWidget(
      _ScrollHarness(withField: true, passThrough: passThrough),
    );
    await tester.pumpAndSettle();
    // 同一个 FocusScope 里 autofocus 只兑现一次，shell 的 Focus 先占了名额，
    // 必须真实点一下输入框才能把焦点交过去。
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(_pixels(tester, page), 0);
    expect(passThrough.value, 1, reason: '门控不过时返回 ignored，按键要继续冒泡');
  });

  testWidgets('弹窗打开时不滚背后的页面', (tester) async {
    final page = find.byType(SingleChildScrollView);
    final passThrough = ValueNotifier<int>(0);
    addTearDown(passThrough.dispose);
    await tester.pumpWidget(_ScrollHarness(passThrough: passThrough));
    RemoteFocusRegistry.dialogDepth = 1;

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(_pixels(tester, page), 0);
    expect(passThrough.value, 1);
  });

  testWidgets('播放页打开时不滚背后的页面', (tester) async {
    final page = find.byType(SingleChildScrollView);
    final passThrough = ValueNotifier<int>(0);
    addTearDown(passThrough.dispose);
    await tester.pumpWidget(
      _ScrollHarness(blocked: true, passThrough: passThrough),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(_pixels(tester, page), 0);
    expect(passThrough.value, 1);
  });
}
