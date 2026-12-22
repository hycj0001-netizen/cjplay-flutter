import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/nav.dart' show lcbNavEntryHideKey;
import '../core/search_state.dart';
import '../models/models.dart';
import 'background_images.dart';
import 'cms_source.dart';
import 'config_fetcher.dart';
import 'custom_fonts.dart';
import 'danmaku/danmaku_api.dart';
import 'danmaku/source_danmaku.dart';
import 'demo_data.dart' as demo;
import 'emby_client.dart';
import 'live_catalogue.dart';
import 'live_split.dart';
import 'local_script_store.dart'
    show
        androidDataRootFromSystemTemp,
        appDataDirectory,
        legacyAndroidDataRootFromSystemTemp,
        stageLocalScript;
import 'site_parser.dart' show LiveEntry;
import 'source_catalogue.dart';
import 'source_import.dart' show countLiveChannels;
import 'source_probe.dart';
import 'site_probe.dart';
import 'detail_cache.dart';
import 'home_feed_cache.dart';
import 'media_mount.dart';
import 'picture.dart';
import 'play_target.dart';
import 'short_drama_follow.dart';
import 'player_info.dart';
import 'skip_rule.dart';
import 'script_runtime.dart';
import 'spider_client.dart' show SpiderClass, SpiderHome, SpiderList;
import 'tvbox_catalogue.dart';
import 'tvbox_source.dart';
import 'webdav_client.dart';
import 'spider_session.dart';
import 'track_choice.dart';
import 'video_codec_guard.dart';
import 'widgets/widget_models.dart';
import 'widgets/widget_runtime.dart';

/// Test seam for building a CMS client. The real one opens HTTP sockets, which
/// widget tests cannot do, so a fake client can be substituted for store-level
/// routing tests without changing the source record.
typedef CmsClientBuilder = CmsSource Function(SiteInfo site);

/// Test seam for a single site's availability check. The real one opens HTTP
/// sockets or boots a spider, neither of which a widget test can do.
typedef SiteProbeFn = Future<SiteProbeReport> Function(
  SourceInfo source,
  SiteInfo site,
);

/// Application-wide persistent state: watch history, favourites (in their own
/// store, matching the original's `flutter.favorites` + `flutter.favoriteFolders`),
/// the source list and the active source. The on-disk format mirrors the
/// original's `shared_preferences` keys so behaviour stays comparable.
class AppStore extends ChangeNotifier {
  AppStore._(
    this._prefs,
    this._history,
    this._favorites,
    this._favoriteFolders,
    this._sources,
    this._current,
    this._settings,
    this._followAccounts,
    this._follows,
    this._shortDramaFollows,
    FollowPlatform selectedFollowPlatform,
    List<CodecCompatEntry> codecCompat, {
    Set<String>? codecNoticePending,
  })  : _selectedFollowPlatform = selectedFollowPlatform,
        _codecCompat = codecCompat,
        _codecNoticePending = codecNoticePending ?? const <String>{} {
    // Cold start restores last session's real home rails so the first frame is
    // filled before any source asks for a fresh (slow) answer.
    homeFeed.bind(_prefs);
  }

  final SharedPreferences _prefs;

  final List<HistoryEntry> _history;
  final List<FavoriteEntry> _favorites;
  final List<FavoriteFolder> _favoriteFolders;
  final List<FollowAccount> _followAccounts;
  final List<FollowEntry> _follows;
  final List<ShortDramaFollow> _shortDramaFollows;

  /// 直出硬解曾让应用异常退出的视频。只存本机，不进备份：它是设备解码器
  /// 的结论，换设备不该继承。
  List<CodecCompatEntry> _codecCompat;

  /// 本次启动刚从异常退出里恢复、需要提示一次的视频 key。只在进程内存里，
  /// 消费掉就不再提示——兼容名单是持久的，但「上次异常退出」只发生一次，
  /// 不能让同一条视频每次进播放页都弹同一句提示。
  final Set<String> _codecNoticePending;

  /// 本机字体索引，首次访问时从 prefs 读。可变字段避免改动构造签名，
  /// 让现有大量 `AppStore.load()` 测试不受影响。
  List<CustomFont>? _customFonts;

  /// 1.1.9 自定义背景配置（两张图 + 遮挡/模糊），独立 prefs key，不进备份。
  BackgroundConfig? _backgroundConfig;

  /// 搜索页「搜索历史」词条，最近的排最前。和字体索引一样懒加载，
  /// 避免在构造签名里加参数影响现有测试。
  List<String>? _searchHistory;

  /// 进播放时写 active 标记的 future。正常退出必须排在它后面清，否则快速
  /// 进出时清除先落盘、写入后落盘，会留下一个假的异常退出记录。
  Future<void>? _playbackActiveWrite;

  /// 用户选中的追更平台（从 prefs 读，不进 AppSettings/备份）。
  FollowPlatform _selectedFollowPlatform = FollowPlatform.none;

  final List<SourceInfo> _sources;
  String? _current;
  AppSettings _settings;

  /// The catvod (猫源) runtime, wired up lazily on first use. Null when the
  /// app has no `js`-type source or the runtime paths were never configured --
  /// in which case nothing can answer a spider request, and the pages say so
  /// rather than filling in fixtures.
  SpiderSession? spider;

  /// The TVBox script runtimes (Python and js), also wired up lazily. Null when
  /// neither binary is present -- the same rule as [spider]: no runtime, no
  /// answer, and the pages say so.
  ScriptSources? scripts;

  /// CapyPlayer / Forward 组件宿主。跟 spider/scripts 一样懒装配，缺 node.exe
  /// 时为 null，组件数据源会明说运行环境没起来。
  WidgetRuntimeApi? widgets;

  /// Test seam: when set, [searchRealStream] answers from here instead of the
  /// cat host. The search page is worth exercising without node.exe, and a stub
  /// is the only way to do that -- a real session needs the runtime on disk.
  @visibleForTesting
  Stream<SpiderSearchSite>? Function(String keyword, {bool strict})? searchStub;

  /// Test seam: when set, [detailReal] answers from here instead of the cat
  /// host. Same reason as [searchStub]: the detail page's behaviour with a real
  /// record is worth covering without node.exe on the test machine.
  @visibleForTesting
  Future<MediaItem?> Function(MediaItem item)? detailStub;

  /// Test seam: when set, [liveCatalogue] reads the list from here instead of
  /// opening a socket. The widget test binding mocks HttpClient, so a fake
  /// answer is the only way to cover the live source's home rails.
  @visibleForTesting
  LiveTextFetcher? liveTextStub;

  /// Test seam: when set, [cmsCatalogue] gets its rails from here instead of
  /// opening HTTP sockets. A CMS source can be exercised end-to-end in a
  /// widget test without a live interface.
  @visibleForTesting
  Future<CatalogueFeed?> Function(SiteInfo site)? cmsCatalogueStub;

  /// Test seam: substitutes a fake [CmsSource] for the HTTP-backed one, so the
  /// store's detail / play / search routing can be exercised without sockets.
  @visibleForTesting
  CmsClientBuilder? cmsClientBuilder;

  /// Test seam for [probeSite]. No source record is changed by the check
  /// itself; turning a failed site off is the caller's decision.
  @visibleForTesting
  SiteProbeFn? siteProbeStub;

  CmsSource _cmsClient(SiteInfo site) =>
      cmsClientBuilder?.call(site) ?? CmsSource(site);

  /// 首页片单的上一次答案，按「源 + 站点」分开存。切回首页时先用它铺满，
  /// 再在后台重取一次（原版 `services/home_cache.dart` 的那条）。
  ///
  /// 它挂在 store 上而不是做成全局单例：每次 `AppStore.load()` 都是一份新的，
  /// 测试之间不会互相喂片单。
  final HomeFeedCache homeFeed = HomeFeedCache();

  /// The in-progress lazy home feed for the script source+site currently on
  /// screen. Holds the category list and cursor so scrolling to the bottom
  /// continues where the first paint stopped. Dropped whenever the source or
  /// site changes, the same events that invalidate [homeFeed].
  TvBoxCatalogue? _scriptFeed;
  String? _scriptFeedKey;

  /// 详情页剧集列表的上一次成功答案。跟 [homeFeed] 一样挂在 store 上，
  /// 每次 AppStore.load() 都是新实例，测试之间不会互相喂详情。
  final DetailCache detailCache = DetailCache();

  /// Active tab inside 我的 (0 = 历史, 1 = 收藏, 2 = 追剧). Kept here so the
  /// header tabs and the body stay in sync without threading a controller.
  int mineTab = 0;

  /// 历史页头「网格」按钮：切到海报网格，列表仍是默认视图。
  bool historyGrid = false;

  void toggleHistoryView() {
    historyGrid = !historyGrid;
    notifyListeners();
  }

  /// Selected favourite folder; null = "全部". Persisted so the filter survives
  /// navigation.
  String? favoriteFolderId;

  // shared_preferences (Windows/Linux) auto-prefixes every key with "flutter.",
  // so these bare keys land at `flutter.history`, `flutter.favorites`, etc. —
  // exactly matching the original's shared_preferences.json layout.
  static const _kHistory = 'history';
  /// 搜索页「搜索历史」胶囊词。1.1.9 明文 `searchHistory` / `init:searchHistory`
  /// / `clearSearchHistory`，与观看历史 `history` 是两回事，独立存放。
  static const _kSearchHistory = 'searchHistory';
  static const _kFavorites = 'favorites';
  static const _kFavoriteFolders = 'favoriteFolders';
  // 追更账号 token 与列表独立存放，不进备份（和 tmdbApiKey 一样的敏感数据）。
  static const _kFollowAccounts = 'followAccounts';
  static const _kFollows = 'follows';
  static const _kFollowPlatform = 'followPlatform';
  /// 原资源短剧追更快照。与云预约凭据无关，记录只含公开的站点/资源 id。
  static const _kShortDramaFollows = 'shortDramaFollows';
  /// 播放中 active 标记：正常退出清掉，下次启动还在就是异常退出。
  static const _kPlaybackActive = 'playbackActive';
  static const _kCodecCompat = 'codecCompatVideos';
  /// 本机导入的字体索引。字体文件只在磁盘，索引也不进备份（原版明文）。
  static const _kCustomFonts = 'customFonts';
  static const _kCustomBackground = 'customBackground';
  static const _kSources = 'sources';
  static const _kCurrent = 'current';
  static const _kSettings = 'settings';
  static const _kSeeded = 'seeded';

  /// Set once the fixture rows left behind by earlier builds are gone.
  static const _kPurgedFixtures = 'purgedFixtureRows';

  /// Set once local py/js files still pointing at their original folder (e.g.
  /// the Desktop) have been copied into the app's data directory. Without the
  /// marker the copy would be re-attempted on every launch.
  static const _kLocalScriptsStaged = 'localScriptsStaged';

  /// 数据根迁移标记。上一版把数据放到了 `files/lcb_data`，并且已经置位过
  /// `androidDataRootMigrated`；这次统一到 appDataDirectory() 必须换新 key，
  /// 否则那些设备不会再迁一次，py/js 源会留在没人读的中间目录。
  ///
  /// 旧 key 不再读写：它记录的是另一件事（`code_cache` → `files/lcb_data`），
  /// 置位与否都说明不了这次搬家做过没有。它已置位的设备照样要迁，见
  /// test/android_data_root_test.dart 里那条「旧 key 已置位仍要迁」的用例。
  static const _kAppDataDirectoryMigrated = 'appDataDirectoryMigrated';

  /// Earlier builds shipped `danmakuEnabled = true`, so real installs persisted
  /// a true the code-level default can no longer undo (fromJson only falls back
  /// when the key is missing). Flip that stored value off exactly once; after
  /// this the user's own choice, on or off, is left alone.
  static const _kDanmakuDefaultOff = 'danmakuDefaultOff';

  /// Whether a first launch starts with a sample history row and favourite.
  ///
  /// Defaults to [demo.lcbSeedSampleUserData] (off). Tests that need rows to
  /// exercise the 历史 and 收藏 pages flip it in `setUpAll`, which keeps the
  /// fixtures out of the app while leaving the pages covered.
  @visibleForTesting
  static bool seedSampleUserData = demo.lcbSeedSampleUserData;

  /// Test seam for where [stageLocalScript] copies local sources. Null in the
  /// app (the data directory); tests point it at a temp folder so migration
  /// tests never write into the real user data root.
  @visibleForTesting
  static Directory? localScriptDirOverride;

  /// Test-only seam: seed one neutral source so source-backed pages can be
  /// exercised. Always false in the app -- shipping a source is exactly what
  /// this shell must not do. The fixture has no real name, URL or site list.
  @visibleForTesting
  static bool seedSampleSource = false;

  // -------------------------------------------------------------------------
  // Load
  // -------------------------------------------------------------------------

  /// Loads persisted state. Call once before `runApp`.
  static Future<AppStore> load() async {
    final prefs = await SharedPreferences.getInstance();

    final history = _decodeList(
      prefs.getString(_kHistory),
      HistoryEntry.fromJson,
    );
    final favorites = _decodeList(
      prefs.getString(_kFavorites),
      FavoriteEntry.fromJson,
    );
    final folders = _decodeList(
      prefs.getString(_kFavoriteFolders),
      FavoriteFolder.fromJson,
    );
    final followAccounts = _decodeList(
      prefs.getString(_kFollowAccounts),
      FollowAccount.fromJson,
    );
    final follows = _decodeList(
      prefs.getString(_kFollows),
      FollowEntry.fromJson,
    );
    final shortDramaFollows = _decodeList(
      prefs.getString(_kShortDramaFollows),
      ShortDramaFollow.fromJson,
    );

    // 进播放写的 active 标记如果活到了下次启动，说明上次是异常退出：把这条
    // 视频记进兼容名单，然后无论如何都清掉标记，不能让它反复生效。
    var codecCompat = _decodeList(
      prefs.getString(_kCodecCompat),
      CodecCompatEntry.fromJson,
    );
    final activeRaw = prefs.getString(_kPlaybackActive);
    final codecNoticePending = <String>{};
    if (activeRaw != null && activeRaw.isNotEmpty) {
      try {
        final active = CodecCompatEntry.fromJson(_decodeMap(activeRaw));
        if (active.key.isNotEmpty) {
          codecCompat = VideoCodecGuard.markAbnormal(
            codecCompat,
            key: active.key,
            label: active.label.isEmpty ? active.key : active.label,
            at: active.at == 0
                ? DateTime.now().millisecondsSinceEpoch
                : active.at,
          );
          await prefs.setString(
            _kCodecCompat,
            jsonEncode(codecCompat.map((e) => e.toJson()).toList()),
          );
          // 这次启动是刚从异常退出恢复的，记下 key 供播放页提示一次。
          codecNoticePending.add(active.key);
        }
      } on Object {
        // 坏掉的历史标记直接丢弃，不能挡住启动。
        debugPrint('LcbCodecGuard: dropped malformed active marker');
      }
      await prefs.remove(_kPlaybackActive);
    }

    final selectedFollowPlatform =
        FollowPlatformX.fromStorage(prefs.getString(_kFollowPlatform));
    final sources = _decodeList(
      prefs.getString(_kSources),
      SourceInfo.fromJson,
    );

    // This is a shell: no source ships with the app. Earlier builds seeded one
    // subscription, so remove just that stored row on upgrade. Anything the
    // user added himself is left untouched.
    final bundledSourceRemoved = await _removeBundledSource(sources, prefs);
    // 猫源 used to be stored as `tvbox` and told apart only by its .md5 address.
    // Give those sources their true identity so the stored type matches what
    // the runtime actually does; every other source keeps its chosen type.
    final typesFixed = _migrateSourceTypes(sources);
    // Android 数据先在会被升级清空的 `code_cache`，上一版又挪到中间目录
    // `files/lcb_data`。两处都要 rescue 到统一的 appDataDirectory()，并在
    // 通用本地脚本迁移看到它们之前改写已存的路径。
    final androidRootMigrated = Platform.isAndroid
        ? await migrateAndroidDataRoots(
            sources: sources,
            prefs: prefs,
            legacyRoots: [
              // 先迁较新的中间目录，同名文件由它占坑；code_cache 里的更旧。
              androidDataRootFromSystemTemp(Directory.systemTemp.path),
              legacyAndroidDataRootFromSystemTemp(Directory.systemTemp.path),
            ],
            newRoot: appDataDirectory().path,
          )
        : false;
    // Older builds stored local py/js paths verbatim (e.g. a Desktop file) and
    // left `sites` empty, so the card said 待联网拉取 while the runtime quietly
    // synthesised a site. Copy such files into the data directory once and
    // write the site back; 检测/search/detail then read the same source record.
    final scriptsStaged = await _migrateLocalScripts(sources, prefs);
    // Live cards from a config used the config file name (tvbox) as their
    // group instead of the package name (小虎斑). Repair stored rows so they
    // join the same group as the VOD source without a re-import.
    final liveGroupsFixed = _migrateLiveGroupNames(sources);

    var current = prefs.getString(_kCurrent);
    if (current != null && current.length >= 2 && current.startsWith('"')) {
      current = jsonDecode(current) as String;
    }

    var settings = AppSettings.fromJson(
      _decodeMap(prefs.getString(_kSettings)),
    );

    // One-time repair for installs that persisted the old on-by-default value.
    // Only a stored `true` is flipped; a missing key already means off, and once
    // the marker is set the user's own on/off choice is never touched again.
    if (!(prefs.getBool(_kDanmakuDefaultOff) ?? false)) {
      if (settings.danmakuEnabled) {
        settings = settings.copyWith(danmakuEnabled: false);
        await prefs.setString(_kSettings, jsonEncode(settings.toJson()));
      }
      await prefs.setBool(_kDanmakuDefaultOff, true);
    }

    // Seed on the true first launch only, tracked by an explicit flag. Seeding
    // on "list is empty" would resurrect rows after the user clears their
    // history/favourites, so the flag is authoritative.
    final isFirstLaunch = !(prefs.getBool(_kSeeded) ?? false);
    if (isFirstLaunch) {
      // 壳应用：首启不带任何源。资源页在无源时给出「去添加」的空态，用户
      // 自行添加的源与本项目无关。只有测试显式打开 seam 才塞一条中性源。
      if (seedSampleSource && sources.isEmpty) {
        sources.add(_sampleSourceForTests());
      }
      // A sample watch history and favourite are not kept: they read exactly
      // like something the user did, and there is no way to tell them apart on
      // the page.
      if (AppStore.seedSampleUserData) {
        if (history.isEmpty) {
          history.add(_demoHistoryEntry());
        }
        if (folders.isEmpty) {
          folders.add(_demoFolder());
        }
        if (favorites.isEmpty) {
          favorites.add(_demoFavorite(folders.first.id));
        }
      }
      // Persist the seeded state so a relaunch does not lose it (the flag alone
      // would skip seeding while the lists were never written).
      await prefs.setString(
        _kSources,
        jsonEncode(sources.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        _kHistory,
        jsonEncode(history.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        _kFavoriteFolders,
        jsonEncode(folders.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        _kFavorites,
        jsonEncode(favorites.map((e) => e.toJson()).toList()),
      );
      await prefs.setBool(_kSeeded, true);
    } else if (bundledSourceRemoved ||
        typesFixed ||
        androidRootMigrated ||
        scriptsStaged ||
        liveGroupsFixed) {
      await prefs.setString(
        _kSources,
        jsonEncode(sources.map((e) => e.toJson()).toList()),
      );
    }

    // Installs that ran while the fixture catalogue was live still carry a
    // sample watch history and favourite. They cannot be told apart from real
    // records on screen, so they are dropped once: a real record's poster is a
    // URL its source served, and `assets/demo/` was only ever the fixtures'.
    if (!AppStore.seedSampleUserData &&
        !(prefs.getBool(_kPurgedFixtures) ?? false)) {
      final beforeHistory = history.length;
      final beforeFavorites = favorites.length;
      history.removeWhere((e) => e.poster.startsWith('assets/demo/'));
      favorites.removeWhere((e) => e.poster.startsWith('assets/demo/'));
      // The demo folder only ever held that favourite; leave it if it has
      // anything real in it now.
      folders.removeWhere(
        (f) =>
            f.id == _demoFolderId &&
            !favorites.any((e) => e.folderId == f.id),
      );
      if (history.length != beforeHistory) {
        await prefs.setString(
          _kHistory,
          jsonEncode(history.map((e) => e.toJson()).toList()),
        );
      }
      if (favorites.length != beforeFavorites) {
        await prefs.setString(
          _kFavorites,
          jsonEncode(favorites.map((e) => e.toJson()).toList()),
        );
        await prefs.setString(
          _kFavoriteFolders,
          jsonEncode(folders.map((e) => e.toJson()).toList()),
        );
      }
      await prefs.setBool(_kPurgedFixtures, true);
    }

    // Fall back to the first source so the resources page has a card to show.
    if (current == null || current.isEmpty) {
      current = sources.isNotEmpty ? sources.first.id : null;
      if (current != null) {
        await prefs.setString(_kCurrent, jsonEncode(current));
      }
    }

    return AppStore._(
      prefs,
      history,
      favorites,
      folders,
      sources,
      current,
      settings,
      followAccounts,
      follows,
      shortDramaFollows,
      selectedFollowPlatform,
      codecCompat,
      codecNoticePending: codecNoticePending,
    );
  }

  static Map<String, dynamic> _decodeMap(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    final decoded = jsonDecode(raw);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return const {};
  }

  static List<T> _decodeList<T>(
    String? raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw == null || raw.isEmpty) return <T>[];
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((e) => fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  // -------------------------------------------------------------------------
  // History
  // -------------------------------------------------------------------------

  /// 搜索页「搜索历史」词条，最近的排最前。首次访问时从 prefs 读，
  /// 坏数据（非字符串列表）按空处理，不让一条坏记录挡住搜索页。
  List<String> get searchHistory {
    final cached = _searchHistory;
    if (cached != null) return List.unmodifiable(cached);
    final raw = _prefs.getString(_kSearchHistory);
    var decoded = const <String>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw);
        if (list is List) {
          decoded = list.whereType<String>().where((w) => w.trim().isNotEmpty).toList();
        }
      } on Object {
        // 坏数据丢弃，等价于没有历史。
      }
    }
    _searchHistory = decoded;
    return List.unmodifiable(decoded);
  }

  /// 搜索历史上限。原版明文没给出上限，取 10：够覆盖常用词，
  /// 又不会让胶囊铺满整屏。
  static const searchHistoryLimit = 10;

  /// 记录一次提交过的搜索词：去空白、去空串、去重后插到最前，
  /// 超过 [searchHistoryLimit] 丢掉最旧的。
  Future<void> recordSearchHistory(String keyword) async {
    final word = keyword.trim();
    if (word.isEmpty) return;
    final next = <String>[word];
    for (final w in searchHistory) {
      if (w != word) next.add(w);
      if (next.length >= searchHistoryLimit) break;
    }
    _searchHistory = next;
    await _persistSearchHistory();
    notifyListeners();
  }

  /// 删除单条搜索历史（长按胶囊触发）。无该词时不动、不落盘。
  Future<void> removeSearchHistory(String word) async {
    final current = searchHistory;
    if (!current.contains(word)) return;
    _searchHistory = current.where((w) => w != word).toList();
    await _persistSearchHistory();
    notifyListeners();
  }

  /// 清空全部搜索历史（「清空」按钮触发）。
  Future<void> clearSearchHistory() async {
    if (searchHistory.isEmpty) return;
    _searchHistory = const <String>[];
    await _persistSearchHistory();
    notifyListeners();
  }

  Future<void> _persistSearchHistory() async {
    await _prefs.setString(
      _kSearchHistory,
      jsonEncode(_searchHistory ?? const <String>[]),
    );
  }

  List<HistoryEntry> get history => List.unmodifiable(_history);

  /// The home "继续观看" rail, derived from watch history (most recent first).
  /// Ties the home feed to the same store the history page reads, so clearing
  /// history also empties the rail — the Phase 1 data-loop goal.
  ///
  /// Each card is the history row's own record, so it carries the real vod id
  /// (detail lookups work) and the episode that was being watched (the card
  /// reopens that episode, not 第1集).
  List<ContinueWatching> get continueWatching => [
    for (final e in _history)
      ContinueWatching(
        media: e.toMediaItem(),
        episodeLabel: e.episode,
        episodeIndex: e.episodeIndex,
        positionMs: e.positionMs,
        durationMs: e.durationMs,
      ),
  ];

  /// The history row for [item], if it has been watched.
  ///
  /// Matched by the source's own vod id first (and site, when both sides name
  /// one), because that is the same identity the detail lookup uses. Rows from
  /// before the vod id was stored only have a title to go on, so they are a
  /// fallback -- and only those, otherwise a title clash across sites would
  /// resume the wrong work.
  HistoryEntry? historyFor(MediaItem item) {
    HistoryEntry? legacy;
    for (final e in _history) {
      final vod = e.vodId;
      if (vod == null || vod.isEmpty) {
        if (legacy == null && e.title == item.title) legacy = e;
        continue;
      }
      if (vod != item.id) continue;
      if (item.siteKey != null &&
          e.siteKey != null &&
          e.siteKey != item.siteKey) {
        continue;
      }
      return e;
    }
    return legacy;
  }

  /// Which episode 播放 opens for [item]: the one last watched, or the first.
  ///
  /// A hero card only shows a poster and a title, so pressing 播放 on a series
  /// used to start 第1集 even when the viewer was on 第39集. The recorded index
  /// is clamped to the episode list because a source can renumber between
  /// visits; an unknown count leaves the index alone.
  int startEpisodeFor(MediaItem item) {
    final row = historyFor(item);
    final index = row?.episodeIndex ?? 0;
    if (index <= 0) return 0;
    if (item.episodes.isEmpty) return index;
    return index < item.episodes.length ? index : item.episodes.length - 1;
  }

  Future<void> clearHistory() async {
    _history.clear();
    await _persistHistory();
    notifyListeners();
  }

  /// Upserts a history entry (the original records one row per watch).
  Future<void> putHistory(HistoryEntry entry) async {
    final i = _history.indexWhere((e) => e.key == entry.key);
    if (i >= 0) {
      _history[i] = entry;
    } else {
      _history.insert(0, entry);
    }
    await _persistHistory();
    notifyListeners();
  }

  /// Removes a single history entry by key. No-op if absent.
  Future<void> removeHistory(String key) async {
    final before = _history.length;
    _history.removeWhere((e) => e.key == key);
    if (_history.length == before) return;
    await _persistHistory();
    notifyListeners();
  }

  /// 历史页右键进入的批量选择模式。选择状态只在内存里，退出即清空。
  bool historySelecting = false;
  final Set<String> _selectedHistoryKeys = {};

  Set<String> get selectedHistoryKeys => Set.unmodifiable(_selectedHistoryKeys);

  void enterHistorySelection(String key) {
    _selectedHistoryKeys
      ..clear()
      ..add(key);
    historySelecting = true;
    notifyListeners();
  }

  /// Enter the batch-selection mode without pre-picking a row. Touch screens
  /// have no right-click, so the history header exposes this as an explicit
  /// 多选 entry; the rows themselves also accept a long-press, which routes to
  /// [enterHistorySelection] and pre-picks the pressed row like the desktop
  /// right-click does.
  void beginHistorySelection() {
    _selectedHistoryKeys.clear();
    historySelecting = true;
    notifyListeners();
  }

  void toggleHistorySelection(String key) {
    if (!_selectedHistoryKeys.remove(key)) _selectedHistoryKeys.add(key);
    notifyListeners();
  }

  void selectAllHistory() {
    _selectedHistoryKeys
      ..clear()
      ..addAll(_history.map((e) => e.key));
    notifyListeners();
  }

  void exitHistorySelection() {
    _selectedHistoryKeys.clear();
    historySelecting = false;
    notifyListeners();
  }

  Future<void> deleteSelectedHistory() async {
    if (_selectedHistoryKeys.isEmpty) {
      exitHistorySelection();
      return;
    }
    _history.removeWhere((e) => _selectedHistoryKeys.contains(e.key));
    _selectedHistoryKeys.clear();
    historySelecting = false;
    await _persistHistory();
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Favourites (own store, matching flutter.favorites / flutter.favoriteFolders)
  // -------------------------------------------------------------------------

  List<FavoriteEntry> get favorites => List.unmodifiable(_favorites);

  List<FavoriteFolder> get favoriteFolders =>
      List.unmodifiable(_favoriteFolders);

  /// Favourites filtered by the selected folder (null = "全部").
  List<FavoriteEntry> get visibleFavorites {
    final id = favoriteFolderId;
    if (id == null) return favorites;
    return _favorites.where((e) => e.folderId == id).toList();
  }

  void setMineTab(int tab) {
    if (tab == mineTab) return;
    mineTab = tab;
    // Leaving history selection behind makes the shared header deterministic.
    if (historySelecting) exitHistorySelection();
    notifyListeners();
  }

  /// 「我的界面」三个 tab 的显示顺序（0 历史 / 1 收藏 / 2 追剧）。
  List<int> get mineTabOrder => _settings.mineTabOrder;

  /// 「导航栏」四个入口的显示顺序（0 媒体 / 1 我的 / 2 资源 / 3 设置）。
  List<int> get navOrder => _settings.navOrder;

  /// 拖动「导航栏」入口后的真实重排，写盘持久化。
  Future<void> reorderNavEntry(int oldIndex, int newIndex) async {
    final order = List<int>.from(_settings.navOrder);
    if (oldIndex < 0 ||
        oldIndex >= order.length ||
        newIndex < 0 ||
        newIndex >= order.length ||
        oldIndex == newIndex) {
      return;
    }
    final moved = order.removeAt(oldIndex);
    order.insert(newIndex, moved);
    await updateSettings(_settings.copyWith(navOrder: order));
  }

  /// 播放页顶栏 / 底栏按钮布局，写回设置并持久化。
  PlayerButtonLayout get playerButtonLayout => _settings.playerButtonLayout;

  Future<void> updatePlayerButtonLayout(PlayerButtonLayout next) async {
    if (next.sameAs(_settings.playerButtonLayout)) return;
    await updateSettings(_settings.copyWith(playerButtonLayout: next));
  }

  Future<void> resetPlayerButtonLayout() =>
      updatePlayerButtonLayout(PlayerButtonLayout.defaults);

  /// 「导航栏」入口显隐。设置入口（id=3）按 1.1.9 说明不可隐藏，这里再
  /// 兜一层：即便 UI 传错也不写进偏好，避免把用户锁在无法回到设置的界面里。
  Future<void> setNavEntryEnabled(int id, bool enabled) async {
    final key = lcbNavEntryHideKey[id];
    if (key == null) return;
    final extra = Map<String, Object?>.from(_settings.extra);
    extra[key] = enabled;
    await updateSettings(_settings.copyWith(extra: extra));
  }

  bool navEntryEnabled(int id) {
    final key = lcbNavEntryHideKey[id];
    if (key == null) return true;
    return _settings.extra[key] as bool? ?? true;
  }

  /// Reorders the 我的 tabs and persists the arrangement (1.1.9 「我的界面」
  /// draggable rows). Bounds are checked by the caller-friendly guard here so
  /// a stale index from a rebuild cannot corrupt the stored permutation.
  Future<void> reorderMineTab(int oldIndex, int newIndex) async {
    final order = List<int>.from(_settings.mineTabOrder);
    if (oldIndex < 0 ||
        oldIndex >= order.length ||
        newIndex < 0 ||
        newIndex >= order.length ||
        oldIndex == newIndex) {
      return;
    }
    final moved = order.removeAt(oldIndex);
    order.insert(newIndex, moved);
    await updateSettings(_settings.copyWith(mineTabOrder: order));
  }

  /// 收藏页顶栏的放大镜：点开才出现内联搜索框，文案和原版一致。
  bool favoritesSearchOpen = false;
  String favoritesQuery = '';

  void toggleFavoritesSearch() {
    favoritesSearchOpen = !favoritesSearchOpen;
    if (!favoritesSearchOpen) favoritesQuery = '';
    notifyListeners();
  }

  void setFavoritesQuery(String query) {
    if (favoritesQuery == query) return;
    favoritesQuery = query;
    notifyListeners();
  }

  void setFavoriteFolder(String? folderId) {
    if (folderId == favoriteFolderId) return;
    favoriteFolderId = folderId;
    notifyListeners();
  }

  /// Adds or removes a favourite. When removing, the whole entry is dropped
  /// (the original has no per-entry favourite flag — it is its own record).
  Future<void> toggleFavorite(FavoriteEntry entry) async {
    final i = _favorites.indexWhere((e) => e.key == entry.key);
    if (i >= 0) {
      _favorites.removeAt(i);
    } else {
      _favorites.insert(0, entry);
    }
    await _persistFavorites();
    notifyListeners();
  }

  /// Moves one favourite to another folder (null = uncategorised) and
  /// persists it. Backs the 1.1.9 「移动到"XX"」 action on a favourite card's
  /// ⋯ dialog; the entry keeps its key/title so it stays the same favourite.
  Future<void> moveFavoriteToFolder(String key, String? folderId) async {
    final i = _favorites.indexWhere((e) => e.key == key);
    if (i < 0 || _favorites[i].folderId == folderId) return;
    _favorites[i] = _favorites[i].copyWithFolder(folderId);
    await _persistFavorites();
    notifyListeners();
  }

  /// Creates a folder and persists it. The id mirrors the original's
  /// 13-digit millisecond timestamp (e.g. `1795101875822513`).
  Future<void> createFavoriteFolder(String name) async {
    _favoriteFolders.add(
      FavoriteFolder(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: name,
      ),
    );
    await _persistFolders();
    notifyListeners();
  }

  /// Moves a folder to a new position. Mirrors 1.1.9's drag handle in the
  /// 管理收藏夹 sheet; the reordered list is persisted and listeners notified.
  Future<void> reorderFavoriteFolder(int oldIndex, int newIndex) async {
    if (oldIndex < 0 ||
        oldIndex >= _favoriteFolders.length ||
        newIndex < 0 ||
        newIndex >= _favoriteFolders.length ||
        oldIndex == newIndex) {
      return;
    }
    final folder = _favoriteFolders.removeAt(oldIndex);
    _favoriteFolders.insert(newIndex, folder);
    await _persistFolders();
    notifyListeners();
  }

  /// Renames a folder in place. No-op if the id is unknown.
  Future<void> renameFavoriteFolder(String id, String name) async {
    final i = _favoriteFolders.indexWhere((f) => f.id == id);
    if (i < 0) return;
    _favoriteFolders[i] = FavoriteFolder(id: id, name: name);
    await _persistFolders();
    notifyListeners();
  }

  /// Deletes a folder and returns its favourites to the uncategorised pool
  /// (folderId → null). The folder id stays valid on the surviving entries'
  /// other fields.
  Future<void> deleteFavoriteFolder(String id) async {
    _favoriteFolders.removeWhere((f) => f.id == id);
    for (var i = 0; i < _favorites.length; i++) {
      if (_favorites[i].folderId == id) {
        _favorites[i] = _favorites[i].copyWithFolder(null);
      }
    }
    // If the deleted folder was the active filter, reset to 全部.
    if (favoriteFolderId == id) {
      favoriteFolderId = null;
    }
    await _persistFolders();
    await _persistFavorites();
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Settings
  // -------------------------------------------------------------------------

  AppSettings get settings => _settings;

  /// Updates a subset of settings and persists the whole map under
  /// `flutter.settings`, mirroring the original's flat JSON blob.
  Future<void> updateSettings(AppSettings next) async {
    _settings = next;
    await _persistSettings();
    notifyListeners();
  }

  Future<void> _persistSettings() async {
    await _prefs.setString(_kSettings, jsonEncode(_settings.toJson()));
  }

  // -------------------------------------------------------------------------
  // 播放中异常退出标记（video_codec_sniff）
  // -------------------------------------------------------------------------

  List<CodecCompatEntry> get codecCompatEntries =>
      List<CodecCompatEntry>.unmodifiable(_codecCompat);

  bool isCodecCompat(String key) => _codecCompat.any((e) => e.key == key);

  /// 本次启动是否刚从这条视频的异常退出里恢复。取走后清空，保证同一条视频
  /// 只提示一次；兼容名单仍在，解码降级不受影响。
  bool consumeCodecNotice(String key) => _codecNoticePending.remove(key);

  /// 进播放写 active 标记。返回 future 让调用方可以在 dispose 里接上，
  /// 但正常路径不必等待——写标记不能挡住开播。
  Future<void> beginPlayback(String key, String label) {
    if (key.isEmpty) return Future<void>.value();
    final write = _prefs.setString(
      _kPlaybackActive,
      jsonEncode(
        CodecCompatEntry(
          key: key,
          label: label,
          at: DateTime.now().millisecondsSinceEpoch,
        ).toJson(),
      ),
    );
    _playbackActiveWrite = write;
    return write;
  }

  /// 正常退出只清自己那一条 active 标记；换集时旧页先 dispose，不能把新页
  /// 刚写下的标记误清掉。
  Future<void> endPlayback(String key) async {
    final write = _playbackActiveWrite;
    if (write != null) {
      try {
        await write;
      } on Object {
        // 写失败时标记本来就不存在，继续按「没留下标记」处理。
      }
      if (identical(_playbackActiveWrite, write)) {
        _playbackActiveWrite = null;
      }
    }
    final raw = _prefs.getString(_kPlaybackActive);
    if (raw == null || raw.isEmpty) return;
    try {
      final active = CodecCompatEntry.fromJson(_decodeMap(raw));
      if (active.key == key) await _prefs.remove(_kPlaybackActive);
    } on Object {
      await _prefs.remove(_kPlaybackActive);
    }
  }

  /// 清一条让这条视频下次再用直出硬解试一次；不传 key 则清空全部。
  Future<void> clearCodecCompat([String? key]) async {
    _codecCompat = VideoCodecGuard.clear(_codecCompat, key: key);
    await _prefs.setString(
      _kCodecCompat,
      jsonEncode(_codecCompat.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // 本机自定义字体（字体文件与索引都不进备份）
  // -------------------------------------------------------------------------

  List<CustomFont> get customFonts {
    final cached = _customFonts;
    if (cached != null) return List.unmodifiable(cached);
    final parsed = CustomFonts().readIndex(_prefs.getString(_kCustomFonts) ?? '');
    _customFonts = parsed;
    return List.unmodifiable(parsed);
  }

  Future<void> _persistCustomFonts(List<CustomFont> fonts) async {
    _customFonts = fonts;
    await _prefs.setString(_kCustomFonts, CustomFonts().encodeIndex(fonts));
    notifyListeners();
  }

  Future<void> addCustomFont(CustomFont font) async {
    final next = [
      ...customFonts.where((f) => f.family != font.family),
      font,
    ];
    await _persistCustomFonts(next);
  }

  Future<void> removeCustomFont(CustomFont font) async {
    await _persistCustomFonts(
      customFonts.where((f) => f.family != font.family).toList(),
    );
  }

  // -------------------------------------------------------------------------
  // 1.1.9 自定义背景（图片文件与配置都不进备份）
  // -------------------------------------------------------------------------

  BackgroundStore get backgroundStore => BackgroundStore();

  BackgroundConfig get backgroundConfig {
    final cached = _backgroundConfig;
    if (cached != null) return cached;
    final parsed = backgroundStore.readConfig(
      _prefs.getString(_kCustomBackground) ?? '',
    );
    _backgroundConfig = parsed;
    return parsed;
  }

  Future<void> updateBackgroundConfig(BackgroundConfig next) async {
    _backgroundConfig = next;
    await _prefs.setString(_kCustomBackground, backgroundStore.encodeConfig(next));
    notifyListeners();
  }

  /// 选图落盘：把 [sourcePath] 复制进私有目录，更新指定槽位的文件名。
  /// [slot] 为 'main' 或 'sidebar'；[pickFileName] 便于测试注入。
  Future<void> setBackgroundImage(
    String sourcePath, {
    required String slot,
    String? Function(String path)? pickFileName,
  }) async {
    final name = await backgroundStore.importImage(
      sourcePath,
      slot: slot,
      pickFileName: pickFileName,
    );
    final current = backgroundConfig;
    final oldName = slot == 'main' ? current.mainFile : current.sidebarFile;
    final next = slot == 'main'
        ? current.copyWith(mainFile: name)
        : current.copyWith(sidebarFile: name);
    await updateBackgroundConfig(next);
    // 清掉被替换的旧文件（复制成功之后才删，避免失败时丢失原背景）。
    if (oldName.isNotEmpty && oldName != name) {
      await backgroundStore.remove(oldName);
    }
  }

  /// 清除指定槽位背景并删除私有目录文件。
  Future<void> clearBackgroundImage(String slot) async {
    final current = backgroundConfig;
    final oldName = slot == 'main' ? current.mainFile : current.sidebarFile;
    final next = slot == 'main'
        ? current.copyWith(mainFile: '')
        : current.copyWith(sidebarFile: '');
    await updateBackgroundConfig(next);
    if (oldName.isNotEmpty) await backgroundStore.remove(oldName);
  }

  /// What the viewer asked to have skipped at the head and tail of an episode.
  ///
  /// Zero everywhere unless they set it, and [SkipRule.none] when the toggle is
  /// off — so a fresh install seeks nowhere rather than guessing an intro.
  SkipRule get skipRule {
    if (!_settings.skipIntroOutro) return SkipRule.none;
    final intro = _settings.introSkipMs;
    final outro = _settings.outroSkipMs;
    if (intro <= 0 && outro <= 0) return SkipRule.none;
    return SkipRule(
      intro: Duration(milliseconds: intro < 0 ? 0 : intro),
      outro: Duration(milliseconds: outro < 0 ? 0 : outro),
    );
  }

  /// 一部作品在「本剧设置」里的键。
  ///
  /// 用作品名而不是 vod id：同一部剧在不同站点有不同的 id，换了线路就认不出
  /// 是同一部剧了；而片头长短是作品自身的属性，跟从哪个站点播没关系。代价是
  /// 同名作品会共用一组设置——这比"换线路就丢设置"更少见，也不会造成实际伤害
  /// （[SkipRule] 的护栏会拦住对不上的秒数）。
  String skipKeyOf(String title) => title.trim();

  /// 这部作品自己设过的片头片尾，没设过就是空覆盖（全跟随全局）。
  SkipOverride skipOverrideFor(String title) {
    final raw = _settings.skipOverrides[skipKeyOf(title)];
    if (raw == null) return SkipOverride.none;
    return SkipOverride.fromJson(raw);
  }

  /// 这部作品实际生效的跳过规则：全局值 + 本剧覆盖，逐字段合并。
  ///
  /// 总开关关掉时一律 [SkipRule.none]——本剧覆盖不能绕过那个开关，否则用户
  /// 在设置里关掉"跳过片头片尾"之后，某些剧还会继续跳。
  SkipRule skipRuleFor(String title) {
    if (!_settings.skipIntroOutro) return SkipRule.none;
    return skipRule.mergeOverride(skipOverrideFor(title));
  }

  /// 记住本剧的片头片尾。两个字段都为空时等于"取消本剧设置"，会把条目删掉。
  Future<void> setSkipOverride(String title, SkipOverride override) async {
    final key = skipKeyOf(title);
    if (key.isEmpty) return;
    final next = Map<String, Map<String, int>>.from(_settings.skipOverrides);
    if (override.isEmpty) {
      if (!next.containsKey(key)) return;
      next.remove(key);
    } else {
      if (next[key] != null && _sameOverride(next[key]!, override)) return;
      next[key] = override.toJson();
    }
    await updateSettings(_settings.copyWith(skipOverrides: next));
  }

  bool _sameOverride(Map<String, int> raw, SkipOverride override) {
    final current = SkipOverride.fromJson(raw);
    return current == override;
  }

  /// Remembers the volume and speed the player was left at, so the next
  /// episode opens the same way. Written once when the player closes, not on
  /// every slider tick.
  Future<void> savePlaybackPrefs({
    required int volume,
    required double rate,
  }) async {
    if (volume == _settings.playerVolume && rate == _settings.playerRate) {
      return;
    }
    await updateSettings(
      _settings.copyWith(playerVolume: volume, playerRate: rate),
    );
  }

  /// 画面比例短码，`AspectMode.slug`。认不出退回 `fit`（原始比例）。
  String get aspectFit => _settings.aspectFit;

  /// 记住画面比例，跨会话沿用（同一部剧、不同剧都用同一档）。
  Future<void> saveAspectFit(String slug) async {
    if (slug == _settings.aspectFit) return;
    await updateSettings(_settings.copyWith(aspectFit: slug));
  }

  /// 画面调节五个量（亮度/对比度/饱和度/色相/伽马），值域 -100..100。
  PictureAdjust get pictureAdjust =>
      PictureAdjust.fromJson(_settings.pictureAdjust);

  /// 记住画面调节。原版「各资源记住自己调过的亮度」目前只做到全局一档，
  /// 不做按资源记忆——那是另一个维度，先对齐可见的画面调节本身。
  Future<void> savePictureAdjust(PictureAdjust adjust) async {
    final current = pictureAdjust;
    if (current == adjust) return;
    await updateSettings(_settings.copyWith(pictureAdjust: adjust.toJson()));
  }

  /// 播放页常驻信息浮层要显示的信息短码（有序），空列表 = 不显示浮层。
  List<PlayerInfoField> get playerInfoFields =>
      PlayerInfoField.parseList(_settings.playerInfoFields);

  /// 记住信息浮层显示哪些信息。原版「信息显示」是设置页多选，这里先落到
  /// 全局一档（跨剧沿用），不做按资源记忆。
  Future<void> savePlayerInfoFields(List<PlayerInfoField> fields) async {
    final next = fields.map((f) => f.slug).join(',');
    if (next == _settings.playerInfoFields) return;
    await updateSettings(_settings.copyWith(playerInfoFields: next));
  }

  /// 播放页最底下的「迷你进度条」开关（蓝=已播、浅蓝=已缓冲，常驻）。
  bool get miniProgress => _settings.miniProgress;

  Future<void> saveMiniProgress(bool on) async {
    if (on == _settings.miniProgress) return;
    await updateSettings(_settings.copyWith(miniProgress: on));
  }

  /// The tracks the viewer picked last time on the same work and line.
  ///
  /// Empty when nothing was ever picked, which the player reads as "follow
  /// mpv's default" rather than "turn everything off".
  TrackPrefs trackPrefsFor(String key) =>
      TrackPrefs.fromJson(_settings.trackPrefs[key]);

  /// Remembers a track pick for one line. Clearing every pick on that line
  /// removes the entry instead of storing three nulls.
  Future<void> saveTrackPrefs(String key, TrackPrefs prefs) async {
    if (key.isEmpty) return;
    final current = _settings.trackPrefs[key];
    final nextPick = prefs.isEmpty ? null : prefs.toJson();
    if (_sameTracks(current, nextPick)) return;

    final next = Map<String, Map<String, String>>.from(_settings.trackPrefs);
    if (nextPick == null) {
      next.remove(key);
    } else {
      next[key] = nextPick;
    }
    await updateSettings(_settings.copyWith(trackPrefs: next));
  }

  /// 有多少条线路记过轨道选择，设置页拿它显示条数。
  int get trackPrefCount => _settings.trackPrefs.length;

  /// 这一集挂过的外挂字幕（本地文件路径）。文件被删掉时返回 null——记着的
  /// 路径还在，但播放页不该拿一个不存在的文件去开。
  String? externalSubtitleFor(String key) {
    final path = _settings.externalSubtitles[key];
    if (path == null || path.isEmpty) return null;
    return File(path).existsSync() ? path : null;
  }

  /// 把字幕记在这一集上。传 null 表示「这一集不要外挂字幕了」。
  Future<void> saveExternalSubtitle(String key, String? path) async {
    if (key.isEmpty) return;
    final current = _settings.externalSubtitles;
    if (path == null || path.isEmpty) {
      if (!current.containsKey(key)) return;
      final next = Map<String, String>.from(current)..remove(key);
      await updateSettings(_settings.copyWith(externalSubtitles: next));
      return;
    }
    if (current[key] == path) return;
    final next = Map<String, String>.from(current)..[key] = path;
    await updateSettings(_settings.copyWith(externalSubtitles: next));
  }

  /// 有多少集的外挂字幕文件还在。文件被删掉的那些不算——设置页说的是
  /// 「下次打开会自己挂上」，已经不存在的文件不配这句话。
  int get externalSubtitleCount {
    var live = 0;
    for (final path in _settings.externalSubtitles.values) {
      if (path.isNotEmpty && File(path).existsSync()) live++;
    }
    return live;
  }

  /// 把所有记下来的外挂字幕清掉（文件本身不动）。
  Future<void> clearExternalSubtitles() async {
    if (_settings.externalSubtitles.isEmpty) return;
    await updateSettings(_settings.copyWith(externalSubtitles: const {}));
  }

  /// 手动刮削记下的 TMDB 匹配，键同样是作品名（换线路仍认得同一部剧）。
  /// 值是一份 TMDB 真的答上来的条目：id / 片名 / 海报 / 简介，没有占位。
  Map<String, Map<String, String>> get manualTmdb =>
      Map<String, Map<String, String>>.from(
        (_settings.extra['manualTmdb'] as Map?)?.map(
              (key, value) => MapEntry(
                key.toString(),
                (value as Map).map(
                  (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
                ),
              ),
            ) ??
        const {},
      );

  /// 这部作品手动刮削出的 TMDB 条目；没刮削过返回 null。
  Map<String, String>? manualTmdbFor(String title) {
    final value = manualTmdb[title.trim()];
    if (value == null || value.isEmpty) return null;
    return value;
  }

  /// 保存手动刮削结果；传 null 表示这部作品「不使用 TMDB」。
  Future<void> saveManualTmdb(String title, Map<String, String>? match) async {
    final key = title.trim();
    if (key.isEmpty) return;
    final next = manualTmdb;
    if (match == null || match.isEmpty) {
      if (!next.containsKey(key)) return;
      next.remove(key);
    } else {
      if (next[key] != null && _sameManualTmdb(next[key]!, match)) return;
      next[key] = match;
    }
    final extra = Map<String, dynamic>.from(_settings.extra)
      ..['manualTmdb'] = next;
    await updateSettings(_settings.copyWith(extra: extra));
  }

  static bool _sameManualTmdb(Map<String, String> a, Map<String, String> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  /// 把所有记住的轨道选择清掉，全部回到各线路的默认轨道。
  Future<void> clearTrackPrefs() async {
    if (_settings.trackPrefs.isEmpty) return;
    await updateSettings(_settings.copyWith(trackPrefs: const {}));
  }

  static bool _sameTracks(
    Map<String, String>? a,
    Map<String, String>? b,
  ) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (b[e.key] != e.value) return false;
    }
    return true;
  }

  // -------------------------------------------------------------------------
  // Danmaku
  // -------------------------------------------------------------------------

  /// 弹幕源与缓存。整个应用共用一个实例，同一部剧换集时能命中它的缓存。
  final DanmakuService danmaku = DanmakuService();

  /// 弹幕源表，内置源永远排第一。
  ///
  /// 用户给内置源填过 AppId/AppSecret 时用的就是他填的那份配置（同一个 id），
  /// 没填过才是那个不带凭据的常量——否则设置里填的凭据永远不会生效。
  List<DanmakuSource> get danmakuSources {
    final parsed = <DanmakuSource>[];
    for (final raw in _settings.danmakuSources) {
      final s = DanmakuSource.fromJson(raw);
      if (s != null) parsed.add(s);
    }
    final builtin = parsed.firstWhere(
      (s) => s.isBuiltin,
      orElse: () => DanmakuSource.builtin,
    );
    return [
      builtin,
      for (final s in parsed)
        if (!s.isBuiltin) s,
    ];
  }

  /// 用户自己加的源（不计内置的那一条）。
  int get customDanmakuSourceCount =>
      danmakuSources.where((s) => !s.isBuiltin).length;

  /// 新增或按 id 覆盖一条源。内置源也能改（填凭据、停用），但删不掉。
  Future<void> saveDanmakuSource(DanmakuSource source) async {
    final next = <Map<String, Object?>>[];
    var replaced = false;
    for (final s in danmakuSources) {
      if (s.id == source.id) {
        next.add(source.toJson());
        replaced = true;
      } else {
        next.add(s.toJson());
      }
    }
    if (!replaced) next.add(source.toJson());
    await updateSettings(_settings.copyWith(danmakuSources: next));
    danmaku.clearCache();
  }

  /// 删掉一条用户源。内置源删不掉：删了以后播放页就没有任何可问的地址。
  Future<void> removeDanmakuSource(String id) async {
    if (id == DanmakuSource.builtin.id) return;
    final next = [
      for (final s in danmakuSources)
        if (s.id != id) s.toJson(),
    ];
    await updateSettings(_settings.copyWith(danmakuSources: next));
    danmaku.clearCache();
  }

  // -------------------------------------------------------------------------
  // Content
  //
  // The bundled fixture catalogue is only ever returned while
  // [lcbDemoCatalogue] is on. With it off -- the default -- these getters say
  // "nothing", which is the truth: no source has been asked yet at this layer.
  // The pages ask a source themselves ([spiderCatalogue], [mountLibrary]) and
  // render the answer; an empty answer stays empty rather than borrowing
  // fixtures, so what is on screen is always something a source said.
  // -------------------------------------------------------------------------

  /// Hero carousel entries, tagged with the site they came from.
  List<MediaItem> get heroItems =>
      demo.lcbDemoCatalogue ? _attribute(demo.heroItems) : const [];

  /// Category rows, in display order.
  List<HomeSection> get homeSections => demo.lcbDemoCatalogue
      ? [
          for (final section in demo.homeSections)
            HomeSection(title: section.title, items: _attribute(section.items)),
        ]
      : const [];

  /// Card definition -> the full record the detail page needs.
  ///
  /// Only the fixture catalogue has a "fuller" payload than its card; a real
  /// source's card already carries what its detail call returned, so this is a
  /// pass-through unless the fixtures are in use.
  MediaItem detailOf(MediaItem item) => demo.lcbDemoCatalogue
      ? demo.detailFor(item).withSiteKey(item.siteKey)
      : item;

  /// Whether a card needs one detailContent round-trip before it can render.
  ///
  /// TVBox/jar home, category and search rows already carry the full payload —
  /// `vodToItem` parses vod_play_url / vod_content / vod_actor off them — so
  /// asking the source again just adds a slow network hop (the original TV app
  /// renders detail from the card and only calls detailContent on play).
  /// Lightweight cards (收藏/历史) keep only id/title/poster and still need the
  /// lookup to fill in lines and synopsis.
  static bool needsDetailLookup(MediaItem item) => item.playLines.isEmpty;

  /// Pins a fixture to the site the home feed is supposed to come from.
  ///
  /// The bundled cards were transcribed from one live session on the source's
  /// home site, so that is what they claim -- not a per-title hash, which would
  /// have 尚公主 arrive from 「盘」夸克 in the detail page while history says it
  /// was watched on 「直」荐片. Real source responses will carry their own key
  /// and this becomes a no-op.
  List<MediaItem> _attribute(List<MediaItem> items) {
    final site = homeSite;
    if (site == null) return items;
    return [for (final item in items) item.withSiteKey(site.key)];
  }

  // -------------------------------------------------------------------------
  // Real source data (spider)
  //
  // These reach the catvod spider and are what the pages call to get content.
  // Every one degrades gracefully -- a missing session, a dead site or a failed
  // download returns nothing rather than throwing -- and nothing is substituted
  // for the missing answer.
  // -------------------------------------------------------------------------

  /// The subscription address a source can be booted from, or null when this
  /// source cannot run in the cat host at all.
  ///
  /// Strict on purpose: a catvod subscription is a directory holding
  /// `index.js` + `index.config.js`, addressed as `.../index.js.md5` or
  /// `.../index.js` -- exactly the two shapes [CatBundle] knows how to resolve.
  /// A TVBox config URL (`.../config.json`), an Emby mount, a live list and a
  /// local spider file are all addressed differently, and booting them as a
  /// bundle would only produce a download failure that reads like "source is
  /// broken" instead of "this kind of source is checked another way".
  String? spiderAddressOf(SourceInfo source) {
    if (source.type != 'cat' && source.type != 'js' && source.type != 'tvbox') {
      return null;
    }
    final url = source.url.trim();
    return isCatBundleAddress(url) ? url : null;
  }

  /// The current source's id and subscription address, or null when the active
  /// source does not run in the cat host.
  ///
  /// Deliberately looser than [spiderAddressOf]: search is worth attempting for
  /// any `js`/`tvbox` source with a remote address, and a bundle that fails to
  /// resolve simply yields no hits.
  (String, String)? _jsSource([SourceInfo? selected]) {
    final source = selected ?? currentSource;
    if (source == null) return null;
    if (source.type != 'cat' && source.type != 'js' && source.type != 'tvbox') {
      return null;
    }
    final url = source.url.trim();
    if (url.isEmpty) return null;
    final lower = url.toLowerCase();
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      return null;
    }
    return (source.id, url);
  }

  /// The source id and subscription address a cat host request needs for
  /// [source], or null when the source cannot run in the host.
  ///
  /// Remote sources keep [_jsSource]'s looser rule. Locally imported cat
  /// bundles are addressed with `file://`, which [_jsSource] rejects, yet the
  /// host boots them through [spiderAddressOf] -- the same address the home
  /// feed uses. Every spider call site goes through here so search, play,
  /// categories and the filter panel agree with the home page about which
  /// sources can run.
  ({String sourceId, String md5Url})? _catHostAddressOf(SourceInfo? source) {
    if (source == null) return null;
    final remote = _jsSource(source);
    if (remote != null) return (sourceId: remote.$1, md5Url: remote.$2);
    final local = spiderAddressOf(source);
    if (local == null) return null;
    return (sourceId: source.id, md5Url: local);
  }

  // -------------------------------------------------------------------------
  // CMS (JSON API) sources
  //
  // A MoonTV-style config carries plain JSON CMS interfaces rather than a
  // spider bundle or a script. They need no node / python runtime: a handful of
  // HTTP calls answer home, browse, search and detail, and `vod_play_url`
  // already holds the final stream address. Every path below goes through the
  // same [SiteInfo] shape as the other runtimes so pages stay runtime-agnostic.
  // -------------------------------------------------------------------------

  /// The sites of [source] that speak the CMS JSON protocol.
  List<SiteInfo> cmsSitesOf(SourceInfo? source) {
    if (source == null) return const [];
    return [
      for (final site in source.sites) if (CmsSource.isCmsSite(site)) site,
    ];
  }

  /// The site a CMS source's home page draws from: the configured one when it
  /// is still present and enabled, else the first enabled CMS site.
  SiteInfo? cmsHomeSiteOf(SourceInfo? source) {
    final sites = cmsSitesOf(source);
    if (sites.isEmpty) return null;
    final wanted = source?.homeSite ?? '';
    for (final site in sites) {
      if (site.key == wanted && site.enabled) return site;
    }
    for (final site in sites) {
      if (site.enabled) return site;
    }
    return sites.first;
  }

  /// True when the active source has a CMS site that can answer the home page.
  bool get hasCmsHome => cmsHomeSiteOf(currentSource) != null;

  /// The active CMS site's rails, or null for any other source type.
  Future<CatalogueFeed?> cmsCatalogue() async {
    final source = currentSource;
    if (source == null) return null;
    final site = cmsHomeSiteOf(source);
    if (site == null) return null;
    final stub = cmsCatalogueStub;
    if (stub != null) return stub(site);
    final client = _cmsClient(site);
    try {
      return await CmsCatalogue(client).load();
    } finally {
      client.close();
    }
  }

  /// The CMS site an item came from. Cards carry only a site key; a missing or
  /// stale key falls back to the site the home page uses.
  SiteInfo? _cmsSiteOf(SourceInfo source, MediaItem item) {
    final key = item.siteKey;
    if (key != null && key.isNotEmpty) {
      for (final site in cmsSitesOf(source)) {
        if (site.key == key) return site;
      }
    }
    return cmsHomeSiteOf(source);
  }

  // -------------------------------------------------------------------------
  // Script (TVBox) sources
  //
  // Three shapes reach a script runtime: an imported `main.py` / `main.js`
  // (type `py` / `js`, its url is the file), a TVBox config whose sites point at
  // a `.py` or `.js` file (possibly remote), and the platforms an aggregate
  // Python file expands into. All of them are expressed as [SiteInfo] so
  // everything above this line -- routing, detail, play -- has one shape to
  // reason about; which runtime serves a site is decided by its api suffix.
  // -------------------------------------------------------------------------

  /// The sites of [source] a script host can run (`.py` or `.js`).
  ///
  /// A `py` source is one site that happens to be a single file: its own id is
  /// used as the site key, which keeps history rows and detail lookups stable
  /// without inventing a site that the user never saw. Once 检测 expands an
  /// aggregate file, the platforms it declares are stored as its sites and win.
  List<SiteInfo> scriptSitesOf(SourceInfo? source) {
    if (source == null) return const [];
    if (source.type == 'py' || source.type == 'js') {
      if (source.sites.isNotEmpty) return source.sites;
      if (!isRuntimeApi(source.url)) return const [];
      return [
        SiteInfo(key: source.id, name: source.name, api: source.url),
      ];
    }
    if (source.type == 'tvbox') {
      return [
        for (final site in source.sites)
          if (isRuntimeApi(site.api)) site,
      ];
    }
    return const [];
  }

  /// The site the home page should draw from: the one the config nominated,
  /// else the first enabled script site.
  SiteInfo? scriptHomeSiteOf(SourceInfo? source) {
    final sites = scriptSitesOf(source);
    if (sites.isEmpty) return null;
    final wanted = source?.homeSite ?? '';
    for (final site in sites) {
      if (site.key == wanted && site.enabled) return site;
    }
    for (final site in sites) {
      if (site.enabled) return site;
    }
    return sites.first;
  }

  /// True when the active source answers the home screen through a script host.
  bool get hasScriptHome {
    final source = currentSource;
    return scripts != null && source != null && scriptHomeSiteOf(source) != null;
  }

  /// True when the player must ask the source for its final URL instead of
  /// playing the address the detail handed out.
  ///
  /// TVBox's `playerContent` is what turns a `play_url` entry into an actual
  /// stream (and attaches the headers some CDNs require); playing the raw entry
  /// works only for the sources that already point at an m3u8.
  bool get resolvesPlayUrl {
    final source = currentSource;
    return scripts != null && scriptSitesOf(source).isNotEmpty;
  }

  /// The active source's home rails through its script host, or null when it
  /// does not run there.
  ///
  /// [onProgress] receives the rails settled so far as each category answers,
  /// so the home page can paint the first ones before a slow serial host has
  /// worked through the rest of the batch.
  Future<CatalogueFeed?> scriptCatalogue({
    void Function(List<HomeSection> sections)? onProgress,
  }) async {
    final runtime = scripts;
    final source = currentSource;
    if (runtime == null || source == null) return null;
    final site = scriptHomeSiteOf(source);
    if (site == null) return null;
    final client = await runtime.sourceFor(source: source, site: site);
    if (client == null) {
      return CatalogueFeed.failure(
        runtime.lastError ?? '脚本宿主没有启动',
        siteName: site.name,
      );
    }
    final key = '${source.id}|${site.key}';
    // Only reuse the cursor for the same source+site; a switch must start a
    // fresh feed rather than continue the previous one's category list.
    final existing = _scriptFeedKey == key ? _scriptFeed : null;
    final feed = existing ?? TvBoxCatalogue(client, siteName: site.name);
    if (existing == null) {
      // Abandon the previous site's unfinished batch so its queued category
      // calls cannot pile up on a serial host and slow this site down.
      _scriptFeed?.cancel();
    }
    _scriptFeedKey = key;
    _scriptFeed = feed;
    return feed.load(onProgress: onProgress);
  }

  /// Fetches the next batch of categories for the home page and returns only
  /// the new rails, or null when every category has been loaded. Callers append
  /// these to what [scriptCatalogue] already painted.
  Future<CatalogueFeed?> scriptCatalogueMore({
    void Function(List<HomeSection> sections)? onProgress,
  }) async {
    final feed = _scriptFeed;
    if (feed == null) return null;
    return feed.loadMore(onProgress: onProgress);
  }

  /// True when the current script feed still has categories left to fetch.
  bool get scriptFeedHasMore => _scriptFeed?.hasMore ?? false;

  /// True when the last script batch timed out or ran out of budget.
  bool get scriptFeedStalled => _scriptFeed?.lastBatchStalled ?? false;

  /// Forget the lazy feed so the next [scriptCatalogue] starts from the first
  /// category. Paired with the homeFeed drop on source changes.
  void _dropScriptFeed() {
    _scriptFeed?.cancel();
    _scriptFeed = null;
    _scriptFeedKey = null;
  }

  /// The script client behind one [site] of the active source.
  Future<TvBoxSource?> _scriptClientFor(SourceInfo source, SiteInfo site) async {
    final runtime = scripts;
    if (runtime == null) return null;
    return runtime.sourceFor(source: source, site: site);
  }

  /// The site an item came back from. A `py` source has exactly one, so an
  /// untagged row (a favourite carried across a re-import, say) still resolves.
  SiteInfo? _scriptSiteOf(SourceInfo source, MediaItem item) {
    final sites = scriptSitesOf(source);
    if (sites.isEmpty) return null;
    final key = item.siteKey;
    if (key != null) {
      for (final site in sites) {
        if (site.key == key) return site;
      }
    }
    return sites.first;
  }

  /// Whether [source] is a media mount (Emby / Jellyfin) rather than a scraper.
  ///
  /// Kept as one predicate because three call sites must agree on it: which
  /// client answers a search, which one answers a detail, and whether 检测 runs
  /// the mount or pulls a config document. A source that disagrees with itself
  /// between those three is how "the card says 58 部 but search is empty" bugs
  /// happen.
  static bool isMountSource(SourceInfo? source) {
    if (source == null) return false;
    return source.type == 'emby' ||
        source.type == 'jellyfin' ||
        source.type == 'webdav';
  }

  /// A client for [source]'s mount, or null when it is not a mount or is not
  /// set up yet. The caller owns the result and must [MediaMount.close] it --
  /// every call site is a short request, and leaking a socket per keystroke is
  /// not worth a connection pool this early.
  ///
  /// Emby / Jellyfin need a token from a login; WebDAV needs the credential
  /// itself, because the protocol has no token exchange. That password is
  /// stored in the source record (local prefs, plain) -- the same place the
  /// original keeps it, and the only way a share can be reopened without asking
  /// the user every launch.
  MediaMount? mountClientOf(SourceInfo? source) {
    if (!isMountSource(source)) return null;
    if (source!.url.trim().isEmpty) return null;
    if (source.type == 'webdav') {
      return WebDavClient(
        baseUrl: source.url,
        username: source.username,
        password: source.password,
        sourceName: source.name,
      );
    }
    if (source.token.isEmpty || source.tokenUserId.isEmpty) return null;
    return EmbyClient(
      baseUrl: source.url,
      token: source.token,
      userId: source.tokenUserId,
      sourceName: source.name,
    );
  }

  /// Headers the player must send along with a stream URL from the current
  /// source. Empty for every source whose URL already carries its credential
  /// (spiders, Emby's `api_key`); a WebDAV share needs Basic auth here.
  Map<String, String> get playbackHeaders {
    final mount = mountClientOf(currentSource);
    if (mount == null) return const {};
    try {
      return mount.playbackHeaders;
    } finally {
      mount.close();
    }
  }

  /// Whether a real search is possible right now: a cat host to run the spider,
  /// a logged-in mount to query, or a stub standing in for either.
  bool get canSearchReal => searchUnavailableReason == SearchUnavailableReason.none;

  /// Why a search cannot reach a source right now, so the page can name the real
  /// cause instead of always blaming the cat runtime. Checked most-specific
  /// first: an IPTV list never supports keyword search regardless of runtime;
  /// a VOD source with no runnable host is the one case the runtime wording
  /// fits; everything else means the selected source has nothing searchable.
  SearchUnavailableReason get searchUnavailableReason {
    if (searchStub != null) return SearchUnavailableReason.none;
    final source = currentSource;

    // 直播 / IPTV: channels are the whole source, there is no keyword search
    // to run and no component is missing.
    if (source != null && source.type == 'live') {
      return SearchUnavailableReason.liveSource;
    }

    if (mountClientOf(source) != null) return SearchUnavailableReason.none;
    if (cmsSitesOf(source).isNotEmpty) return SearchUnavailableReason.none;
    if (scripts != null && scriptSitesOf(source).isNotEmpty) {
      return SearchUnavailableReason.none;
    }

    // A cat / js / tvbox source with a usable address needs the spider host.
    // Only when that host is actually missing does the runtime wording apply.
    if (_catHostAddressOf(source) != null) {
      return spider != null
          ? SearchUnavailableReason.none
          : SearchUnavailableReason.missingRuntime;
    }

    // No source at all, or a source with nothing searchable configured.
    return SearchUnavailableReason.noSites;
  }

  /// The active mount's library, newest first, for the home rails.
  ///
  /// Returns an empty list for "not a mount", "not logged in" and "the server
  /// did not answer" alike: the home page only needs to know what to draw, and
  /// it already has the source card to explain a broken mount. It is never
  /// replaced with sample rows: an empty library must look empty.
  Future<List<MediaItem>> mountLibrary({int limit = 24}) async {
    final mount = mountClientOf(currentSource);
    if (mount == null) return const [];
    try {
      return await mount.library(limit: limit);
    } on Object {
      // A mount that cannot be read draws an empty library; the source card is
      // where the reason belongs, and 检测 is where it gets written down.
      return const [];
    } finally {
      mount.close();
    }
  }

  /// True when the active source is a logged-in mount, i.e. the home page
  /// should draw the server's library rather than the bundled catalogue.
  bool get hasMount => mountClientOf(currentSource) != null;

  /// True when the active source is an M3U / TXT live list. Its channels are
  /// the home rails: there is no site chip and no detail action to run.
  bool get hasLiveHome {
    final source = currentSource;
    return source != null &&
        source.type == 'live' &&
        source.url.trim().isNotEmpty;
  }

  /// The active live list's channel rails, or null for any other source type.
  Future<CatalogueFeed?> liveCatalogue() async {
    final source = currentSource;
    if (source == null || !hasLiveHome) return null;
    return LiveCatalogue(fetch: liveTextStub).load(source);
  }

  /// True when the active source can run in the cat host, i.e. the home page
  /// should draw the source's own rails rather than the bundled catalogue.
  ///
  /// Deliberately keyed on [spiderAddressOf] (strict) rather than the looser
  /// search rule: the front page is drawn from the source or not at all, and a
  /// TVBox config URL that cannot be booted has no rails to offer. Such a
  /// source leaves the page in its "no source" state.
  bool get hasSpiderHome {
    final source = currentSource;
    return source != null && spiderAddressOf(source) != null;
  }

  /// The active 猫源's home rails, or null when the active source does not run
  /// in the cat host.
  ///
  /// Null and an empty feed mean different things: null is "not a spider
  /// source at all", while an empty feed is "this source answered with
  /// nothing". Both are stated on the page, the second with the source's own
  /// site name, and neither is filled in with borrowed titles.
  Future<CatalogueFeed?> spiderCatalogue() async {
    final session = spider;
    final source = currentSource;
    if (session == null || source == null) return null;
    final address = spiderAddressOf(source);
    if (address == null) return null;
    // 首页画的就是 [homeSite] 这一个站点。换站之后这里跟着换，页面才不会一边
    // 顶着新站的名字、一边摆着旧站的片单。
    return SourceCatalogue(
      session,
    ).load(source: source, md5Url: address, site: homeSite);
  }

  /// Runs a keyword search against every enabled site behind the active source.
  /// Returns null when the runtime is unavailable, which the search page reads
  /// as "this query cannot leave the machine" rather than "no results".
  Future<SpiderSearch?> searchReal(String keyword, {bool strict = false}) async {
    final mount = mountClientOf(currentSource);
    if (mount != null) {
      try {
        final items = _applyStrict(await mount.search(keyword), strict, keyword);
        return SpiderSearch(
          groups: [
            SpiderSearchSite(site: currentSource!.name, items: items),
          ],
        );
      } on Object catch (e) {
        return SpiderSearch.failure('$e');
      } finally {
        mount.close();
      }
    }
    final source = currentSource;
    final session = spider;
    final host = _catHostAddressOf(source);
    if (source == null || session == null || host == null) return null;
    final sites = source.searchableSites;
    if (sites.isEmpty) return null;
    return session.search(
      sourceId: host.sourceId,
      md5Url: host.md5Url,
      sites: sites,
      keyword: keyword,
      strict: strict,
    );
  }

  /// Streams search results one site at a time, in completion order, so the UI
  /// can show each site's hits as soon as it responds. Returns null when the
  /// runtime is unavailable.
  Stream<SpiderSearchSite>? searchRealStream(
    String keyword, {
    bool strict = false,
  }) {
    final stub = searchStub;
    if (stub != null) return stub(keyword, strict: strict);

    // A mount answers as a single "site" named after the source, which is the
    // truth: one Emby box is one library, not a list of scraped sites. The
    // search page fans out over `SpiderSearchSite` groups without knowing
    // which kind of source produced them.
    final mount = mountClientOf(currentSource);
    if (mount != null) return _mountSearchStream(mount, keyword, strict);

    final cmsSites = cmsSitesOf(currentSource);
    if (cmsSites.isNotEmpty) {
      return _cmsSearchStream(cmsSites, keyword, strict);
    }

    final pySites = scriptSitesOf(currentSource);
    if (scripts != null && pySites.isNotEmpty) {
      return _scriptSearchStream(currentSource!, pySites, keyword, strict);
    }

    final source = currentSource;
    final session = spider;
    final host = _catHostAddressOf(source);
    if (source == null || session == null || host == null) return null;
    final sites = source.searchableSites;
    if (sites.isEmpty) return null;
    return session.searchStream(
      sourceId: host.sourceId,
      md5Url: host.md5Url,
      sites: sites,
      keyword: keyword,
      strict: strict,
    );
  }

  /// One group, emitted once the library has answered. Cancelling the
  /// subscription still closes the client, because the whole body runs inside
  /// `try/finally` -- the search page cancels on every new keystroke.
  Stream<SpiderSearchSite> _mountSearchStream(
    MediaMount client,
    String keyword,
    bool strict,
  ) async* {
    try {
      final hits = _applyStrict(await client.search(keyword), strict, keyword);
      // Always one group, even when it is empty: an empty group says "your
      // library has nothing matching", which is a different statement from
      // "the search never ran".
      yield SpiderSearchSite(
        site: currentSource?.name ?? '影片库',
        items: hits,
      );
    } finally {
      client.close();
    }
  }

  /// One group per CMS site, emitted as each answers. Same contract as the
  /// spider and script streams so the search page needs no runtime branch.
  Stream<SpiderSearchSite> _cmsSearchStream(
    List<SiteInfo> sites,
    String keyword,
    bool strict,
  ) {
    final controller = StreamController<SpiderSearchSite>();
    controller.onCancel = () {
      if (!controller.isClosed) controller.close();
    };
    Future<void>(() async {
      await Future.wait([
        for (final site in sites) _searchOneCmsSite(site, keyword, strict, controller),
      ]);
      if (!controller.isClosed) await controller.close();
    });
    return controller.stream;
  }

  Future<void> _searchOneCmsSite(
    SiteInfo site,
    String keyword,
    bool strict,
    StreamController<SpiderSearchSite> sink,
  ) async {
    final client = _cmsClient(site);
    try {
      final page = await client.search(keyword);
      if (sink.isClosed) return;
      sink.add(
        SpiderSearchSite(
          site: site.name,
          items: _applyStrict(page.items, strict, keyword),
        ),
      );
    } on Object {
      // One dead CMS interface must not silence the other sites' hits.
    } finally {
      client.close();
    }
  }

  /// Applies 严格 to hits the server matched fuzzily. Emby's `SearchTerm` and a
  /// TVBox source's `searchContent` both return contains-matches, so strict has
  /// to be applied here or the toggle would do nothing on those sources.
  /// Comparison ignores spaces and case, because a library titled `流浪 地球`
  /// should still be an exact hit for `流浪地球`.
  List<MediaItem> _applyStrict(
    List<MediaItem> items,
    bool strict,
    String keyword,
  ) {
    if (!strict) return items;
    final wanted = keyword.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (wanted.isEmpty) return items;
    return items
        .where(
          (item) =>
              item.title.toLowerCase().replaceAll(RegExp(r'\s+'), '') ==
              wanted,
        )
        .toList(growable: false);
  }

  /// One group per script site, emitted as each answers -- the same contract as
  /// the 猫源 stream, so the search page does not care which runtime produced
  /// the rows. A site that fails contributes no group (a dead site is not a
  /// statement that the title does not exist); cancel by unsubscribing, which
  /// closes the controller and stops waiting for the stragglers.
  Stream<SpiderSearchSite> _scriptSearchStream(
    SourceInfo source,
    List<SiteInfo> sites,
    String keyword,
    bool strict,
  ) {
    final controller = StreamController<SpiderSearchSite>();
    controller.onCancel = () {
      if (!controller.isClosed) controller.close();
    };
    Future<void>(() async {
      await Future.wait([
        for (final site in sites)
          _searchOneScriptSite(source, site, keyword, strict, controller),
      ]);
      if (!controller.isClosed) await controller.close();
    });
    return controller.stream;
  }

  Future<void> _searchOneScriptSite(
    SourceInfo source,
    SiteInfo site,
    String keyword,
    bool strict,
    StreamController<SpiderSearchSite> sink,
  ) async {
    try {
      final client = await _scriptClientFor(source, site);
      if (client == null) return;
      final page = await client.search(keyword);
      if (sink.isClosed) return;
      sink.add(
        SpiderSearchSite(
          site: site.name,
          items: _applyStrict(page.items, strict, keyword),
        ),
      );
    } on Object {
      // A source that raises is a source with nothing to show here; the other
      // sites' results still arrive.
    }
  }

  /// Fetches the full record for [item] from its site. Returns null when the
  /// item carries no site key / vod id or the runtime is unavailable.
  ///
  /// A successful answer with play lines is kept in [detailCache] for 15
  /// minutes, so leaving and re-entering the same detail page costs no second
  /// source round-trip. Failures are never cached. [force] bypasses and
  /// refreshes the entry -- that is what the detail page's retry button uses.
  Future<MediaItem?> detailReal(MediaItem item, {bool force = false}) async {
    final key = DetailCache.keyOf(currentSource?.id ?? '', item.siteKey, item.id);
    if (!force) {
      final cached = detailCache.read(key);
      if (cached != null) return cached;
    }
    final full = await _detailRealUncached(item);
    if (full != null && full.playLines.isNotEmpty) {
      detailCache.put(key, full);
    }
    return full;
  }

  /// The uncached source round-trip behind [detailReal].
  Future<MediaItem?> _detailRealUncached(MediaItem item) async {
    final stub = detailStub;
    if (stub != null) return stub(item);

    // 组件条目由 siteKey 标记，详情链接放在 id 上（CapyPlayer 推荐 id=link）。
    // loadDetail 是组件的二次解析出口，返回播放线路 / 季集 / 简介补充。
    final siteKey = item.siteKey;
    if (siteKey != null && siteKey.startsWith('widget:')) {
      final widgetId = siteKey.substring('widget:'.length);
      WidgetInfo? widget;
      for (final raw in _settings.widgetItems) {
        if (raw['id'] == widgetId) {
          widget = WidgetInfo.fromJson(raw);
          break;
        }
      }
      final runtime = widgets;
      if (widget == null || runtime == null) return null;
      try {
        final detail = await runtime.detail(widget.scriptPath, item.id);
        if (detail == null) return null;
        final lines = <PlayLine>[
          for (final line in detail.lines)
            PlayLine(
              name: line.name,
              episodes: [PlayEpisode(label: '正片', url: line.url)],
            ),
        ];
        if (detail.episodes.isNotEmpty) {
          lines.add(
            PlayLine(
              name: '组件',
              episodes: [
                for (final episode in detail.episodes)
                  PlayEpisode(label: episode.label, url: episode.url),
              ],
            ),
          );
        }
        return item.withDetail(
          title: detail.title.isEmpty ? item.title : detail.title,
          overview: item.overview,
          categories: detail.tags.isEmpty ? item.categories : detail.tags,
          actors: detail.cast.isEmpty ? item.actors : detail.cast,
          episodes: [
            for (final episode in detail.episodes) episode.label,
          ],
          playLines: lines,
        );
      } on Object {
        return null;
      }
    }

    final mount = mountClientOf(currentSource);
    if (mount != null) {
      try {
        return await mount.detail(item);
      } on Object {
        // A detail that cannot be read leaves the list row on screen; the
        // player will say the URL is missing rather than the page dying.
        return null;
      } finally {
        mount.close();
      }
    }

    final cmsSource = currentSource;
    if (cmsSource != null && cmsSitesOf(cmsSource).isNotEmpty) {
      final site = _cmsSiteOf(cmsSource, item);
      if (site == null) return null;
      final client = _cmsClient(site);
      try {
        return await client.detail(item.id);
      } on Object {
        // A CMS interface that cannot answer leaves the row on screen; the
        // player then says the URL is missing rather than the page dying.
        return null;
      } finally {
        client.close();
      }
    }

    final pySites = scriptSitesOf(currentSource);
    if (scripts != null && pySites.isNotEmpty) {
      final source = currentSource!;
      final site = _scriptSiteOf(source, item);
      if (site == null) return null;
      try {
        final client = await _scriptClientFor(source, site);
        if (client == null) return null;
        return await client.detail(item);
      } on Object {
        // A TVBox source that cannot answer leaves the row on screen; the
        // player then says the URL is missing rather than the page dying.
        return null;
      }
    }

    final session = spider;
    if (session == null) return null;
    final source = currentSource;
    final host = _catHostAddressOf(source);
    if (source == null || host == null) return null;
    final site = siteKey == null ? null : siteOf(host.sourceId, siteKey);
    if (site == null) return null;
    // The search list's vod_id is the id the source uses for a detail lookup.
    final vodId = item.id;
    if (vodId.isEmpty) return null;
    return session.detail(
      sourceId: host.sourceId,
      md5Url: host.md5Url,
      site: site,
      vodId: vodId,
    );
  }

  /// Resolves the play URL for one episode of [item]. Returns null when the
  /// item carries no site / vod id or the runtime cannot produce a URL. The
  /// detail page prefers the URLs already parsed into [item.playLines]; this
  /// is the fallback that asks the source's `play` action directly.
  Future<String?> playReal(
    MediaItem item, {
    String? flag,
    int? nid,
  }) async {
    final target = await playTargetReal(item, flag: flag, nid: nid);
    return target?.url;
  }

  /// The URL **and** the headers the player must send to open one episode.
  ///
  /// Headers matter for two of the three source kinds and are empty for the
  /// third: a WebDAV share needs Basic auth, a TVBox source may demand the
  /// referer it scraped with, and an Emby stream carries its token in the URL.
  /// Returning them together is what lets the caller open the player once
  /// instead of resolving, then discovering a second answer.
  Future<PlayTarget?> playTargetReal(
    MediaItem item, {
    String? flag,
    int? nid,
  }) async {
    final mount = mountClientOf(currentSource);
    if (mount != null) {
      try {
        // `detail` already wrote every episode's URL into the play lines, and
        // the player prefers those. Reaching here means a card whose detail was
        // never fetched, so fall back to the item's own stream.
        final episodes = [
          for (final line in item.playLines) ...line.episodes,
        ];
        final index = nid ?? 0;
        final url = (index >= 0 && index < episodes.length)
            ? episodes[index].url
            : mount.streamUrl(item.id);
        if (url.isEmpty) return null;
        return PlayTarget(url: url, headers: mount.playbackHeaders);
      } finally {
        mount.close();
      }
    }

    final cmsSource = currentSource;
    if (cmsSource != null && cmsSitesOf(cmsSource).isNotEmpty) {
      final site = _cmsSiteOf(cmsSource, item);
      if (site == null) return null;
      final client = _cmsClient(site);
      try {
        return await client.playTarget(item, flag: flag, nid: nid);
      } on Object {
        return null;
      } finally {
        client.close();
      }
    }

    final pySites = scriptSitesOf(currentSource);
    if (scripts != null && pySites.isNotEmpty) {
      return _scriptPlayTarget(currentSource!, item, flag: flag, nid: nid);
    }

    final session = spider;
    final host = _catHostAddressOf(currentSource);
    if (session == null || host == null) return null;
    final siteKey = item.siteKey;
    final site = siteKey == null ? null : siteOf(host.sourceId, siteKey);
    if (site == null) return null;
    final vodId = item.id;
    if (vodId.isEmpty) return null;
    final target = await session.playTarget(
      sourceId: host.sourceId,
      md5Url: host.md5Url,
      site: site,
      vodId: vodId,
      flag: flag,
      nid: nid,
    );
    if (target == null || target.url.isEmpty) return null;
    return PlayTarget(url: target.url, headers: target.headers);
  }

  /// Asks a TVBox source's `playerContent` about one episode.
  ///
  /// The id passed along is the episode's own address from the play line, which
  /// is what the source's `playerContent(flag, id, vipFlags)` expects -- its
  /// site key already rode along on the item, so no lookup is needed here.
  Future<PlayTarget?> _scriptPlayTarget(
    SourceInfo source,
    MediaItem item, {
    String? flag,
    int? nid,
  }) async {
    final site = _scriptSiteOf(source, item);
    if (site == null) return null;
    final lines = item.playLines;
    PlayLine? line;
    if (flag != null) {
      for (final candidate in lines) {
        if (candidate.name == flag) {
          line = candidate;
          break;
        }
      }
    }
    line ??= lines.isEmpty ? null : lines.first;
    if (line == null || line.episodes.isEmpty) return null;
    final index = (nid ?? 0).clamp(0, line.episodes.length - 1);
    final id = line.episodes[index].url;
    if (id.isEmpty) return null;
    try {
      final client = await _scriptClientFor(source, site);
      if (client == null) return null;
      final answer = await client.playTarget(flag: line.name, id: id);
      if (answer == null || answer.url.isEmpty) return null;
      return PlayTarget(url: answer.url, headers: answer.headers);
    } on Object {
      // A source that cannot answer leaves the player closed; the page already
      // owns the "cannot play this" wording.
      return null;
    }
  }

  /// The saved position for [item], for 续播, together with the duration it was
  /// recorded against.
  ///
  /// Matches a history row by title and, for a series, by the episode index;
  /// returns null when the title has never been watched or was finished. A
  /// resume position of zero (or a nearly-finished one) is not worth seeking
  /// to, so it is treated as absent.
  ///
  /// The total is handed along because the store cannot tell whether the row
  /// was recorded on the same cut the player is about to open; only the player
  /// learns the real duration. See `PlaybackClock`.
  ResumePoint? resumePointFor(MediaItem item, {int? episodeIndex}) {
    for (final e in _history) {
      if (e.title != item.title) continue;
      if (episodeIndex != null && e.episodeIndex != episodeIndex) continue;
      final ms = e.positionMs;
      if (ms <= 0) continue;
      // Skip if it was watched to the end (a fresh play, not a resume).
      if (e.durationMs > 0 && ms >= e.durationMs - 3000) continue;
      return ResumePoint(positionMs: ms, totalMs: e.durationMs);
    }
    return null;
  }

  /// Records (or updates) the watch history when the player closes, so 续播
  /// resumes from here next time. [episodeIndex] is null for a film; [lineName]
  /// is the play line's name (may be empty). A film's episode label is the title
  /// itself; a series uses its episode label from [item.episodes].
  Future<void> recordPlayback(
    MediaItem item, {
    required int? episodeIndex,
    required int positionMs,
    required int durationMs,
    required String lineName,
  }) async {
    final source = currentSource;
    if (source == null) return;
    final siteKey = item.siteKey;
    final vodId = item.id;

    // The history key needs a stable vod id; the demo catalogue's card id is
    // the fixture id, which is fine for demo continuity but won't match a real
    // source lookup. Real records carry the source's own vod_id in `id`.
    final key = '${source.id}|${siteKey ?? ''}|$vodId';

    String episodeLabel;
    if (episodeIndex == null) {
      episodeLabel = item.title; // film
    } else if (episodeIndex >= 0 && episodeIndex < item.episodes.length) {
      episodeLabel = item.episodes[episodeIndex];
    } else {
      episodeLabel = '第${episodeIndex + 1}集';
    }

    await putHistory(
      HistoryEntry(
        key: key,
        sourceId: source.id,
        title: item.title,
        poster: item.image ?? '',
        episode: episodeLabel,
        episodeIndex: episodeIndex ?? 0,
        positionMs: positionMs,
        durationMs: durationMs,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        siteKey: siteKey,
        vodId: vodId,
        flag: lineName.isEmpty ? null : lineName,
        sourceName: source.name,
      ),
    );
  }

  /// 上次实际能播的线路名：先读设置（切换时立刻写），再退回历史行的 flag。
  /// 线路列表换了顺序也不能按 index 记，所以这里存名字。
  String? rememberedPlayLine(MediaItem item) =>
      _settings.playLines[item.id] ?? historyFor(item)?.flag;

  Future<void> savePlayLine(MediaItem item, String lineName) async {
    if (lineName.isEmpty) return;
    if (_settings.playLines[item.id] == lineName) return;
    await updateSettings(
      _settings.copyWith(playLines: {..._settings.playLines, item.id: lineName}),
    );
  }

  /// 打开作品/播放时该选哪条线路。没记住或名字已不存在时回到第一条。
  int playLineFor(MediaItem item) {
    final flag = rememberedPlayLine(item);
    if (flag == null || flag.isEmpty) return 0;
    final index = item.playLines.indexWhere((line) => line.name == flag);
    return index < 0 ? 0 : index;
  }

  /// Home categories for the active home site, e.g. 电影 / 电视剧.
  Future<List<SpiderClass>> homeCategoriesReal() async {
    final site = homeSite;
    if (site == null) return const [];
    if (hasCmsHome) {
      final client = _cmsClient(site);
      try {
        return await client.home();
      } finally {
        client.close();
      }
    }
    final session = spider;
    final host = _catHostAddressOf(currentSource);
    if (session == null || host == null) return const [];
    return await session.home(
          sourceId: host.sourceId,
          md5Url: host.md5Url,
          site: site,
        ) ??
        const [];
  }

  /// The browse panel's data: the home site's categories and, per category, the
  /// filter groups it offers.
  ///
  /// This asks for the whole `home` answer rather than reusing [spiderCatalogue],
  /// because the catalogue only needs the rails and drops `filters` on the
  /// floor. Null when no site is selected or the source did not answer.
  Future<SpiderHome?> browseHome() async {
    final source = currentSource;
    final site = homeSite;
    if (source == null || site == null) return null;
    if (hasCmsHome) {
      final client = _cmsClient(site);
      try {
        return await client.homeFull();
      } finally {
        client.close();
      }
    }
    if (hasScriptHome) {
      final client = await _scriptClientFor(source, site);
      return client?.homeFull();
    }
    final session = spider;
    final host = _catHostAddressOf(source);
    if (session == null || host == null) return null;
    return session.homeFull(
      sourceId: host.sourceId,
      md5Url: host.md5Url,
      site: site,
    );
  }

  /// One page of category [tid] on the home site, for the grid page.
  ///
  /// Both runtimes answer through this method -- which one serves the source is
  /// not the grid's business. Items carry their site key so a detail page
  /// opened from the grid plays from the same site the grid asked.
  ///
  /// [filters] are the browse panel's picks (`class` / `area` / `year` / `by`);
  /// an empty map asks for the category as-is.
  Future<CategoryPage> categoryPageReal(
    String tid, {
    int page = 1,
    Map<String, String> filters = const {},
    String? siteKey,
  }) async {
    final source = currentSource;
    // 省略 siteKey 时用 homeSite（网格「查看全部」等入口）；给出时按卡片所属
    // 站点定位，口径与 detailReal 一致——folder 二级列表必须从同一站点取。
    final site = siteKey == null ? homeSite : siteOf(source?.id ?? '', siteKey);
    if (source == null || site == null) {
      return const CategoryPage.failure('没有可用的站点');
    }
    if (hasCmsHome) {
      final client = _cmsClient(site);
      try {
        return _pageOf(
          await client.category(tid, page: '$page', filters: filters),
          site.key,
        );
      } finally {
        client.close();
      }
    }
    if (hasScriptHome) {
      final client = await _scriptClientFor(source, site);
      if (client == null) {
        return CategoryPage.failure(scripts?.lastError ?? '脚本宿主没有启动');
      }
      // A TVBox source takes the same conditions as its `extend`, with
      // `filter` telling it the conditions are real.
      return _pageOf(
        await client.category(
          tid,
          page: '$page',
          filter: filters.isNotEmpty,
          extend: filters,
        ),
        site.key,
      );
    }
    final session = spider;
    final host = _catHostAddressOf(source);
    if (session == null || host == null) {
      return const CategoryPage.failure('猫源宿主没有启动');
    }
    return _pageOf(
      await session.category(
        sourceId: host.sourceId,
        md5Url: host.md5Url,
        site: site,
        tid: tid,
        page: '$page',
        filters: filters,
      ),
      site.key,
    );
  }

  CategoryPage _pageOf(SpiderList list, String siteKey) => CategoryPage(
    items: [for (final item in list.items) item.withSiteKey(siteKey)],
    page: list.page,
    pageCount: list.pageCount,
    total: list.total,
  );

  /// Category feed for one `tid`. Empty when the upstream site has no fresh
  /// feed for that category.
  Future<List<MediaItem>> categoryReal(String tid) async {
    final source = currentSource;
    final site = homeSite;
    if (source == null || site == null) return const [];
    if (hasCmsHome) {
      final client = _cmsClient(site);
      try {
        final page = await client.category(tid);
        return [for (final item in page.items) item.withSiteKey(site.key)];
      } finally {
        client.close();
      }
    }
    final session = spider;
    final host = _catHostAddressOf(source);
    if (session == null || host == null) return const [];
    final list = await session.category(
      sourceId: host.sourceId,
      md5Url: host.md5Url,
      site: site,
      tid: tid,
    );
    return [for (final item in list.items) item.withSiteKey(site.key)];
  }

  // -------------------------------------------------------------------------
  // 追更（Trakt / Bangumi）
  // -------------------------------------------------------------------------

  /// 已登录的平台账号。token 只保存在本机，不进备份。
  List<FollowAccount> get followAccounts => List.unmodifiable(_followAccounts);

  FollowAccount? followAccount(FollowPlatform platform) {
    for (final account in _followAccounts) {
      if (account.platform == platform) return account;
    }
    return null;
  }

  /// 当前选中的追更平台。没登录任何账号时为 none，UI 如实显示空态。
  FollowPlatform get followPlatform {
    if (_selectedFollowPlatform != FollowPlatform.none &&
        followAccount(_selectedFollowPlatform)?.isLoggedIn == true) {
      return _selectedFollowPlatform;
    }
    // 存储的平台没登录时，退回到唯一已登录的那个。
    for (final platform in FollowPlatform.values) {
      if (platform != FollowPlatform.none && followAccount(platform)?.isLoggedIn == true) {
        return platform;
      }
    }
    return FollowPlatform.none;
  }

  List<FollowEntry> get follows => List.unmodifiable(_follows);

  bool isFollowed(String key) => _follows.any((entry) => entry.key == key);

  Future<void> setFollowPlatform(FollowPlatform platform) async {
    if (_selectedFollowPlatform == platform) return;
    _selectedFollowPlatform = platform;
    notifyListeners();
    await _prefs.setString(_kFollowPlatform, platform.storageKey);
  }

  /// 保存或更新一个平台的登录凭据。
  Future<void> saveFollowAccount(FollowAccount account) async {
    final i = _followAccounts.indexWhere((a) => a.platform == account.platform);
    if (i >= 0) {
      _followAccounts[i] = account;
    } else {
      _followAccounts.add(account);
    }
    notifyListeners();
    await _persistFollowAccounts();
    // 登录第一个账号时自动选为当前平台。
    if (followPlatform == FollowPlatform.none && account.isLoggedIn) {
      await setFollowPlatform(account.platform);
    }
  }

  Future<void> removeFollowAccount(FollowPlatform platform) async {
    _followAccounts.removeWhere((a) => a.platform == platform);
    _follows.removeWhere((e) => e.platform == platform);
    if (followPlatform == platform) await setFollowPlatform(FollowPlatform.none);
    notifyListeners();
    await _persistFollowAccounts();
    await _persistFollows();
  }

  /// 加入追更：本地去重，真实平台写入由 FollowClient 完成后再调这里。
  Future<void> addFollow(FollowEntry entry) async {
    if (_follows.any((e) => e.key == entry.key)) return;
    _follows.insert(0, entry);
    notifyListeners();
    await _persistFollows();
  }

  Future<void> removeFollow(String key) async {
    final before = _follows.length;
    _follows.removeWhere((e) => e.key == key);
    if (_follows.length == before) return;
    notifyListeners();
    await _persistFollows();
  }

  /// 用服务端返回的真实列表覆盖本地追更缓存。
  Future<void> replaceFollows(List<FollowEntry> entries) async {
    _follows
      ..clear()
      ..addAll(entries);
    notifyListeners();
    await _persistFollows();
  }

  // -------------------------------------------------------------------------
  // 短剧追更（从原资源跟踪季集，不依赖云预约）
  // -------------------------------------------------------------------------

  List<ShortDramaFollow> get shortDramaFollows =>
      List.unmodifiable(_shortDramaFollows);

  bool isShortDramaFollowed(String key) =>
      _shortDramaFollows.any((entry) => entry.key == key);

  /// 有更新但用户还没进追更页看过。导航红点读它。
  bool get hasUnreadShortDramaUpdate =>
      _shortDramaFollows.any((entry) => entry.hasUpdate);

  Future<void> addShortDramaFollow(ShortDramaFollow entry) async {
    if (_shortDramaFollows.any((e) => e.key == entry.key)) return;
    _shortDramaFollows.insert(0, entry);
    notifyListeners();
    await _persistShortDramaFollows();
  }

  Future<void> removeShortDramaFollow(String key) async {
    final before = _shortDramaFollows.length;
    _shortDramaFollows.removeWhere((entry) => entry.key == key);
    if (_shortDramaFollows.length == before) return;
    notifyListeners();
    await _persistShortDramaFollows();
  }

  /// 检查完成后写回新快照；[markRead] 为 true 时同时清掉红点。
  Future<void> replaceShortDramaFollows(
    List<ShortDramaFollow> entries, {
    bool markRead = false,
  }) async {
    _shortDramaFollows
      ..clear()
      ..addAll(markRead
          ? entries.map((e) => e.copyWith(hasUpdate: false))
          : entries);
    notifyListeners();
    await _persistShortDramaFollows();
  }

  /// 进入追剧页后的红点已读：只清未读标记，不改快照/检查时刻/更新文案。
  /// 与 [replaceShortDramaFollows] 的 markRead 区分：后者是检查完成后写回，
  /// 这里只是看过，不能把「最后更新」「已更新」这些信息抹掉。
  Future<void> markShortDramaRead() async {
    if (!_shortDramaFollows.any((entry) => entry.hasUpdate)) return;
    for (var i = 0; i < _shortDramaFollows.length; i++) {
      final entry = _shortDramaFollows[i];
      if (entry.hasUpdate) {
        _shortDramaFollows[i] = entry.copyWith(hasUpdate: false);
      }
    }
    notifyListeners();
    await _persistShortDramaFollows();
  }

  Future<void> _persistShortDramaFollows() async {
    await _prefs.setString(
      _kShortDramaFollows,
      jsonEncode(_shortDramaFollows.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistFollowAccounts() async {
    await _prefs.setString(
      _kFollowAccounts,
      jsonEncode(_followAccounts.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistFollows() async {
    await _prefs.setString(
      _kFollows,
      jsonEncode(_follows.map((e) => e.toJson()).toList()),
    );
  }

  // -------------------------------------------------------------------------
  // Sources
  // -------------------------------------------------------------------------

  List<SourceInfo> get sources => List.unmodifiable(_sources);

  /// Sources that can actually take part in a keyword search.
  ///
  /// An IPTV / live list carries channels (`channelCount`) but no sites, so
  /// ticking it in 「搜索哪些资源」 widens nothing and only suggests a search
  /// that can never run. [searchUnavailableReason] already treats it as a
  /// non-search source; keep the picker on the same rule.
  List<SourceInfo> get searchableSources =>
      List.unmodifiable(_sources.where((s) => s.type != 'live'));

  String? get currentSourceId => _current;

  SourceInfo? get currentSource {
    for (final s in _sources) {
      if (s.id == _current) return s;
    }
    return _sources.isNotEmpty ? _sources.first : null;
  }

  /// Switches the active source and persists the choice. The original stores
  /// the id JSON-quoted under `flutter.current`; we keep the raw string here
  /// and only quote it when it is read back from disk.
  Future<void> selectSource(String id) async {
    if (id == _current) return;
    // 「重新选择一次这个源即可刷新」——切走再切回时详情缓存也要跟着失效，
    // 否则用户按提示操作后仍看到上一次的剧集列表。
    detailCache.drop(id);
    _dropScriptFeed();
    _current = id;
    await _prefs.setString(_kCurrent, jsonEncode(id));
    notifyListeners();
  }

  /// The sites declared by one source's config, enabled or not.
  List<SiteInfo> sitesOf(String sourceId) {
    for (final source in _sources) {
      if (source.id == sourceId) return source.sites;
    }
    return const [];
  }

  /// Sites the active source contributes to search and to the category rows.
  List<SiteInfo> get activeSites => currentSource?.searchableSites ?? const [];

  /// The site the home feed claims to come from.
  ///
  /// The original stores this as `homeSite` on the source;
  /// when the config has not named one -- or the user disabled it -- the first
  /// enabled site stands in, which is also what the original does. Null means
  /// there is nothing to show a name for.
  SiteInfo? get homeSite {
    final source = currentSource;
    if (source == null) return null;
    // A single-file script source (`main.py`, `main.js`) declares no sites of
    // its own -- it *is* one site, synthesised by [scriptSitesOf]. Reading only
    // `source.sites` here left the header saying 「全部站点」 for a source that
    // was answering the front page from one perfectly real site.
    final declared = _declaredSites(source);
    for (final site in declared) {
      if (site.key == source.homeSite && site.enabled) return site;
    }
    final enabled = [
      for (final site in declared)
        if (site.enabled) site,
    ];
    return enabled.isEmpty ? null : enabled.first;
  }

  /// The sites a source really has: the declared list, or the single site a
  /// one-file script source stands for. Everything that resolves a key to a
  /// name goes through this, so a `main.py` source is not nameless everywhere
  /// except the header.
  List<SiteInfo> _declaredSites(SourceInfo source) =>
      source.sites.isNotEmpty ? source.sites : scriptSitesOf(source);

  /// One site of one source by key, enabled or not.
  SiteInfo? siteOf(String sourceId, String? siteKey) {
    if (siteKey == null || siteKey.isEmpty) return null;
    for (final source in _sources) {
      if (source.id != sourceId) continue;
      for (final site in _declaredSites(source)) {
        if (site.key == siteKey) return site;
      }
    }
    return null;
  }

  /// Hands a card's raw `action` instruction back to the source that produced
  /// the card. Config-panel sources (csp_ConfigCAT / csp_MyCloudCAT / csp_MarketCAT)
  /// own the meaning of their instructions: the shell forwards the string
  /// verbatim and never enumerates or reinterprets it. Returns true only when
  /// the source was reached and answered; false leaves the UI free to say so.
  ///
  /// The card carries a `siteKey`; find the source owning that site so a card
  /// still routes correctly after the user switches platforms.
  Future<bool> sourceAction(MediaItem item) async {
    final instruction = item.action?.trim() ?? '';
    if (instruction.isEmpty) return false;
    final siteKey = item.siteKey;
    SourceInfo? owner;
    SiteInfo? site;
    for (final source in _sources) {
      for (final candidate in scriptSitesOf(source)) {
        if (siteKey != null && candidate.key == siteKey) {
          owner = source;
          site = candidate;
          break;
        }
      }
      if (owner != null) break;
    }
    // An untagged card from a single-site source still resolves to that source.
    owner ??= currentSource;
    if (owner == null) return false;
    site ??= _scriptSiteOf(owner, item);
    if (site == null) return false;
    try {
      final client = await _scriptClientFor(owner, site);
      if (client == null) return false;
      final reply = await client.action(instruction);
      return reply != null;
    } on Object {
      return false;
    }
  }

  /// Display name for a `siteKey` that history / favourites / cards carry.
  /// Returns [fallback] when the key is unknown (its source was deleted, or the
  /// record predates sites) so callers never have to print a raw key.
  String siteNameOf(String sourceId, String? siteKey, {String fallback = ''}) {
    return siteOf(sourceId, siteKey)?.name ?? fallback;
  }

  /// Display name for a site key when the caller does not know the source --
  /// cards and favourites carry only `siteKey`. Falls back when the key is
  /// unknown (the source was deleted, or the record predates sites).
  String siteNameOfKey(String? siteKey, {String fallback = ''}) {
    if (siteKey == null || siteKey.isEmpty) return fallback;
    for (final source in _sources) {
      for (final site in _declaredSites(source)) {
        if (site.key == siteKey) return site.name;
      }
    }
    return fallback;
  }

  /// Points the home feed at another site, mirroring the original's `homeSite`.
  Future<void> selectHomeSite(String siteKey) async {
    final index = _sources.indexWhere((source) => source.id == _current);
    if (index < 0) return;
    if (_sources[index].homeSite == siteKey) return;
    _sources[index] = _sources[index].copyWith(homeSite: siteKey);
    // The previous site's category batch belongs to a page that is no longer
    // shown; stop it before it queues more requests on a serial host.
    _dropScriptFeed();
    await _persistSources();
    notifyListeners();
  }

  /// Sites behind [selection] (null = every source), de-duplicated by display
  /// name so two sources that both ship 玩偶 produce one chip, not two.
  ///
  /// This is the single junction every page reads from. Search fans out over
  /// it, and the resource page's counts come from it, so adding or deleting a
  /// source changes what the whole app sees without any page knowing how.
  List<SiteInfo> sitesForSelection(Set<String>? selection) {
    final out = <String, SiteInfo>{};
    for (final source in _sources) {
      if (selection != null && !selection.contains(source.id)) continue;
      for (final site in source.searchableSites) {
        out.putIfAbsent(site.name, () => site);
      }
    }
    return List.unmodifiable(out.values);
  }

  /// Sites a *search* should fan out to. `null` selection already means every
  /// source, so aggregation only widens an explicit selection: when the user
  /// picked one source, include every other source of the same type as well
  /// (the setting's wording is 「同时搜索该类型的全部资源」).
  ///
  /// Kept separate from [sitesForSelection] on purpose: the resource page's
  /// counts read that one, and aggregation must not change what it reports.
  List<SiteInfo> sitesForSearch(
    Set<String>? selection, {
    bool? aggregate,
    String? mode,
  }) {
    // 1.1.9「聚合搜索」三态：off 不聚合；emby 只聚合挂载源族；tvbox 只聚合
    // 爬虫源族。旧调用方传 bool aggregate，等价全类型聚合，保留兼容。
    final resolved = mode ?? (aggregate == true ? 'all' : 'off');
    if (resolved == 'off' || selection == null || selection.isEmpty) {
      return sitesForSelection(selection);
    }
    final inFamily = _sources.where(
      (source) =>
          selection.contains(source.id) && _inAggregateFamily(source.type, resolved),
    );
    final types = inFamily.map((source) => source.type).toSet();
    if (types.isEmpty) return sitesForSelection(selection);
    final expanded = <String>{
      ...selection,
      for (final source in _sources)
        if (types.contains(source.type) && _inAggregateFamily(source.type, resolved))
          source.id,
    };
    return sitesForSelection(expanded);
  }

  /// Emby 族是媒体挂载（Emby / Jellyfin / WebDAV），TVBox 族是爬虫源；
  /// 其余类型（IPTV 等）两族都不认，保持旧版只聚合同类型的边界。
  static bool _inAggregateFamily(String type, String mode) {
    final mount = type == 'emby' || type == 'jellyfin' || type == 'webdav';
    if (mode == 'emby') return mount;
    if (mode == 'tvbox') return !mount && type != 'live';
    return true; // 'all' 旧行为：任何类型都按同类型聚合。
  }

  /// Silences or re-enables one site inside a source.
  Future<void> toggleSite(String sourceId, String siteKey) async {
    final index = _sources.indexWhere((source) => source.id == sourceId);
    if (index < 0) return;
    final source = _sources[index];
    final siteIndex = source.sites.indexWhere((site) => site.key == siteKey);
    if (siteIndex < 0) return;
    final updated = source.withSite(
      source.sites[siteIndex].copyWith(
        enabled: !source.sites[siteIndex].enabled,
      ),
    );
    _sources[index] = updated;
    await _persistSources();
    notifyListeners();
  }

  /// Replaces a source's site list wholesale -- what a successful config parse
  /// does. Keeps the source's other fields (name, url, metrics) untouched.
  Future<void> replaceSites(String sourceId, List<SiteInfo> sites) async {
    final index = _sources.indexWhere((source) => source.id == sourceId);
    if (index < 0) return;
    _sources[index] = _sources[index].copyWith(sites: sites);
    await _persistSources();
    notifyListeners();
  }

  /// Runs 检测 against a spider source: boots it in the host, reads its home
  /// screen, writes the numbers back onto the source and returns the report so
  /// the caller can say what happened. Inert: a dead source comes back as a
  /// failed report, never an exception.
  ///
  /// Ask one site for real data, without touching the site list.
  ///
  /// A site that answers no categories is as unusable as one that times out:
  /// neither can feed the home page or a search. The caller decides what a
  /// failure means for the site's switch, so this check itself never writes
  /// to the store and never throws -- one dead interface must not stop a
  /// hundred-site bulk check run.
  Future<SiteProbeReport> probeSite(SourceInfo source, SiteInfo site) async {
    final stub = siteProbeStub;
    if (stub != null) return stub(source, site);

    final watch = Stopwatch()..start();
    SpiderHome? home;
    String? error;
    try {
      if (CmsSource.isCmsSite(site)) {
        final client = _cmsClient(site);
        try {
          home = await client.homeFull();
          error = client.lastError;
        } finally {
          client.close();
        }
      } else if (scripts != null && isRuntimeApi(site.api)) {
        final client = await _scriptClientFor(source, site);
        if (client == null) {
          error = scripts!.lastError ?? '脚本宿主没有启动';
        } else {
          home = await client.homeFull();
        }
      } else {
        final address = spiderAddressOf(source);
        final session = spider;
        if (session == null || address == null) {
          error = '这个站点暂时无法检测';
        } else {
          home = await session.homeFull(
            sourceId: source.id,
            md5Url: address,
            site: site,
          );
        }
      }
    } on Object catch (e) {
      error = '$e';
    }
    watch.stop();
    final latency = watch.elapsedMilliseconds;
    if (home == null || home.classes.isEmpty) {
      return SiteProbeReport.failure(
        error ?? '没有返回分类',
        latencyMs: latency,
      );
    }
    return SiteProbeReport.success(
      latencyMs: latency,
      count: home.classes.length,
    );
  }

  /// A mount is checked by asking the server for its library counts, which is
  /// the same question ("does this source have anything to show?") answered the
  /// only way a mount can answer it. [md5Url] is ignored for those.
  Future<ProbeReport> probeSource(SourceInfo source, String md5Url) async {
    final mount = mountClientOf(source);
    if (mount != null) {
      try {
        final report = await mount.probe();
        await applyProbe(source.id, report);
        return report;
      } finally {
        mount.close();
      }
    }

    final runtime = scripts;
    if (runtime != null && scriptSitesOf(source).isNotEmpty) {
      // 检测是「这个源到底能给我什么」的唯一时机，也正好是展开聚合源的时机：
      // 一个 main.py 声明的平台只有跑起来才知道，展开后写回，站点 chip 与
      // 首页/搜索/详情才对得上。
      final effective = await _expandPySites(source);
      final sites = scriptSitesOf(effective);
      final site = scriptHomeSiteOf(effective) ?? sites.first;
      final client = await runtime.sourceFor(source: effective, site: site);
      if (client == null) {
        final failed = ProbeReport.failure(
          runtime.lastError ?? '脚本宿主没有启动',
        );
        await applyProbe(source.id, failed);
        return failed;
      }
      final report = await client.probe(siteCount: sites.length);
      await applyProbe(source.id, report);
      return report;
    }

    final cmsSites = cmsSitesOf(source);
    if (cmsSites.isNotEmpty) {
      final site = cmsHomeSiteOf(source) ?? cmsSites.first;
      final client = _cmsClient(site);
      try {
        final report = await client.probe(siteCount: cmsSites.length);
        await applyProbe(source.id, report);
        return report;
      } finally {
        client.close();
      }
    }

    final session = spider;
    if (session == null) {
      return const ProbeReport.failure('没有可用的源运行时，先加载源文件');
    }
    // 订阅源的站点清单以 bundle 为准：新加的源还没有站点，而已有的源可能
    // 存着过时/串到别的订阅上的站点名（拿它们去请求只会全部失败）。检测前
    // 总是从订阅重新解析并校正，用户手动禁用的站点按 key 保留 enabled 状态。
    // 解析失败时：原本有站点就退回旧清单继续检测，原本没站点才明确报错。
    var effective = source;
    if (md5Url.isNotEmpty) {
      final resolved = await session.resolveSites(md5Url);
      if (resolved.ok) {
        final previous = {for (final s in effective.sites) s.key: s};
        final corrected = resolved.sites
            .map((s) => previous.containsKey(s.key)
                ? s.copyWith(enabled: previous[s.key]!.enabled)
                : s)
            .toList(growable: false);
        await replaceSites(effective.id, corrected);
        // homeSite 指向的站点若已不在新清单里，SourceProbe 会退回第一个站点。
        effective = effective.copyWith(sites: corrected);
      } else if (effective.sites.isEmpty) {
        final failed = ProbeReport.failure(
          resolved.error ?? '拉取站点失败',
        );
        await applyProbe(source.id, failed);
        return failed;
      }
    }
    final report = await SourceProbe(session).run(
      source: effective,
      md5Url: md5Url,
    );
    await applyProbe(source.id, report);
    return report;
  }

  /// Expands an aggregate Python file into the platforms it declares and writes
  /// the result back, returning the source to use from here on.
  ///
  /// Nothing to expand (an ordinary single-site file, or a runtime that cannot
  /// be started right now) returns [source] unchanged -- 检测 then fails on its
  /// own terms instead of reporting a second, unrelated problem.
  Future<SourceInfo> _expandPySites(SourceInfo source) async {
    final runtime = scripts;
    if (runtime == null) return source;
    final sites = await runtime.expandSites(source);
    if (sites == null || sites.isEmpty) return source;
    final index = _sources.indexWhere((existing) => existing.id == source.id);
    if (index < 0) return source;
    // A home site that pointed at the file which just expanded no longer
    // exists; fall back to its first platform. An empty home site stays empty
    // -- [scriptHomeSiteOf] already knows how to pick one.
    final home = _sources[index].homeSite;
    final kept = home.isEmpty || sites.any((site) => site.key == home)
        ? home
        : _firstScriptKey(sites) ?? home;
    final updated = _sources[index].copyWith(sites: sites, homeSite: kept);
    _sources[index] = updated;
    await _persistSources();
    notifyListeners();
    return updated;
  }

  static String? _firstScriptKey(List<SiteInfo> sites) {
    for (final site in sites) {
      if (isRuntimeApi(site.api)) return site.key;
    }
    return null;
  }

  /// Writes a 检测 result onto one source and persists it.  ///
  /// A failed check keeps whatever latency it measured -- the user waited that
  /// long -- but drops the counts: leaving a stale `58 部` on a source that just
  /// failed is exactly the borrowed number the card must not show.
  Future<void> applyProbe(String sourceId, ProbeReport report) async {
    final index = _sources.indexWhere((source) => source.id == sourceId);
    if (index < 0) return;
    // 重新检测意味着站点/线路可能变了，旧详情里的 playLines 不再可信。
    detailCache.drop(sourceId);
    _dropScriptFeed();
    _sources[index] = _sources[index].copyWith(
      latencyMs: report.latencyMs,
      movieCount: report.ok ? report.movieCount : 0,
      showCount: report.ok ? report.showCount : 0,
      checkedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _persistSources();
    notifyListeners();
  }

  /// Appends a source. Returns its id so the caller can select or edit it.
  Future<String> addSource(SourceInfo source) async {
    _sources.add(source);
    if (_current == null) {
      _current = source.id;
      await _prefs.setString(_kCurrent, jsonEncode(source.id));
    }
    await _persistSources();
    notifyListeners();
    return source.id;
  }

  /// Repairs live cards whose stored group came from the config file name
  /// (`tvbox 直播`) rather than the parent source's package group (`小虎斑`).
  /// Ids still carry the parent id (`<parent>_live_<index>`), so the right
  /// group can be derived without touching standalone live subscriptions.
  static bool _migrateLiveGroupNames(List<SourceInfo> sources) {
    final byId = {for (final source in sources) source.id: source};
    var changed = false;
    for (var index = 0; index < sources.length; index++) {
      final source = sources[index];
      if (source.type != 'live') continue;
      final parentId = liveParentIdOf(source.id);
      if (parentId == null) continue;
      final parent = byId[parentId];
      if (parent == null) continue;
      final group = '${liveGroupBase(parent.name, parent.groupName)} 直播';
      if (source.groupName == group) continue;
      sources[index] = source.copyWith(groupName: group);
      changed = true;
    }
    return changed;
  }

  /// Creates (or refreshes) the 直播 cards declared in a config's `lives`.
  ///
  /// Ids are stable (`<parent>_live_<index>`), so re-checking a source updates
  /// the same cards instead of adding duplicates. An address change is kept
  /// up to date. The config is the source of truth: a card the user removed
  /// comes back on the next check as long as its playlist is still declared.
  /// Returns the number of valid entries declared by the config.
  Future<int> syncLiveSources(
    String parentId,
    String parentName,
    List<LiveEntry> entries,
  ) async {
    if (entries.isEmpty) return 0;
    var changed = false;
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (!entry.valid) continue;
      final id = liveSourceId(parentId, i);
      final index = _sources.indexWhere((s) => s.id == id);
      if (index >= 0) {
        final existing = _sources[index];
        if (existing.url == entry.url && existing.name == entry.name) continue;
        _sources[index] = existing.copyWith(name: entry.name, url: entry.url);
        changed = true;
        continue;
      }
      _sources.add(
        SourceInfo(
          id: id,
          type: 'live',
          name: entry.name,
          url: entry.url,
          groupName: '${parentName.trim()} 直播',
        ),
      );
      changed = true;
    }
    if (changed) {
      await _persistSources();
      notifyListeners();
    }
    return entries.where((e) => e.valid).length;
  }

  Future<void> updateSource(SourceInfo source) async {
    final index = _sources.indexWhere((existing) => existing.id == source.id);
    if (index < 0) return;
    detailCache.drop(source.id);
    _dropScriptFeed();
    _sources[index] = source;
    await _persistSources();    notifyListeners();
  }

  /// Live cards split from a config carry `<parent>_live_<index>` ids. When a
  /// parent is deleted its children go with it; deleting a live card on its
  /// own leaves the parent and its siblings alone.
  Set<String> _liveChildrenOf(Iterable<String> parentIds) {
    final parents = parentIds.toSet();
    final out = <String>{};
    for (final source in _sources) {
      final parentId = liveParentIdOf(source.id);
      if (parentId != null && parents.contains(parentId)) {
        out.add(source.id);
      }
    }
    return out;
  }

  /// Removes a source (and the live cards split from it). When the active one
  /// is gone the next source (or nothing) takes over, so [currentSource] never
  /// points at a missing id.
  Future<void> removeSource(String id) async {
    if (!_sources.any((source) => source.id == id)) return;
    final gone = _liveChildrenOf([id])..add(id);
    _sources.removeWhere((source) => gone.contains(source.id));
    for (final removed in gone) {
      homeFeed.drop(removed);
      detailCache.drop(removed);
      _dropScriptFeed();
    }
    if (_current == null || gone.contains(_current)) {
      _current = _sources.isNotEmpty ? _sources.first.id : null;
      await _prefs.setString(_kCurrent, jsonEncode(_current));
    }
    await _persistSources();
    notifyListeners();
  }

  /// Removes several sources in one step, the way 勾选要删除的资源 does.
  /// Parents also take their split live cards with them.
  ///
  /// One persist and one notify: removing them one by one would rebuild the
  /// list once per card and flash the page while the checkboxes are still up.
  Future<void> removeSources(Iterable<String> ids) async {
    final gone = _liveChildrenOf(ids)..addAll(ids);
    if (gone.isEmpty) return;
    _sources.removeWhere((source) => gone.contains(source.id));
    for (final id in gone) {
      homeFeed.drop(id);
      detailCache.drop(id);
      _dropScriptFeed();
    }
    if (_current == null || gone.contains(_current)) {
      _current = _sources.isNotEmpty ? _sources.first.id : null;
      await _prefs.setString(_kCurrent, jsonEncode(_current));
    }
    await _persistSources();
    notifyListeners();
  }

  /// Puts the sources in [orderedIds] order; ids the list does not name keep
  /// their previous relative order at the end.
  ///
  /// 检测全部 uses this to sort by the latency it just measured, which is what
  /// the original means by「已按速度排序」. An id that no longer exists (it was
  /// deleted mid-check) simply drops out -- nothing is invented to fill a gap.
  Future<void> reorderSources(List<String> orderedIds) async {
    if (orderedIds.isEmpty) return;
    final rank = <String, int>{
      for (var i = 0; i < orderedIds.length; i++) orderedIds[i]: i,
    };
    final previous = <String, int>{
      for (var i = 0; i < _sources.length; i++) _sources[i].id: i,
    };
    final next = List<SourceInfo>.from(_sources);
    next.sort((a, b) {
      final ra = rank[a.id] ?? orderedIds.length;
      final rb = rank[b.id] ?? orderedIds.length;
      if (ra != rb) return ra.compareTo(rb);
      return (previous[a.id] ?? 0).compareTo(previous[b.id] ?? 0);
    });
    _sources
      ..clear()
      ..addAll(next);
    await _persistSources();
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Backup
  // -------------------------------------------------------------------------

  /// Checks a 直播 source by pulling its list and counting channels.
  ///
  /// A live list answers a different question than a VOD source: it has no
  /// sites and no titles, only channels. So the count lands on [channelCount]
  /// (what the card prints) rather than on the title counts, and an empty list
  /// is a failure with the reason spelled out instead of a quiet zero.
  Future<ProbeReport> probeLiveSource(SourceInfo source) async {
    final result = await fetchPlainText(source.url);
    final channels = result.error == null && result.text != null
        ? countLiveChannels(result.text!)
        : 0;
    final index = _sources.indexWhere((existing) => existing.id == source.id);
    if (index >= 0) {
      _sources[index] = _sources[index].copyWith(
        latencyMs: result.latencyMs,
        channelCount: channels,
        checkedAt: DateTime.now().millisecondsSinceEpoch,
      );
      await _persistSources();
      notifyListeners();
    }
    if (result.error != null) {
      return ProbeReport.failure(result.error!, latencyMs: result.latencyMs);
    }
    if (channels == 0) {
      return ProbeReport.failure(
        '没读到频道，确认这是 M3U 或 TXT 直播列表',
        latencyMs: result.latencyMs,
      );
    }
    return ProbeReport(latencyMs: result.latencyMs, showCount: channels);
  }

  /// Puts one source into the user's own [group]. An empty (or blank) name
  /// clears it, which is 原版's「分组名称（留空移出分组）」: the source goes back
  /// to being grouped by its type.
  Future<void> setSourceGroup(String sourceId, String group) async {
    final index = _sources.indexWhere((source) => source.id == sourceId);
    if (index < 0) return;
    final name = group.trim();
    if (_sources[index].groupName == name) return;
    _sources[index] = _sources[index].copyWith(groupName: name);
    await _persistSources();
    notifyListeners();
  }

  /// Every user-made group name, sorted, for the 添加资源 form's existing-name
  /// shortcuts. A group is just a shared [SourceInfo.groupName] value: renaming
  /// or dissolving one is done by editing each source's 分组 field.
  List<String> get customGroups =>
      <String>{
        for (final source in _sources)
          if (source.groupName.isNotEmpty) source.groupName,
      }.toList()..sort();

  /// Gives one source an icon from the bundled pack, an imported 图标包 or a
  /// local file. An empty id and path clear it, which puts the source back on
  /// the glyph for its type.
  Future<void> setSourceIcon(
    String sourceId,
    String iconId, {
    String iconPath = '',
  }) async {
    final index = _sources.indexWhere((source) => source.id == sourceId);
    if (index < 0) return;
    final current = _sources[index];
    if (current.iconId == iconId && current.iconPath == iconPath) return;
    _sources[index] = current.copyWith(iconId: iconId, iconPath: iconPath);
    await _persistSources();
    notifyListeners();
  }

  /// Total sites across every source -- what 数据与存储 reports and what the
  /// resource card counts.
  int get siteCount =>
      _sources.fold(0, (total, source) => total + source.sites.length);

  /// The whole local dataset in the shape the preferences store keeps it, so a
  /// backup can be read back key by key.
  Map<String, dynamic> exportBundle() => {
    'sources': [for (final source in _sources) source.toJson()],
    'current': _current,
    'follows': [for (final entry in _follows) entry.toJson()],
    // 短剧追更只含公开的资源标识，和 follows 同属追更数据，一起备份。
    'shortDramaFollows': [
      for (final entry in _shortDramaFollows) entry.toJson(),
    ],
    'history': [for (final entry in _history) entry.toJson()],
    'favorites': [for (final entry in _favorites) entry.toJson()],
    'favoriteFolders': [for (final entry in _favoriteFolders) entry.toJson()],
    // 组件代理只保存在本机，不随备份或同步传输（原版明文）。
    'settings': _exportSettings(),
  };

  Map<String, dynamic> _exportSettings() {
    final json = _settings.toJson();
    json.remove('widgetProxy');
    json.remove('tmdbApiKey');
    json.remove('aiApiKey');
    // 字体文件只在本机；备份里带一个指向不存在文件的族名没有意义。
    json.remove('customFontFamily');
    return json;
  }

  /// Replaces every list with the bundle's and persists once.
  ///
  /// A bundle that would wipe everything is rejected rather than silently
  /// emptying the app: an empty or malformed file must never look like a
  /// successful restore.
  Future<void> importBundle(Map<String, dynamic> bundle) async {
    final sources = _listFrom(bundle['sources'], SourceInfo.fromJson);
    final history = _listFrom(bundle['history'], HistoryEntry.fromJson);
    final favorites = _listFrom(bundle['favorites'], FavoriteEntry.fromJson);
    // Older bundles have no follows key; keep the current list in that case so
    // upgrading never silently drops someone's Trakt / Bangumi tracking.
    final follows = bundle.containsKey('follows')
        ? _listFrom(bundle['follows'], FollowEntry.fromJson)
        : List<FollowEntry>.from(_follows);
    // 旧备份没有短剧追更；缺 key 时保留现状，升级不丢已有追更。
    final shortDramaFollows = bundle.containsKey('shortDramaFollows')
        ? _listFrom(bundle['shortDramaFollows'], ShortDramaFollow.fromJson)
        : List<ShortDramaFollow>.from(_shortDramaFollows);
    final folders = _listFrom(
      bundle['favoriteFolders'],
      FavoriteFolder.fromJson,
    );
    if (sources.isEmpty && history.isEmpty && favorites.isEmpty) {
      throw const FormatException('备份里没有可恢复的源、收藏或历史');
    }

    final rawSettings = bundle['settings'];
    final settings = rawSettings is Map
        ? AppSettings.fromJson(Map<String, dynamic>.from(rawSettings))
        : _settings;

    _sources
      ..clear()
      ..addAll(sources);
    _history
      ..clear()
      ..addAll(history);
    _favorites
      ..clear()
      ..addAll(favorites);
    _favoriteFolders
      ..clear()
      ..addAll(folders);
    _follows
      ..clear()
      ..addAll(follows);
    _shortDramaFollows
      ..clear()
      ..addAll(shortDramaFollows);
    _settings = settings;

    final rawCurrent = bundle['current'];
    final validCurrent =
        rawCurrent is String && _sources.any((s) => s.id == rawCurrent);
    _current = validCurrent
        ? rawCurrent
        : (_sources.isEmpty ? null : _sources.first.id);
    favoriteFolderId = null;

    await _persistSources();
    await _persistHistory();
    await _persistFavorites();
    await _persistFolders();
    await _persistFollows();
    await _persistShortDramaFollows();
    await _persistSettings();
    await _prefs.setString(_kCurrent, jsonEncode(_current));
    // A restored bundle is a populated install; without this the next launch
    // would run the first-launch seeding on top of it.
    await _prefs.setBool(_kSeeded, true);
    notifyListeners();
  }

  static List<T> _listFrom<T>(
    Object? raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw is! List) return <T>[];
    return [
      for (final item in raw)
        if (item is Map) fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  // -------------------------------------------------------------------------
  // Persistence helpers
  // -------------------------------------------------------------------------

  Future<void> _persistHistory() async {
    await _prefs.setString(
      _kHistory,
      jsonEncode(_history.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistFavorites() async {
    await _prefs.setString(
      _kFavorites,
      jsonEncode(_favorites.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistFolders() async {
    await _prefs.setString(
      _kFavoriteFolders,
      jsonEncode(_favoriteFolders.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistSources() async {
    await _prefs.setString(
      _kSources,
      jsonEncode(_sources.map((e) => e.toJson()).toList()),
    );
  }

  /// Earlier builds shipped one bundled subscription. This is a shell app: no
  /// source is bundled, and anything the user adds later is his own and stays
  /// untouched. Remove only that one stored row on upgrade, once.
  static const _bundledSourceId = '1794457036493149';
  static const _kBundledSourceRemoved = 'bundledSourceRemoved';

  static Future<bool> _removeBundledSource(
    List<SourceInfo> sources,
    SharedPreferences prefs,
  ) async {
    if (prefs.getBool(_kBundledSourceRemoved) ?? false) return false;
    await prefs.setBool(_kBundledSourceRemoved, true);

    final before = sources.length;
    sources.removeWhere((s) => s.id == _bundledSourceId);

    // `current` is stored as a JSON string and may still point at the row we
    // just removed; clear it so the normal fallback picks a real source.
    final raw = prefs.getString(_kCurrent);
    if (raw != null && raw.startsWith('"') && jsonDecode(raw) == _bundledSourceId) {
      await prefs.remove(_kCurrent);
    }
    return sources.length != before;
  }

  /// One-time identity repair for 猫源 stored as `tvbox`.
  ///
  /// The add-source form used to write every 影视源 as `type: 'tvbox'`, and the
  /// runtime told a 猫源 apart only by its `.md5` / `index.js` address. That left
  /// the stored type lying about the source and made every reader re-run the
  /// address inference. Migrate only the unambiguous case: a `tvbox` source
  /// whose address is a catvod bundle. A real config URL (`.json`, `.txt`, a
  /// local file) keeps `tvbox`, and any type the user already has is untouched.
  ///
  /// Idempotent: after the first run no source is still a `tvbox` bundle, so a
  /// later load is a no-op. Returns true when something changed so [load] can
  /// persist the corrected list.
  static bool _migrateSourceTypes(List<SourceInfo> sources) {
    var changed = false;
    for (var index = 0; index < sources.length; index++) {
      final source = sources[index];
      if (source.type != 'tvbox' || !isCatBundleAddress(source.url)) continue;
      sources[index] = source.copyWith(type: 'cat');
      changed = true;
    }
    return changed;
  }

  /// Rewrite a stored absolute path from the old Android data root to the
  /// persistent one. Desktop originals, remote URLs and plain site keys are
  /// returned untouched.
  @visibleForTesting
  static String relocateDataRootPath(
    String value,
    String legacyRoot,
    String newRoot,
  ) {
    if (value.isEmpty || legacyRoot == newRoot) return value;
    final normalized = value.replaceAll('\\', '/');
    final oldRoot = legacyRoot.replaceAll('\\', '/');
    final targetRoot = newRoot.replaceAll('\\', '/');
    final prefix = oldRoot.endsWith('/') ? oldRoot : '$oldRoot/';
    if (!normalized.startsWith(prefix)) return value;
    return '$targetRoot/${normalized.substring(prefix.length)}';
  }

  /// Copies [from] into [to], skipping names that already exist there.
  ///
  /// Returns how many files could not be copied. One unreadable file must not
  /// abort the whole tree -- the rest still has to land -- and the caller uses
  /// the count to decide whether the migration is actually complete.
  static Future<int> _copyDataTree(Directory from, Directory to) async {
    var failed = 0;
    try {
      await to.create(recursive: true);
    } on Object catch (e) {
      debugPrint('LcbDataRoot: could not create ${to.path}: $e');
      return 1;
    }
    await for (final entity in from.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final relative = p.relative(entity.path, from: from.path);
      final target = File(p.join(to.path, relative));
      if (target.existsSync()) continue;
      try {
        await target.parent.create(recursive: true);
        await entity.copy(target.path);
      } on Object catch (e) {
        debugPrint('LcbDataRoot: could not copy $relative: $e');
        failed++;
      }
    }
    return failed;
  }

  /// 一次性把 Android 历史数据迁到统一的 `appDataDirectory()`。
  ///
  /// 两个来源都要处理：`code_cache/lcb_data`（最初位置，升级会被清空）和
  /// `files/lcb_data`（上一版引入的中间位置）。文件用复制而非移动，复制失败
  /// 不会毁掉唯一副本；目标已有同名文件时保留先迁入的那份。旧目录已被系统
  /// 清空时同样置位标记——没得救，每次启动重试没有意义。
  ///
  /// 先搬完、再改写路径：只要有一个文件没搬成功，这一轮就既不置位标记也不
  /// 改写任何路径。源文件仍在旧目录里能正常打开，下次启动重试（已成功的文件
  /// 按同名跳过，重试是幂等的）。反过来先置位再搬，就会得到「路径指到新目录、
  /// 文件却没进去」——正是这次丢源事故的形态。
  ///
  /// 全部搬到位之后才删旧根，见 [_dropMigratedRoots]。
  @visibleForTesting
  static Future<bool> migrateAndroidDataRoots({
    required List<SourceInfo> sources,
    required SharedPreferences prefs,
    required List<String> legacyRoots,
    required String newRoot,
  }) async {
    if (prefs.getBool(_kAppDataDirectoryMigrated) ?? false) return false;

    var failed = 0;
    for (final legacyRoot in legacyRoots) {
      if (legacyRoot == newRoot) continue;
      final old = Directory(legacyRoot);
      if (old.existsSync()) {
        failed += await _copyDataTree(old, Directory(newRoot));
      }
    }
    if (failed > 0) {
      debugPrint(
        'LcbDataRoot: $failed file(s) could not be copied; '
        'keeping the old paths and retrying next launch',
      );
      return false;
    }

    var changed = false;
    for (final legacyRoot in legacyRoots) {
      if (legacyRoot == newRoot) continue;
      for (var index = 0; index < sources.length; index++) {
        final source = sources[index];
        final url = relocateDataRootPath(source.url, legacyRoot, newRoot);
        var sitesChanged = false;
        final sites = <SiteInfo>[];
        for (final site in source.sites) {
          final api = relocateDataRootPath(site.api, legacyRoot, newRoot);
          if (api != site.api) {
            sites.add(site.copyWith(api: api));
            sitesChanged = true;
          } else {
            sites.add(site);
          }
        }
        if (url != source.url || sitesChanged) {
          sources[index] = source.copyWith(url: url, sites: sites);
          changed = true;
        }
      }
    }
    await prefs.setBool(_kAppDataDirectoryMigrated, true);
    await _dropMigratedRoots(legacyRoots, newRoot: newRoot);
    return changed;
  }

  /// 迁移收尾：把已经搬空的旧根删掉。
  ///
  /// 复制而不移动，是为了「复制失败时唯一副本还在」；代价是成功后旧根会永久
  /// 留一份（`files/lcb_data` 里是用户导入的 py/js 源）。搬到位后它就是纯冗余，
  /// 留着只会让下一次排查分不清在读哪一份。
  ///
  /// 删之前逐文件核对「新根里有没有同名对应」：同名即说明要么这次复制进去了，
  /// 要么目标本来就有更新的一份（复制按同名跳过），两种情况下旧副本都不是唯一
  /// 真相。核对只看 stat，不读内容。任一文件对不上、或扫描本身失败，就整根
  /// 留着——多一份副本不会让功能坏，删掉唯一副本才会。删除失败也只记日志。
  static Future<void> _dropMigratedRoots(
    List<String> legacyRoots, {
    required String newRoot,
  }) async {
    for (final legacyRoot in legacyRoots) {
      if (legacyRoot == newRoot) continue;
      final old = Directory(legacyRoot);
      if (!old.existsSync()) continue;
      final unaccounted = await _filesMissingAt(old, newRoot);
      if (unaccounted.isNotEmpty) {
        debugPrint(
          'LcbDataRoot: kept $legacyRoot, ${unaccounted.length} file(s) are '
          'not at the new root (${unaccounted.take(3).join(', ')})',
        );
        continue;
      }
      try {
        await old.delete(recursive: true);
        debugPrint('LcbDataRoot: removed the migrated root $legacyRoot');
      } on Object catch (e) {
        debugPrint('LcbDataRoot: could not remove $legacyRoot: $e');
      }
    }
  }

  /// [from] 下有哪些文件在 [newRoot] 里找不到同名对应（相对路径相同）。
  static Future<List<String>> _filesMissingAt(
    Directory from,
    String newRoot,
  ) async {
    final missing = <String>[];
    try {
      await for (final entity in from.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final relative = p.relative(entity.path, from: from.path);
        if (!File(p.join(newRoot, relative)).existsSync()) {
          missing.add(relative);
        }
      }
    } on Object catch (e) {
      debugPrint('LcbDataRoot: could not scan ${from.path}: $e');
      // 扫不完就当「对不上」，让调用方保留这个根。
      missing.add('<unreadable>');
    }
    return missing;
  }

  /// One-time copy of local py/js source files into the app's data directory.
  ///
  /// Only sources that still point at their original folder (Desktop, Downloads,
  /// an unpacked bundle) are touched. A source whose `sites` is empty gets one
  /// site written back so the card, 检测 and search all read the same record;
  /// one that already declares sites (a new import, or an aggregate file the
  /// user configured) keeps its site list and only has its url/copy updated.
  /// Remote `.py` addresses are skipped -- `ScriptRuntime` caches those itself.
  static Future<bool> _migrateLocalScripts(
    List<SourceInfo> sources,
    SharedPreferences prefs,
  ) async {
    if (prefs.getBool(_kLocalScriptsStaged) ?? false) return false;
    var changed = false;
    for (var index = 0; index < sources.length; index++) {
      final source = sources[index];
      if (source.type != 'py' && source.type != 'js') continue;
      final staged = await stageLocalScript(
        source.url,
        directory: localScriptDirOverride,
      );
      if (!staged.copied) continue;
      final sites = source.sites.isEmpty
          ? [SiteInfo(key: source.id, name: source.name, api: staged.path)]
          : source.sites;
      sources[index] = source.copyWith(url: staged.path, sites: sites);
      changed = true;
    }
    await prefs.setBool(_kLocalScriptsStaged, true);
    return changed;
  }

  // Test-only fixture rows: they exercise 历史/收藏 pages without a real
  // source. IDs are neutral so no source name, site key or URL ships with them.
  static const _fixtureSourceId = 'sample-source';

  static List<SiteInfo> _sampleSitesForTests() {
    const named = {
      'nodejs_duoduo': '「盘」多多',
      'nodejs_jianpian': '「直」荐片',
      'nodejs_guazi': '「直」瓜子',
      'nodejs_myquark': '「盘」夸克',
      'nodejs_wanou': '「盘」玩偶',
    };
    final sites = [
      for (final entry in named.entries)
        SiteInfo(key: entry.key, name: entry.value, type: '3', api: entry.key),
    ];
    for (var i = sites.length; i < 59; i++) {
      final key = 'nodejs_sample_$i';
      sites.add(SiteInfo(key: key, name: '「盘」测试站点$i', type: '3', api: key));
    }
    return sites;
  }

  static SourceInfo _sampleSourceForTests() => SourceInfo(
    id: _fixtureSourceId,
    type: 'cat',
    name: '示例源',
    url: 'https://example.invalid/cat/index.js.md5',
    sites: _sampleSitesForTests(),
    homeSite: 'nodejs_jianpian',
  );

  static HistoryEntry _demoHistoryEntry() => HistoryEntry(
    key: '$_fixtureSourceId|nodejs_jianpian|575857',
    sourceId: _fixtureSourceId,
    title: '尚公主',
    poster: 'assets/demo/cont0.webp',
    episode: '第39集',
    episodeIndex: 38,
    positionMs: 31840,
    durationMs: 2905400,
    updatedAt: DateTime.now().millisecondsSinceEpoch,
    siteKey: 'nodejs_jianpian',
    vodId: '575857',
    flag: 'LZ线路',
    sourceName: '示例源',
  );

  static const _demoFolderId = '1795101875822513';

  static FavoriteFolder _demoFolder() =>
      const FavoriteFolder(id: _demoFolderId, name: '好看的电影');

  static FavoriteEntry _demoFavorite(String folderId) => FavoriteEntry(
    key: '$_fixtureSourceId|nodejs_duoduo|575252',
    sourceId: _fixtureSourceId,
    title: '欢迎来龙餐馆',
    poster: 'assets/demo/b0.jpg',
    siteKey: 'nodejs_duoduo',
    vodId: '575252',
    folderId: folderId,
    latest: '共 2 集',
    addedAt: 1795101878495,
  );
}
