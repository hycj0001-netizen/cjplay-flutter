import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/models.dart';
import 'idna_host.dart';
import 'network_settings.dart';
import 'play_target.dart';
import 'source_catalogue.dart';
import 'source_probe.dart';
import 'spider_client.dart';

/// A single JSON CMS site (`api.php/provide/vod`) behind a MoonTV-style config.
///
/// These interfaces are neither a catvod bundle nor a script: they answer four
/// plain HTTP queries and hand back catvod-shaped `vod` rows directly. The row
/// mapping is therefore shared with [SpiderClient.vodToItem] rather than
/// rewritten -- the only thing this class owns is URL construction and the
/// transport, which keeps the "play URL is already final" rule explicit.
///
/// `ac=class` is not consistent across CMS forks: a standard deployment
/// returns `{class:[{type_id,type_name}]}`, while several popular ones answer
/// with a page of `vod` rows instead. In the latter case categories are derived
/// from the rows' `type_name`, in the order the site published them, so a site
/// that never declares a class list still produces usable rails.
class CmsSource {
  CmsSource(this.site, {HttpClient? client})
    : _client =
          client ??
          NetworkSettings.createHttpClient(
            connectionTimeout: const Duration(seconds: 12),
          );

  final SiteInfo site;
  final HttpClient _client;

  static const timeout = Duration(seconds: 12);
  static const maxCategories = 20;

  /// Why the last call failed. Null after a successful answer.
  String? lastError;

  /// True when [site] can be served by this runtime.
  ///
  /// The type is written by [parseConfig] for `api_site` entries; the api
  /// suffix check also lets a hand-pasted `type: 1` CMS site work, which is
  /// how TVBox configs normally spell a JSON interface.
  static bool isCmsSite(SiteInfo site) {
    if (site.type.toLowerCase() == 'cms') return true;
    final lower = site.api.toLowerCase();
    return lower.contains('api.php/provide/vod') ||
        lower.contains('api_mac10.php');
  }

  /// The site's categories, or null when the interface did not answer at all.
  Future<SpiderHome?> homeFull() async {
    final json = await _call(const {'ac': 'class'});
    if (json == null) return null;
    var classes = _classesOf(json['class']);
    if (classes.isEmpty) classes = _classesOfRows(json['list']);
    return SpiderHome(classes: classes, filters: const {});
  }

  Future<List<SpiderClass>> home() async =>
      (await homeFull())?.classes ?? const [];

  /// One page of a category. `pg` is the page number.
  ///
  /// Most interfaces read the category id from `t`, but some (e.g. 电影天堂)
  /// only honour `tid` and return an empty list when `t` is present. Sending
  /// both does not work -- those interfaces pick `t` first and stay empty --
  /// so retry with `tid` alone only when the standard call came back empty.
  Future<SpiderList> category(
    String tid, {
    String page = '1',
    Map<String, String> filters = const {},
  }) async {
    final json = await _call({'ac': 'detail', 't': tid, 'pg': page});
    if (json == null) return _emptyList;
    final list = _listFrom(json);
    if (list.items.isNotEmpty) return list;

    final byTid = await _call({'ac': 'detail', 'tid': tid, 'pg': page});
    if (byTid == null) return list;
    return _listFrom(byTid);
  }

  /// Keyword search. CMS uses `wd`; `strict` has no equivalent on this
  /// protocol, so it is accepted for call-site parity and ignored.
  Future<SpiderList> search(
    String keyword, {
    String page = '1',
    bool strict = false,
  }) async {
    final json = await _call({'ac': 'list', 'wd': keyword, 'pg': page});
    if (json == null) return _emptyList;
    return _listFrom(json);
  }

  /// Full record for one vod id, with play lines. CMS detail answers the same
  /// `vod` object as a spider, so no second mapping is needed.
  Future<MediaItem?> detail(String vodId) async {
    if (vodId.trim().isEmpty) return null;
    final json = await _call({'ac': 'detail', 'ids': vodId.trim()});
    final list = (json?['list'] as List?) ?? const [];
    for (final raw in list) {
      if (raw is! Map) continue;
      final item = SpiderClient.vodToItem(
        Map<String, dynamic>.from(raw),
        site.key,
      );
      if (item.playLines.isEmpty) continue;
      return item;
    }
    return null;
  }

  /// The play URL is already present in `vod_play_url`: unlike a script
  /// source, a CMS interface has no `playerContent` to ask. Picking the line
  /// and episode here keeps the store's play path uniform.
  Future<PlayTarget?> playTarget(
    MediaItem item, {
    String? flag,
    int? nid,
  }) async {
    PlayLine? line;
    if (flag != null && flag.isNotEmpty) {
      for (final candidate in item.playLines) {
        if (candidate.name == flag) {
          line = candidate;
          break;
        }
      }
    }
    line ??= item.playLines.isEmpty ? null : item.playLines.first;
    if (line == null || line.episodes.isEmpty) return null;
    final index = (nid ?? 0).clamp(0, line.episodes.length - 1);
    final url = line.episodes[index].url.trim();
    if (!_isHttp(url)) return null;
    return PlayTarget(url: url);
  }

  /// A 检测 answer measured against the real interface, not the config text.
  Future<ProbeReport> probe({int siteCount = 0}) async {
    final watch = Stopwatch()..start();
    try {
      final home = await homeFull();
      if (home == null) {
        return ProbeReport.failure(
          lastError ?? '没有返回分类',
          latencyMs: watch.elapsedMilliseconds,
        );
      }
      final classes = home.classes.take(4).toList();
      var count = 0;
      for (final category in classes) {
        final page = await this.category(category.typeId);
        count += page.items.map((item) => item.id).toSet().length;
      }
      return ProbeReport(
        latencyMs: watch.elapsedMilliseconds,
        movieCount: count,
        showCount: classes.length,
        siteCount: siteCount,
        note: classes.isEmpty ? '源没有返回分类' : null,
      );
    } on Object catch (error) {
      return ProbeReport.failure(
        '$error',
        latencyMs: watch.elapsedMilliseconds,
      );
    }
  }

  void close() => _client.close(force: true);

  List<SpiderClass> _classesOf(Object? raw) {
    if (raw is! List) return const [];
    final seen = <String>{};
    final classes = <SpiderClass>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final id = '${entry['type_id'] ?? ''}'.trim();
      final name = '${entry['type_name'] ?? ''}'.trim();
      if (id.isEmpty || name.isEmpty || !seen.add(id)) continue;
      classes.add(SpiderClass(typeId: id, name: name));
    }
    return classes;
  }

  /// Some CMS builds answer `ac=class` with a page of vod rows. Their
  /// `type_name` is still a real category, so use the first occurrence of
  /// each type as a rail rather than declaring the source unusable.
  List<SpiderClass> _classesOfRows(Object? raw) {
    if (raw is! List) return const [];
    final seen = <String>{};
    final classes = <SpiderClass>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final id = '${entry['type_id'] ?? ''}'.trim();
      final name = '${entry['type_name'] ?? ''}'.trim();
      if (id.isEmpty || name.isEmpty || !seen.add(id)) continue;
      classes.add(SpiderClass(typeId: id, name: name));
      if (classes.length >= maxCategories) break;
    }
    return classes;
  }

  SpiderList _listFrom(Map<String, dynamic> json) {
    final raw = (json['list'] as List?) ?? const [];
    final items = <MediaItem>[];
    for (final row in raw) {
      if (row is! Map) continue;
      items.add(
        SpiderClient.vodToItem(Map<String, dynamic>.from(row), site.key),
      );
    }
    return SpiderList(
      items: items,
      page: int.tryParse('${json['page'] ?? 1}') ?? 1,
      pageCount: int.tryParse('${json['pagecount'] ?? 1}') ?? 1,
      total: int.tryParse('${json['total'] ?? items.length}') ?? items.length,
    );
  }

  static const _emptyList = SpiderList(
    items: [],
    page: 1,
    pageCount: 1,
    total: 0,
  );

  Future<Map<String, dynamic>?> _call(Map<String, String> params) async {
    lastError = null;
    Uri uri;
    try {
      final base = normalizeUriHost(Uri.parse(site.api.trim()));
      uri = base.replace(
        queryParameters: {...base.queryParameters, ...params},
      );
    } on Object {
      lastError = '接口地址不对';
      return null;
    }
    if (!_isHttp(uri.toString())) {
      lastError = '接口地址不对';
      return null;
    }

    try {
      final request = await _client.getUrl(uri).timeout(timeout);
      request.headers.set(
        HttpHeaders.userAgentHeader,
        NetworkSettings.userAgent(
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) LaiCuiBa/0.1',
        ),
      );
      request.headers.set(HttpHeaders.acceptHeader, 'application/json, */*');
      final response = await request.close().timeout(timeout);
      final bytes = <int>[];
      await for (final chunk in response.timeout(timeout)) {
        bytes.addAll(chunk);
      }
      if (response.statusCode != HttpStatus.ok) {
        lastError = 'HTTP ${response.statusCode}';
        return null;
      }
      final text = _decode(bytes);
      final decoded = jsonDecode(text);
      if (decoded is! Map) {
        lastError = '接口没有返回 JSON 对象';
        return null;
      }
      return Map<String, dynamic>.from(decoded);
    } on TimeoutException {
      lastError = '请求超时（${timeout.inSeconds} 秒）';
      return null;
    } on SocketException catch (error) {
      lastError = '连不上：${error.osError?.message ?? error.message}';
      return null;
    } on Object catch (error) {
      lastError = '请求失败：$error';
      return null;
    }
  }
}

String _decode(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

bool _isHttp(String url) {
  final uri = Uri.tryParse(url.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

/// Turns one CMS site's `class` + `category` into the rails the home page
/// draws. Mirrors [SourceCatalogue]'s limits and empty-state wording so a CMS
/// source reads exactly like a spider source in the UI.
class CmsCatalogue {
  const CmsCatalogue(this.source);

  final CmsSource source;

  Future<CatalogueFeed> load() async {
    final siteName = source.site.name;
    final home = await source.homeFull();
    if (home == null) {
      return CatalogueFeed(
        sections: const [],
        siteName: siteName,
        error: '首页加载失败：$siteName ${source.lastError ?? '没有答上来'}',
      );
    }
    final classes = home.classes.take(SourceCatalogue.maxSections).toList();
    if (classes.isEmpty) {
      return CatalogueFeed(
        sections: const [],
        siteName: siteName,
        note: SourceCatalogue.noContent,
      );
    }
    final pages = await Future.wait([
      for (final category in classes) source.category(category.typeId),
    ]);
    final sections = <HomeSection>[];
    for (var i = 0; i < classes.length; i++) {
      final items = [
        for (final item in pages[i].items.take(SourceCatalogue.maxItemsPerSection))
          item.withSiteKey(source.site.key),
      ];
      if (items.isEmpty) continue;
      sections.add(
        HomeSection(
          title: classes[i].name,
          items: items,
          typeId: classes[i].typeId,
        ),
      );
    }
    if (sections.isEmpty) {
      return CatalogueFeed(
        sections: const [],
        siteName: siteName,
        note: '$siteName 给了 ${classes.length} 个分类，但分类下暂时没有片单',
      );
    }
    return CatalogueFeed(sections: sections, siteName: siteName);
  }
}
