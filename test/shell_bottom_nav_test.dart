import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/shell.dart';
import 'package:lai_cui_ba/ui/widgets/shell_bottom_nav.dart';
import 'package:lai_cui_ba/ui/widgets/shell_header.dart';

void main() {
  test('compact breakpoint matches the original platform sidebar switch', () {
    expect(shellUsesBottomNav(320), isTrue);
    expect(shellUsesBottomNav(411), isTrue); // the measured overflowing phone
    expect(shellUsesBottomNav(599), isTrue);
    expect(shellUsesBottomNav(600), isFalse);
    expect(shellUsesBottomNav(1280), isFalse);
  });

  test('bottom nav exposes the same four pages as the desktop rail', () {
    expect(
      shellNavItems().map((item) => item.$3).toList(),
      const [
        LcbPage.home,
        LcbPage.resources,
        LcbPage.mine,
        LcbPage.settings,
      ],
    );
    expect(shellNavItems().map((item) => item.$2).toList(), const [
      '首页',
      '资源',
      '我的',
      '设置',
    ]);
  });

  testWidgets('bottom nav shows the current page and reports taps', (tester) async {
    LcbPage? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ShellBottomNav(
          current: LcbPage.mine,
          onSelect: (page) => picked = page,
        ),
      ),
    ));

    final nav = find.byKey(const ValueKey('shell-bottom-nav'));
    expect(nav, findsOneWidget);
    // Arcane 对齐的玻璃胶囊底栏：当前页在胶囊内有高亮选中态。
    expect(
      find.byKey(const ValueKey('shell-nav-selected-mine')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('shell-nav-item-resources')));
    await tester.pumpAndSettle();
    expect(picked, LcbPage.resources);
  });

  testWidgets('底栏右侧圆形搜索钮与胶囊并排，点击回调', (tester) async {
    var searched = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            const Spacer(),
            ShellBottomNav(
              current: LcbPage.home,
              onSelect: (_) {},
              onSearch: () => searched++,
            ),
          ],
        ),
      ),
    ));
    expect(find.byKey(const ValueKey('shell-search-fab')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shell-search-fab')));
    await tester.pump();
    expect(searched, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact shell layout has no overflow on a phone viewport',
      (tester) async {
    tester.view.physicalSize = const Size(411, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            const SizedBox(height: 60),
            const Expanded(child: Center(child: Text('content'))),
            ShellBottomNav(current: LcbPage.home, onSelect: (_) {}),
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('content'), findsOneWidget);
    expect(find.byKey(const ValueKey('shell-bottom-nav')), findsOneWidget);
  });

  /// Real end-to-end regression: on a phone-sized viewport the full Shell used
  /// to throw `RIGHT OVERFLOWED BY 56 PIXELS` because the 224px sidebar stayed
  /// resident. Flutter surfaces that layout error through tester.takeException,
  /// so this is a direct反证 of the fix without needing a flaky emulator.
  testWidgets('full Shell on a 411dp phone: bottom nav, no sidebar, no overflow',
      (tester) async {
    tester.view.physicalSize = const Size(411, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();

    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    expect(tester.takeException(), isNull);
    expect(find.byType(Shell), findsOneWidget);
    expect(find.byKey(const ValueKey('shell-bottom-nav')), findsOneWidget);
    // The desktop rail's group captions are gone in compact mode.
    expect(find.text('媒体库'), findsNothing);
    // The brand block and frameless-window buttons are gone too.
    expect(find.text('LaiCuiBa'), findsNothing);

    // Walk every destination: each page has its own header controls, and a
    // fixed-width row on any one of them would reintroduce the overflow.
    for (final page in ['resources', 'mine', 'settings', 'home']) {
      await tester.tap(find.byKey(ValueKey('shell-nav-item-$page')));
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: '$page 页在窄屏下布局溢出',
      );
    }
  });

  /// Real-device regression: screen-recorded on an x86_64 Android emulator in
  /// edge-to-edge mode, the status bar clock/battery sat on top of the app's
  /// "首页" title and search icon. Widget tests use a zero-padding MediaQuery,
  /// so the only way to catch it is to inject a realistic viewPadding.top.
  /// With SafeArea(top) the header must start at or below the status bar;
  /// with immersiveSticky (hideStatusBar) viewPadding.top is 0 and it starts
  /// at 0 again -- both are asserted here.
  testWidgets('edge-to-edge status bar does not overlap the header',
      (tester) async {
    tester.view.physicalSize = const Size(411, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetPadding();
    });

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    final headerTop = tester.getTopLeft(find.byType(ShellHeader)).dy;
    expect(
      headerTop,
      greaterThanOrEqualTo(24),
      reason: '状态栏（viewPadding.top=24）压住了标题栏',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact search header keeps the full 60px bar and divider',
      (tester) async {
    tester.view.physicalSize = const Size(411, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    Rect headerSurface() {
      final surface = find.descendant(
        of: find.byType(ShellHeader),
        matching: find.byWidgetPredicate((widget) {
          if (widget is! DecoratedBox) return false;
          final decoration = widget.decoration;
          if (decoration is! BoxDecoration) return false;
          final border = decoration.border;
          return border is Border && border.bottom.width > 0;
        }),
      );
      expect(surface, findsOneWidget);
      return tester.getRect(surface);
    }

    expect(headerSurface(), const Rect.fromLTWH(0, 0, 411, 60));

    await tester.tap(find.byKey(const ValueKey('global-search-entry')));
    await tester.pumpAndSettle();

    final searchSurface = headerSurface();
    expect(searchSurface.top, 0);
    expect(searchSurface.height, 60);
    expect(searchSurface.bottom, 60);

    // 手机端搜索框 40 高；严格/视图/取消的透明热区 44/40/44 宽、40 高，
    // 视觉尺寸不变，间距并入热区内边距。
    final fieldFinder = find.byKey(const ValueKey('global-search-field'));
    final fieldRect = tester.getRect(fieldFinder);
    final strictVisual = tester.getRect(
      find.byKey(const ValueKey('global-search-strict')),
    );
    final strictHitFinder = find.byKey(
      const ValueKey('global-search-strict-hit'),
    );
    final strictHit = tester.getRect(strictHitFinder);
    final viewHitFinder = find.byKey(const ValueKey('global-search-view-hit'));
    final viewHit = tester.getRect(viewHitFinder);
    final cancelHitFinder = find.byKey(
      const ValueKey('global-search-cancel-hit'),
    );
    final cancelHit = tester.getRect(cancelHitFinder);
    expect(fieldRect.height, 40);
    expect(strictVisual.width, 40);
    expect(strictVisual.height, 26);
    expect(strictHit.size, const Size(44, 40));
    expect(viewHit.size, const Size(40, 40));
    expect(cancelHit.size, const Size(44, 40));
    expect(strictHit.left - fieldRect.right, 6);
    expect(viewHit.left, strictHit.right);
    expect(cancelHit.left, viewHit.right);
    expect(searchSurface.right - cancelHit.right, 8);
    expect(strictVisual.left - fieldRect.right, 8, reason: '视觉间距仍为 8');
    expect(strictVisual.center, strictHit.center);
    expect(cancelHit.center.dy, strictHit.center.dy);
    expect(
      tester.getCenter(find.text('取消')),
      cancelHit.center,
    );

    // 点在严格胶囊的透明热区内也能切换，不再只认 40×26 的胶囊本体。
    Color pillColor() => ((tester
                .widget<Container>(
                  find.byKey(const ValueKey('global-search-strict')),
                )
                .decoration!) as BoxDecoration)
        .color!;
    final pillBefore = pillColor();
    await tester.tapAt(
      Offset(strictHit.left + 2, strictHit.top + 2),
    );
    await tester.pumpAndSettle();
    expect(pillColor(), isNot(pillBefore));

    // 点在田字图标外的透明热区也能切换视图图标。
    bool showsSquareGrid() => find
        .descendant(
          of: viewHitFinder,
          matching: find.byIcon(CupertinoIcons.square_grid_2x2),
        )
        .evaluate()
        .isNotEmpty;
    final gridBefore = showsSquareGrid();
    await tester.tapAt(
      Offset(viewHit.left + 2, viewHit.top + 2),
    );
    await tester.pumpAndSettle();
    expect(showsSquareGrid(), isNot(gridBefore));

    // 输入内容后清除圆 16×16，热区 28×28 贴输入框右缘，点透明角也能清空。
    final textField = find.descendant(
      of: fieldFinder,
      matching: find.byType(TextField),
    );
    await tester.enterText(textField, '三体');
    await tester.pumpAndSettle();
    final clearHitFinder = find.byKey(
      const ValueKey('global-search-clear-hit'),
    );
    expect(clearHitFinder, findsOneWidget);
    final clearHit = tester.getRect(clearHitFinder);
    expect(clearHit.size, const Size(28, 28));
    expect(clearHit.right, closeTo(fieldRect.right, 0.01));
    await tester.tapAt(
      Offset(clearHit.left + 2, clearHit.top + 2),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(textField).controller!.text, isEmpty);

    // 取消的透明热区同样可点，点中后关闭搜索态。
    await tester.tapAt(
      Offset(cancelHit.left + 2, cancelHit.top + 2),
    );
    await tester.pumpAndSettle();
    expect(fieldFinder, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop search header keeps measured layout with taller hit areas',
      (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    await tester.tap(find.byKey(const ValueKey('global-search-entry')));
    await tester.pumpAndSettle();

    final fieldFinder = find.byKey(const ValueKey('global-search-field'));
    final fieldRect = tester.getRect(fieldFinder);
    final strictVisual = tester.getRect(
      find.byKey(const ValueKey('global-search-strict')),
    );
    final strictHit = tester.getRect(
      find.byKey(const ValueKey('global-search-strict-hit')),
    );
    final viewHitFinder = find.byKey(const ValueKey('global-search-view-hit'));
    final viewHit = tester.getRect(viewHitFinder);
    final cancelHitFinder = find.byKey(
      const ValueKey('global-search-cancel-hit'),
    );
    final cancelHit = tester.getRect(cancelHitFinder);

    // 桌面端输入框略收到 44 高，水平占位与 12px 间距保持原版。
    expect(fieldRect.height, 44);
    expect(strictVisual.size, const Size(44, 28));
    expect(strictHit.size, const Size(44, 40));
    expect(viewHit.size, const Size(21, 40));
    expect(cancelHit.height, 40);
    expect(strictHit.left - fieldRect.right, 12);
    expect(strictHit.left, strictVisual.left);
    expect(viewHit.left - strictHit.right, 12);
    expect(cancelHit.left - viewHit.right, 12);
    expect(
      tester.getCenter(find.text('取消')),
      cancelHit.center,
    );

    // 点在视图图标上方扩出的透明区域也能切换，不再只认 21×21。
    bool showsSquareGrid() => find
        .descendant(
          of: viewHitFinder,
          matching: find.byIcon(CupertinoIcons.square_grid_2x2),
        )
        .evaluate()
        .isNotEmpty;
    final gridBefore = showsSquareGrid();
    await tester.tapAt(Offset(viewHit.center.dx, viewHit.top + 3));
    await tester.pumpAndSettle();
    expect(showsSquareGrid(), isNot(gridBefore));

    // 清除圆视觉 18 仍贴输入框右边 6px，热区 28×28 只向左扩。
    final textField = find.descendant(
      of: fieldFinder,
      matching: find.byType(TextField),
    );
    await tester.enterText(textField, '三体');
    await tester.pumpAndSettle();
    final clearHitFinder = find.byKey(
      const ValueKey('global-search-clear-hit'),
    );
    final clearHit = tester.getRect(clearHitFinder);
    expect(clearHit.size, const Size(28, 28));
    expect(clearHit.right, closeTo(fieldRect.right - 6, 0.01));
    await tester.tapAt(Offset(clearHit.left + 3, clearHit.center.dy));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(textField).controller!.text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('immersive mode without system bars keeps the header at the top',
      (tester) async {
    tester.view.physicalSize = const Size(411, 800);
    tester.view.devicePixelRatio = 1;
    // hideStatusBar uses immersiveSticky: the system bar is gone, so top
    // padding is zero and the header must not leave an empty band.
    tester.view.padding = const FakeViewPadding(top: 0);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetPadding();
    });

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    expect(tester.getTopLeft(find.byType(ShellHeader)).dy, 0);
    expect(tester.takeException(), isNull);
  });
}
