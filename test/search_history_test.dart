import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/search_state.dart';
import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/search_page.dart';

/// 搜索页「搜索历史」：1.1.9 实机截图是左上标题 + 右上「清空」+ 灰底胶囊词
/// + 「长按可删除单条」。历史只来自真实提交过的词，持久化到 searchHistory 键。
void main() {
  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    return AppStore.load();
  }

  group('AppStore.searchHistory', () {
    test('starts empty on a real first launch', () async {
      final store = await freshStore();
      expect(store.searchHistory, isEmpty);
    });

    test('records a committed keyword, most recent first, de-duped', () async {
      final store = await freshStore();
      await store.recordSearchHistory('  尚公主  ');
      await store.recordSearchHistory('庆余年');
      await store.recordSearchHistory('尚公主'); // 再搜一次 → 置顶，不重复

      expect(store.searchHistory, ['尚公主', '庆余年']);
    });

    test('ignores blank keywords', () async {
      final store = await freshStore();
      await store.recordSearchHistory('   ');
      expect(store.searchHistory, isEmpty);
    });

    test('caps at searchHistoryLimit and drops the oldest', () async {
      final store = await freshStore();
      for (var i = 0; i < AppStore.searchHistoryLimit + 3; i++) {
        await store.recordSearchHistory('词$i');
      }
      expect(store.searchHistory, hasLength(AppStore.searchHistoryLimit));
      expect(store.searchHistory.first, '词${AppStore.searchHistoryLimit + 2}');
      expect(store.searchHistory.last, '词3');
    });

    test('survives a relaunch from shared preferences', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.recordSearchHistory('尚公主');
      await store.recordSearchHistory('庆余年');

      final reloaded = await AppStore.load();
      expect(reloaded.searchHistory, ['庆余年', '尚公主']);
    });

    test('remove deletes one word, clear empties all', () async {
      final store = await freshStore();
      await store.recordSearchHistory('尚公主');
      await store.recordSearchHistory('庆余年');

      await store.removeSearchHistory('尚公主');
      expect(store.searchHistory, ['庆余年']);
      await store.removeSearchHistory('不存在');
      expect(store.searchHistory, ['庆余年'], reason: '删不存在的词不应改动');

      await store.clearSearchHistory();
      expect(store.searchHistory, isEmpty);
    });

    test('malformed persisted data is treated as empty', () async {
      SharedPreferences.setMockInitialValues({
        'searchHistory': 'not-json',
      });
      final store = await AppStore.load();
      expect(store.searchHistory, isEmpty);

      SharedPreferences.setMockInitialValues({
        'searchHistory': jsonEncode([1, 2, '  ', '有效词']),
      });
      final store2 = await AppStore.load();
      expect(store2.searchHistory, ['有效词']);
    });
  });

  group('LcbSearch history recording', () {
    test('submit records the query, blank submit does not', () {
      final recorded = <String>[];
      final search = LcbSearch(
        canReachSource: () => false,
        onRecordHistory: recorded.add,
      );
      search.setQuery('尚公主');
      search.submit();
      expect(recorded, ['尚公主']);

      search.setQuery('   ');
      search.submit();
      expect(recorded, ['尚公主'], reason: '空词不进历史');
    });
  });

  group('SearchPage history UI', () {
    LcbSearch emptySearch() => LcbSearch(canReachSource: () => false);

    Widget host(AppStore store, LcbSearch search) => StoreScope(
          store: store,
          child: LcbSearchScope(
            search: search,
            child: const MaterialApp(home: Scaffold(body: SearchPage())),
          ),
        );

    testWidgets('shows history chips with title, 清空 and the long-press hint',
        (tester) async {
      final store = await freshStore();
      await store.recordSearchHistory('尚公主');
      await store.recordSearchHistory('庆余年');
      final search = emptySearch();

      await tester.pumpWidget(host(store, search));
      await tester.pumpAndSettle();

      expect(find.text('搜索历史'), findsOneWidget);
      expect(find.text('清空'), findsOneWidget);
      expect(find.text('长按可删除单条'), findsOneWidget);
      expect(find.text('尚公主'), findsOneWidget);
      expect(find.text('庆余年'), findsOneWidget);
      // 有历史时不再显示「搜索影视」居中提示。
      expect(find.text('搜索影视'), findsNothing);
    });

    testWidgets('no history keeps the original centred explainer', (tester) async {
      final store = await freshStore();
      await tester.pumpWidget(host(store, emptySearch()));
      await tester.pumpAndSettle();

      expect(find.text('搜索影视'), findsOneWidget);
      expect(find.text('搜索历史'), findsNothing);
      expect(find.text('长按可删除单条'), findsNothing);
    });

    testWidgets('tapping a chip fills the field and submits a search',
        (tester) async {
      final store = await freshStore();
      await store.recordSearchHistory('尚公主');
      final recorded = <String>[];
      final search = LcbSearch(
        canReachSource: () => false,
        onRecordHistory: recorded.add,
      );

      await tester.pumpWidget(host(store, search));
      await tester.pumpAndSettle();
      await tester.tap(find.text('尚公主'));
      await tester.pumpAndSettle();

      expect(search.query, '尚公主');
      expect(recorded, contains('尚公主'));
    });

    testWidgets('long-press deletes a single chip', (tester) async {
      final store = await freshStore();
      await store.recordSearchHistory('尚公主');
      await store.recordSearchHistory('庆余年');

      await tester.pumpWidget(host(store, emptySearch()));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('尚公主'));
      await tester.pumpAndSettle();

      expect(store.searchHistory, ['庆余年']);
      expect(find.text('尚公主'), findsNothing);
      expect(find.text('庆余年'), findsOneWidget);
    });

    testWidgets('清空 removes every chip', (tester) async {
      final store = await freshStore();
      await store.recordSearchHistory('尚公主');
      await store.recordSearchHistory('庆余年');

      await tester.pumpWidget(host(store, emptySearch()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清空'));
      await tester.pumpAndSettle();

      expect(store.searchHistory, isEmpty);
      expect(find.text('搜索历史'), findsNothing);
      expect(find.text('尚公主'), findsNothing);
    });
  });
}
