import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

/// 首页片单的本地缓存，按「源 + 站点」分开存。
///
/// 首页是唯一一个会因为「切走再切回来」而重跑一次源的页面：猫源一回合要走
/// node 子进程，脚本源要跑 Python，慢的时候回到首页就是一片白。原版为此留了
/// `services/home_cache.dart`——先用上次那份把页面铺满，再在后台重取一次。
///
/// 只存源真的答上来的那份（包括「今天没有片单」这种空答案）。失败不缓存，
/// 所以缓存里出现的每一行都是源说过的话，不是占位数据。
///
/// 缓存同时落盘：冷启动时进程内存是空的，但上一回 Answers 还在 SharedPreferences
/// 里。[bind] 在 [AppStore.load] 构造时恢复它，首页第一帧就能看见真实片单，
/// 而不必等一轮 JNI + 网络（jar 源这一轮最长 20 个分类 × 8s）。
class HomeFeedCache {
  /// One JSON blob, keyed by `sourceId|siteKey` inside. A single key keeps the
  /// restore pass to one read and lets a whole cache be cleared atomically.
  static const storageKey = 'homeFeedCache';

  final Map<String, _CachedFeed> _feeds = {};
  SharedPreferences? _prefs;

  /// Attach the persistent store and restore last session's real answers.
  /// Synchronous: SharedPreferences keeps its values in memory, so startup
  /// cannot be delayed by disk I/O. A corrupt blob just starts empty.
  void bind(SharedPreferences prefs) {
    _prefs = prefs;
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      for (final entry in decoded.entries) {
        if (entry.value is! Map) continue;
        final saved = (entry.value as Map).cast<String, dynamic>();
        final sections = (saved['sections'] as List?)
                ?.map(
                  (e) =>
                      HomeSection.fromJson((e as Map).cast<String, dynamic>()),
                )
                .toList(growable: false) ??
            const <HomeSection>[];
        _feeds[entry.key] =
            _CachedFeed(sections, '${saved['siteName'] ?? ''}');
      }
    } on Object {
      // A corrupt or outdated cache must never block startup.
    }
  }

  /// Write-through. Only successful answers reach [put], so every stored row
  /// is something a source actually said. A source absent this session keeps
  /// its entry -- deleting the source calls [drop] explicitly.
  void _persist() {
    final prefs = _prefs;
    if (prefs == null) return;
    unawaited(
      prefs.setString(
        storageKey,
        jsonEncode(
          _feeds.map(
            (key, feed) => MapEntry<String, dynamic>(key, {
              'siteName': feed.siteName,
              'sections': feed.sections.map((e) => e.toJson()).toList(),
            }),
          ),
        ),
      ),
    );
  }

  /// A source alone is not the identity of what 首页 shows: home is drawn from
  /// one site, so the same source can answer with different rails per site.
  static String keyOf(String sourceId, String? siteKey) =>
      '$sourceId|${siteKey ?? ''}';

  /// The rails this source+site answered last time, or null if it never did.
  List<HomeSection>? sectionsOf(String key) => _feeds[key]?.sections;

  /// The site name that came with those rails, for the notice that names who
  /// did not answer this time.
  String siteNameOf(String key) => _feeds[key]?.siteName ?? '';

  /// Remembers a successful answer. A failure must not call this -- an empty
  /// screen is never more informative than the last real片单.
  void put(String key, {required List<HomeSection> sections, String siteName = ''}) {
    _feeds[key] = _CachedFeed(sections, siteName);
    _persist();
  }

  /// Drops everything this source cached, for when it is deleted or its site
  /// list is re-detected and none of the old keys can be reached again.
  void drop(String sourceId) {
    _feeds.removeWhere((key, _) => key.startsWith('$sourceId|'));
    _persist();
  }

  int get length => _feeds.length;
}

class _CachedFeed {
  const _CachedFeed(this.sections, this.siteName);

  final List<HomeSection> sections;
  final String siteName;
}
