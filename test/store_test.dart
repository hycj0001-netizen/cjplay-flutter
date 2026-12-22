import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/danmaku/danmaku_api.dart';
import 'package:lai_cui_ba/services/playback_clock.dart';
import 'package:lai_cui_ba/services/picture.dart';
import 'package:lai_cui_ba/services/player_info.dart';
import 'package:lai_cui_ba/services/script_runtime.dart';
import 'package:lai_cui_ba/services/skip_rule.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/track_choice.dart';

HistoryEntry _entry({
  String key = 'src|nodejs_jianpian|1',
  String title = '尚公主',
  bool favorite = false,
  bool following = false,
  int positionMs = 31840,
  int durationMs = 2905400,
  int episodeIndex = 38,
}) {
  return HistoryEntry(
    key: key,
    sourceId: 'src',
    title: title,
    poster: '',
    episode: '第${episodeIndex + 1}集',
    episodeIndex: episodeIndex,
    positionMs: positionMs,
    durationMs: durationMs,
    updatedAt: 0,
    siteKey: 'nodejs_jianpian',
    vodId: '1',
    flag: 'LZ线路',
    sourceName: '豆儿猫源',
    isFavorite: favorite,
    isFollowing: following,
  );
}

FavoriteEntry _fav({
  String key = 'src|nodejs_jianpian|9',
  String title = '欢迎来龙餐馆',
  String? folderId,
  String latest = '共 2 集',
}) {
  return FavoriteEntry(
    key: key,
    sourceId: 'src',
    title: title,
    poster: '',
    siteKey: 'nodejs_jianpian',
    vodId: '9',
    folderId: folderId,
    latest: latest,
    addedAt: 0,
  );
}

void main() {
  // The app does not seed a sample history or favourite any more; these tests
  // need rows to exercise those pages, so they opt in explicitly.
  setUpAll(() {
    AppStore.seedSampleUserData = true;
    // 壳应用不播种默认源；这些用例需要一条源才能跑，显式打开中性测试源。
    AppStore.seedSampleSource = true;
  });

  group('HistoryEntry', () {
    test('round-trips through json preserving all fields', () {
      final e = _entry(favorite: true, following: true);
      final json = e.toJson();
      final back = HistoryEntry.fromJson(json);

      expect(back.key, e.key);
      expect(back.title, '尚公主');
      expect(back.episode, '第39集');
      expect(back.episodeIndex, 38);
      expect(back.positionMs, 31840);
      expect(back.durationMs, 2905400);
      expect(back.siteKey, 'nodejs_jianpian');
      expect(back.vodId, '1');
      expect(back.flag, 'LZ线路');
      expect(back.isFavorite, isTrue);
      expect(back.isFollowing, isTrue);
    });

    test('progress clamps to [0,1] and computes correctly', () {
      expect(_entry(positionMs: 0, durationMs: 100).progress, 0);
      expect(_entry(positionMs: 50, durationMs: 100).progress, 0.5);
      expect(_entry(positionMs: 200, durationMs: 100).progress, 1.0);
      expect(_entry(positionMs: 10, durationMs: 0).progress, 0);
    });

    test('copyWith only overrides the given flags', () {
      final e = _entry(favorite: false, following: false);
      final fav = e.copyWith(isFavorite: true);
      expect(fav.isFavorite, isTrue);
      expect(fav.isFollowing, isFalse);
      expect(fav.title, e.title);
      expect(fav.positionMs, e.positionMs);
    });

    test('toMediaItem maps vod id/title/episode/image', () {
      final e = _entry();
      final m = e.toMediaItem();
      // The id is the source's vod id: the composite key is not an id any
      // source can look a title up by, and sending it as `{id}` returns
      // nothing.
      expect(m.id, '1');
      expect(m.id, isNot(e.key));
      expect(m.title, '尚公主');
      expect(m.tag, '第39集');
      expect(m.siteKey, 'nodejs_jianpian');
    });
  });

  group('FavoriteEntry', () {
    test('round-trips through json preserving all fields', () {
      final e = _fav(folderId: 'folder1', latest: '共 2 集');
      final back = FavoriteEntry.fromJson(e.toJson());

      expect(back.key, e.key);
      expect(back.title, '欢迎来龙餐馆');
      expect(back.siteKey, 'nodejs_jianpian');
      expect(back.vodId, '9');
      expect(back.folderId, 'folder1');
      expect(back.latest, '共 2 集');
    });

    test('toMediaItem maps vod id/title/latest/image', () {
      final m = _fav().toMediaItem();
      expect(m.id, '9');
      expect(m.title, '欢迎来龙餐馆');
      expect(m.tag, '共 2 集');
    });
  });

  group('FavoriteFolder', () {
    test('round-trips through json', () {
      const f = FavoriteFolder(id: 'id1', name: '好看的电影');
      final back = FavoriteFolder.fromJson(f.toJson());
      expect(back.id, 'id1');
      expect(back.name, '好看的电影');
    });
  });

  group('SourceInfo', () {
    test('round-trips through json preserving all fields', () {
      const s = SourceInfo(
        id: '1794457036493149',
        type: 'tvbox',
        name: '豆儿猫源',
        url: 'https://example.com/index.js',
        username: 'u',
        password: 'p',
        latencyMs: 5000,
        movieCount: 58,
        showCount: 1,
        checkedAt: 123456,
      );
      final back = SourceInfo.fromJson(s.toJson());
      expect(back.id, s.id);
      expect(back.type, 'tvbox');
      expect(back.name, '豆儿猫源');
      expect(back.url, s.url);
      expect(back.latencyMs, 5000);
      expect(back.movieCount, 58);
      expect(back.showCount, 1);
    });
  });

  group('AppSettings', () {
    test('round-trips modelled fields and preserves unknown keys', () {
      final s = AppSettings.fromJson({
        'themeMode': 'dark',
        'liquidGlass': false,
        'adaptiveColor': true,
        'skipIntroOutro': false,
        'playerKernel': 'mpv', // unmodelled -> extra
        'danmaku': {'enabled': true},
      });

      expect(s.themeMode, 'dark');
      expect(s.liquidGlass, isFalse);
      expect(s.adaptiveColor, isTrue); // 显式读入的值保持
      expect(s.skipIntroOutro, isFalse);
      expect(s.extra['playerKernel'], 'mpv');
      expect(s.extra['danmaku'], {'enabled': true});

      // Round-trip keeps the unmodelled keys.
      final back = AppSettings.fromJson(s.toJson());
      expect(back.extra['playerKernel'], 'mpv');
      expect(back.liquidGlass, isFalse);
    });

    test('defaults when the map is empty', () {
      final s = AppSettings.fromJson({});
      expect(s.themeMode, 'system');
      expect(s.language, 'zh');
      expect(s.liquidGlass, isFalse);
      expect(s.adaptiveColor, isFalse); // 原版默认关闭
      expect(s.extra, isEmpty);
    });

    test('copyWith overrides only the given fields', () {
      const s = AppSettings(liquidGlass: false);
      final next = s.copyWith(liquidGlass: true);
      expect(next.liquidGlass, isTrue);
      expect(next.hideStatusBar, isFalse); // untouched default
    });

    test('home/nav and playback fields round-trip with defaults', () {
      final s = AppSettings.fromJson({
        'homeBannerEnabled': false,
        'secondHome': false,
        'navStyle': 'solid',
        'navBehavior': 'scroll',
        'tvClassicUi': true,
        'shortDramaPreload': true,
      });
      expect(s.homeBannerEnabled, isFalse);
      expect(s.secondHome, isFalse);
      expect(s.navStyle, 'solid');
      expect(s.navBehavior, 'scroll');
      expect(s.tvClassicUi, isTrue);
      expect(s.shortDramaPreload, isTrue);

      final back = AppSettings.fromJson(s.toJson());
      expect(back.navStyle, 'solid');
      expect(back.shortDramaPreload, isTrue);
    });

    test('new fields default sensibly when absent', () {
      final s = AppSettings.fromJson({});
      expect(s.homeBannerEnabled, isTrue);
      expect(s.secondHome, isTrue);
      expect(s.navStyle, 'glass');
      expect(s.navBehavior, 'always');
      expect(s.tvClassicUi, isFalse);
      expect(s.shortDramaPreload, isFalse);
      expect(s.tvKeyboard, isFalse);
    });

    test('mineTabOrder defaults, round-trips and rejects broken permutations', () {
      // Default matches 1.1.9: 历史 / 收藏 / 追剧.
      expect(AppSettings.fromJson({}).mineTabOrder, [0, 1, 2]);

      final s = AppSettings.fromJson({'mineTabOrder': [2, 0, 1]});
      expect(s.mineTabOrder, [2, 0, 1]);
      expect(AppSettings.fromJson(s.toJson()).mineTabOrder, [2, 0, 1]);

      // Duplicate / missing / out-of-range / wrong type all fall back.
      for (final bad in [
        [0, 0, 1],
        [0, 1],
        [0, 1, 3],
        ['a', 'b', 'c'],
        [0, 1, 2, 0],
      ]) {
        expect(
          AppSettings.fromJson({'mineTabOrder': bad}).mineTabOrder,
          [0, 1, 2],
          reason: 'bad permutation $bad must fall back to default',
        );
      }
    });

    test('aspectFit and pictureAdjust round-trip', () {
      final s = AppSettings.fromJson({
        'aspectFit': 'fitWidth',
        'pictureAdjust': {'brightness': -20, 'gamma': 30},
      });
      expect(s.aspectFit, 'fitWidth');
      expect(s.pictureAdjust, {'brightness': -20, 'gamma': 30});

      final back = AppSettings.fromJson(s.toJson());
      expect(back.aspectFit, 'fitWidth');
      expect(back.pictureAdjust, {'brightness': -20, 'gamma': 30});
    });

    test('aspectFit/pictureAdjust defaults and clamps', () {
      final s = AppSettings.fromJson({});
      expect(s.aspectFit, 'fit');
      expect(s.pictureAdjust, isEmpty);

      final clamped = AppSettings.fromJson({
        'pictureAdjust': {'brightness': 500},
      });
      expect(clamped.pictureAdjust['brightness'], 100);
    });

    test('playerInfoFields and miniProgress round-trip', () {
      final s = AppSettings.fromJson({
        'playerInfoFields': 'frameRate,resolution',
        'miniProgress': true,
      });
      expect(s.playerInfoFields, 'frameRate,resolution');
      expect(s.miniProgress, isTrue);

      final back = AppSettings.fromJson(s.toJson());
      expect(back.playerInfoFields, 'frameRate,resolution');
      expect(back.miniProgress, isTrue);
    });

    test('playerInfoFields/miniProgress default off', () {
      final s = AppSettings.fromJson({});
      expect(s.playerInfoFields, isEmpty);
      expect(s.miniProgress, isFalse);
    });
  });

  group('AppStore', () {
    test(
      'seeds a neutral source, history and favourite when the seams ask',
      () async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();

        expect(store.sources, isNotEmpty);
        expect(store.sources.first.name, '示例源');
        expect(store.history, isNotEmpty);
        expect(store.history.first.title, '尚公主');
        expect(store.favorites, isNotEmpty);
        expect(store.favorites.first.title, '欢迎来龙餐馆');
        expect(store.favoriteFolders, isNotEmpty);
        expect(store.favoriteFolders.first.name, '好看的电影');
        expect(store.currentSourceId, store.sources.first.id);
      },
    );

    test('seeded sample data survives a relaunch', () async {
      SharedPreferences.setMockInitialValues({});
      await AppStore.load(); // first launch seeds + persists

      // A fresh load (same prefs) must restore the seeded rows, not re-seed.
      final reloaded = await AppStore.load();
      expect(reloaded.sources, isNotEmpty);
      expect(reloaded.favorites, isNotEmpty);
      expect(reloaded.favoriteFolders, isNotEmpty);
      expect(reloaded.history, isNotEmpty);
      expect(reloaded.currentSourceId, reloaded.sources.first.id);
    });

    test('a real first launch is an empty shell: no source, no history', () async {
      // The shipping default: both seams off. This is the shell guarantee --
      // no source or fabricated row ships with the app.
      AppStore.seedSampleUserData = false;
      AppStore.seedSampleSource = false;
      addTearDown(() {
        AppStore.seedSampleUserData = true;
        AppStore.seedSampleSource = true;
      });

      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();

      expect(store.sources, isEmpty, reason: 'shell ships with no source');
      expect(store.currentSourceId, isNull);
      expect(store.history, isEmpty);
      expect(store.favorites, isEmpty);
      expect(store.favoriteFolders, isEmpty);
    });

    test('an old install keeps its bundled source removed once', () async {
      AppStore.seedSampleSource = false;
      addTearDown(() => AppStore.seedSampleSource = true);
      final bundled = {
        'id': '1794457036493149',
        'type': 'cat',
        'name': '内置订阅',
        'url': 'https://example.invalid/cat/index.js.md5',
      };
      SharedPreferences.setMockInitialValues({
        'seeded': true,
        'sources': jsonEncode([bundled]),
        'current': jsonEncode('1794457036493149'),
      });
      final store = await AppStore.load();
      expect(store.sources, isEmpty, reason: 'bundled source is gone');
      expect(store.currentSourceId, isNull);
      // A source the user added himself is never removed.
      final reloaded = await AppStore.load();
      expect(reloaded.sources, isEmpty);
    });

    test('fixture rows left by an older build are dropped, real ones stay', () async {
      AppStore.seedSampleUserData = false;
      addTearDown(() => AppStore.seedSampleUserData = true);

      SharedPreferences.setMockInitialValues({
        'seeded': true,
        'history': jsonEncode([
          {
            'key': 'src|nodejs_jianpian|575987',
            'sourceId': 'src',
            'title': '谷雨',
            'poster': 'https://img.example/gy.webp',
            'episode': '第01集',
            'episodeIndex': 0,
            'positionMs': 72823,
            'durationMs': 2776586,
            'updatedAt': 1795177232674,
          },
          {
            'key': 'src|nodejs_jianpian|575857',
            'sourceId': 'src',
            'title': '尚公主',
            'poster': 'assets/demo/cont0.webp',
            'episode': '第39集',
            'episodeIndex': 38,
            'positionMs': 31840,
            'durationMs': 2905400,
            'updatedAt': 1795135664669,
          },
        ]),
        'favorites': jsonEncode([
          {
            'key': 'src|nodejs_jianpian|575252',
            'sourceId': 'src',
            'title': '欢迎来龙餐馆',
            'poster': 'assets/demo/b0.jpg',
            'vodId': '575252',
            'folderId': '1795101875822513',
            'addedAt': 1795101878495,
          },
        ]),
        'favoriteFolders': jsonEncode([
          {'id': '1795101875822513', 'name': '好看的电影'},
        ]),
      });

      final store = await AppStore.load();

      expect(store.history.map((e) => e.title), ['谷雨']);
      expect(store.favorites, isEmpty);
      expect(
        store.favoriteFolders,
        isEmpty,
        reason: 'the sample folder held nothing but the sample favourite',
      );
    });

    test('visibleFavorites returns all when no folder selected', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      // Seed has one favourite; no folder selected => all visible.
      expect(store.visibleFavorites, hasLength(1));
    });

    test('visibleFavorites filters by selected folder', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final folderId = store.favoriteFolders.first.id;

      // Add a second favourite in a different folder.
      await store.toggleFavorite(
        _fav(
          key: 'src|nodejs_jianpian|10',
          title: '另一部',
          folderId: 'other-folder',
        ),
      );

      store.setFavoriteFolder(folderId);
      expect(store.visibleFavorites, hasLength(1));
      expect(store.visibleFavorites.first.title, '欢迎来龙餐馆');

      store.setFavoriteFolder(null);
      expect(store.visibleFavorites, hasLength(2));
    });

    test('toggleFavorite adds then removes an entry', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final entry = _fav(key: 'src|nodejs_jianpian|11', title: '临时收藏');

      await store.toggleFavorite(entry);
      expect(store.favorites.any((e) => e.key == entry.key), isTrue);

      await store.toggleFavorite(entry);
      expect(store.favorites.any((e) => e.key == entry.key), isFalse);
    });

    test('clearHistory empties the list', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.history, isNotEmpty);

      await store.clearHistory();
      expect(store.history, isEmpty);
    });

    test('continueWatching derives from history and clears with it', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.continueWatching, isNotEmpty);
      expect(store.continueWatching.first.episodeLabel, '第39集');
      expect(store.continueWatching.first.media.title, '尚公主');

      await store.clearHistory();
      expect(store.continueWatching, isEmpty);
    });

    test('updateSettings persists and survives reload', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.updateSettings(
        store.settings.copyWith(liquidGlass: false, adaptiveColor: true),
      );
      expect(store.settings.liquidGlass, isFalse);
      expect(store.settings.adaptiveColor, isTrue);

      final reloaded = await AppStore.load();
      expect(reloaded.settings.liquidGlass, isFalse);
      expect(reloaded.settings.adaptiveColor, isTrue);
    });

    test('selectSource switches current and persists', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final firstId = store.currentSourceId;

      // Add a second source so there is something to switch to.
      await store.selectSource('another-source');
      expect(store.currentSourceId, 'another-source');

      // Reloading from the same prefs restores the selection.
      final reloaded = await AppStore.load();
      expect(reloaded.currentSourceId, 'another-source');

      // Switching back to the seed id still works.
      await reloaded.selectSource(firstId!);
      expect(reloaded.currentSourceId, firstId);
    });

    test('createFavoriteFolder adds a folder with a fresh id', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final before = store.favoriteFolders.length;

      await store.createFavoriteFolder('新收藏夹');
      expect(store.favoriteFolders, hasLength(before + 1));
      expect(store.favoriteFolders.last.name, '新收藏夹');
      expect(store.favoriteFolders.last.id, isNotEmpty);
    });

    test('renameFavoriteFolder renames in place', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final id = store.favoriteFolders.first.id;

      await store.renameFavoriteFolder(id, '重命名后');
      expect(store.favoriteFolders.first.name, '重命名后');
      expect(store.favoriteFolders.first.id, id);
    });

    test(
      'deleteFavoriteFolder removes it and returns favourites to uncategorised',
      () async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        final folderId = store.favoriteFolders.first.id;
        // The seed favourite already belongs to this folder.
        expect(store.favorites.first.folderId, folderId);

        // Select the folder, then delete it.
        store.setFavoriteFolder(folderId);
        await store.deleteFavoriteFolder(folderId);

        expect(store.favoriteFolders, isEmpty);
        expect(store.favorites.first.folderId, isNull);
        // Active filter resets to 全部 after the folder disappears.
        expect(store.favoriteFolderId, isNull);
      },
    );

    test(
      'putHistory upserts by key (same key updates, new key prepends)',
      () async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();

        final first = _entry(key: 'src|nodejs_jianpian|5', title: 'A');
        await store.putHistory(first);
        await store.putHistory(
          _entry(key: 'src|nodejs_jianpian|6', title: 'B'),
        );

        // New entry prepends.
        expect(store.history.first.title, 'B');
        expect(store.history, hasLength(3)); // demo + A + B

        // Upsert same key updates in place without growing the list.
        await store.putHistory(
          _entry(key: 'src|nodejs_jianpian|6', title: 'B2'),
        );
        expect(store.history, hasLength(3));
        expect(store.history.first.title, 'B2');
      },
    );

    test(
      'removeHistory drops one entry and persists; absent key is a no-op',
      () async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        // Add an extra entry so removing one leaves the list non-empty (and the
        // first-launch seed does not kick back in on reload).
        await store.putHistory(
          _entry(key: 'src|nodejs_jianpian|7', title: 'Extra'),
        );
        final before = store.history.length;
        const targetKey = 'src|nodejs_jianpian|7';

        await store.removeHistory(targetKey);
        expect(store.history, hasLength(before - 1));
        expect(store.history.any((e) => e.key == targetKey), isFalse);

        // Reload restores the deletion.
        final reloaded = await AppStore.load();
        expect(reloaded.history.any((e) => e.key == targetKey), isFalse);

        // Removing an unknown key leaves the list unchanged.
        await store.removeHistory('no-such-key');
        expect(store.history, hasLength(before - 1));
      },
    );

    test('clearing history does not re-seed demo data on reload', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.history, isNotEmpty); // demo seeded on first launch

      await store.clearHistory();
      expect(store.history, isEmpty);

      // The first-launch flag is now set, so an empty history stays empty.
      final reloaded = await AppStore.load();
      expect(reloaded.history, isEmpty);
    });

    test('resumePointFor returns the saved position and its total', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      // The demo history seeds 尚公主 at episodeIndex 38, positionMs 31840.
      const item = MediaItem(id: '575857', title: '尚公主');

      final resumed = store.resumePointFor(item, episodeIndex: 38);
      expect(resumed?.positionMs, 31840);
      // The total rides along: the player needs it to reject a position that
      // was recorded on a different cut.
      expect(resumed?.totalMs, 2905400);

      // A different episode has no saved position.
      expect(store.resumePointFor(item, episodeIndex: 0), isNull);

      // A different title has none either.
      expect(
        store.resumePointFor(
          const MediaItem(id: 'x', title: '不存在的剧'),
          episodeIndex: 38,
        ),
        isNull,
      );
    });

    test('resumePointFor skips a position watched to the end', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.putHistory(
        _entry(
          key: 'src|nodejs_jianpian|99',
          title: '看完了',
          episodeIndex: 1,
          positionMs: 100000,
          durationMs: 100000,
        ),
      );
      expect(
        store.resumePointFor(
          const MediaItem(id: '99', title: '看完了'),
          episodeIndex: 1,
        ),
        isNull,
      );
    });

    test('a row recorded during a pre-roll is not replayed as a position',
        () async {
      // The ad-polluted row: 5s into what the session thought was a 15s
      // stream. The store can only check the row against itself, so it hands
      // the pair over; the player, which learns the real 45-minute duration,
      // is what refuses it and starts from the head instead.
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.putHistory(
        _entry(
          key: 'src|nodejs_jianpian|98',
          title: '有贴片的片',
          episodeIndex: 0,
          positionMs: 5000,
          durationMs: 15000,
        ),
      );

      final point = store.resumePointFor(
        const MediaItem(id: '98', title: '有贴片的片'),
        episodeIndex: 0,
      );
      expect(point?.positionMs, 5000);
      expect(point?.totalMs, 15000);
      expect(
        resolveResume(point!, const Duration(minutes: 45)),
        isNull,
      );
    });

    test('recordPlayback upserts a history row with the saved position',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();

      // A series episode, on a real record carrying a site key.
      await store.recordPlayback(
        const MediaItem(
          id: '575857',
          title: '尚公主',
          siteKey: 'nodejs_jianpian',
          episodes: ['第1集', '第2集', '第3集'],
        ),
        episodeIndex: 1,
        positionMs: 45000,
        durationMs: 2700000,
        lineName: 'LZ线路',
      );

      final row = store.history.firstWhere((e) => e.vodId == '575857');
      expect(row.title, '尚公主');
      expect(row.episodeIndex, 1);
      expect(row.episode, '第2集');
      expect(row.positionMs, 45000);
      expect(row.durationMs, 2700000);
      expect(row.flag, 'LZ线路');
      expect(row.siteKey, 'nodejs_jianpian');

      // 续播 now resolves from the recorded row, total included.
      final resume = store.resumePointFor(
        const MediaItem(id: '575857', title: '尚公主'),
        episodeIndex: 1,
      );
      expect(resume?.positionMs, 45000);
      expect(resume?.totalMs, 2700000);
    });

    test('savePlaybackPrefs remembers the volume and speed', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.settings.playerVolume, 100);
      expect(store.settings.playerRate, 1.0);

      await store.savePlaybackPrefs(volume: 45, rate: 1.25);
      expect(store.settings.playerVolume, 45);
      expect(store.settings.playerRate, 1.25);

      // Survives a restart: the next episode opens the way this one ended.
      final reloaded = await AppStore.load();
      expect(reloaded.settings.playerVolume, 45);
      expect(reloaded.settings.playerRate, 1.25);
    });

    test('saveAspectFit and savePictureAdjust remember across a reload', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.aspectFit, 'fit');
      expect(store.pictureAdjust, PictureAdjust.none);

      await store.saveAspectFit('fitWidth');
      await store.savePictureAdjust(const PictureAdjust(brightness: -30));

      expect(store.aspectFit, 'fitWidth');
      expect(store.pictureAdjust.brightness, -30);

      final reloaded = await AppStore.load();
      expect(reloaded.aspectFit, 'fitWidth');
      expect(reloaded.pictureAdjust.brightness, -30);
    });

    test('playerInfoFields and miniProgress remember across a reload', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.playerInfoFields, isEmpty);
      expect(store.miniProgress, isFalse);

      await store.savePlayerInfoFields([
        PlayerInfoField.frameRate,
        PlayerInfoField.resolution,
      ]);
      await store.saveMiniProgress(true);

      expect(
        store.playerInfoFields,
        [PlayerInfoField.frameRate, PlayerInfoField.resolution],
      );
      expect(store.miniProgress, isTrue);

      final reloaded = await AppStore.load();
      expect(
        reloaded.playerInfoFields,
        [PlayerInfoField.frameRate, PlayerInfoField.resolution],
      );
      expect(reloaded.miniProgress, isTrue);
    });

    test('track picks are remembered per line and survive a reload', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.trackPrefsFor('575857|LZ线路').isEmpty, isTrue);

      await store.saveTrackPrefs(
        '575857|LZ线路',
        const TrackPrefs(audio: '2', subtitle: 'no'),
      );
      // Another line is a different memory, not a shared one.
      expect(store.trackPrefsFor('575857|快线').isEmpty, isTrue);

      final pick = store.trackPrefsFor('575857|LZ线路');
      expect(pick.audio, '2');
      expect(pick.subtitle, 'no');
      expect(pick.video, isNull);

      final reloaded = await AppStore.load();
      expect(reloaded.trackPrefsFor('575857|LZ线路').audio, '2');
      expect(reloaded.trackPrefsFor('575857|LZ线路').subtitle, 'no');
      expect(reloaded.trackPrefsFor('575857|快线').isEmpty, isTrue);
    });

    test('clearing every pick removes the entry instead of storing nulls', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.saveTrackPrefs(
        'x|线路',
        const TrackPrefs(audio: '2'),
      );
      await store.saveTrackPrefs('x|线路', TrackPrefs.empty);

      expect(store.settings.trackPrefs.containsKey('x|线路'), isFalse);
      expect(store.trackPrefsFor('x|线路').isEmpty, isTrue);
    });

    test('an empty key is ignored rather than written under ""', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.saveTrackPrefs('', const TrackPrefs(audio: '1'));
      expect(store.settings.trackPrefs, isEmpty);
    });

    test('the count the settings page shows matches what is stored', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.trackPrefCount, 0);

      await store.saveTrackPrefs('a|线路', const TrackPrefs(audio: '2'));
      await store.saveTrackPrefs('b|线路', const TrackPrefs(subtitle: 'no'));
      expect(store.trackPrefCount, 2);

      // Rewriting the same line is not a new entry.
      await store.saveTrackPrefs('a|线路', const TrackPrefs(audio: '3'));
      expect(store.trackPrefCount, 2);
    });

    test('clearing all track picks leaves every line on the player default', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.saveTrackPrefs('a|线路', const TrackPrefs(audio: '2'));
      await store.saveTrackPrefs('b|线路', const TrackPrefs(subtitle: 'no'));

      await store.clearTrackPrefs();
      expect(store.trackPrefCount, 0);
      expect(store.trackPrefsFor('a|线路').isEmpty, isTrue);
      expect(store.trackPrefsFor('b|线路').isEmpty, isTrue);

      // The clear is persisted, not just an in-memory edit.
      final reloaded = await AppStore.load();
      expect(reloaded.trackPrefCount, 0);
    });

    test('外挂字幕记在这集上，文件还在才交回去', () async {
      SharedPreferences.setMockInitialValues({});
      final dir = Directory.systemTemp.createTempSync('lcb-store-subs');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}${Platform.pathSeparator}01.ass')
        ..writeAsStringSync('x');

      final store = await AppStore.load();
      expect(store.externalSubtitleFor('777|ep0'), isNull);

      await store.saveExternalSubtitle('777|ep0', file.path);
      expect(store.externalSubtitleFor('777|ep0'), file.path);
      expect(store.externalSubtitleCount, 1);

      // 另一集不受影响。
      expect(store.externalSubtitleFor('777|ep1'), isNull);

      // 存进去了，重新加载还在。
      final reloaded = await AppStore.load();
      expect(reloaded.externalSubtitleFor('777|ep0'), file.path);

      // 文件被删掉：记忆还在，但不再交给播放页，也不计入条数。
      file.deleteSync();
      expect(store.externalSubtitleFor('777|ep0'), isNull);
      expect(store.externalSubtitleCount, 0);
      expect(store.settings.externalSubtitles.containsKey('777|ep0'), isTrue);
    });

    test('取消外挂字幕就把那一集的记忆删掉，不动别的集', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.saveExternalSubtitle('a|ep0', '/no/such/a.srt');
      await store.saveExternalSubtitle('b|ep0', '/no/such/b.srt');
      await store.saveExternalSubtitle('a|ep0', null);

      expect(store.settings.externalSubtitles.containsKey('a|ep0'), isFalse);
      expect(store.settings.externalSubtitles['b|ep0'], '/no/such/b.srt');
      // 空键不写。
      await store.saveExternalSubtitle('', '/x.srt');
      expect(store.settings.externalSubtitles.length, 1);
    });

    test('resume survives a reload with its total intact', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.recordPlayback(
        const MediaItem(id: '777', title: '跨重启'),
        episodeIndex: null,
        positionMs: 90000,
        durationMs: 2400000,
        lineName: '',
      );

      final reloaded = await AppStore.load();
      final point = reloaded.resumePointFor(
        const MediaItem(id: '777', title: '跨重启'),
      );
      expect(point?.positionMs, 90000);
      expect(point?.totalMs, 2400000);
    });

    test('recordPlayback labels a film with its own title', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();

      await store.recordPlayback(
        const MediaItem(id: '575252', title: '欢迎来龙餐馆'),
        episodeIndex: null, // film
        positionMs: 120000,
        durationMs: 5400000,
        lineName: '',
      );

      final row = store.history.firstWhere((e) => e.vodId == '575252');
      expect(row.episode, '欢迎来龙餐馆');
      expect(row.episodeIndex, 0);
      expect(row.flag, isNull);
    });

    test('HistoryEntry round-trips the cross-source locators', () {
      // The original stores sourceUrl/sourceType/sourceName next to each row so
      // a title can be resumed after the active source changes.
      const entry = HistoryEntry(
        key: 'src|nodejs_jianpian|575857',
        sourceId: 'src',
        title: '尚公主',
        poster: '',
        episode: '第39集',
        episodeIndex: 38,
        positionMs: 31840,
        durationMs: 2905400,
        updatedAt: 1794472323204,
        siteKey: 'nodejs_jianpian',
        vodId: '575857',
        flag: 'LZ线路',
        sourceName: '豆儿猫源',
        sourceUrl: 'https://example.com/douer/index.js.md5',
        sourceType: 'tvbox',
      );

      final back = HistoryEntry.fromJson(entry.toJson());
      expect(back.sourceUrl, 'https://example.com/douer/index.js.md5');
      expect(back.sourceType, 'tvbox');
      expect(back.sourceName, '豆儿猫源');
      expect(back.flag, 'LZ线路');
    });

    test('HistoryEntry survives rows written before the locators existed', () {
      // Older writes have no sourceUrl/sourceType: they must not throw.
      final legacy = {
        'key': 'src|site|1',
        'sourceId': 'src',
        'title': '尚公主',
        'poster': '',
        'episode': '第1集',
        'episodeIndex': 0,
        'positionMs': 0,
        'durationMs': 0,
        'updatedAt': 0,
        'payload': <String, dynamic>{},
      };
      final entry = HistoryEntry.fromJson(legacy);
      expect(entry.sourceUrl, isNull);
      expect(entry.sourceType, isNull);
    });

    // -----------------------------------------------------------------------
    // Sources -> sites: the junction every page reads from
    // -----------------------------------------------------------------------

    test('the home site resolves to the name the header shows', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();

      // `homeSite` mirrors the original's field, and the name comes from the
      // config rather than a literal in the header.
      expect(store.sources.first.homeSite, 'nodejs_jianpian');
      expect(store.homeSite?.key, 'nodejs_jianpian');
      expect(store.homeSite?.name, '「直」荐片');

      // Cards carry their own key now that they come from the source, so the
      // store only has to resolve one to a display name.
      expect(store.siteNameOfKey('nodejs_jianpian'), '「直」荐片');
      expect(store.siteNameOfKey('gone', fallback: '某站'), '某站');

      // The fixture rails are off at runtime: nothing here invents content.
      expect(store.heroItems, isEmpty);
      expect(store.homeSections, isEmpty);
    });

    test('直播源检测时真的去拉列表、数频道并写回', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) {
        request.response
          ..statusCode = 200
          ..headers.contentType = ContentType.text
          ..write(
            '#EXTM3U\n#EXTINF:-1,A\nhttp://a/1.m3u8\n'
            '#EXTINF:-1,B\nhttp://b/1.m3u8\n',
          );
        request.response.close();
      });

      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final id = await store.addSource(
        SourceInfo(
          id: 'live-1',
          type: 'live',
          name: '自家 IPTV',
          url: 'http://127.0.0.1:${server.port}/list.m3u',
        ),
      );

      final report = await store.probeLiveSource(
        store.sources.firstWhere((source) => source.id == id),
      );

      expect(report.ok, isTrue);
      expect(report.showCount, 2);

      final source = store.sources.firstWhere((source) => source.id == id);
      expect(source.channelCount, 2);
      expect(source.latencyMs, greaterThan(0));

      // 持久化：频道数是卡片要显示的，重载后还得在。
      final reloaded = await AppStore.load();
      expect(
        reloaded.sources.firstWhere((source) => source.id == id).channelCount,
        2,
      );
    });

    test('reorderSources 按给定顺序重排，没提到的保持原序排在后面', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final seed = store.sources.first.id;
      await store.addSource(
        const SourceInfo(id: 'a', type: 'tvbox', name: 'A', url: ''),
      );
      await store.addSource(
        const SourceInfo(id: 'b', type: 'tvbox', name: 'B', url: ''),
      );

      await store.reorderSources(['b', seed]);

      // b 提到最前，seed 排第二，没提到的 a 落在最后而不是消失。
      expect(store.sources.map((source) => source.id).toList(), [
        'b',
        seed,
        'a',
      ]);

      // 持久化：重载后顺序还在。
      final reloaded = await AppStore.load();
      expect(reloaded.sources.map((source) => source.id).toList(), [
        'b',
        seed,
        'a',
      ]);
    });

    test('换的图标写进源里，清空就回到类型图标', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final id = store.sources.first.id;

      await store.setSourceIcon(id, 'line_cat');
      expect(store.sources.first.iconId, 'line_cat');

      final reloaded = await AppStore.load();
      expect(reloaded.sources.first.iconId, 'line_cat');

      await reloaded.setSourceIcon(id, '');
      expect(reloaded.sources.first.iconId, '');
    });

    test('分组名写进源里，留空就退回按类型分组', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final id = store.sources.first.id;

      await store.setSourceGroup(id, '我的常用');
      expect(store.sources.first.groupName, '我的常用');

      // 持久化：重新加载还能读回来，不是内存里的临时值。
      final reloaded = await AppStore.load();
      expect(reloaded.sources.first.groupName, '我的常用');

      // 留空（含空白）＝移出分组。
      await reloaded.setSourceGroup(id, '   ');
      expect(reloaded.sources.first.groupName, '');
    });

    test('单文件脚本源的站点也是有名有姓的首页站点', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      // `main.py` 自己就是一个站点：source.sites 是空的，但首页确实有一个
      // 站点在答，顶栏不能写成「全部站点」。
      final id = await store.addSource(
        const SourceInfo(
          id: 'py-single',
          type: 'py',
          name: '单文件源',
          url: r'D://sources//main.py',
        ),
      );
      await store.selectSource(id);

      expect(store.homeSite?.key, 'py-single');
      expect(store.homeSite?.name, '单文件源');
      expect(store.siteNameOfKey('py-single'), '单文件源');
    });

    test('a disabled home site falls back to the first enabled one', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final id = store.sources.first.id;

      await store.toggleSite(id, 'nodejs_jianpian');
      expect(store.homeSite?.key, 'nodejs_duoduo');

      // Picking another site persists and reaches the cards.
      await store.selectHomeSite('nodejs_jianpian');
      expect(
        store.homeSite?.key,
        'nodejs_duoduo',
        reason: 'homeSite still points at a silenced site',
      );

      await store.toggleSite(id, 'nodejs_jianpian');
      await store.selectHomeSite('nodejs_guazi');
      final reloaded = await AppStore.load();
      expect(reloaded.sources.first.homeSite, 'nodejs_guazi');
      expect(reloaded.homeSite?.name, '「直」瓜子');
    });

    test('history resolves its site key to a display name', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();

      // A real site key resolves to that site's own name from the source.
      final name = store.siteNameOf(
        'sample-source',
        'nodejs_duoduo',
        fallback: '示例源',
      );
      expect(name, '「盘」多多');
      // Unknown key / unknown source keep the fallback instead of a raw key.
      expect(
        store.siteNameOf('sample-source', 'gone', fallback: '示例源'),
        '示例源',
      );
      expect(
        store.siteNameOf('no-such-source', 'nodejs_duoduo', fallback: '源'),
        '源',
      );
    });

    test(
      'the seeded source carries the 59 sites its config declares',
      () async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();

        expect(store.sources.first.sites, hasLength(59));
        expect(store.activeSites, hasLength(59));
        // The bundle's first meta block, not a made-up name.
        expect(store.activeSites.first.name, '「盘」多多');
        expect(store.activeSites.first.key, 'nodejs_duoduo');
        // The site the original's history rows point at has to be in there.
        expect(
          store.activeSites.any((site) => site.key == 'nodejs_jianpian'),
          isTrue,
        );
        expect(store.sitesForSelection(null), hasLength(59));
      },
    );

    test('silencing a site drops it from the fan-out and persists', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final id = store.sources.first.id;

      await store.toggleSite(id, 'nodejs_wanou');
      expect(store.activeSites, hasLength(58));
      expect(
        store.activeSites.any((site) => site.key == 'nodejs_wanou'),
        isFalse,
      );
      // What search actually fans out over shrinks with it.
      expect(store.sitesForSelection(null), hasLength(58));

      final reloaded = await AppStore.load();
      expect(reloaded.activeSites, hasLength(58));

      await reloaded.toggleSite(id, 'nodejs_wanou');
      expect(reloaded.activeSites, hasLength(59));
    });

    test('a pasted source joins the fan-out and leaves when deleted', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();

      final id = await store.addSource(
        const SourceInfo(
          id: 'pasted-1',
          type: 'tvbox',
          name: '粘贴的源',
          url: '',
          sites: [SiteInfo(key: 'p1', name: '我自己的站')],
        ),
      );
      expect(id, 'pasted-1');
      // With every source selected both configs contribute.
      expect(store.sitesForSelection(null), hasLength(60));
      expect(store.sitesForSelection({'pasted-1'}).single.name, '我自己的站');

      await store.removeSource('pasted-1');
      expect(store.sitesForSelection(null), hasLength(59));
      expect(store.sources.any((source) => source.id == 'pasted-1'), isFalse);
    });

    test('deleting the active source falls back to the next one', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.addSource(
        const SourceInfo(id: 'b', type: 'tvbox', name: 'B', url: ''),
      );
      await store.selectSource('b');
      expect(store.currentSourceId, 'b');

      await store.removeSource('b');
      expect(store.sources.any((source) => source.id == 'b'), isFalse);
      expect(store.currentSourceId, store.sources.first.id);
    });

    test('SourceInfo round-trips sites and tolerates sources without any', () {
      const source = SourceInfo(
        id: 's',
        type: 'tvbox',
        name: '源',
        url: '',
        sites: [SiteInfo(key: 'a', name: '甲', type: '3', api: 'x')],
      );
      final back = SourceInfo.fromJson(source.toJson());
      expect(back.sites, hasLength(1));
      expect(back.sites.single.name, '甲');
      expect(back.sites.single.api, 'x');
      expect(back.sites.single.enabled, isTrue);

      // A source written before sites existed has no `sites` key at all.
      final legacy = SourceInfo.fromJson({
        'id': 'old',
        'type': 'tvbox',
        'name': '老源',
        'url': 'u',
      });
      expect(legacy.sites, isEmpty);
      expect(legacy.searchableSites, isEmpty);
    });

    test('replaceSites swaps the list but keeps the other fields', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final before = store.sources.first;

      await store.replaceSites(before.id, const [
        SiteInfo(key: 'x', name: '新站'),
      ]);
      final after = store.sources.first;
      expect(after.sites.single.name, '新站');
      expect(after.name, before.name);
      expect(after.url, before.url);
      expect(after.movieCount, before.movieCount);
    });

    test('upgrade drops the old bundled source but keeps user-added ones', () async {
      // Old installs persisted the seeded subscription by its fixed id. The
      // shell must remove exactly that row, and never touch a source the user
      // added himself -- even when both are in storage together.
      AppStore.seedSampleSource = false;
      addTearDown(() => AppStore.seedSampleSource = true);
      SharedPreferences.setMockInitialValues({
        'seeded': true,
        'sources': jsonEncode([
          {
            'id': '1794457036493149',
            'type': 'cat',
            'name': '内置订阅',
            'url': 'https://example.com/douer/index.js.md5',
            'sites': [
              {'key': 'nodejs_duoduo', 'name': '「盘」多多', 'type': '3'},
            ],
          },
          {
            'id': 'mine',
            'type': 'tvbox',
            'name': '我加的源',
            'url': 'https://example.com/config.json',
            'sites': [
              {'key': 'my-own', 'name': '我加的站', 'type': '3'},
            ],
          },
        ]),
        'current': jsonEncode('1794457036493149'),
      });

      final store = await AppStore.load();
      expect(store.sources, hasLength(1));
      expect(store.sources.first.id, 'mine');
      // Selection falls back to the surviving user source, not the removed id.
      expect(store.currentSourceId, 'mine');
      expect(store.activeSites.single.name, '我加的站');

      // The cleanup is one-shot and idempotent across relaunches.
      final reloaded = await AppStore.load();
      expect(reloaded.sources, hasLength(1));
      expect(reloaded.sources.first.id, 'mine');
    });

    test('用户自行添加豆儿猫源后，加源/选中/spider 识别全链路正常', () async {
      // 壳应用不预置任何源，但用户自己加的同形态订阅必须完全可用：
      // 这是「移除内置源不等于移除源支持」的直接反证。
      AppStore.seedSampleSource = false;
      addTearDown(() => AppStore.seedSampleSource = true);
      SharedPreferences.setMockInitialValues({});

      final store = await AppStore.load();
      expect(store.sources, isEmpty, reason: '首启壳应用无内置源');

      const url = 'https://example.com/douer/index.js.md5';
      final id = await store.addSource(
        const SourceInfo(
          id: 'user-douer',
          type: 'cat',
          name: '豆儿猫源',
          url: url,
        ),
      );
      expect(id, 'user-douer');
      expect(store.sources, hasLength(1));
      expect(store.sources.first.name, '豆儿猫源');

      // 用户选中后即成为当前源，且按 md5 地址被识别成 spider 首页源
      // （hasSpiderHome 与内置源时代用的是同一条判定路径）。
      await store.selectSource(id);
      expect(store.currentSourceId, id);
      expect(store.currentSource?.url, url);
      expect(isCatBundleAddress(store.currentSource!.url), isTrue);
      expect(store.hasSpiderHome, isTrue,
          reason: '用户加的豆儿猫源仍应驱动首页 spider 列表');

      // 持久化后重载能力不丢；一次性内置源清理也不会误删它。
      final reloaded = await AppStore.load();
      expect(reloaded.sources, hasLength(1));
      expect(reloaded.sources.first.id, id);
      await reloaded.selectSource(id);
      expect(reloaded.hasSpiderHome, isTrue);
    });
  });

  group('AppStore — 本剧片头片尾', () {
    Future<AppStore> fresh() async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.updateSettings(
        store.settings.copyWith(introSkipMs: 90000, outroSkipMs: 60000),
      );
      return store;
    }

    test('没单独设过的剧用全局那一组', () async {
      final store = await fresh();
      final rule = store.skipRuleFor('三体');
      expect(rule.intro, const Duration(seconds: 90));
      expect(rule.outro, const Duration(seconds: 60));
      expect(store.settings.skipOverrides, isEmpty);
    });

    test('只改片头的那部剧，片尾还是全局的', () async {
      final store = await fresh();
      await store.setSkipOverride('三体', const SkipOverride(introMs: 15000));

      expect(store.skipRuleFor('三体').intro, const Duration(seconds: 15));
      expect(store.skipRuleFor('三体').outro, const Duration(seconds: 60));
      // 别的剧不受影响。
      expect(store.skipRuleFor('狂飙').intro, const Duration(seconds: 90));
      expect(store.settings.skipOverrides, hasLength(1));
    });

    test('单独设置能跨重启留住', () async {
      final store = await fresh();
      await store.setSkipOverride('三体', const SkipOverride(introMs: 15000));

      final reloaded = await AppStore.load();
      expect(reloaded.skipOverrideFor('三体').introMs, 15000);
      expect(reloaded.skipRuleFor('三体').intro, const Duration(seconds: 15));
    });

    test('明确设 0 能让一部剧不跳，而不是回到全局', () async {
      final store = await fresh();
      await store.setSkipOverride('三体', const SkipOverride(introMs: 0));
      expect(store.skipRuleFor('三体').intro, Duration.zero);
      expect(store.skipRuleFor('三体').outro, const Duration(seconds: 60));
    });

    test('总开关关掉时本剧设置也不能绕过', () async {
      final store = await fresh();
      await store.setSkipOverride('三体', const SkipOverride(introMs: 15000));
      await store.updateSettings(
        store.settings.copyWith(skipIntroOutro: false),
      );

      expect(store.skipRuleFor('三体'), SkipRule.none);
      // 关掉不等于删掉：再打开还是原来那组。
      expect(store.settings.skipOverrides, hasLength(1));
      await store.updateSettings(store.settings.copyWith(skipIntroOutro: true));
      expect(store.skipRuleFor('三体').intro, const Duration(seconds: 15));
    });

    test('清除本剧设置会整条删掉，不留空壳', () async {
      final store = await fresh();
      await store.setSkipOverride('三体', const SkipOverride(introMs: 15000));
      await store.setSkipOverride('狂飙', const SkipOverride(outroMs: 30000));
      expect(store.settings.skipOverrides, hasLength(2));

      await store.setSkipOverride('三体', SkipOverride.none);
      expect(store.settings.skipOverrides, hasLength(1));
      expect(store.skipRuleFor('三体').intro, const Duration(seconds: 90));
      expect(store.skipRuleFor('狂飙').outro, const Duration(seconds: 30));
    });

    test('作品名前后的空格不算另一部剧', () async {
      final store = await fresh();
      await store.setSkipOverride(' 三体 ', const SkipOverride(introMs: 15000));
      expect(store.skipOverrideFor('三体').introMs, 15000);
      expect(store.settings.skipOverrides, hasLength(1));
    });
  });

  group('danmaku sources', () {
    Future<AppStore> fresh() async {
      SharedPreferences.setMockInitialValues({});
      return AppStore.load();
    }

    test('the builtin is always first, even with nothing configured', () async {
      final store = await fresh();
      final sources = store.danmakuSources;
      expect(sources, hasLength(1));
      expect(sources.single.isBuiltin, isTrue);
      expect(store.customDanmakuSourceCount, 0);
      // 内置源没有凭据时是"无需签名"的状态，不是错误。
      expect(sources.single.hasCredentials, isFalse);
    });

    test('a custom source is stored, listed after the builtin, and reread',
        () async {
      final store = await fresh();
      const mine = DanmakuSource(
        id: 'mine',
        name: '自建',
        baseUrl: 'https://danmaku.example.com',
        appId: 'id',
        appSecret: 'sec',
      );
      await store.saveDanmakuSource(mine);

      expect(store.customDanmakuSourceCount, 1);
      expect(store.danmakuSources.map((s) => s.id), ['dandanplay', 'mine']);
      expect(store.danmakuSources.last.hasCredentials, isTrue);

      // 重新加载：写进去的 JSON 能被读回来。
      final reloaded = await AppStore.load();
      expect(reloaded.danmakuSources.last.baseUrl, mine.baseUrl);
      expect(reloaded.danmakuSources.last.appSecret, 'sec');
    });

    test('saving the same id twice replaces rather than duplicates', () async {
      final store = await fresh();
      const first = DanmakuSource(id: 'x', name: 'A', baseUrl: 'https://a');
      await store.saveDanmakuSource(first);
      await store.saveDanmakuSource(first.copyWith(name: 'B'));
      expect(store.customDanmakuSourceCount, 1);
      expect(store.danmakuSources.last.name, 'B');
    });

    test('editing the builtin keeps its id, so credentials apply', () async {
      final store = await fresh();
      await store.saveDanmakuSource(
        DanmakuSource.builtin.copyWith(appId: 'a', appSecret: 'b'),
      );
      final builtin = store.danmakuSources.first;
      expect(builtin.isBuiltin, isTrue);
      expect(builtin.hasCredentials, isTrue);
      expect(store.danmakuSources, hasLength(1));
    });

    test('the builtin cannot be deleted, a custom one can', () async {
      final store = await fresh();
      await store.saveDanmakuSource(
        const DanmakuSource(id: 'x', name: 'A', baseUrl: 'https://a'),
      );
      await store.removeDanmakuSource(DanmakuSource.builtin.id);
      expect(store.danmakuSources, hasLength(2));
      await store.removeDanmakuSource('x');
      expect(store.danmakuSources, hasLength(1));
      expect(store.customDanmakuSourceCount, 0);
    });

    test('a broken entry in the JSON does not break the list', () async {
      SharedPreferences.setMockInitialValues({
        'flutter.settings': jsonEncode({
          'danmakuSources': [
            {'id': 'ok', 'name': 'ok', 'baseUrl': 'https://a'},
            {'id': 'no-name'},
            'nonsense',
          ],
        }),
      });
      final store = await AppStore.load();
      expect(store.danmakuSources.map((s) => s.id), ['dandanplay', 'ok']);
    });
  });

  group('我的界面 tab order', () {
    test('reorder permutes the order, persists and survives reload', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.mineTabOrder, [0, 1, 2]);

      // Move 追剧 (index 2) to the front.
      await store.reorderMineTab(2, 0);
      expect(store.mineTabOrder, [2, 0, 1]);

      final reloaded = await AppStore.load();
      expect(reloaded.mineTabOrder, [2, 0, 1]);
    });

    test('out-of-range and no-op reorders are ignored', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.reorderMineTab(0, 0);
      await store.reorderMineTab(-1, 2);
      await store.reorderMineTab(0, 9);
      expect(store.mineTabOrder, [0, 1, 2]);
    });
  });
}
