import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/short_drama_follow.dart';
import 'package:lai_cui_ba/services/short_drama_startup.dart';
import 'package:lai_cui_ba/services/store.dart';

MediaItem _item({
  String title = '短剧一',
  String id = 'vod-1',
  String siteKey = 'site-a',
  int episodes = 12,
  String? latest,
}) => MediaItem(
      id: id,
      title: title,
      siteKey: siteKey,
      episodes: [for (var i = 1; i <= episodes; i++) '第$i集'],
      latest: latest,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('快照解析', () {
    test('剧集列表长度优先，latest 文案兜底', () {
      expect(ShortDramaFollow.parseEpisode(_item(episodes: 12)), 12);
      expect(
        ShortDramaFollow.parseEpisode(const MediaItem(
          id: 'x',
          title: '短剧',
          episodes: [],
          latest: '更新至第40集',
        )),
        40,
      );
      expect(
        ShortDramaFollow.parseEpisode(const MediaItem(id: 'x', title: '短剧')),
        0,
      );
    });

    test('季号识别第N季与 Sxx，取不到按 1 季', () {
      expect(
        ShortDramaFollow.parseSeason(_item(title: '短剧 第2季')),
        2,
      );
      expect(ShortDramaFollow.parseSeason(_item(latest: 'S03 更新中')), 3);
      expect(ShortDramaFollow.parseSeason(_item()), 1);
    });

    test('快照 key 用站点 + 资源 id，不用标题', () {
      final a = ShortDramaFollow.fromMedia(_item(), nowMs: 1);
      final renamed = ShortDramaFollow.fromMedia(
        _item(title: '改了名'),
        nowMs: 1,
      );
      expect(a.key, renamed.key);
      expect(a.key, 'short-drama|site-a|vod-1');
    });
  });

  group('重拉检查', () {
    test('逐集更新与整季上新都算出更新，并推进快照', () async {
      final fresh = <String, MediaItem>{
        'vod-1': _item(episodes: 20), // 集数增加
        'vod-2': _item(
          id: 'vod-2',
          title: '短剧二 第2季',
          episodes: 8,
        ), // 季号增加
      };
      final checker = ShortDramaChecker(
        detailFetcher: (item) async => fresh[item.id],
      );
      final result = await checker.checkAll(
        [
          ShortDramaFollow.fromMedia(_item(episodes: 12), nowMs: 1),
          ShortDramaFollow.fromMedia(
            _item(id: 'vod-2', title: '短剧二', episodes: 8),
            nowMs: 1,
          ),
        ],
        nowMs: 2,
      );
      expect(result.updatedCount, 2);
      expect(result.failedKeys, isEmpty);
      expect(result.entries[0].episode, 20);
      expect(result.entries[0].hasUpdate, isTrue);
      expect(result.entries[0].updateKind, 'episode');
      expect(result.entries[0].lastFoundAt, 2);
      expect(result.entries[0].updateLabel, '已更新，共 20 集');
      expect(result.entries[1].season, 2);
      expect(result.entries[1].updateKind, 'season');
      expect(result.entries[1].updateLabel, '新季上线 · 第 2 季');
    });

    test('整季与逐集同时变化按整季记，没变化时保留上次文案', () async {
      final checker = ShortDramaChecker(
        detailFetcher: (item) async => _item(episodes: 20, title: '短剧 第2季'),
      );
      final base = ShortDramaFollow.fromMedia(
        _item(episodes: 12),
        nowMs: 1,
      ).copyWith(updateKind: 'episode', lastFoundAt: 1);
      final first = await checker.checkAll([base], nowMs: 2);
      expect(first.entries.single.updateKind, 'season');
      expect(first.entries.single.lastFoundAt, 2);

      final noChange = ShortDramaChecker(
        detailFetcher: (item) async => _item(episodes: 20, title: '短剧 第2季'),
      );
      final second = await noChange.checkAll(first.entries, nowMs: 3);
      expect(second.updatedCount, 0);
      expect(second.entries.single.updateKind, 'season');
      expect(second.entries.single.lastFoundAt, 2);
      expect(second.entries.single.checkedAt, 3);
    });

    test('没更新不误报；网络失败保留原快照，不虚报更新', () async {
      final checker = ShortDramaChecker(
        detailFetcher: (item) async {
          if (item.id == 'fail') throw StateError('timeout');
          return _item(id: item.id, episodes: 12);
        },
      );
      final original = ShortDramaFollow.fromMedia(_item(), nowMs: 1);
      final failed = ShortDramaFollow.fromMedia(
        _item(id: 'fail'),
        nowMs: 1,
      );
      final result = await checker.checkAll(
        [original, failed],
        nowMs: 2,
      );
      expect(result.updatedCount, 0);
      expect(result.failedKeys, {'short-drama|site-a|fail'});
      expect(result.entries[1].episode, failed.episode);
      expect(result.entries[1].checkedAt, failed.checkedAt);
    });

    test('没有站点或资源 id 的记录直接判失败，不发起请求', () async {
      var calls = 0;
      final checker = ShortDramaChecker(
        detailFetcher: (item) async {
          calls++;
          return null;
        },
      );
      final result = await checker.checkAll(
        [
          ShortDramaFollow.fromMedia(
            _item(siteKey: ''),
            nowMs: 1,
          ),
        ],
        nowMs: 2,
      );
      expect(calls, 0);
      expect(result.failedKeys, isNotEmpty);
    });
  });

  group('持久化与红点', () {
    Future<AppStore> freshStore() async {
      SharedPreferences.setMockInitialValues({});
      return AppStore.load();
    }

    test('加入、去重、取消、重启仍在', () async {
      var store = await freshStore();
      final entry = ShortDramaFollow.fromMedia(_item(), nowMs: 1);
      await store.addShortDramaFollow(entry);
      await store.addShortDramaFollow(entry);
      expect(store.shortDramaFollows, hasLength(1));
      expect(store.isShortDramaFollowed(entry.key), isTrue);

      store = await AppStore.load();
      expect(store.shortDramaFollows, hasLength(1));
      await store.removeShortDramaFollow(entry.key);
      expect(store.shortDramaFollows, isEmpty);
    });

    test('进入后已读清掉红点；未读来自真实快照', () async {
      final store = await freshStore();
      expect(store.hasUnreadShortDramaUpdate, isFalse);
      final entry = ShortDramaFollow.fromMedia(_item(), nowMs: 1);
      await store.addShortDramaFollow(
        entry.copyWith(hasUpdate: true),
      );
      expect(store.hasUnreadShortDramaUpdate, isTrue);
      await store.replaceShortDramaFollows(
        [entry.copyWith(hasUpdate: true)],
        markRead: true,
      );
      expect(store.hasUnreadShortDramaUpdate, isFalse);
      expect(store.shortDramaFollows.single.hasUpdate, isFalse);
    });

    test('进入后已读只清红点，保留更新文案与检查时刻', () async {
      var store = await freshStore();
      await store.addShortDramaFollow(
        ShortDramaFollow.fromMedia(_item(), nowMs: 1).copyWith(
          hasUpdate: true,
          updateKind: 'episode',
          lastFoundAt: 5,
          checkedAt: 9,
        ),
      );
      await store.markShortDramaRead();
      store = await AppStore.load();
      final saved = store.shortDramaFollows.single;
      expect(saved.hasUpdate, isFalse);
      expect(store.hasUnreadShortDramaUpdate, isFalse);
      expect(saved.updateKind, 'episode');
      expect(saved.updateLabel, '已更新，共 12 集');
      expect(saved.lastFoundAt, 5);
      expect(saved.checkedAt, 9);
    });

    test('更新文案与发现时刻随 JSON 往返', () async {
      var store = await freshStore();
      await store.addShortDramaFollow(
        ShortDramaFollow.fromMedia(_item(), nowMs: 1).copyWith(
          updateKind: 'season',
          lastFoundAt: 42,
        ),
      );
      store = await AppStore.load();
      final saved = store.shortDramaFollows.single;
      expect(saved.updateKind, 'season');
      expect(saved.lastFoundAt, 42);
      expect(saved.updateLabel, '新季上线 · 第 1 季');
    });
  });

  group('启动静默检查', () {
    test('无追更记录直接返回，不拉取', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(await checkShortDramaOnStartup(store, nowMs: 3), isFalse);
    });

    test('有更新时写回快照并留红点，失败保留原记录', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.addShortDramaFollow(
        ShortDramaFollow.fromMedia(_item(), nowMs: 1),
      );
      await store.addShortDramaFollow(
        ShortDramaFollow.fromMedia(_item(id: 'fail'), nowMs: 1),
      );
      store.detailStub = (item) async {
        if (item.id == 'fail') throw StateError('timeout');
        return _item(id: item.id, episodes: 15);
      };

      final found = await checkShortDramaOnStartup(store, nowMs: 7);
      expect(found, isTrue);
      final byId = {for (final e in store.shortDramaFollows) e.vodId: e};
      expect(byId['vod-1']!.episode, 15);
      expect(byId['vod-1']!.hasUpdate, isTrue);
      expect(byId['vod-1']!.updateKind, 'episode');
      expect(store.hasUnreadShortDramaUpdate, isTrue);
      expect(byId['fail']!.episode, 12);
      expect(byId['fail']!.hasUpdate, isFalse);
    });

    test('源整体抛错不阻断启动，返回 false', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.addShortDramaFollow(
        ShortDramaFollow.fromMedia(_item(), nowMs: 1),
      );
      store.detailStub = (item) async => throw StateError('offline');
      expect(await checkShortDramaOnStartup(store, nowMs: 3), isFalse);
      expect(store.shortDramaFollows.single.episode, 12);
    });
  });
}
