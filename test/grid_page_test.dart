import 'dart:ui' show Size;

import 'package:flutter/material.dart'
    show EdgeInsets, GridView, MaterialApp, Padding, SliverPadding, Widget;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/detail_nav.dart';
import 'package:lai_cui_ba/core/nav.dart';
import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/image_disk_cache.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/grid_page.dart';
import 'package:lai_cui_ba/ui/widgets/live_card.dart';

import 'support/fake_py_host.dart';

/// 分类页：首页一条分区点「查看全部」之后看到的东西。
///
/// 一组测分页真的按 page 请求、并且到底就停；一组测第一页失败时说清楚而不是
/// 摆一个空网格。
void main() {
  setUp(() {
    ImageDiskCache.testFetcher = (_, _) async => null;
    ImageDiskCache.testDirectory = null;
    ImageDiskCache.resetForTesting();
  });
  tearDown(() {
    ImageDiskCache.testFetcher = null;
    ImageDiskCache.testDirectory = null;
    ImageDiskCache.resetForTesting();
  });

  Future<AppStore> storeWith(FakePyHost host, {String homeSite = 'a'}) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.scripts = FakeScriptSources(host);
    await store.addSource(
      SourceInfo(
        id: 'py-grid',
        type: 'py',
        name: '分页源',
        url: r'D://sources//main.py',
        homeSite: homeSite,
        sites: const [
          SiteInfo(key: 'a', name: '甲站', api: 'a.py'),
          SiteInfo(key: 'b', name: '乙站', api: 'b.py'),
        ],
      ),
    );
    await store.selectSource('py-grid');
    return store;
  }

  Widget host(AppStore store, Widget child) => MaterialApp(
    home: StoreScope(store: store, child: child),
  );

  testWidgets('分页按源给的页数取完就停', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _PagedHost();
    final store = await storeWith(fake);

    await tester.pumpWidget(host(store, const GridPage(title: '电影', typeId: '1')));
    await tester.pump();

    // 第一页两部。
    expect(find.text('第1页甲'), findsOneWidget);
    expect(find.text('第1页乙'), findsOneWidget);
    expect(find.text('第2页丙'), findsNothing);

    // 滚到底部触发第二页；源的 pagecount=2，所以之后就没了。
    await tester.drag(find.byType(GridPage), const Offset(0, -4000));
    await tester.pump();
    await tester.pump();

    expect(find.text('第2页丙'), findsOneWidget);
    expect(find.text('共 3 部'), findsOneWidget);
    // 只问过两页：到页数上限就停，不空转。
    expect(fake.pages, ['1', '2']);

    // 再滚也不会有第三页。
    await tester.drag(find.byType(GridPage), const Offset(0, -4000));
    await tester.pump();
    expect(fake.pages, ['1', '2']);
  });

  testWidgets('本地列表整组铺开，不向源要分类页', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _PagedHost();
    final store = await storeWith(fake);
    final channels = [
      for (var i = 1; i <= 5; i++)
        MediaItem(id: 'ch$i', title: '频道$i', live: true),
    ];

    await tester.pumpWidget(
      host(store, GridPage(title: '卫视', typeId: '', items: channels)),
    );
    await tester.pump();

    // 无封面频道封面区与标题各显示一次频道名，故 findsWidgets。
    expect(find.text('频道5'), findsWidgets);
    expect(find.text('共 5 个频道'), findsOneWidget);
    // IPTV 分组没有站点分类， grid 不该把它的标题当 id 去问源。
    expect(fake.pages, isEmpty);
  });

  testWidgets('直播卡点击直接起播，不打开详情页', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _PagedHost();
    final store = await storeWith(fake);
    const channel = MediaItem(id: 'ch-live', title: '直播频道', live: true);

    final played = <MediaItem>[];
    final detailed = <MediaItem>[];
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          child: LcbDetailScope(
            open: (item, {int? episodeIndex}) => detailed.add(item),
            child: LcbPlayScope(
              play: (item, {int? episodeIndex}) => played.add(item),
              child: const GridPage(title: '卫视', typeId: '', items: [channel]),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // 卡片里「直播频道」出现两次（封面兜底字 + 标题），按卡片类型点。
    await tester.tap(find.byType(LiveCard));
    await tester.pump();

    expect(played, [channel]);
    expect(detailed, isEmpty);
  });

  testWidgets('影视卡点击仍走详情页，不起播', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _PagedHost();
    final store = await storeWith(fake);
    const film = MediaItem(id: 'vod-1', title: '影视片');

    final played = <MediaItem>[];
    final detailed = <MediaItem>[];
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          child: LcbDetailScope(
            open: (item, {int? episodeIndex}) => detailed.add(item),
            child: LcbPlayScope(
              play: (item, {int? episodeIndex}) => played.add(item),
              child: const GridPage(title: '电影', typeId: '', items: [film]),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('影视片'));
    await tester.pump();

    expect(detailed, [film]);
    expect(played, isEmpty);
  });

  testWidgets('嵌在首页时网格沿首页 gutter，不贴边', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _PagedHost();
    final store = await storeWith(fake);
    const channels = [
      MediaItem(id: 'pad1', title: '频道1', live: true),
    ];

    // 内联网格是 Padding→GridView，独立分类页是 SliverPadding→SliverGrid，
    // 两种结构都要保持各自的左右间距。
    EdgeInsets gridInset() {
      final pads = find.byWidgetPredicate(
        (w) => w is Padding && w.child is GridView,
      );
      if (pads.evaluate().isNotEmpty) {
        return tester.widget<Padding>(pads.first).padding as EdgeInsets;
      }
      return tester.widget<SliverPadding>(find.byType(SliverPadding).first).padding
          as EdgeInsets;
    }

    await tester.pumpWidget(
      host(
        store,
        const GridPage(
          title: '首页筛选',
          typeId: '',
          items: channels,
          inline: true,
        ),
      ),
    );
    await tester.pump();

    final inlineInset = gridInset();
    expect(inlineInset.left, LcbMetrics.pagePaddingFor(1400));
    expect(inlineInset.right, LcbMetrics.pagePaddingFor(1400));

    await tester.pumpWidget(
      host(
        store,
        const GridPage(title: '分类页', typeId: '', items: channels),
      ),
    );
    await tester.pump();

    final pageInset = gridInset();
    expect(pageInset.left, 16);
    expect(pageInset.right, 16);
  });

  testWidgets('面板挑的条件原样交给源', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _PagedHost();
    final store = await storeWith(fake);

    await tester.pumpWidget(
      host(
        store,
        const GridPage(
          title: '电影',
          typeId: '1',
          filters: {'class': '喜剧', 'by': 'score'},
        ),
      ),
    );
    await tester.pump();

    // TVBox 源把条件放在 extend 里；filter 要一起置真，源才会用。
    expect(fake.lastFilter, isTrue);
    expect(fake.lastExtend, {'class': '喜剧', 'by': 'score'});
    expect(find.text('第1页甲'), findsOneWidget);
  });

  testWidgets('没有宿主时第一页直接说加载失败，并给重试', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await storeWith(_PagedHost());
    // 宿主没起来：这不是「这个分类没有片单」，不能说成空分类。
    store.scripts = null;

    await tester.pumpWidget(host(store, const GridPage(title: '电影', typeId: '1')));
    await tester.pump();

    expect(find.text('加载失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.textContaining('下没有取到片单'), findsNothing);
  });
}

/// 两页的分类：第一次问给两部、说共两页，第二次问给一部。
class _PagedHost extends FakePyHost {
  _PagedHost() : super(bodies: const {});

  /// 每次 category 请求带上的页码，按顺序记下来。
  final List<String> pages = [];

  /// The last `[filter, extend]` a category call carried.
  bool? lastFilter;
  Object? lastExtend;

  @override
  Future<String> call({
    required String key,
    required String path,
    required String method,
    String ext = '',
    List<Object?> args = const [],
    Duration? timeout,
  }) async {
    calls.add(method);
    if (method != 'category') throw StateError('没有实现 $method');
    final page = '${args[1] ?? '1'}';
    pages.add(page);
    lastFilter = args[2] as bool?;
    lastExtend = args[3];
    if (page == '2') {
      return '{"page":2,"pagecount":2,"total":3,"list":[{"vod_id":"3",'
          '"vod_name":"第2页丙","vod_pic":"http://example.invalid/c.jpg"}]}';
    }
    return '{"page":1,"pagecount":2,"total":3,"list":['
        '{"vod_id":"1","vod_name":"第1页甲","vod_pic":"http://example.invalid/a.jpg"},'
        '{"vod_id":"2","vod_name":"第1页乙","vod_pic":"http://example.invalid/b.jpg"}]}';
  }
}
