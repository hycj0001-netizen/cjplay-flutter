import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/nav.dart';
import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/live_catalogue.dart' show LiveTextFetcher;
import 'package:lai_cui_ba/ui/pages/live_manager_page.dart';

const _m3u = '''
#EXTM3U
#EXTINF:-1 group-title="央视",CCTV1
http://example.test/cctv1.m3u8
#EXTINF:-1 group-title="央视",CCTV2
http://example.test/cctv2.m3u8
#EXTINF:-1 group-title="卫视",湖南卫视
http://example.test/hunan.m3u8
#EXTINF:-1 group-title="卫视",浙江卫视
http://example.test/zhejiang.m3u8
#EXTINF:-1 group-title="卫视",浙江卫视
http://example.test/zhejiang-alt.m3u8
''';

Future<AppStore> _storeWithLive() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await store.addSource(
    const SourceInfo(
      id: 'live-src',
      type: 'live',
      name: '测试直播列表',
      url: 'https://example.test/live.m3u',
      channelCount: 4,
    ),
  );
  return store;
}

Future<void> _pumpBrowser(
  WidgetTester tester, {
  LiveTextFetcher? fetch,
}) async {
  LiveChannelBrowser.fetchOverride =
      fetch ??
      (url) async => (
        text: _m3u,
        latencyMs: 1,
        error: null,
      );
  addTearDown(() => LiveChannelBrowser.fetchOverride = null);
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final store = await _storeWithLive();
  await tester.pumpWidget(
    StoreScope(
      store: store,
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: LiveChannelBrowser()),
        ),
      ),
    ),
  );
  // 解析是异步的：先在真实异步里等它落地，再泵一帧把结果画出来。
  await tester.runAsync(
    () async => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('直播管理列出真实频道：按源分组、含多线路频道', (tester) async {
    await _pumpBrowser(tester);
    expect(find.text('频道'), findsOneWidget);
    expect(find.text('测试直播列表'), findsOneWidget);
    expect(find.text('4 个频道'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('live-manager-channel-CCTV1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('live-manager-channel-湖南卫视')),
      findsOneWidget,
    );
    // 同名频道两条流合成一张卡，标「2 线路」。
    expect(find.text('2 线路'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('搜索频道名过滤，清空后恢复全部', (tester) async {
    await _pumpBrowser(tester);
    final field = find.byKey(const ValueKey('live-manager-search'));
    await tester.enterText(field, '湖南');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('live-manager-channel-湖南卫视')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('live-manager-channel-CCTV1')),
      findsNothing,
    );
    // 收窄后计数改成「显示 X / 共 Y」，不再只报一个数字。
    expect(find.text('显示 1 / 共 4'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('live-manager-search-clear')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('live-manager-channel-CCTV1')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('点频道用播放作用域起播真实条目', (tester) async {
    MediaItem? played;
    LiveChannelBrowser.fetchOverride =
        (url) async => (text: _m3u, latencyMs: 1, error: null);
    addTearDown(() => LiveChannelBrowser.fetchOverride = null);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _storeWithLive();
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          home: Scaffold(
            body: LcbPlayScope(
              play: (item, {int? episodeIndex}) => played = item,
              child: const SingleChildScrollView(child: LiveChannelBrowser()),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('live-manager-channel-CCTV1')),
    );
    await tester.pumpAndSettle();
    expect(played?.title, 'CCTV1');
    expect(played?.live, isTrue);
    expect(
      played?.playLines.first.episodes.first.url,
      'http://example.test/cctv1.m3u8',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('列表拉不到时如实显示错误，不编造频道', (tester) async {
    await _pumpBrowser(
      tester,
      fetch: (url) async => (text: null, latencyMs: 1, error: '连接超时'),
    );
    expect(
      find.byKey(const ValueKey('live-manager-error-live-src')),
      findsOneWidget,
    );
    expect(find.text('连接超时'), findsOneWidget);
    expect(find.text('读取失败'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('live-manager-channel-CCTV1')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('没有直播源时不渲染频道区', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: const MaterialApp(
          home: Scaffold(body: LiveChannelBrowser()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('频道'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('直播频道收藏：星标只收藏不播放，只看收藏可过滤，并写进偏好', (tester) async {
    MediaItem? played;
    LiveChannelBrowser.fetchOverride =
        (url) async => (text: _m3u, latencyMs: 1, error: null);
    addTearDown(() => LiveChannelBrowser.fetchOverride = null);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _storeWithLive();
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          home: Scaffold(
            body: LcbPlayScope(
              play: (item, {int? episodeIndex}) => played = item,
              child: const SingleChildScrollView(child: LiveChannelBrowser()),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(find.text('只看收藏 0'), findsOneWidget);

    // 点 CCTV1 的星标：只收藏，不触发播放。
    await tester.tap(find.byKey(const ValueKey('live-manager-fav-CCTV1')));
    await tester.pumpAndSettle();
    expect(played, isNull, reason: '点星标不应该起播');
    expect(find.text('只看收藏 1'), findsOneWidget);

    // 只看收藏：列表里只剩收藏的那一个。
    await tester.tap(
      find.byKey(const ValueKey('live-manager-favorites-toggle')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('live-manager-channel-CCTV1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('live-manager-channel-湖南卫视')),
      findsNothing,
    );

    // 写进偏好，重进页面还在。
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getStringList('flutter.arcaneLiveFavorites'),
      contains('http://example.test/cctv1.m3u8'),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('直播频道收藏：一个都没收藏时只看收藏显示如实空态', (tester) async {
    await _pumpBrowser(tester);
    await tester.tap(
      find.byKey(const ValueKey('live-manager-favorites-toggle')),
    );
    await tester.pumpAndSettle();
    expect(find.text('没有收藏的频道'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('live-manager-channel-CCTV1')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('直播分组筛选：分组芯片来自真实 group-title，点选后只剩该组频道', (tester) async {
    await _pumpBrowser(tester);
    // 两个真实分组：央视 / 卫视，外加一个「全部分组」。
    expect(
      find.byKey(const ValueKey('live-manager-group-all')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('live-manager-group-央视')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('live-manager-group-卫视')),
      findsOneWidget,
    );

    // 点「央视」：只剩央视两个频道。
    await tester.tap(find.byKey(const ValueKey('live-manager-group-央视')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('live-manager-channel-CCTV1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('live-manager-channel-CCTV2')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('live-manager-channel-湖南卫视')),
      findsNothing,
    );

    // 点「卫视」：换成卫视两个频道，央视消失。
    await tester.tap(find.byKey(const ValueKey('live-manager-group-卫视')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('live-manager-channel-湖南卫视')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('live-manager-channel-CCTV1')),
      findsNothing,
    );

    // 回「全部分组」：四个频道都在。
    await tester.tap(find.byKey(const ValueKey('live-manager-group-all')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('live-manager-channel-CCTV1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('live-manager-channel-湖南卫视')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('直播分组筛选与搜索叠加：组内搜不到时如实写没有匹配', (tester) async {
    await _pumpBrowser(tester);
    await tester.tap(find.byKey(const ValueKey('live-manager-group-卫视')));
    await tester.pumpAndSettle();

    // 卫视组里搜「湖南」→ 命中湖南卫视。
    await tester.enterText(
      find.byKey(const ValueKey('live-manager-search')),
      '湖南',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('live-manager-channel-湖南卫视')),
      findsOneWidget,
    );

    // 卫视组里搜「CCTV1」→ 组内没有，写「没有匹配的频道」。
    await tester.enterText(
      find.byKey(const ValueKey('live-manager-search')),
      'CCTV1',
    );
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的频道'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('频道超过 120 个时不静默截断：写明还剩多少没显示', (tester) async {
    // 150 个频道，全在同一个「央视」分组里。
    final m3u = StringBuffer('#EXTM3U\n');
    for (var i = 1; i <= 150; i++) {
      m3u.write('#EXTINF:-1 group-title="央视",频道$i\n');
      m3u.write('http://example.test/c$i.m3u8\n');
    }
    await _pumpBrowser(
      tester,
      fetch: (url) async => (
        text: m3u.toString(),
        latencyMs: 1,
        error: null,
      ),
    );

    // 计数写「显示 120 / 共 150」，而不是只报 150 让人以为全画出来了。
    expect(find.text('显示 120 / 共 150'), findsOneWidget);
    // 剩余数量如实写出来。
    expect(
      find.byKey(const ValueKey('live-manager-truncated-live-src')),
      findsOneWidget,
    );
    expect(find.textContaining('还有 30 个频道未显示'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('直播列表快照：抓取失败时退回上次的本地快照并明确标注', (tester) async {
    await _pumpBrowser(tester);
    // 第一次抓取成功：频道正常显示，快照已落盘。
    expect(
      find.byKey(const ValueKey('live-manager-channel-CCTV1')),
      findsOneWidget,
    );
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('flutter.arcaneLiveSnap.live-src'),
      isNotNull,
      reason: '抓取成功应把列表存成本地快照',
    );
    expect(
      find.byKey(const ValueKey('live-manager-stale-live-src')),
      findsNothing,
      reason: '刚抓到的不该标成快照',
    );

    // 网络断了：再读一次应退回快照，并写明在用本地快照。
    LiveChannelBrowser.fetchOverride =
        (url) async => (text: null, latencyMs: 1, error: '连接超时');
    await tester.tap(
      find.byKey(const ValueKey('live-manager-reload-测试直播列表')),
    );
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('live-manager-stale-live-src')),
      findsOneWidget,
      reason: '用快照时要标注出来',
    );
    expect(find.textContaining('本地快照'), findsWidgets);
    // 快照里的频道仍然可用，不是空列表。
    expect(
      find.byKey(const ValueKey('live-manager-channel-CCTV1')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
