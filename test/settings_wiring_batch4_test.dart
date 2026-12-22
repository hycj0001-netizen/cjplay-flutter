import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/player_page.dart' show initialDanmakuOn;

Future<AppStore> _pumpApp(
  WidgetTester tester, {
  Size size = const Size(1920, 1040),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
  return store;
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.text('设置').first);
  await tester.pumpAndSettle();
}

void main() {
  test('弹幕初始开关跟随设置，不再固定关闭', () {
    expect(initialDanmakuOn(true), isTrue);
    expect(initialDanmakuOn(false), isFalse);
  });

  testWidgets('默认倍速弹窗把值写进 store，行上立即显示新值', (tester) async {
    final store = await _pumpApp(tester);
    await _openSettings(tester);
    await tester.tap(find.text('播放'));
    await tester.pumpAndSettle();

    expect(find.text('1x'), findsOneWidget);
    // 内核组新增「自定义 mpv.conf」后，这一行落到了视口下方；先滚进去再点。
    await tester.scrollUntilVisible(
      find.text('默认倍速'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('默认倍速'));
    await tester.pumpAndSettle();

    // 1.1.9 uses five fixed choices, not a slider.
    await tester.tap(find.text('1.5x'));
    await tester.pumpAndSettle();

    expect(store.settings.playerRate, 1.5);
    expect(find.textContaining('默认倍速已设为'), findsOneWidget);
  });

  testWidgets('首页布局三开关写入 store 并即时隐藏顶栏入口', (tester) async {
    final store = await _pumpApp(tester);
    expect(find.byKey(const ValueKey('home-source-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-platform-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-category-button')), findsOneWidget);

    await _openSettings(tester);
    await tester.tap(find.text('首页与导航'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页布局'));
    await tester.pumpAndSettle();

    expect(find.text('左上角资源按钮'), findsOneWidget);
    expect(find.text('顶部平台按钮'), findsOneWidget);
    expect(find.text('右下角分类按钮'), findsOneWidget);

    // 1.1.9 弹框基线：558 外壳 + #F6F6F8 分组 + 两道 66/16 缩进分隔线；
    // 之前是 480 宽裸 ListTile，无分组无分隔线。
    expect(
      tester.getSize(find.byKey(const ValueKey('home-layout-dialog-shell'))).width,
      558,
    );
    final group = tester.widget<Container>(
      find.byKey(const ValueKey('home-layout-dialog-group')),
    );
    expect(group.color, const Color(0xFFF6F6F8));
    for (var i = 0; i < 2; i++) {
      final divider = tester.widget<Divider>(
        find.byKey(ValueKey('home-layout-dialog-divider-$i')),
      );
      expect(divider.indent, 66);
      expect(divider.endIndent, 16);
      expect(divider.color, const Color(0xFFEDEDF0));
    }

    // 1.1.9 的「首页布局」是弹框，不再是可 push 的子页；点右侧开关原生写入。
    await tester.tap(find.byKey(const ValueKey('home-layout-homeSourceButton')));
    await tester.tap(find.byKey(const ValueKey('home-layout-homePlatformButton')));
    await tester.pumpAndSettle();
    expect(store.settings.homeSourceButton, isFalse);
    expect(store.settings.homePlatformButton, isFalse);

    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-source-button')), findsNothing);
    expect(find.byKey(const ValueKey('home-platform-button')), findsNothing);
    // 分类入口仍在，验证「只隐藏、不删能力」。
    expect(find.byKey(const ValueKey('home-category-button')), findsOneWidget);
  });

  testWidgets('手机宽度的首页显示源与站点当前值，分类入口隐藏', (tester) async {
    await _pumpApp(tester, size: const Size(411, 915));
    // 手机顶栏保留页面标题，源/站点入口显示当前值（带截断 chip）；
    // 分类入口隐藏，仍可从资源页进入。
    expect(find.byKey(const ValueKey('home-source-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-platform-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-category-button')), findsNothing);
    expect(tester.takeException(), isNull, reason: '顶栏入口不能把手机宽度撑爆');
  });

  testWidgets('操作按钮入口切文字/图标，默认显示弹幕开关写入 store', (
    tester,
  ) async {
    final store = await _pumpApp(tester);
    await _openSettings(tester);
    await tester.tap(find.text('播放'));
    await tester.pumpAndSettle();

    expect(store.settings.playerButtons, 'icon');
    await tester.scrollUntilVisible(
      find.text('播放页按钮样式'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('播放页按钮样式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文字'));
    await tester.pumpAndSettle();
    expect(store.settings.playerButtons, 'text');

    // A fresh install starts with danmaku off; the switch itself still writes through.
    expect(store.settings.danmakuEnabled, isFalse);
    await tester.scrollUntilVisible(
      find.text('默认显示弹幕'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('默认显示弹幕'));
    await tester.pumpAndSettle();
    expect(store.settings.danmakuEnabled, isTrue);
  });
}
