import 'dart:convert';
import 'dart:io';

import '../models/models.dart';
import 'data_locale.dart';
import 'tmdb_cache.dart';

/// 一个真实的 TMDB 片单。slug 写进页面配置，endpoint 是 v3 的真实路径；
/// 1.1.9 页面编辑器的片单下拉有这十项，这里照它的语义接真接口。
class TmdbPreset {
  const TmdbPreset(this.slug, this.label, this.endpoint, this.kind);

  final String slug;
  final String label;
  final String endpoint;
  final String kind;

  static const presets = <TmdbPreset>[
    TmdbPreset('movie-week', 'TMDB 每周趋势', 'trending/movie/week', 'movie'),
    TmdbPreset('movie-day', '今日趋势', 'trending/movie/day', 'movie'),
    TmdbPreset('movie-popular', '热门电影', 'movie/popular', 'movie'),
    TmdbPreset('movie-now', '正在上映', 'movie/now_playing', 'movie'),
    TmdbPreset('movie-upcoming', '即将上映', 'movie/upcoming', 'movie'),
    TmdbPreset('movie-top', '高分电影', 'movie/top_rated', 'movie'),
    TmdbPreset('tv-week', 'TMDB 每周剧集趋势', 'trending/tv/week', 'tv'),
    TmdbPreset('tv-popular', '热门剧集', 'tv/popular', 'tv'),
    TmdbPreset('tv-airing', '今日播出', 'tv/airing_today', 'tv'),
    TmdbPreset('tv-on', '当前热播', 'tv/on_the_air', 'tv'),
    TmdbPreset('tv-top', '高分剧集', 'tv/top_rated', 'tv'),
  ];

  static TmdbPreset of(String slug) => presets.firstWhere(
    (preset) => preset.slug == slug,
    orElse: () => presets.first,
  );
}

/// TMDB v3 的最小真实数据源，只做首页组件区域需要的「热门片单」。
///
/// Key 来自设置里用户自己填的那一个，不随应用分发，也不进备份。没有 Key
/// 时界面明说「请先到设置配置 TMDB API Key」，不回落假片单。
class TmdbService {
  TmdbService._();

  static const baseUrl = 'https://api.themoviedb.org/3';
  static const imageBase = 'https://image.tmdb.org/t/p/w500';

  /// 分集剧照比海报宽，TMDB 的 w780 正好落在原版卡片的 16:9 比例上。
  static const stillImageBase = 'https://image.tmdb.org/t/p/w780';

  /// 取原始响应体。抽成可替换的函数是为了在没有网络的测试里验证缓存命中/
  /// 未命中；默认实现走真实 HttpClient。
  static Future<String> Function(Uri uri) fetchBody = _fetchBody;

  /// 缓存实例。测试可换成临时目录，不碰用户的真实缓存。
  static TmdbCache cache = TmdbCache();

  static Future<List<MediaItem>> trending(
    String apiKey, {
    String kind = 'movie',
    int page = 1,
  }) async {
    final language = DataLocale.tmdbLanguageOf(DataLocale.currentCode);
    final langParam = language.isEmpty ? '' : '&language=$language';
    // 命中直接用上次的响应，不发网络请求；失败响应从不落盘，见下方 write。
    // language 进缓存键：切资料语言后不能读到上一语种的片名。
    final cached = cache.read(apiKey, kind, page, language);
    if (cached != null) return parseTrending(jsonDecode(cached), kind: kind);

    final uri = Uri.parse(
      '$baseUrl/trending/$kind/week?api_key=${Uri.encodeComponent(apiKey)}'
      '$langParam&page=$page',
    );
    try {
      final body = await fetchBody(uri);
      // 只有成功解析的响应才落盘；401 / HTTP 错误 / 坏 JSON 都不会缓存，
      // 下次仍会重新请求，不会把失败状态记住。
      final items = parseTrending(jsonDecode(body), kind: kind);
      cache.write(apiKey, kind, page, body, language);
      return items;
    } on FormatException {
      rethrow;
    } on Object catch (error) {
      throw FormatException('TMDB 推荐加载失败：$error');
    }
  }

  /// 按 1.1.9 的十种片单预设取真数据。缓存键用 slug，切片单不会读串。
  static Future<List<MediaItem>> collection(
    String apiKey,
    String slug, {
    int page = 1,
  }) async {
    final preset = TmdbPreset.of(slug);
    final language = DataLocale.tmdbLanguageOf(DataLocale.currentCode);
    final langParam = language.isEmpty ? '' : '&language=$language';
    final cached = cache.read(apiKey, preset.slug, page, language);
    if (cached != null) {
      return parseTrending(jsonDecode(cached), kind: preset.kind);
    }
    final uri = Uri.parse(
      '$baseUrl/${preset.endpoint}?api_key=${Uri.encodeComponent(apiKey)}'
      '$langParam&page=$page',
    );
    final body = await fetchBody(uri);
    final items = parseTrending(jsonDecode(body), kind: preset.kind);
    cache.write(apiKey, preset.slug, page, body, language);
    return items;
  }

  /// 按片名搜索 TMDB，供追更把作品匹配到 tmdb id。
  ///
  /// 没有 Key 时不发请求、直接空列表；上层据此如实说「请先配置 TMDB API Key」，
  /// 不拿空结果冒充「匹配不到」。
  static Future<List<MediaItem>> search(
    String apiKey,
    String query, {
    String kind = 'tv',
  }) async {
    final key = apiKey.trim();
    final term = query.trim();
    if (key.isEmpty || term.isEmpty) return const [];
    // 原版明文「搜索匹配仍按简体中文」：搜索固定 zh-CN，不受资料语言影响，
    // 否则用户用中文名就匹配不到作品了。只有取资料才跟随 DataLocale。
    final uri = Uri.parse(
      '$baseUrl/search/$kind?api_key=${Uri.encodeComponent(key)}'
      '&query=${Uri.encodeComponent(term)}&language=zh-CN&page=1',
    );
    try {
      final body = await fetchBody(uri);
      return parseTrending(jsonDecode(body), kind: kind);
    } on FormatException {
      rethrow;
    } on Object catch (error) {
      throw FormatException('TMDB 搜索失败：$error');
    }
  }

  /// 用片名找 TMDB 剧集 id。只接受真搜索结果，找不到返回 null 让界面回退
  /// 文字选集，不用猜一个 id 去请求不存在的剧照。
  static Future<int?> findTmdbId(
    String apiKey,
    String title, {
    String kind = 'tv',
  }) {
    final key = apiKey.trim();
    final term = title.trim();
    if (key.isEmpty || term.isEmpty) return Future.value(null);
    return search(key, term, kind: kind).then((items) {
      for (final item in items) {
        final id = int.tryParse(item.id.startsWith('tmdb-')
            ? item.id.substring(5)
            : '');
        if (id != null) return id;
      }
      return null;
    });
  }

  /// 已经带着 TMDB id 的记录（组件/TMDB 数据源）直接用，不再搜一次。
  static int? tmdbIdOf(MediaItem item) {
    if (!item.id.startsWith('tmdb-')) return null;
    return int.tryParse(item.id.substring(5));
  }

  /// 取一季所有分集的剧照，按 episode_number 索引。一次请求拿完整季，
  /// 不给每集各发一次 API；失败的响应不落盘。
  static Future<Map<int, String>> episodeStills(
    String apiKey,
    int tmdbId, {
    int season = 1,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) return const {};
    final cacheKey = 'stills-$tmdbId-s$season';
    final language = DataLocale.tmdbLanguageOf(DataLocale.currentCode);
    final langParam = language.isEmpty ? '' : '&language=$language';
    final cached = cache.read(key, cacheKey, 1, language);
    if (cached != null) return parseEpisodeStills(jsonDecode(cached));
    final uri = Uri.parse(
      '$baseUrl/tv/$tmdbId/season/$season?api_key=${Uri.encodeComponent(key)}'
      '$langParam',
    );
    final body = await fetchBody(uri);
    final stills = parseEpisodeStills(jsonDecode(body));
    cache.write(key, cacheKey, 1, body, language);
    return stills;
  }

  /// 纯解析：TMDB 季详情的 `episodes[].still_path` 才是真剧照，`still_path`
  /// 为空的分集不塞占位图，让上面的文字 chip 继续工作。
  static Map<int, String> parseEpisodeStills(Object? data) {
    if (data is! Map) return const {};
    final episodes = data['episodes'];
    if (episodes is! List) return const {};
    final result = <int, String>{};
    for (final raw in episodes) {
      if (raw is! Map) continue;
      final number = raw['episode_number'];
      final path = '${raw['still_path'] ?? ''}';
      if (number is! int || number < 1) continue;
      if (path.isEmpty || path == 'null') continue;
      result[number] = '$stillImageBase$path';
    }
    return Map.unmodifiable(result);
  }

  /// 默认取网实现：[fetchBody] 的替换点。
  static Future<String> _fetchBody(Uri uri) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(uri);
      request.headers.set('accept', 'application/json');
      final response =
          await request.close().timeout(const Duration(seconds: 20));
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode == 401) {
        throw const FormatException('TMDB API Key 无效');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw FormatException('TMDB 推荐加载失败，HTTP ${response.statusCode}');
      }
      return body;
    } finally {
      client.close();
    }
  }

  /// 解析 TMDB 的 `results` 数组。抽成纯函数，测试不需要碰网络。
  static List<MediaItem> parseTrending(Object? data, {String kind = 'movie'}) {
    final results = data is Map ? data['results'] : null;
    if (results is! List) return const [];
    final items = <MediaItem>[];
    for (final raw in results) {
      if (raw is! Map) continue;
      final id = '${raw['id'] ?? ''}';
      if (id.isEmpty || id == 'null') continue;
      final title = '${raw['title'] ?? raw['name'] ?? ''}';
      if (title.isEmpty) continue;
      final poster = '${raw['poster_path'] ?? ''}';
      final date = '${raw[kind == 'tv' ? 'first_air_date' : 'release_date'] ?? ''}';
      final year = int.tryParse(date.length >= 4 ? date.substring(0, 4) : '');
      final score = raw['vote_average'];
      items.add(
        MediaItem(
          id: 'tmdb-$id',
          title: title,
          subtitle: '${raw['overview'] ?? ''}'.trim().isEmpty
              ? null
              : '${raw['overview']}',
          score: score is num ? score.toDouble() : null,
          tag: 'TMDB',
          year: year,
          image: poster.isEmpty || poster == 'null'
              ? null
              : '$imageBase$poster',
          siteKey: 'tmdb',
        ),
      );
    }
    return items;
  }
}
