import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/grid_page.dart';

import 'support/fake_py_host.dart';

/// 外壳：目录卡片点击与空壳兜底。
///
/// 点击带 vod_tag=folder 的卡片直接进二级网格、不进详情；没有标记的空壳
/// 详情才试探同一 id 的分类；详情请求失败时不再试探，留在详情页如实报错。
void main() {
  Future<void> pumpApp(
    WidgetTester tester,
    AppStore store, {
    Size size = const Size(1600, 960),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<AppStore> scriptStore(
    FakePyHost host, {
    bool homeBanner = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.scripts = FakeScriptSources(host);
    await store.addSource(
      const SourceInfo(
        id: 'py-folder',
        type: 'py',
        name: '本地脚本源',
        url: r'D://sources//main.py',
        homeSite: 'a',
        sites: [
          SiteInfo(key: 'a', name: '甲站', api: 'a.py'),
          SiteInfo(key: 'b', name: '乙站', api: 'b.py'),
        ],
      ),
    );
    await store.selectSource('py-folder');
    if (!homeBanner) {
      // 关掉轮播图，避免同一张目录卡片在轮播和分区里各出现一次。
      await store.updateSettings(
        store.settings.copyWith(homeBannerEnabled: false),
      );
    }
    return store;
  }

  testWidgets('点目录卡片直接打开二级网格，不进详情也不问 detail', (tester) async {
    final host = _FolderHost(tagged: true);
    final store = await scriptStore(host);
    await pumpApp(tester, store);

    expect(find.text('杨丽萍老师'), findsOneWidget);
    await tester.tap(find.text('杨丽萍老师'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(GridPage), findsOneWidget);
    expect(find.text('子视频'), findsOneWidget);
    expect(host.calls.contains('detail'), isFalse);
    expect(host.categoryCalls, contains('a.py:f1'));
  });

  testWidgets('从播放按钮拿到目录卡片也打开二级网格，不开空播放器', (tester) async {
    final host = _FolderHost(tagged: true);
    final store = await scriptStore(host, homeBanner: true);
    await pumpApp(tester, store);

    await tester.tap(find.text('播放'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(GridPage), findsOneWidget);
    expect(find.text('子视频'), findsOneWidget);
    expect(host.calls.contains('detail'), isFalse);
    expect(host.categoryCalls, contains('a.py:f1'));
  });

  testWidgets('同一分类 id 连续打开二级网格也会重新取数', (tester) async {
    final host = _NestedFolderHost();
    final store = await scriptStore(host);
    await pumpApp(tester, store);

    await tester.tap(find.text('目录合集'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('下一级'), findsOneWidget);

    // 网格里的子目录再次打开同一 id：Key 必须变化，否则会复用旧 State
    // 把第一层列表留在屏幕上。
    await tester.tap(find.text('下一级'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('第二层视频'), findsOneWidget);
    expect(
      host.categoryCalls.where((c) => c.endsWith(':f1')).length,
      2,
    );
  });

  testWidgets('无标记空壳详情试探同一 id 分类并打开二级网格', (tester) async {
    final host = _FolderHost(tagged: false);
    final store = await scriptStore(host);
    store.detailStub = (item) async => MediaItem(
      id: item.id,
      title: item.title,
      siteKey: item.siteKey,
    );

    await pumpApp(tester, store);
    expect(find.text('无标记合集'), findsOneWidget);
    await tester.tap(find.text('无标记合集'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(GridPage), findsOneWidget);
    expect(find.text('子视频'), findsOneWidget);
    expect(host.categoryCalls, contains('a.py:u1'));
  });

  testWidgets('详情请求失败时不再试探分类，留在详情页如实报错', (tester) async {
    final host = _FolderHost(tagged: false);
    final store = await scriptStore(host);
    store.detailStub = (item) async => null;

    await pumpApp(tester, store);
    await tester.tap(find.text('无标记合集'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(GridPage), findsNothing);
    expect(find.text('这个平台没有返回剧集列表，可能是暂时不可用。'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(host.categoryCalls, isNot(contains('a.py:u1')));
  });
}

class _FolderHost extends FakePyHost {
  _FolderHost({required this.tagged}) : super(bodies: const {});

  final bool tagged;
  final List<String> categoryCalls = [];

  String get _railTitle => tagged ? '名师' : '合集';

  String get _cardTitle => tagged ? '杨丽萍老师' : '无标记合集';

  String get _cardId => tagged ? 'f1' : 'u1';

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
    if (method == 'home') {
      return '{"class":[{"type_id":"rail","type_name":"$_railTitle"}]}';
    }
    if (method == 'category') {
      final tid = args.isNotEmpty ? '${args[0]}' : '';
      categoryCalls.add('$path:$tid');
      if (tid == 'rail') {
        return jsonEncode({
          'list': [
            {
              'vod_id': _cardId,
              'vod_name': _cardTitle,
              if (tagged) 'vod_tag': 'folder',
            },
          ],
        });
      }
      if (tid == _cardId) {
        return jsonEncode({
          'list': [
            {
              'vod_id': 'v1',
              'vod_name': '子视频',
              'vod_play_from': '线路',
              'vod_play_url': '正片\$https://cdn.example/v.m3u8',
            },
          ],
        });
      }
      return '{"list":[]}';
    }
    if (method == 'detail') {
      return '{"list":[]}';
    }
    throw StateError('没有实现 $method');
  }
}

/// 「名师」→「下一级」→ 子视频：第二层目录的 id 与第一层父目录相同，用来
/// 验证连续打开同一分类 id 时外壳会给 GridPage 换 Key 并重新取数。
class _NestedFolderHost extends FakePyHost {
  _NestedFolderHost() : super(bodies: const {});

  final List<String> categoryCalls = [];
  int _f1Loads = 0;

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
    if (method == 'home') {
      return '{"class":[{"type_id":"rail","type_name":"名师"}]}';
    }
    if (method == 'category') {
      final tid = args.isNotEmpty ? '${args[0]}' : '';
      categoryCalls.add('$path:$tid');
      if (tid == 'rail') {
        return jsonEncode({
          'list': [
            {'vod_id': 'f1', 'vod_name': '目录合集', 'vod_tag': 'folder'},
          ],
        });
      }
      if (tid == 'f1') {
        _f1Loads++;
        if (_f1Loads == 1) {
          return jsonEncode({
            'list': [
              {'vod_id': 'f1', 'vod_name': '下一级', 'vod_tag': 'folder'},
            ],
          });
        }
        return jsonEncode({
          'list': [
            {'vod_id': 'v2', 'vod_name': '第二层视频'},
          ],
        });
      }
      return '{"list":[]}';
    }
    if (method == 'detail') return '{"list":[]}';
    throw StateError('没有实现 $method');
  }
}
