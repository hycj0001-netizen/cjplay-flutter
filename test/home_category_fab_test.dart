import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/browse_dialog.dart';

/// 手机端顶栏放不下 ⊞，分类入口改由首页右下角的悬浮按钮承担。这里锁住
/// 它的显示条件（仅手机/首页/点播源/开关开启）和点击后展开分类栏的行为。
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<AppStore> vodStore() async {
    final store = await AppStore.load();
    final id = await store.addSource(
      const SourceInfo(
        id: 'fab-vod',
        type: 'cat',
        name: '示例点播源',
        url: 'https://example.test/spider.js',
      ),
    );
    await store.selectSource(id);
    return store;
  }

  Future<void> pumpAt(WidgetTester tester, AppStore store, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
  }

  testWidgets('手机端首页显示右下角分类悬浮按钮', (tester) async {
    await pumpAt(tester, await vodStore(), const Size(360, 780));

    final fab = find.byKey(const ValueKey('home-category-fab'));
    expect(fab, findsOneWidget);
    // 48px 镂空圆形按钮，贴在右下角（距右、距内容区底均 24）。
    final rect = tester.getRect(fab);
    expect(rect.width, 48);
    expect(rect.height, 48);
    expect(rect.right, 336.0);
    final navTop = tester.getTopLeft(
      find.byKey(const ValueKey('shell-bottom-nav')),
    ).dy;
    // 底栏是 Arcane 风格悬浮胶囊：胶囊顶在 widget 顶下 4px（顶部留白），
    // 悬浮按钮与 widget 顶保持原来的 24，因此到胶囊顶为 28。
    expect(navTop - rect.bottom, 28.0);
    // 顶栏 ⊞ 在手机端仍然隐藏，避免两处重复入口。
    expect(find.byKey(const ValueKey('home-category-button')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('悬浮按钮是主题色镂空样式，浅色主题下不靠实心底', (tester) async {
    await pumpAt(tester, await vodStore(), const Size(360, 780));

    final fab = find.byKey(const ValueKey('home-category-fab'));
    final decoration =
        tester.widget<Container>(fab).decoration! as BoxDecoration;
    expect(decoration.shape, BoxShape.circle);
    expect(decoration.color!.a, lessThanOrEqualTo(0.10));
    expect(decoration.color, isNot(LcbColors.card));
    expect(decoration.border!.top.color, LcbColors.primary);
    expect(decoration.border!.top.width, 1.8);
    final icon = tester.widget<Icon>(
      find.descendant(of: fab, matching: find.byType(Icon)),
    );
    expect(icon.color, LcbColors.primary);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点击悬浮按钮展开分类栏', (tester) async {
    await pumpAt(tester, await vodStore(), const Size(360, 780));

    final fab = find.byKey(const ValueKey('home-category-fab'));
    final idle = tester.widget<Container>(fab).decoration! as BoxDecoration;
    await tester.tap(fab);
    await tester.pumpAndSettle();

    expect(find.byType(HomeBrowseBar), findsOneWidget);
    final active = tester.widget<Container>(fab).decoration! as BoxDecoration;
    expect(active.border!.top.width, 2.2);
    expect(active.color!.a, greaterThan(idle.color!.a));
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面宽度不显示悬浮按钮', (tester) async {
    await pumpAt(tester, await vodStore(), const Size(1280, 800));

    expect(find.byKey(const ValueKey('home-category-fab')), findsNothing);
    // 桌面仍用顶栏 ⊞，入口没有消失。
    expect(find.byKey(const ValueKey('home-category-button')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('直播源不显示悬浮按钮', (tester) async {
    final store = await AppStore.load();
    store.liveTextStub = (url) async => (
      text: '#EXTM3U\n#EXTINF:-1,示例频道\nhttps://cdn.example/live/t.m3u8\n',
      latencyMs: 10,
      error: null,
    );
    final id = await store.addSource(
      const SourceInfo(
        id: 'fab-live',
        type: 'live',
        name: '示例直播源',
        url: 'https://example.test/live.m3u',
      ),
    );
    await store.selectSource(id);
    await pumpAt(tester, store, const Size(360, 780));

    expect(find.byKey(const ValueKey('home-category-fab')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('关闭首页分类按钮开关后不显示悬浮按钮', (tester) async {
    final store = await vodStore();
    await store.updateSettings(
      store.settings.copyWith(homeCategoryButton: false),
    );
    await pumpAt(tester, store, const Size(360, 780));

    expect(find.byKey(const ValueKey('home-category-fab')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
