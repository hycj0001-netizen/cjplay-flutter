import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/nav.dart';
import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/shell.dart';
import 'package:lai_cui_ba/ui/widgets/shell_bottom_nav.dart';

/// 1.1.9「设置 → 首页与导航 → 导航栏」四入口显隐/排序真实接入。
/// 反证：写坏的 navOrder 回退、重排/显隐写盘、设置入口不可隐藏、
/// 底栏/侧栏按同一份配置渲染。
void main() {
  group('navOrder 数据校验', () {
    test('默认是侧栏顺序 媒体/资源/我的/设置', () {
      expect(const AppSettings().navOrder, const [0, 2, 1, 3]);
    });

    test('合法排列原样读回', () {
      final s = AppSettings.fromJson({'navOrder': [1, 3, 0, 2]});
      expect(s.navOrder, const [1, 3, 0, 2]);
    });

    test('重复/缺项/越界/类型不对回退默认', () {
      for (final bad in [
        [0, 0, 1, 2],
        [0, 1, 2],
        [0, 1, 2, 9],
        ['0', 1, 2, 3],
        'nope',
      ]) {
        expect(
          AppSettings.fromJson({'navOrder': bad}).navOrder,
          const [0, 2, 1, 3],
          reason: '脏数据 $bad 应回退默认',
        );
      }
    });

    test('toJson 带上 navOrder，round-trip 不丢', () {
      final s = AppSettings.fromJson({'navOrder': [3, 1, 2, 0]});
      final restored = AppSettings.fromJson(s.toJson());
      expect(restored.navOrder, const [3, 1, 2, 0]);
    });
  });

  group('store 重排/显隐', () {
    test('reorderNavEntry 真改顺序并写盘', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.navOrder, const [0, 2, 1, 3]);

      // 把「设置」从末位拖到首位。
      await store.reorderNavEntry(3, 0);
      expect(store.navOrder, const [3, 0, 2, 1]);
      final restored = await AppStore.load();
      expect(restored.navOrder, const [3, 0, 2, 1]);
    });

    test('越界重排不写盘', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.reorderNavEntry(0, 0);
      await store.reorderNavEntry(-1, 2);
      await store.reorderNavEntry(0, 9);
      expect(store.navOrder, const [0, 2, 1, 3]);
    });

    test('显隐写盘，设置入口(id=3)不可隐藏', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.navEntryEnabled(lcbNavEntryMedia), isTrue);

      await store.setNavEntryEnabled(lcbNavEntryMedia, false);
      expect(store.navEntryEnabled(lcbNavEntryMedia), isFalse);
      expect(
        (await AppStore.load()).settings.extra['navEntryMedia'],
        isFalse,
      );

      await store.setNavEntryEnabled(lcbNavEntrySettings, false);
      // 设置入口无显隐键，调用被吞掉；never write entry。
      expect(store.settings.extra.containsKey('navEntrySettings'), isFalse);
      expect(store.navEntryEnabled(lcbNavEntrySettings), isTrue);
    });
  });

  group('resolvedNavItems / resolvedNavGroups', () {
    test('关掉的入口被过滤，设置入口始终保留', () {
      final items = resolvedNavItems(
        const [0, 2, 1, 3],
        {'navEntryMedia': false, 'navEntrySource': false},
      );
      expect(items.map((e) => e.$3), const [
        LcbPage.mine,
        LcbPage.settings,
      ]);
    });

    test('order 缺设置也兜底补上，用户不会被锁死', () {
      final items = resolvedNavItems(const [0, 1, 2], const {});
      expect(items.last.$3, LcbPage.settings);
      final groups = resolvedNavGroups(const [0, 1, 2], const {});
      expect(groups.last.$2.single.$3, LcbPage.settings);
    });

    test('顺序变化直接反映到底栏项', () {
      final items = shellNavItems(const [3, 1, 0, 2], const {});
      expect(items.map((e) => e.$3), const [
        LcbPage.settings,
        LcbPage.mine,
        LcbPage.home,
        LcbPage.resources,
      ]);
    });
  });

  testWidgets('手机底栏固定四项，忽略侧栏的隐藏与重排配置', (
    tester,
  ) async {
    LcbPage? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ShellBottomNav(
          current: LcbPage.home,
          onSelect: (page) => picked = page,
          order: const [3, 0, 2, 1],
          enabled: const {'navEntryMine': false},
        ),
      ),
    ));

    // 即使配置里隐藏了「我的」并把「设置」拖到首位，手机底栏仍是
    // 安卓原版的固定顺序：首页、我的、缓存、设置；资源不在手机底栏。
    const pages = ['home', 'mine', 'cache', 'settings'];
    for (var i = 0; i < pages.length; i++) {
      final finder = find.byKey(ValueKey('shell-nav-item-${pages[i]}'));
      expect(finder, findsOneWidget, reason: '${pages[i]} 应在手机底栏');
      if (i > 0) {
        final prev = tester.getTopLeft(
          find.byKey(ValueKey('shell-nav-item-${pages[i - 1]}')),
        );
        expect(
          tester.getTopLeft(finder).dx,
          greaterThan(prev.dx),
          reason: '${pages[i]} 应排在 ${pages[i - 1]} 右边',
        );
      }
    }
    expect(find.byKey(const ValueKey('shell-nav-item-resources')), findsNothing);
    expect(find.text('缓存'), findsOneWidget);

    // 点底部「缓存」真实切到缓存页。
    await tester.tap(find.byKey(const ValueKey('shell-nav-item-cache')));
    await tester.pump();
    expect(picked, LcbPage.cache);
    await tester.tap(find.byKey(const ValueKey('shell-nav-item-settings')));
    await tester.pump();
    expect(picked, LcbPage.settings);
  });

  testWidgets('导航栏子页四行图标与 1.1.9 一致，设置开关选中且禁用', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页与导航'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导航栏'));
    await tester.pumpAndSettle();

    // 1.1.9 原版四行：播放方块 / 实心爱心 / 档案盒 / 实心齿轮。
    // 侧栏用 home / tray_2 / heart / gear，和这些图标不重叠。
    expect(find.byIcon(CupertinoIcons.play_rectangle_fill), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.heart_fill), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.archivebox_fill), findsOneWidget);
    expect(find.byIcon(Icons.settings), findsOneWidget);
    // 反证：旧的错误图标不该再出现。
    expect(find.byIcon(CupertinoIcons.folder_fill), findsNothing);

    // 设置行开关是紫色开态；readOnly 让它不响应点击。
    final settingsRow = find.byKey(const ValueKey('nav-entry-3'));
    expect(settingsRow, findsOneWidget);
    final switcher = tester.widget<AnimatedContainer>(
      find.descendant(
        of: settingsRow,
        matching: find.byWidgetPredicate(
          (w) =>
              w is AnimatedContainer &&
              w.decoration is BoxDecoration &&
              (w.decoration! as BoxDecoration).borderRadius ==
                  BorderRadius.circular(15),
        ),
      ),
    );
    expect(
      (switcher.decoration! as BoxDecoration).color,
      LcbColors.primaryDim,
      reason: '设置入口不能隐藏，开关应是选中（紫）态',
    );
    await tester.tap(settingsRow);
    await tester.pumpAndSettle();
    expect(store.navEntryEnabled(lcbNavEntrySettings), isTrue);
    expect(store.settings.extra.containsKey('navEntrySettings'), isFalse);
  });

  testWidgets('侧栏按 store 配置渲染：关掉资源后抽屉里不再有资源', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(
      MaterialApp(home: StoreScope(store: store, child: const Shell())),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // 默认侧栏四个入口都在。
    expect(find.text('资源'), findsWidgets);
    expect(find.text('我的'), findsWidgets);

    // 关掉「资源」入口：抽屉文本消失，页面内容仍在（隐藏只是不在导航栏）。
    await store.setNavEntryEnabled(lcbNavEntrySource, false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('资源'), findsNothing);

    // 重排后侧栏顺序变化：设置被拖到最前（取侧栏区域里两个 caption 的 y）。
    await store.reorderNavEntry(3, 0);
    await tester.pump(const Duration(milliseconds: 100));
    final other = tester.getRect(find.text('其他').first).top;
    final mediaLib = tester.getRect(find.text('媒体库').first).top;
    expect(other, lessThan(mediaLib), reason: '设置拖到首位后「其他」应在「媒体库」上方');
  });
}
