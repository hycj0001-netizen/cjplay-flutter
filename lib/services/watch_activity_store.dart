import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 某一天的观看活动：真实播放秒数、按小时分布、当天看过的电影/剧集集合。
///
/// 对齐 Arcane mod「我的 → 观看活动」卡片的三个数字：小时、部电影、集剧，
/// 以及 24 小时柱状图。集合只保留稳定标识（电影用片名，剧集用「片名|集序号」），
/// 同一天重复播放同一部电影 / 同一集不会重复计数。
class WatchDay {
  WatchDay({
    this.seconds = 0,
    List<int>? hourly,
    Set<String>? movies,
    Set<String>? episodes,
  }) : hourly = hourly ?? List<int>.filled(24, 0),
       movies = movies ?? <String>{},
       episodes = episodes ?? <String>{};

  int seconds;
  final List<int> hourly;
  final Set<String> movies;
  final Set<String> episodes;

  bool get isActive => seconds > 0 || movies.isNotEmpty || episodes.isNotEmpty;

  Map<String, dynamic> toJson() => {
    's': seconds,
    'h': hourly,
    'm': movies.toList(),
    'e': episodes.toList(),
  };

  factory WatchDay.fromJson(Map<String, dynamic> json) {
    final hourly = List<int>.filled(24, 0);
    final rawHourly = json['h'];
    if (rawHourly is List) {
      for (var i = 0; i < 24 && i < rawHourly.length; i++) {
        final value = rawHourly[i];
        hourly[i] = value is num ? value.toInt() : 0;
      }
    }
    final movies = <String>{};
    final rawMovies = json['m'];
    if (rawMovies is List) {
      for (final item in rawMovies) {
        if (item is String && item.isNotEmpty) movies.add(item);
      }
    }
    final episodes = <String>{};
    final rawEpisodes = json['e'];
    if (rawEpisodes is List) {
      for (final item in rawEpisodes) {
        if (item is String && item.isNotEmpty) episodes.add(item);
      }
    }
    return WatchDay(
      seconds: json['s'] is num ? (json['s'] as num).toInt() : 0,
      hourly: hourly,
      movies: movies,
      episodes: episodes,
    );
  }
}

/// 按作品累计的观看时长（电影按片名；剧集按剧名汇总所有已看集数）。
/// 用于「我的」页的观看概览、类型分布与刷剧排行。
class WatchTitleStat {
  WatchTitleStat({
    required this.title,
    required this.isSeries,
    this.seconds = 0,
    this.lastWatchedAt = 0,
    Set<String>? categories,
  }) : categories = categories ?? <String>{};

  final String title;
  final bool isSeries;
  int seconds;
  int lastWatchedAt;

  /// 该作品的题材标签（来自源数据的 categories，例如 剧情/悬疑/犯罪）。
  /// 没有源数据时为空集合，「我的」页据此把这类时长归到「未分类」。
  final Set<String> categories;

  double get hours => seconds / 3600.0;

  Map<String, dynamic> toJson() => {
    'title': title,
    'isSeries': isSeries,
    'seconds': seconds,
    'lastWatchedAt': lastWatchedAt,
    if (categories.isNotEmpty) 'categories': categories.toList(),
  };

  factory WatchTitleStat.fromJson(Map<String, dynamic> json) => WatchTitleStat(
    title: '${json['title'] ?? ''}',
    isSeries: json['isSeries'] == true,
    seconds: json['seconds'] is num ? (json['seconds'] as num).toInt() : 0,
    lastWatchedAt: json['lastWatchedAt'] is num
        ? (json['lastWatchedAt'] as num).toInt()
        : 0,
    categories: {
      for (final raw in (json['categories'] is List
          ? json['categories'] as List
          : const []))
        if (raw is String && raw.trim().isNotEmpty) raw.trim(),
    },
  );
}

/// 多天观看活动的纯数据模型（无插件依赖，方便单测）。
class WatchActivityData {
  WatchActivityData({
    Map<String, WatchDay>? days,
    Map<String, WatchTitleStat>? titles,
  }) : days = days ?? <String, WatchDay>{},
       titles = titles ?? <String, WatchTitleStat>{};

  /// `yyyy-MM-dd` → 当天活动。
  final Map<String, WatchDay> days;

  /// `'m|片名'` / `'s|剧名'` → 全时期累计作品时长。
  final Map<String, WatchTitleStat> titles;

  static String titleKey(String title, bool isSeries) =>
      '${isSeries ? 's' : 'm'}|$title';

  static String dayKey(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  WatchDay dayOf(DateTime date) => days[dayKey(date)] ?? WatchDay();

  void record({
    required DateTime now,
    int seconds = 0,
    String title = '',
    bool isSeries = false,
    String? episodeKey,
    Iterable<String> categories = const [],
  }) {
    final key = dayKey(now);
    final day = days.putIfAbsent(key, WatchDay.new);
    final normalized = seconds > 0 ? seconds.clamp(0, 86400) : 0;
    if (normalized > 0) {
      day.seconds += normalized;
      final hour = now.hour.clamp(0, 23);
      day.hourly[hour] += normalized;
    }
    final cleanTitle = title.trim();
    if (cleanTitle.isNotEmpty) {
      if (isSeries) {
        final ep = (episodeKey ?? '').trim();
        day.episodes.add(ep.isEmpty ? cleanTitle : '$cleanTitle|$ep');
      } else {
        day.movies.add(cleanTitle);
      }
      if (normalized > 0) {
        final stat = titles.putIfAbsent(
          titleKey(cleanTitle, isSeries),
          () => WatchTitleStat(title: cleanTitle, isSeries: isSeries),
        );
        stat.seconds += normalized;
        stat.lastWatchedAt = now.millisecondsSinceEpoch;
        for (final raw in categories) {
          final tag = raw.trim();
          if (tag.isNotEmpty) stat.categories.add(tag);
        }
      }
    }
    _prune(now);
  }

  void _prune(DateTime now) {
    final cutoff = DateTime(now.year, now.month, now.day)
        .subtract(const Duration(days: 180));
    final cutoffKey = dayKey(cutoff);
    days.removeWhere((key, _) => key.compareTo(cutoffKey) < 0);
  }

  /// 从 [start] 到 [now]（含首尾自然日）的聚合。
  WatchRangeSummary summarize(DateTime start, DateTime now) {
    final from = DateTime(start.year, start.month, start.day);
    final to = DateTime(now.year, now.month, now.day);
    var seconds = 0;
    final hourly = List<int>.filled(24, 0);
    final movies = <String>{};
    final episodes = <String>{};
    var cursor = from;
    while (!cursor.isAfter(to)) {
      final day = days[dayKey(cursor)];
      if (day != null) {
        seconds += day.seconds;
        for (var i = 0; i < 24; i++) {
          hourly[i] += day.hourly[i];
        }
        movies.addAll(day.movies);
        episodes.addAll(day.episodes);
      }
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 1);
    }
    return WatchRangeSummary(
      seconds: seconds,
      hourly: hourly,
      movies: movies.length,
      episodes: episodes.length,
    );
  }

  /// 按累计观看秒数从多到少返回作品；同秒按标题稳定排序。
  List<WatchTitleStat> topTitles([int limit = 3]) {
    final sorted = titles.values.toList()
      ..sort((a, b) {
        final bySeconds = b.seconds.compareTo(a.seconds);
        return bySeconds != 0 ? bySeconds : a.title.compareTo(b.title);
      });
    return sorted.take(limit).toList();
  }

  /// 按题材聚合累计观看时长（同一部作品有多个题材时各计一份）。
  /// 没有题材数据的时长统一归到「未分类」，并永远排在真实题材之后。
  List<({String label, int seconds})> categoryTotals({int limit = 5}) {
    final map = <String, int>{};
    for (final stat in titles.values) {
      if (stat.seconds <= 0) continue;
      if (stat.categories.isEmpty) {
        map['未分类'] = (map['未分类'] ?? 0) + stat.seconds;
        continue;
      }
      for (final tag in stat.categories) {
        map[tag] = (map[tag] ?? 0) + stat.seconds;
      }
    }
    final entries = [
      for (final entry in map.entries)
        (label: entry.key, seconds: entry.value),
    ]..sort((a, b) {
      final bySeconds = b.seconds.compareTo(a.seconds);
      if (bySeconds != 0) return bySeconds;
      if (a.label == '未分类') return 1;
      if (b.label == '未分类') return -1;
      return a.label.compareTo(b.label);
    });
    return entries.take(limit).toList();
  }

  Map<String, dynamic> toJson() => {
    'v': 2,
    'days': {for (final entry in days.entries) entry.key: entry.value.toJson()},
    'titles': [for (final stat in titles.values) stat.toJson()],
  };

  factory WatchActivityData.fromJson(Map<String, dynamic> json) {
    final result = WatchActivityData();
    final rawDays = json['days'];
    if (rawDays is Map) {
      for (final entry in rawDays.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && value is Map) {
          result.days[key] = WatchDay.fromJson(
            Map<String, dynamic>.from(value),
          );
        }
      }
    }
    final rawTitles = json['titles'];
    if (rawTitles is List) {
      for (final item in rawTitles) {
        if (item is Map) {
          final stat = WatchTitleStat.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (stat.title.isNotEmpty) {
            result.titles[titleKey(stat.title, stat.isSeries)] = stat;
          }
        }
      }
    }
    return result;
  }
}

/// 一个时间段的观看汇总（今天 / 最近 7 天 / 本月观看）。
class WatchRangeSummary {
  const WatchRangeSummary({
    required this.seconds,
    required this.hourly,
    required this.movies,
    required this.episodes,
  });

  final int seconds;
  final List<int> hourly;
  final int movies;
  final int episodes;

  double get hours => seconds / 3600.0;

  /// 24 小时分布里最大的一格，供小柱状图归一化；全 0 时返回 0。
  int get maxHourly {
    var max = 0;
    for (final value in hourly) {
      if (value > max) max = value;
    }
    return max;
  }
}

/// 全局观看活动存储：播放页每秒上报真实播放秒数；「我的」页读取/监听。
class WatchActivityStore extends ChangeNotifier {
  WatchActivityStore._();

  static final WatchActivityStore instance = WatchActivityStore._();

  static const _prefsKey = 'flutter.arcaneWatchActivity';

  WatchActivityData _data = WatchActivityData();
  bool _loaded = false;
  Future<void>? _loading;
  Timer? _saveTimer;
  SharedPreferences? _prefs;

  WatchActivityData get data => _data;
  bool get loaded => _loaded;

  Future<void> ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _loading ??= _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _data = WatchActivityData.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }
    } on Object {
      // 没有插件/旧数据损坏时退回空数据，绝不影响播放。
      _data = WatchActivityData();
    }
    _loaded = true;
    notifyListeners();
  }

  /// 播放页每秒调用一次。[seconds] 为真实经过的播放秒数。
  Future<void> record({
    required int seconds,
    required String title,
    bool isSeries = false,
    String? episodeKey,
    Iterable<String> categories = const [],
    DateTime? now,
  }) async {
    await ensureLoaded();
    final at = now ?? DateTime.now();
    _data.record(
      now: at,
      seconds: seconds,
      title: title,
      isSeries: isSeries,
      episodeKey: episodeKey,
      categories: categories,
    );
    notifyListeners();
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () {
      unawaited(flush());
    });
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      _prefs = prefs;
      await prefs.setString(_prefsKey, jsonEncode(_data.toJson()));
    } on Object {
      // 持久化失败不影响内存统计。
    }
  }

  /// 测试用：重置内存/加载状态并写入给定数据。
  @visibleForTesting
  Future<void> resetForTests({WatchActivityData? data}) async {
    _saveTimer?.cancel();
    _saveTimer = null;
    _prefs = null;
    _loaded = true;
    _loading = null;
    _data = data ?? WatchActivityData();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      if (data == null) {
        await prefs.remove(_prefsKey);
      } else {
        await prefs.setString(_prefsKey, jsonEncode(data.toJson()));
      }
    } on Object {
      // 测试未初始化插件时忽略。
    }
  }
}
