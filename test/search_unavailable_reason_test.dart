import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/search_state.dart';
import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/spider_session.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/search_page.dart';

/// 搜索页在「查不到东西」时必须讲真实原因：IPTV 直播源本来就没有关键词搜索，
/// 不能笼统说成「缺少猫源运行时」——那会让人去找一个根本没坏的东西。
/// 这里测三层：store 的原因判定、LcbSearch 的透传、文案映射。
void main() {
  Future<AppStore> loadStore() async {
    // 标记为已播种，避免首次启动自动塞进一个 demo 源干扰「无源」用例。
    SharedPreferences.setMockInitialValues({'seeded': true});
    return AppStore.load();
  }

  Future<AppStore> storeWith(SourceInfo source) async {
    final store = await loadStore();
    final id = await store.addSource(source);
    await store.selectSource(id);
    return store;
  }

  // 只需一个「有没有 spider host」的判定缝，不必真的启 node。构造参数齐全
  // 但不握手；这些用例不会调用它的方法。
  SpiderSession idleSpider() => SpiderSession(
    nodePath: 'node',
    hostScript: 'host.js',
    bundleRoot: Directory.systemTemp,
  );

  group('AppStore.searchUnavailableReason', () {
    test('IPTV 直播源 → liveSource，即使有 spider 也不说缺运行时', () async {
      final store = await storeWith(
        const SourceInfo(
          id: 'iptv',
          type: 'live',
          name: '直播',
          url: 'https://example.com/live.m3u',
        ),
      );
      store.spider = idleSpider();
      expect(store.searchUnavailableReason, SearchUnavailableReason.liveSource);
      expect(store.canSearchReal, isFalse);
    });

    test('猫源有地址但没有 spider host → missingRuntime', () async {
      final store = await storeWith(
        const SourceInfo(
          id: 'cat',
          type: 'cat',
          name: '猫源',
          url: 'https://example.com/index.js',
        ),
      );
      store.spider = null;
      expect(store.searchUnavailableReason, SearchUnavailableReason.missingRuntime);
      expect(store.canSearchReal, isFalse);
    });

    test('同一个猫源接上 spider host 后 → none，可搜索', () async {
      final store = await storeWith(
        const SourceInfo(
          id: 'cat2',
          type: 'cat',
          name: '猫源',
          url: 'https://example.com/index.js',
        ),
      );
      store.spider = idleSpider();
      expect(store.searchUnavailableReason, SearchUnavailableReason.none);
      expect(store.canSearchReal, isTrue);
    });

    test('影视源没配站点、地址为空 → noSites，不冤枉运行时', () async {
      final store = await storeWith(
        const SourceInfo(
          id: 'empty',
          type: 'tvbox',
          name: '空资源',
          url: '',
        ),
      );
      store.spider = null;
      expect(store.searchUnavailableReason, SearchUnavailableReason.noSites);
      expect(store.canSearchReal, isFalse);
    });

    test('没有选中任何源 → noSites', () async {
      final store = await loadStore();
      expect(store.searchUnavailableReason, SearchUnavailableReason.noSites);
      expect(store.canSearchReal, isFalse);
    });
  });

  group('LcbSearch.searchUnavailableReason', () {
    test('能搜时返回 none', () {
      final search = LcbSearch(
        canReachSource: () => true,
        unavailableReason: () => SearchUnavailableReason.liveSource,
      );
      expect(search.searchUnavailableReason, SearchUnavailableReason.none);
    });

    test('不能搜时透传注入的原因', () {
      final search = LcbSearch(
        canReachSource: () => false,
        unavailableReason: () => SearchUnavailableReason.liveSource,
      );
      expect(search.searchUnavailableReason, SearchUnavailableReason.liveSource);
    });

    test('没有注入原因时回退到 missingRuntime，保留旧行为', () {
      final search = LcbSearch(
        realSearchStream: null,
        canReachSource: () => false,
      );
      expect(search.searchUnavailableReason, SearchUnavailableReason.missingRuntime);
    });
  });

  testWidgets('IPTV 场景的搜索页显示「直播源不支持搜索」，不再冤枉运行时', (tester) async {
    final store = await storeWith(
      const SourceInfo(
        id: 'iptv-widget',
        type: 'live',
        name: '直播',
        url: 'https://example.com/live.m3u',
      ),
    );
    store.spider = idleSpider();
    final search = LcbSearch(
      sitesProvider: (_) => const [],
      realSearchStream: null,
      canReachSource: () => store.canSearchReal,
      unavailableReason: () => store.searchUnavailableReason,
    );
    search.setQuery('周星星');
    search.submit();

    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: LcbSearchScope(
          search: search,
          child: const MaterialApp(home: Scaffold(body: SearchPage())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('直播源不支持搜索'), findsOneWidget);
    expect(find.textContaining('IPTV 直播源'), findsOneWidget);
    expect(find.textContaining('缺少猫源运行时'), findsNothing);
  });

  group('SearchUnavailableText', () {
    test('IPTV 用「直播源不支持搜索」，不出现「缺少猫源运行时」', () {
      const reason = SearchUnavailableReason.liveSource;
      expect(reason.title, '直播源不支持搜索');
      expect(reason.subtitle, contains('IPTV'));
      expect(reason.subtitle, contains('切换到影视资源'));
      expect(reason.subtitle, isNot(contains('缺少猫源运行时')));
    });

    test('缺运行时保留原文案', () {
      const reason = SearchUnavailableReason.missingRuntime;
      expect(reason.title, '暂时无法搜索');
      expect(reason.subtitle, contains('缺少猫源运行时'));
    });

    test('无可搜索平台给出换资源的提示', () {
      const reason = SearchUnavailableReason.noSites;
      expect(reason.subtitle, contains('没有可搜索的平台'));
      expect(reason.subtitle, isNot(contains('缺少猫源运行时')));
    });
  });
}
