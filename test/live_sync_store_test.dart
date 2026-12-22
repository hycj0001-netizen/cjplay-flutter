import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/site_parser.dart';
import 'package:lai_cui_ba/services/store.dart';

List<SourceInfo> liveCards(AppStore store) =>
    store.sources.where((s) => s.id.startsWith('parent_live_')).toList();

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('existing live cards follow the parent package group on load', () async {
    const parent = SourceInfo(
      id: 'parent',
      type: 'tvbox',
      name: 'tvbox',
      url: '',
      groupName: '小虎斑',
    );
    const live = SourceInfo(
      id: 'parent_live_0',
      type: 'live',
      name: '钵钵鸡(四网通用)',
      url: 'http://x/live.m3u',
      groupName: 'tvbox 直播',
    );
    SharedPreferences.setMockInitialValues({
      'flutter.sources': jsonEncode([parent.toJson(), live.toJson()]),
    });
    final store = await AppStore.load();
    expect(
      store.sources.firstWhere((s) => s.id == 'parent_live_0').groupName,
      '小虎斑 直播',
    );
  });

  test('deleting the parent takes its live cards with it', () async {
    final store = await AppStore.load();
    await store.addSource(const SourceInfo(
      id: 'parent',
      type: 'tvbox',
      name: 'tvbox',
      url: '',
      groupName: '小虎斑',
    ));
    await store.syncLiveSources('parent', '小虎斑', const [
      LiveEntry(name: 'A', url: 'http://a/x'),
      LiveEntry(name: 'B', url: 'http://b/y'),
    ]);
    await store.selectSource('parent_live_0');

    await store.removeSource('parent');

    expect(store.sources, isEmpty);
    expect(store.currentSource, isNull);
  });

  test('bulk delete cascades live cards of the ticked parents only', () async {
    final store = await AppStore.load();
    for (final id in ['p1', 'p2']) {
      await store.addSource(SourceInfo(
        id: id,
        type: 'tvbox',
        name: id,
        url: '',
      ));
      await store.syncLiveSources(
        id,
        id,
        const [LiveEntry(name: 'A', url: 'http://a/x')],
      );
    }

    await store.removeSources(['p1']);

    expect(store.sources.map((s) => s.id).toList(), ['p2', 'p2_live_0']);
  });

  test('deleting one live card leaves the parent and its sibling', () async {
    final store = await AppStore.load();
    await store.addSource(const SourceInfo(
      id: 'parent',
      type: 'tvbox',
      name: 'tvbox',
      url: '',
    ));
    await store.syncLiveSources('parent', '小虎斑', const [
      LiveEntry(name: 'A', url: 'http://a/x'),
      LiveEntry(name: 'B', url: 'http://b/y'),
    ]);

    await store.removeSource('parent_live_0');

    expect(store.sources.map((s) => s.id).toList(), [
      'parent',
      'parent_live_1',
    ]);
  });

  test('syncLiveSources creates one card per playlist', () async {
    final store = await AppStore.load();
    final n = await store.syncLiveSources('parent', '饭太硬', const [
      LiveEntry(name: '综合', url: 'http://a/x'),
      LiveEntry(name: '虎牙一起看', url: 'http://b/y'),
    ]);
    expect(n, 2);
    expect(liveCards(store).length, 2);
    expect(liveCards(store).map((s) => s.name).toList(), [
      '综合',
      '虎牙一起看',
    ]);
    expect(liveCards(store).every((s) => s.groupName == '饭太硬 直播'), isTrue);
  });

  test('re-checking the same config does not duplicate cards', () async {
    final store = await AppStore.load();
    const lives = [
      LiveEntry(name: '综合', url: 'http://a/x'),
      LiveEntry(name: 'YY轮播', url: 'http://b/y'),
    ];
    await store.syncLiveSources('parent', '饭太硬', lives);
    await store.syncLiveSources('parent', '饭太硬', lives);
    expect(liveCards(store).length, 2);
  });

  test('an address change updates the existing card in place', () async {
    final store = await AppStore.load();
    await store.syncLiveSources('parent', '饭太硬', const [
      LiveEntry(name: '综合', url: 'http://old/x'),
    ]);
    final before = liveCards(store).single;
    await store.syncLiveSources('parent', '饭太硬', const [
      LiveEntry(name: '综合', url: 'http://new/x'),
    ]);
    final after = liveCards(store).single;
    expect(liveCards(store).length, 1);
    expect(after.id, before.id);
    expect(after.url, 'http://new/x');
  });

  test('the config is the source of truth after a card is removed', () async {
    final store = await AppStore.load();
    await store.syncLiveSources('parent', '饭太硬', const [
      LiveEntry(name: '综合', url: 'http://a/x'),
      LiveEntry(name: 'YY轮播', url: 'http://b/y'),
    ]);
    // A removed card comes back on the next check while the config still
    // declares it -- same as the original re-reading its subscription.
    await store.removeSource('parent_live_0');
    await store.syncLiveSources('parent', '饭太硬', const [
      LiveEntry(name: '综合', url: 'http://a/x'),
    ]);
    expect(store.sources.any((s) => s.id == 'parent_live_0'), isTrue);
  });
}
