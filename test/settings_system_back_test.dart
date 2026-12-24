// TV 遥控器系统返回键：设置子页应逐级返回，而不是直接退出 app。
//
// 设置子页是页面内状态切换（SettingsPage._sub），不是 Navigator 路由，
// 没有 PopScope 时 Android BACK 会直接结束 Activity。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/spider_session.dart';
import 'package:lai_cui_ba/services/store.dart';

Future<MediaItem?> _fakeDetail(MediaItem item) async => MediaItem(
  id: item.id,
  title: item.title,
  image: item.image,
  latest: '第40集',
  year: 2026,
  area: '中国大陆',
  categories: const ['剧情'],
  overview: '系统返回键测试的详情替身。',
  actors: const ['演员甲'],
  episodes: [for (var i = 1; i <= 40; i++) '第$i集'],
  siteKey: item.siteKey,
  sourceName: item.sourceName,
);

Stream<SpiderSearchSite>? Function(String, {bool strict}) _fakeSearch(
  List<String> sites,
) {
  return (String keyword, {bool strict = false}) async* {
    if (keyword.trim().isEmpty) return;
    if (strict && keyword != '尚公主') return;
    if (!'尚公主'.contains(keyword)) return;
    for (final site in sites) {
      yield SpiderSearchSite(
        site: site,
        items: [
          MediaItem(
            id: 'back-test',
            title: '尚公主',
            image: '',
            sourceName: site,
            siteKey: site,
          ),
        ],
      );
    }
  };
}

Future<void> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 1040);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
}

void main() {
  testWidgets('系统返回键在设置子页回上一级，不退出 app', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();

    expect(find.text('外观模式'), findsOneWidget, reason: '前置条件：确实进了外观子页');

    // 模拟 Android/TV 遥控器的系统返回键。
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(
      find.text('播放与显示'),
      findsOneWidget,
      reason: '返回键应从外观子页回到设置根页，而不是退出整个 app',
    );
    expect(find.text('外观模式'), findsNothing);
  });

  testWidgets('设置根页的 PopScope 放行系统返回键', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();

    expect(find.text('播放与显示'), findsOneWidget);
    final scopes = find.byWidgetPredicate((w) => w is PopScope);
    expect(scopes, findsWidgets, reason: '设置页应有 PopScope 处理系统返回键');
    // 根页 canPop=true：返回键交给系统（退出 app），这里不拦截。
    expect(
      tester.widgetList<PopScope>(scopes).any((w) => w.canPop),
      isTrue,
      reason: '根页没有应用内覆盖状态，返回键应放行',
    );
  });

  testWidgets('系统返回键关闭详情页，回到搜索结果而不是退出 app', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.searchStub = _fakeSearch(const ['「直」荐片']);
    store.detailStub = _fakeDetail;
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    await tester.tap(find.text('搜索...'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '尚公主');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.text('尚公主').at(1));
    await tester.pumpAndSettle();

    expect(find.text('选集'), findsOneWidget, reason: '前置条件：详情页已打开');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('选集'), findsNothing, reason: '返回键应关掉详情页');
    expect(find.text('全部'), findsOneWidget, reason: '应回到搜索结果，而不是退出 app');
  });

  testWidgets('系统返回键在三级子页逐级回退，不跳级', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('播放'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('字幕'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('字幕'));
    await tester.pumpAndSettle();

    expect(find.text('默认字幕'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('默认倍速'), findsOneWidget, reason: '字幕 → 播放 应回上一级，而不是跳到根页');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('播放与显示'), findsOneWidget, reason: '播放 → 根页');
  });
}
