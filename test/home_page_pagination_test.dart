import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/script_runtime.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/tvbox_catalogue.dart';
import 'package:lai_cui_ba/services/tvbox_source.dart';
import 'package:lai_cui_ba/ui/pages/home_page.dart';

import 'support/fake_py_host.dart';

/// Paging used to hang off `ScrollEndNotification`, which a page shorter than
/// the window never produces: the first batch of 5 categories could come back
/// as one short rail (or as no rails at all) and the rest were unreachable.
/// These tests pin the other half of the contract -- a page with nothing to
/// scroll keeps pulling on its own, and a page that already scrolls does not.
void main() {
  setUp(() {
    AppStore.seedSampleUserData = false;
    SharedPreferences.setMockInitialValues({});
  });

  /// A phone-sized surface (360x780 logical). The default 800x600 test window
  /// is wider than a phone, which makes a single rail taller than the half
  /// screen it occupies here -- the short page this file is about only exists
  /// at the size the app is actually used at.
  void phoneSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// Routes the store's script home to a source that answers from [host].
  Future<AppStore> storeWith(FakePyHost host) async {
    final store = await AppStore.load();
    final id = await store.addSource(
      const SourceInfo(
        id: 'py-1',
        type: 'py',
        name: '脚本源',
        url: 'http://example.com/main.py',
      ),
    );
    store.scripts = _FakeSources(
      TvBoxSource(host: host, key: 'py-1', path: 'main.py'),
    );
    await store.selectSource(id);
    return store;
  }

  String classes(int count) => jsonEncode({
    'class': [
      for (var i = 0; i < count; i++)
        {'type_id': 't$i', 'type_name': '分类$i'},
    ],
  });

  /// Index of a `t<n>` type id back to `n`.
  int indexOf(List<Object?> args) =>
      int.parse('${args.first}'.substring(1));

  testWidgets('第一批只剩一条 rail 时自己补拉后面的分类', (tester) async {
    phoneSurface(tester);
    // 11 个分类，第一批 5 个里只有第 1 个有片单：一条 rail 撑不满一屏，
    // 页面滚不动，也就不会有 ScrollEndNotification。
    final host = FakePyHost(
      bodies: {
        'home': (_) => classes(11),
        'category': (args) {
          final index = indexOf(args);
          final hasItems = index == 0 || index >= 5;
          return jsonEncode({
            'list': hasItems
                ? [
                    {'vod_id': 'v$index', 'vod_name': '片$index'},
                  ]
                : [],
          });
        },
      },
    );
    final store = await storeWith(host);

    await tester.pumpWidget(
      MaterialApp(home: StoreScope(store: store, child: const HomePage())),
    );
    await tester.pumpAndSettle();

    expect(find.text('分类0'), findsOneWidget);
    // 用户没有做任何滚动动作，第二批也已经自己到了。
    expect(find.text('分类5'), findsOneWidget);
  });

  testWidgets('已经能滚动的首页不会自己多拉一批', (tester) async {
    phoneSurface(tester);
    final host = FakePyHost(
      bodies: {
        'home': (_) => classes(11),
        'category': (args) => jsonEncode({
          'list': [
            {'vod_id': 'v${indexOf(args)}', 'vod_name': '片'},
          ],
        }),
      },
    );
    final store = await storeWith(host);

    await tester.pumpWidget(
      MaterialApp(home: StoreScope(store: store, child: const HomePage())),
    );
    await tester.pumpAndSettle();

    // 5 条 rail 已经超过一屏：剩下的分类等用户滚到底再拉，不在首屏抢跑。
    expect(
      host.calls.where((method) => method == 'category').length,
      TvBoxCatalogue.firstBatch,
    );
    expect(find.text('分类5'), findsNothing);
  });

  testWidgets('串行宿主下一个分类卡住时，先到的 rail 不会被整页挡住', (tester) async {
    phoneSurface(tester);
    final gate = Completer<void>();
    final host = _SerialGatedHost(
      gate: gate,
      gatedTids: {'t1', 't2', 't3', 't4'},
      bodies: {
        'home': (_) => classes(5),
        'category': (args) => jsonEncode({
          'list': [
            {'vod_id': 'v${indexOf(args)}', 'vod_name': '片'},
          ],
        }),
      },
    );
    final store = await storeWith(host);

    await tester.pumpWidget(
      MaterialApp(home: StoreScope(store: store, child: const HomePage())),
    );
    // 第一条分类已经答完，后面的还压在宿主队列/等待里。
    await tester.pump();
    await tester.pump();
    expect(find.text('分类0'), findsOneWidget);
    expect(find.text('分类1'), findsNothing);
    // 首屏还没取完时会提示正在加载，而不是谎报已经到底。
    expect(find.text('正在加载更多…'), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('分类0'), findsOneWidget);
    expect(find.text('分类1'), findsOneWidget);
    expect(find.text('正在加载更多…'), findsNothing);
  });
}

/// A [ScriptSources] that hands out one already-built source, so the page can
/// be driven without a CPython or Node runtime on the test machine.
class _FakeSources implements ScriptSources {
  _FakeSources(this.source);

  final TvBoxSource source;

  @override
  Future<TvBoxSource?> sourceFor({
    required SourceInfo source,
    required SiteInfo site,
  }) async => this.source;

  @override
  Future<List<SiteInfo>?> expandSites(SourceInfo source) async => null;

  @override
  String? get lastError => null;

  @override
  Future<void> dispose() async {}
}

/// A serial host that holds selected categories until [gate] completes, so the
/// page's progressive first paint can be observed while the batch is in flight.
class _SerialGatedHost extends FakePyHost {
  _SerialGatedHost({
    required super.bodies,
    required this.gate,
    required this.gatedTids,
  });

  final Completer<void> gate;
  final Set<String> gatedTids;

  @override
  bool get serializesCalls => true;

  @override
  Future<String> call({
    required String key,
    required String path,
    required String method,
    String ext = '',
    List<Object?> args = const [],
    Duration? timeout,
  }) async {
    if (method == 'category' && gatedTids.contains('${args.first}')) {
      await gate.future;
    }
    return super.call(
      key: key,
      path: path,
      method: method,
      ext: ext,
      args: args,
      timeout: timeout,
    );
  }
}
