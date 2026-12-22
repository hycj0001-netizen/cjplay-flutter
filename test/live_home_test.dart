import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/main.dart' show LcbApp;
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/detail_page.dart';
import 'package:lai_cui_ba/ui/pages/grid_page.dart';
import 'package:lai_cui_ba/ui/pages/home_page.dart';
import 'package:lai_cui_ba/ui/widgets/live_card.dart';
import 'package:lai_cui_ba/ui/widgets/media_card.dart';

/// The live list's channels are the front page. A source can be detected as
/// "9 个频道" on its card and still leave the home screen saying there is no
/// source, so this walks the whole path: source list -> store -> rails.
void main() {
  setUp(() {
    AppStore.seedSampleUserData = false;
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('选中的直播源在首页画出频道，而不是空态', (tester) async {
    final store = await AppStore.load();
    store.liveTextStub = (url) async => (
      text: '#EXTM3U\n'
          '#EXTINF:-1 group-title="测试分组",测试频道\n'
          'https://cdn.example/live/test.m3u8\n',
      latencyMs: 12,
      error: null,
    );
    final id = await store.addSource(
      const SourceInfo(
        id: 'live-1',
        type: 'live',
        name: '测试直播',
        url: 'https://example.com/live.m3u',
      ),
    );
    await store.selectSource(id);

    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(store: store, child: const HomePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('还没有资源'), findsNothing);
    expect(find.text('测试频道'), findsWidgets);
    expect(find.text('测试分组'), findsWidgets);
    // 直播分组铺横向台标卡，不能退回影视的 2:3 海报卡。
    expect(find.byType(LiveCard), findsWidgets);
    expect(find.byType(PosterCard), findsNothing);
  });

  testWidgets('直播分组的查看全部打开整组频道网格', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    final list = StringBuffer('#EXTM3U\n');
    for (var i = 1; i <= 230; i++) {
      list.writeln('#EXTINF:-1 group-title="卫视",频道$i');
      list.writeln('https://cdn.example/ch$i.m3u8');
    }
    store.liveTextStub = (url) async => (
      text: list.toString(),
      latencyMs: 8,
      error: null,
    );
    final id = await store.addSource(
      const SourceInfo(
        id: 'live-more',
        type: 'live',
        name: '整组直播',
        url: 'https://example.com/full.m3u',
      ),
    );
    await store.selectSource(id);

    await tester.pumpWidget(LcbApp(store: store));
    await tester.pumpAndSettle();

    // 直播没有站点分类 id，以前这里没有「查看全部」，只能一直横滑。
    expect(find.text('查看全部'), findsOneWidget);
    expect(find.text('只显示前'), findsNothing);

    await tester.tap(find.text('查看全部'));
    await tester.pumpAndSettle();

    expect(find.byType(GridPage), findsOneWidget);
    expect(
      tester.widget<GridPage>(find.byType(GridPage)).items,
      hasLength(230),
    );
    // 直播网格里的频道是 LiveCard（点它直接起播，不经详情页）——这条接线
    // 由 grid_page_test 用 spy scope 钉住；这里只确认整组频道铺开且用直播卡。
    expect(find.byType(LiveCard), findsWidgets);
    expect(find.byType(DetailPage), findsNothing);
  });

  testWidgets('直播源拉不到列表时按原版保持空白，不回落空态', (tester) async {
    final store = await AppStore.load();
    store.liveTextStub = (url) async => (
      text: null,
      latencyMs: 8,
      error: '网络超时',
    );
    final id = await store.addSource(
      const SourceInfo(
        id: 'live-2',
        type: 'live',
        name: '坏掉的直播',
        url: 'https://example.com/bad.m3u',
      ),
    );
    await store.selectSource(id);

    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(store: store, child: const HomePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('还没有资源'), findsNothing);
    // 拉不到列表属于源的问题：按原版不画错误块，也不回落「没有内容」空态。
    expect(find.byType(HomeNotice), findsNothing);
    expect(find.text('加载失败'), findsNothing);
    expect(find.text('网络超时'), findsNothing);
    expect(find.text('这里空空如也'), findsNothing);
    expect(find.text('这个站点没有推荐内容，换一个站点试试。'), findsNothing);
  });
}
