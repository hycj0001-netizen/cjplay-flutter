import 'dart:convert';

import 'player_button_layout.dart';

export 'player_button_layout.dart';

/// String-list fields read back from a persisted cache. Source payloads are
/// loosely typed, so coerce rather than trust the cast.
List<String> _lcbStrings(Object? raw) => (raw as List?)
        ?.map((e) => '$e')
        .toList(growable: false) ??
    const <String>[];

/// A playable title: movie, series, variety show or anime.
class MediaItem {
  const MediaItem({
    required this.id,
    required this.title,
    this.subtitle,
    this.score,
    this.tag,
    this.year,
    this.overview,
    this.posterSeed = 0,
    this.image,
    this.latest,
    this.area,
    this.categories = const [],
    this.actors = const [],
    this.episodes = const [],
    this.playLines = const [],
    this.siteKey,
    this.sourceName,
    this.live = false,
    this.action,
    this.isFolder,
  });

  final String id;
  final String title;
  final String? subtitle;

  /// Rating shown in the green badge, e.g. 9.3
  final double? score;

  /// Quality / language chip, e.g. TC国语, TC中字, 枪版
  final String? tag;
  final int? year;
  final String? overview;

  /// Deterministic placeholder palette index used when [image] is null.
  final int posterSeed;

  /// Bundled cover artwork, mirroring the poster the original caches locally.
  final String? image;

  /// Latest episode label as the source reports it, e.g. 第40集 / 全30集.
  final String? latest;

  /// Production region, e.g. 中国大陆.
  final String? area;

  /// Genre tags shown as chips, e.g. 剧情 / 爱情 / 古装.
  final List<String> categories;

  /// Cast names, shown in the detail page's 演员阵容 rail.
  final List<String> actors;

  /// Episode labels for series; empty for films.
  final List<String> episodes;

  /// Playable lines (线路) and, within each, the play URL of every episode.
  /// Parsed from the catvod `vod_play_from` / `vod_play_url` fields a real
  /// detail payload carries. Empty until a real detail has been fetched; the
  /// demo catalogue has none.
  final List<PlayLine> playLines;

  /// Which site this record came from (the key its source declared). Every card the
  /// pages render carries it, so the detail page can name the site in its
  /// 选集 filter row and history can say where a title was watched. Null only
  /// for fixtures that predate the source layer.
  final String? siteKey;

  /// Display name of the mount a record came from, for sources that have no
  /// site keys at all -- an Emby library has one library, not a list of sites.
  /// The detail page and the player print this instead of leaving the 选集 row
  /// saying 全部站点. Null for 猫源 records, whose [siteKey] resolves to a name.
  final String? sourceName;

  /// 直播频道：底栏按无时间轴渲染，关闭时不写观看历史。
  ///
  /// 可空是为了热重载：新增字段时旧对象读回来是 null，读取处一律按 false 兜底。
  final bool? live;

  /// 应用市场类源（`csp_MarketCAT`）条目的动作指令。源用这个字段告诉宿主
  /// 点按后该做什么：zip 直链表示下载并更新本地源包，`说明-<url>` 表示打开
  /// 网站，纯文字（如 更新提示开关）是应用内动作。空值表示普通影视卡片。
  /// 可空是为了热重载：旧对象读回来是 null，读取处一律当普通卡片兜底。
  final String? action;

  /// 目录/合集卡片（catvod `vod_tag=folder`），点开应列出子视频而不是进详情。
  /// 「名师」下的「杨丽萍老师」即此类：detail 只回空壳，category 才给播放列表。
  /// 可空是为了热重载与旧缓存：读取处一律按 false 兜底。
  final bool? isFolder;

  /// 这张卡是不是二级目录入口（在解析阶段就已确定，不靠点击后试探）。
  bool get isDirectory => isFolder ?? false;

  /// 导航/推荐源（如「导航|万事顺遂」的 `csp_DoubanCAT`）给出的条目本身没有
  /// 播放地址，源用 `msearch:<站外id>` 前缀明确告诉宿主「这是去别处搜的入口」。
  /// 原版点这类条目直接跳搜索页按片名搜，不进没有选集的详情页。
  bool get isSearchLink => id.startsWith('msearch:');

  /// Same record, re-tagged with [siteKey]. Used when the store attributes
  /// fixture cards to the sites the config declared.
  MediaItem withSiteKey(String? siteKey) => MediaItem(
    id: id,
    title: title,
    subtitle: subtitle,
    score: score,
    tag: tag,
    year: year,
    overview: overview,
    posterSeed: posterSeed,
    image: image,
    latest: latest,
    area: area,
    categories: categories,
    actors: actors,
    episodes: episodes,
    playLines: playLines,
    siteKey: siteKey ?? this.siteKey,
    sourceName: sourceName,
    live: live,
    action: action,
    isFolder: isFolder,
  );

  /// Keeps a usable poster from [other] when a fresh detail response has none.
  MediaItem withPosterFrom(MediaItem other) => MediaItem(
    id: id,
    title: title,
    subtitle: subtitle,
    score: score,
    tag: tag,
    year: year,
    overview: overview,
    posterSeed: image == null || image!.isEmpty ? other.posterSeed : posterSeed,
    image: image == null || image!.isEmpty ? other.image : image,
    latest: latest,
    area: area,
    categories: categories,
    actors: actors,
    episodes: episodes,
    playLines: playLines,
    siteKey: siteKey,
    sourceName: sourceName,
    live: live,
    action: action,
    isFolder: isFolder,
  );

  /// Same record with the fields only a detail fetch can supply. Every
  /// argument is optional, so a caller fills in just what its source has --
  /// Emby, for instance, has no `vod_play_from` equivalent and only sets the
  /// play lines it synthesised.
  MediaItem withDetail({
    String? title,
    String? overview,
    String? latest,
    List<String>? categories,
    List<String>? actors,
    List<String>? episodes,
    List<PlayLine>? playLines,
  }) => MediaItem(
    id: id,
    title: title ?? this.title,
    subtitle: subtitle,
    score: score,
    tag: tag,
    year: year,
    overview: overview ?? this.overview,
    posterSeed: posterSeed,
    image: image,
    latest: latest ?? this.latest,
    area: area,
    categories: categories ?? this.categories,
    actors: actors ?? this.actors,
    episodes: episodes ?? this.episodes,
    playLines: playLines ?? this.playLines,
    siteKey: siteKey,
    sourceName: sourceName,
    live: live,
    action: action,
    isFolder: isFolder,
  );

  /// Same record with manually scraped TMDB artwork/meta applied. Only the
  /// display fields change; episodes, play lines and site identity stay put so
  /// a scrape can never break playback. [match] holds TMDB's real fields.
  MediaItem withTmdbMeta(Map<String, String> match) => MediaItem(
    id: id,
    title: title,
    subtitle: subtitle,
    score: score,
    tag: tag,
    year: match['year'] == null ? year : int.tryParse(match['year']!) ?? year,
    overview: (match['overview'] == null || match['overview']!.isEmpty)
        ? overview
        : match['overview'],
    posterSeed: posterSeed,
    image: (match['image'] == null || match['image']!.isEmpty)
        ? image
        : match['image'],
    latest: latest,
    area: area,
    categories: categories,
    actors: actors,
    episodes: episodes,
    playLines: playLines,
    siteKey: siteKey,
    sourceName: sourceName,
    live: live,
    action: action,
    isFolder: isFolder,
  );

  /// Persisted only for the home feed cache: cold start paints last week's
  /// real answer before the source is asked again. Detail-only fields
  /// ([overview], [playLines]) are kept too so a cached card still opens into a
  /// complete record while the fresh detail is in flight.
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (subtitle != null) 'subtitle': subtitle,
    if (score != null) 'score': score,
    if (tag != null) 'tag': tag,
    if (year != null) 'year': year,
    if (overview != null) 'overview': overview,
    'posterSeed': posterSeed,
    if (image != null) 'image': image,
    if (latest != null) 'latest': latest,
    if (area != null) 'area': area,
    'categories': categories,
    'actors': actors,
    'episodes': episodes,
    'playLines': playLines.map((e) => e.toJson()).toList(),
    if (siteKey != null) 'siteKey': siteKey,
    if (sourceName != null) 'sourceName': sourceName,
    if (live != null) 'live': live,
    if (action != null) 'action': action,
    if (isFolder != null) 'isFolder': isFolder,
  };

  factory MediaItem.fromJson(Map<String, dynamic> json) => MediaItem(
    id: '${json['id'] ?? ''}',
    title: '${json['title'] ?? ''}',
    subtitle: json['subtitle'] as String?,
    score: (json['score'] as num?)?.toDouble(),
    tag: json['tag'] as String?,
    year: json['year'] as int?,
    overview: json['overview'] as String?,
    posterSeed: json['posterSeed'] as int? ?? 0,
    image: json['image'] as String?,
    latest: json['latest'] as String?,
    area: json['area'] as String?,
    categories: _lcbStrings(json['categories']),
    actors: _lcbStrings(json['actors']),
    episodes: _lcbStrings(json['episodes']),
    playLines: (json['playLines'] as List?)
            ?.map((e) => PlayLine.fromJson((e as Map).cast<String, dynamic>()))
            .toList(growable: false) ??
        const [],
    siteKey: json['siteKey'] as String?,
    sourceName: json['sourceName'] as String?,
    live: json['live'] as bool?,
    action: json['action'] as String?,
    isFolder: json['isFolder'] as bool?,
  );
}

/// One playable line (线路) of a title, e.g. 「直」蓝光 / 「盘」夸克. A source
/// detail payload lists every line in `vod_play_from` (separated by `$$$`) and
/// each line's episodes in the parallel `vod_play_url` field.
class PlayLine {
  const PlayLine({required this.name, this.episodes = const []});

  /// Line name as the source reports it, e.g. LZ线路.
  final String name;

  /// Playable episodes inside the line. Empty for a film, which carries a
  /// single entry (itself).
  final List<PlayEpisode> episodes;

  Map<String, dynamic> toJson() => {
    'name': name,
    'episodes': episodes.map((e) => e.toJson()).toList(),
  };

  factory PlayLine.fromJson(Map<String, dynamic> json) => PlayLine(
    name: '${json['name'] ?? ''}',
    episodes: (json['episodes'] as List?)
            ?.map(
              (e) => PlayEpisode.fromJson((e as Map).cast<String, dynamic>()),
            )
            .toList(growable: false) ??
        const [],
  );
}

/// One playable episode: a display label (第1集 / 正片) plus the URL that plays.
class PlayEpisode {
  const PlayEpisode({required this.label, required this.url});

  final String label;
  final String url;

  Map<String, dynamic> toJson() => {'label': label, 'url': url};

  factory PlayEpisode.fromJson(Map<String, dynamic> json) => PlayEpisode(
    label: '${json['label'] ?? ''}',
    url: '${json['url'] ?? ''}',
  );
}

class Episode {
  const Episode({
    required this.index,
    required this.title,
    this.durationMs = 0,
  });

  final int index;
  final String title;
  final int durationMs;
}

class ContinueWatching {
  const ContinueWatching({
    required this.media,
    required this.episodeLabel,
    required this.positionMs,
    required this.durationMs,
    this.episodeIndex = 0,
  });

  final MediaItem media;
  final String episodeLabel;
  final int positionMs;
  final int durationMs;

  /// Which episode was being watched. Carried along so the card can reopen the
  /// work on that episode instead of always on the first one -- the label on
  /// the card says 第39集, and the detail page used to preselect 第1集.
  final int episodeIndex;

  double get progress =>
      durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0);

  String get positionLabel {
    final total = positionMs ~/ 1000;
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

/// A saved position that is worth resuming from, together with the total the
/// recording session measured.
///
/// The total travels with the position because a position only means something
/// against the timeline it was measured on. A source that splices a pre-roll ad
/// into the same stream records "12s of 15s"; replaying that as "seek to 12s"
/// against the real 42-minute feature drops the viewer into the ad break. Only
/// the player, which learns the real duration, can tell the two apart — see
/// `PlaybackClock` in `services/playback_clock.dart`.
class ResumePoint {
  const ResumePoint({required this.positionMs, required this.totalMs});

  final int positionMs;

  /// The duration the position was recorded against; 0 when the recording
  /// session never learned one.
  final int totalMs;

  Duration get position => Duration(milliseconds: positionMs);

  @override
  String toString() => 'ResumePoint($positionMs/$totalMs)';
}

class HomeSection {
  const HomeSection({required this.title, required this.items, this.typeId});

  final String title;
  final List<MediaItem> items;

  /// The site's own category id behind this rail, when it has one.
  ///
  /// 「查看全部」opens that category as a paged grid, and the grid is asked for
  /// by id, not by the rail's display name -- names repeat across sites and are
  /// localised. Null for a rail that is not a real category (a mount's 影片库).
  final String? typeId;

  Map<String, dynamic> toJson() => {
    'title': title,
    'items': items.map((e) => e.toJson()).toList(),
    if (typeId != null) 'typeId': typeId,
  };

  factory HomeSection.fromJson(Map<String, dynamic> json) => HomeSection(
    title: '${json['title'] ?? ''}',
    items: (json['items'] as List?)
            ?.map((e) => MediaItem.fromJson((e as Map).cast<String, dynamic>()))
            .toList(growable: false) ??
        const [],
    typeId: json['typeId'] as String?,
  );
}

enum LcbPage { home, resources, favorites, history, mine, cache, settings }

// ---------------------------------------------------------------------------
// Persistence models (aligned with the original's shared_preferences keys)
// ---------------------------------------------------------------------------

/// One watch-history entry, matching the original's `flutter.history`. The
/// original keeps favourites in their own `flutter.favorites` store (see
/// [FavoriteEntry]); the legacy [isFavorite] / [isFollowing] flags here are
/// kept only for backward-compatible deserialization and are no longer used to
/// drive the favourites page.
class HistoryEntry {
  const HistoryEntry({
    required this.key,
    required this.sourceId,
    required this.title,
    required this.poster,
    required this.episode,
    required this.episodeIndex,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAt,
    this.siteKey,
    this.vodId,
    this.flag,
    this.sourceName,
    this.sourceUrl,
    this.sourceType,
    this.isFavorite = false,
    this.isFollowing = false,
  });

  /// Composite id `sourceId|siteKey|vodId`, stable across sessions.
  final String key;
  final String sourceId;
  final String title;
  final String poster;
  final String episode;
  final int episodeIndex;
  final int positionMs;
  final int durationMs;
  final int updatedAt;

  /// Source payload, mirroring the original's `payload` object.
  final String? siteKey;
  final String? vodId;
  final String? flag;
  final String? sourceName;

  /// Cross-source locators the original stores alongside each history row so an
  /// entry can be resumed even after the active source changes.
  final String? sourceUrl;
  final String? sourceType;

  /// Favourites flags (the original folds favourites into history).
  final bool isFavorite;
  final bool isFollowing;

  double get progress =>
      durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0);

  /// A lightweight [MediaItem] view for grid rendering (favourites / follow).
  ///
  /// The id is the source's vod id, not [key]: the key is `sourceId|site|vodId`
  /// and a detail lookup that sends it as `{id}` gets nothing back. Rows written
  /// before the vod id was stored fall back to the key, which is all they have.
  MediaItem toMediaItem() => MediaItem(
    id: vodId ?? key,
    title: title,
    tag: episode,
    image: poster.isEmpty ? null : poster,
    posterSeed: key.hashCode,
    siteKey: siteKey,
    sourceName: sourceName,
  );

  HistoryEntry copyWith({
    bool? isFavorite,
    bool? isFollowing,
    int? positionMs,
    int? updatedAt,
  }) {
    return HistoryEntry(
      key: key,
      sourceId: sourceId,
      title: title,
      poster: poster,
      episode: episode,
      episodeIndex: episodeIndex,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs,
      updatedAt: updatedAt ?? this.updatedAt,
      siteKey: siteKey,
      vodId: vodId,
      flag: flag,
      sourceName: sourceName,
      sourceUrl: sourceUrl,
      sourceType: sourceType,
      isFavorite: isFavorite ?? this.isFavorite,
      isFollowing: isFollowing ?? this.isFollowing,
    );
  }

  Map<String, dynamic> toJson() => {
    'key': key,
    'sourceId': sourceId,
    'title': title,
    'poster': poster,
    'episode': episode,
    'episodeIndex': episodeIndex,
    'positionMs': positionMs,
    'durationMs': durationMs,
    'updatedAt': updatedAt,
    'payload': {
      if (siteKey != null) 'siteKey': siteKey,
      if (vodId != null) 'vodId': vodId,
      if (flag != null) 'flag': flag,
    },
    'sourceName': sourceName,
    if (sourceUrl != null) 'sourceUrl': sourceUrl,
    if (sourceType != null) 'sourceType': sourceType,
    if (isFavorite) 'favorite': true,
    if (isFollowing) 'following': true,
  };

  factory HistoryEntry.fromJson(Map<String, dynamic> json) {
    final payload = json['payload'] as Map<String, dynamic>? ?? const {};
    return HistoryEntry(
      key: json['key'] as String,
      sourceId: json['sourceId'] as String,
      title: json['title'] as String? ?? '',
      poster: json['poster'] as String? ?? '',
      episode: json['episode'] as String? ?? '',
      episodeIndex: json['episodeIndex'] as int? ?? 0,
      positionMs: json['positionMs'] as int? ?? 0,
      durationMs: json['durationMs'] as int? ?? 0,
      updatedAt: json['updatedAt'] as int? ?? 0,
      siteKey: payload['siteKey'] as String?,
      vodId: payload['vodId'] as String?,
      flag: payload['flag'] as String?,
      sourceName: json['sourceName'] as String?,
      sourceUrl: json['sourceUrl'] as String?,
      sourceType: json['sourceType'] as String?,
      isFavorite: json['favorite'] as bool? ?? false,
      isFollowing: json['following'] as bool? ?? false,
    );
  }
}

/// One site inside a source.
///
/// A TVBox / 猫源 source is not itself a site: it points at a config document
/// whose `sites` array lists the actual backends, and every search fans out to
/// those. The original never exposes them in the UI, which is why this rebuild
/// reads them out of the config instead of asking the user to type them.
///
/// [key] is the stable identifier the original also stores on history rows
/// (`flutter.history[].siteKey`), so it has to survive a config reload.
/// Repairs an `ext` that an older build wrote out as Dart's `Map.toString()`.
///
/// Before `site_parser` started encoding objects properly, a config whose `ext`
/// was an object was interpolated straight into a string, so the store ended up
/// holding things like:
///
/// ```
/// {site: http://38.76.197.172:16969/, key: value}
/// ```
///
/// No quotes on either side. Gson's lenient mode then reads the `//` in a URL as
/// a line comment, the whole value fails to parse, `ext` collapses to an empty
/// object, and the spider NPEs inside `init` on `ext.get("site")` — a failure
/// whose stack trace never mentions the config at all.
///
/// Fixing the writer does not heal rows already on disk, so this runs on the way
/// in. It only returns a rewritten value when the result is confirmed to be a
/// JSON object; anything ambiguous is passed through untouched, because a
/// guessed value would be worse than the broken one it replaced.
String repairLegacyExtText(String raw) {
  final text = raw.trim();
  if (text.length < 2 || !text.startsWith('{') || !text.endsWith('}')) {
    return raw;
  }
  // Already valid JSON: nothing to repair.
  if (_isJsonContainer(text)) return raw;
  final repaired = _stringMapToJson(text);
  if (repaired != null && _isJsonContainer(repaired)) return repaired;
  return raw;
}

bool _isJsonContainer(String text) {
  try {
    final decoded = jsonDecode(text);
    return decoded is Map || decoded is List;
  } on FormatException {
    return false;
  }
}

/// Rewrites `{k: v, k2: v2}` into `{"k":"v","k2":"v2"}`. Returns null whenever
/// the shape is not confidently a flat string map.
String? _stringMapToJson(String text) {
  final body = text.substring(1, text.length - 1);
  final parts = _splitTopLevel(body);
  if (parts.isEmpty) return null;
  final out = <String, Object?>{};
  for (final part in parts) {
    final sep = _topLevelColon(part);
    if (sep <= 0) return null;
    final key = part.substring(0, sep).trim();
    // A quoted key means this is not the Map.toString() shape, so back off
    // rather than risk corrupting an unusual (but valid) payload.
    if (key.isEmpty || key.contains('"') || key.contains("'")) return null;
    out[key] = _legacyValue(part.substring(sep + 1).trim());
  }
  return jsonEncode(out);
}

Object? _legacyValue(String raw) {
  if (raw.isEmpty) return '';
  if (raw.startsWith('{') && raw.endsWith('}')) {
    final nested = _stringMapToJson(raw);
    if (nested != null && _isJsonContainer(nested)) {
      final decoded = jsonDecode(nested);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    return raw;
  }
  if (raw == 'true') return true;
  if (raw == 'false') return false;
  if (raw == 'null') return null;
  final asInt = int.tryParse(raw);
  if (asInt != null) return asInt;
  final asDouble = double.tryParse(raw);
  if (asDouble != null) return asDouble;
  // Map.toString() leaves strings bare; strip quotes only if there really are
  // a matching pair, so a value that legitimately starts with one survives.
  if (raw.length >= 2 &&
      ((raw.startsWith('"') && raw.endsWith('"')) ||
          (raw.startsWith("'") && raw.endsWith("'")))) {
    return raw.substring(1, raw.length - 1);
  }
  return raw;
}

/// Splits on commas that are not inside a nested `{}`/`[]` or a quoted run.
List<String> _splitTopLevel(String body) {
  final parts = <String>[];
  var depth = 0;
  var quote = '';
  var start = 0;
  for (var i = 0; i < body.length; i++) {
    final ch = body[i];
    if (quote.isNotEmpty) {
      if (ch == quote) quote = '';
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
    } else if (ch == '{' || ch == '[') {
      depth++;
    } else if (ch == '}' || ch == ']') {
      depth--;
    } else if (ch == ',' && depth == 0) {
      parts.add(body.substring(start, i));
      start = i + 1;
    }
  }
  final last = body.substring(start).trim();
  if (last.isNotEmpty) parts.add(last);
  return parts;
}

/// Index of the first `:` outside quotes and nesting, or -1.
int _topLevelColon(String part) {
  var depth = 0;
  var quote = '';
  for (var i = 0; i < part.length; i++) {
    final ch = part[i];
    if (quote.isNotEmpty) {
      if (ch == quote) quote = '';
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
    } else if (ch == '{' || ch == '[') {
      depth++;
    } else if (ch == '}' || ch == ']') {
      depth--;
    } else if (ch == ':' && depth == 0) {
      return i;
    }
  }
  return -1;
}

class SiteInfo {
  const SiteInfo({
    required this.key,
    required this.name,
    this.type = '',
    this.api = '',
    this.ext = '',
    this.enabled = true,
  });

  final String key;
  final String name;

  /// Raw catvod `type` (0 XML, 1 JSON, 3 spider, 4 …). Kept as text because the
  /// original writes it both ways.
  final String type;
  final String api;
  final String ext;

  /// Whether the site takes part in search. The original's config uses
  /// `searchable: 0` to opt out; parsed configs land here already filtered, but
  /// the user can still silence a noisy site from the editor.
  final bool enabled;

  SiteInfo copyWith({
    String? name,
    String? type,
    String? api,
    String? ext,
    bool? enabled,
  }) => SiteInfo(
    key: key,
    name: name ?? this.name,
    type: type ?? this.type,
    api: api ?? this.api,
    ext: ext ?? this.ext,
    enabled: enabled ?? this.enabled,
  );

  Map<String, dynamic> toJson() => {
    'key': key,
    'name': name,
    if (type.isNotEmpty) 'type': type,
    if (api.isNotEmpty) 'api': api,
    if (ext.isNotEmpty) 'ext': ext,
    if (!enabled) 'enabled': false,
  };

  factory SiteInfo.fromJson(Map<String, dynamic> json) => SiteInfo(
    key: json['key'] as String? ?? json['name'] as String? ?? '',
    name: json['name'] as String? ?? json['key'] as String? ?? '',
    type: '${json['type'] ?? ''}',
    api: json['api'] as String? ?? '',
    // Older builds stored the Dart `Map.toString()` shape here; heal it on read
    // so already-imported sources work without being re-imported.
    ext: repairLegacyExtText(json['ext'] as String? ?? ''),
    enabled: json['enabled'] as bool? ?? true,
  );
}

/// Display label for a source type. Kept in one place so resource groups, card
/// tags and the search dialog cannot drift into different spellings. The
/// original mixed Chinese and English labels; these are all English.
String sourceTypeLabelOf(String type) {
  switch (type) {
    case 'cat':
      return 'CatVod';
    case 'cms':
      return 'CMS';
    case 'emby':
      return 'Emby';
    case 'webdav':
      return 'WebDAV';
    case 'alist':
      return 'AList';
    case 'mount':
      return 'Mount';
    case 'hiker':
      return 'Hiker';
    case 'kazumi':
      return 'Kazumi';
    case 'php':
      return 'PHP';
    case 'py':
      return 'PY';
    case 'js':
      return 'JS';
    case 'live':
      return 'IPTV';
    case 'jellyfin':
      return 'Jellyfin';
    case 'tvbox':
    default:
      return 'TVBox';
  }
}

/// Chinese names stay searchable even though the displayed labels are English.
const Map<String, String> sourceTypeSearchAliases = {
  'cat': '猫源',
  'cms': '影视接口',
  'live': '直播',
  'mount': '挂载',
  'hiker': '海阔',
};

/// One content source (TVBox / CatVod / Emby / WebDAV / AList), matching the
/// original's `flutter.sources` entries and its availability metrics.
class SourceInfo {
  const SourceInfo({
    required this.id,
    required this.type,
    required this.name,
    required this.url,
    this.username = '',
    this.password = '',
    this.token = '',
    this.tokenUserId = '',
    this.latencyMs = 0,
    this.movieCount = 0,
    this.showCount = 0,
    this.checkedAt = 0,
    this.sites = const [],
    this.homeSite = '',
    this.channelCount = 0,
    this.groupName = '',
    this.iconId = '',
    this.iconPath = '',
    this.spider = '',
  });

  final String id;
  final String type;
  final String name;
  final String url;
  final String username;
  final String password;

  /// The config's top-level `spider` address -- a jar holding the `csp_*`
  /// spiders the config's sites name in their `api`. Empty for configs that
  /// need no jar (CMS, live, a script site). Kept on the source, not per site:
  /// one TVBox config ships one jar shared by all of its sites.
  final String spider;

  /// The access token an Emby / Jellyfin login returned, plus the user id it
  /// belongs to. The password is never persisted -- a token is what the server
  /// actually re-uses, and it is revocable from the server side, which a stored
  /// password is not.
  final String token;
  final String tokenUserId;
  final int latencyMs;
  final int movieCount;
  final int showCount;
  final int checkedAt;

  /// The sites this source's config document declared. Empty until the config
  /// has been parsed (see `services/site_parser.dart`); every page that fans
  /// out over sites reads this rather than a hard-coded list.
  final List<SiteInfo> sites;

  /// Channels a local live list declared. Only `live` sources carry one; it is
  /// what the card shows instead of a site count.
  final int channelCount;

  /// The user's own group for this source. Empty means "group by type", which
  /// is what the original does when 分组名称 is left blank.
  final String groupName;

  /// An id from the bundled 图标包 (`assets/app_icons/icons.json`). Empty means
  /// "draw the glyph for this source's type", which is 原版's
  /// 「使用源自带图标；没有时显示默认图标」.
  final String iconId;

  /// An icon copied out of an imported 图标包 (or picked from a local file).
  /// It is stored per source on purpose: 原版 keeps applied icons after the
  /// pack is deleted, so the card must not point back into the pack folder.
  final String iconPath;

  /// The site the home feed is drawn from, matching the original's
  /// `homeSite` field. Empty when the config has not named one;
  /// the store then falls back to the first active site.
  final String homeSite;

  /// Sites that should take part in search and category fetches.
  List<SiteInfo> get searchableSites =>
      sites.where((site) => site.enabled).toList(growable: false);

  SourceInfo copyWith({
    String? type,
    String? name,
    String? url,
    String? username,
    String? password,
    String? token,
    String? tokenUserId,
    int? latencyMs,
    int? movieCount,
    int? showCount,
    int? checkedAt,
    List<SiteInfo>? sites,
    String? homeSite,
    int? channelCount,
    String? groupName,
    String? iconId,
    String? iconPath,
    String? spider,
  }) => SourceInfo(
    id: id,
    type: type ?? this.type,
    name: name ?? this.name,
    url: url ?? this.url,
    username: username ?? this.username,
    password: password ?? this.password,
    token: token ?? this.token,
    tokenUserId: tokenUserId ?? this.tokenUserId,
    latencyMs: latencyMs ?? this.latencyMs,
    movieCount: movieCount ?? this.movieCount,
    showCount: showCount ?? this.showCount,
    checkedAt: checkedAt ?? this.checkedAt,
    sites: sites ?? this.sites,
    homeSite: homeSite ?? this.homeSite,
    channelCount: channelCount ?? this.channelCount,
    groupName: groupName ?? this.groupName,
    iconId: iconId ?? this.iconId,
    iconPath: iconPath ?? this.iconPath,
    spider: spider ?? this.spider,
  );

  /// Replaces one site by key, leaving the rest in order. Used by the editor to
  /// silence or re-enable a single site.
  SourceInfo withSite(SiteInfo updated) => copyWith(
    sites: [
      for (final site in sites)
        if (site.key == updated.key) updated else site,
    ],
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type,
    'name': name,
    'url': url,
    'username': username,
    'password': password,
    // Omitted while empty: every source written before mounts existed keeps the
    // exact shape it had, and no other source type carries a token.
    if (token.isNotEmpty) 'token': token,
    if (tokenUserId.isNotEmpty) 'tokenUserId': tokenUserId,
    'latencyMs': latencyMs,
    'movieCount': movieCount,
    'showCount': showCount,
    'checkedAt': checkedAt,
    // Omitted while empty so sources written before sites existed keep the
    // exact shape the original produces.
    if (sites.isNotEmpty) 'sites': sites.map((e) => e.toJson()).toList(),
    if (homeSite.isNotEmpty) 'homeSite': homeSite,
    if (channelCount != 0) 'channelCount': channelCount,
    if (groupName.isNotEmpty) 'groupName': groupName,
    if (iconId.isNotEmpty) 'iconId': iconId,
    if (iconPath.isNotEmpty) 'iconPath': iconPath,
    if (spider.isNotEmpty) 'spider': spider,
  };

  factory SourceInfo.fromJson(Map<String, dynamic> json) => SourceInfo(
    id: json['id'] as String,
    type: json['type'] as String? ?? 'tvbox',
    name: json['name'] as String? ?? '',
    url: json['url'] as String? ?? '',
    username: json['username'] as String? ?? '',
    password: json['password'] as String? ?? '',
    token: json['token'] as String? ?? '',
    tokenUserId: json['tokenUserId'] as String? ?? '',
    latencyMs: json['latencyMs'] as int? ?? 0,
    movieCount: json['movieCount'] as int? ?? 0,
    showCount: json['showCount'] as int? ?? 0,
    checkedAt: json['checkedAt'] as int? ?? 0,
    sites: [
      for (final raw in (json['sites'] as List?) ?? const [])
        if (raw is Map) SiteInfo.fromJson(Map<String, dynamic>.from(raw)),
    ],
    homeSite: json['homeSite'] as String? ?? '',
    channelCount: json['channelCount'] as int? ?? 0,
    groupName: json['groupName'] as String? ?? '',
    iconId: json['iconId'] as String? ?? '',
    iconPath: json['iconPath'] as String? ?? '',
    spider: json['spider'] as String? ?? '',
  );
}

/// One favourite, matching the original's `flutter.favorites` array. The
/// original keeps favourites in their own store (NOT folded into history):
/// each entry references a [folderId] and carries a human-readable [latest]
/// label ("共 N 集") plus an [addedAt] timestamp.
class FavoriteEntry {
  const FavoriteEntry({
    required this.key,
    required this.sourceId,
    required this.title,
    required this.poster,
    this.siteKey,
    this.vodId,
    this.folderId,
    this.latest = '',
    this.addedAt = 0,
  });

  final String key;
  final String sourceId;
  final String title;
  final String poster;

  /// Source payload.
  final String? siteKey;
  final String? vodId;

  /// The folder this favourite belongs to (null = uncategorised).
  final String? folderId;

  /// Human-readable progress label, e.g. "共 2 集".
  final String latest;
  final int addedAt;

  MediaItem toMediaItem() => MediaItem(
    id: vodId ?? key,
    title: title,
    tag: latest.isEmpty ? null : latest,
    image: poster.isEmpty ? null : poster,
    posterSeed: key.hashCode,
    siteKey: siteKey,
  );

  /// Returns a copy moved to a different folder (null = uncategorised).
  FavoriteEntry copyWithFolder(String? folderId) => FavoriteEntry(
    key: key,
    sourceId: sourceId,
    title: title,
    poster: poster,
    siteKey: siteKey,
    vodId: vodId,
    folderId: folderId,
    latest: latest,
    addedAt: addedAt,
  );

  Map<String, dynamic> toJson() => {
    'key': key,
    'sourceId': sourceId,
    'title': title,
    'poster': poster,
    'payload': {
      if (siteKey != null) 'siteKey': siteKey,
      if (vodId != null) 'vodId': vodId,
    },
    if (folderId != null) 'folderId': folderId,
    'latest': latest,
    'addedAt': addedAt,
  };

  factory FavoriteEntry.fromJson(Map<String, dynamic> json) {
    final payload = json['payload'] as Map<String, dynamic>? ?? const {};
    return FavoriteEntry(
      key: json['key'] as String,
      sourceId: json['sourceId'] as String,
      title: json['title'] as String? ?? '',
      poster: json['poster'] as String? ?? '',
      siteKey: payload['siteKey'] as String?,
      vodId: payload['vodId'] as String?,
      folderId: json['folderId'] as String?,
      latest: json['latest'] as String? ?? '',
      addedAt: json['addedAt'] as int? ?? 0,
    );
  }
}

/// A favourite folder (category), matching `flutter.favoriteFolders`. The
/// favourites page renders one tab per folder plus a leading "全部".
class FavoriteFolder {
  const FavoriteFolder({required this.id, required this.name});

  final String id;
  final String name;

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  factory FavoriteFolder.fromJson(Map<String, dynamic> json) => FavoriteFolder(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
  );
}

/// Application settings, matching the original's `flutter.settings` map.
///
/// Only the fields the rebuilt UI currently reads/writes are modelled; the
/// rest of the original's ~80 keys are preserved verbatim in [extra] so a
/// round-trip never drops data the real source layer will need later.
class AppSettings {
  const AppSettings({
    this.themeMode = 'system',
    // 1.1.9「电视模式」：auto(默认,按平台) / on(强制显示焦点框,盒子未被识别成电视时手动开启) / off。
    this.tvMode = 'auto',
    this.accent = '自定义',
    this.customAccent = 0,
    this.fontScale = 1.0,
    this.customFontFamily = '',
    this.language = 'zh',
    this.uiLanguage = 'zh',
    this.startupStats = true,
    this.startupNotify = true,
    this.autoCheckUpdate = true,
    this.skippedUpdateVersion = '',
    this.liquidGlass = false,
    this.hideStatusBar = false,
    this.wheelchairLoading = true,
    this.adaptiveColor = false,
    this.homeBannerEnabled = true,
    this.skipIntroOutro = true,
    this.introSkipMs = 0,
    this.outroSkipMs = 0,
    this.skipOverrides = const {},
    // 1.1.10「播完自动下一集」：一集自然播到结尾就接着放下一集。默认开，
    // 因为看剧的人几乎总是连着看，不想要的人一次就能关掉。它与「跳过片
    // 头片尾」无关——那条路要用户自己配了片尾时间点才走。
    this.autoNextEpisode = true,
    this.shortDramaPreload = false,
    this.secondHome = true,
    this.homeCategoryButton = true,
    this.homePlatformButton = true,
    this.homeSourceButton = true,
    this.navStyle = 'glass',
    this.navBehavior = 'always',
    this.tvClassicUi = false,
    this.tvKeyboard = false,
    this.platformListLayout = 'preset2',
    this.aggregateSearchMode = 'off',
    this.autoSwitchKernel = false,
    this.autoSwitchSource = false,
    this.m3u8AdFilter = true,
    this.liveSwitchStyle = 'text',
    this.koreanVideoLayout = false,
    this.browserUA = '',
    this.backgroundPlay = true,
    this.inheritSystemProxy = false,
    this.longPressRate = 2.0,
    this.subtitlePriority = 'follow',
    this.gesturePosition = 'volumeLeft',
    this.verticalEpisodeSwitch = false,
    this.twoFingerEpisodeSwitch = false,
    this.twoFingerEpisodeSwitchPreferred = true,
    this.bossKey = 'Ctrl + Alt + H|104',
    this.miniWindowKey = 'P|112',
    this.preloadMaxMinutes = 5,
    this.platformNameLimit = 10,
    this.badgeInPlayer = true,
    this.badgeFollowControls = true,
    this.badgeInCards = true,
    // 1.1.9「我的界面」可拖拽排序：历史/收藏/追剧三个 tab 的显示顺序。
    // 存的是 tab id（0=历史/1=收藏/2=追剧），默认顺序与原版一致。
    this.mineTabOrder = const [0, 1, 2],
    // 1.1.9「导航栏」四个入口的显示顺序（入口 id：0=媒体/1=我的/2=资源/3=设置）。
    // 默认与已对齐的侧栏顺序一致（媒体库/来源/列表/其他 = 首页/资源/我的/设置），
    // 即 [媒体, 资源, 我的, 设置]；显隐在 extra 的 navEntry* 键里，设置入口强制显示。
    this.navOrder = const [0, 2, 1, 3],

    this.playerVolume = 100,
    this.playerRate = 1.0,
    this.aspectFit = 'fit',
    this.pictureAdjust = const {},
    this.playerInfoFields = '',
    this.playLines = const {},
    this.infoPositions = const {},
    this.miniProgress = false,
    this.subtitlePref = 'auto',
    this.subtitleSize = 32,
    this.secondarySubtitle = 'off',
    this.externalSubtitles = const {},
    this.danmakuEnabled = false,
    this.danmakuBlockTop = false,
    this.danmakuBlockBottom = false,
    this.danmakuSources = const [],
    this.trackPrefs = const {},
    this.mediaBadgesEnabled = true,
    this.badgeSpot = 'leftTop',
    this.badgeText = false,
    this.badgeSpecs = const {},
    this.customPages = const [],
    this.homePageId = '',
    this.widgetRepos = const [],
    this.widgetItems = const [],
    this.widgetProxy = const {},
    this.tmdbApiKey = '',
    this.playerButtons = 'icon',
    this.playerButtonLayout = PlayerButtonLayout.defaults,
    this.decoderMode = 'hardware',
    this.mpvConfig = '',
    this.mpvMaxBufferMB = 400,
    this.mpvMaxBufferSeconds = 300,
    this.mpvRenderer = 'gpu',
    this.subtitleSites = const [],
    this.aiBaseUrl = 'https://api.openai.com/v1',
    this.aiModel = 'gpt-4o-mini',
    this.aiApiKey = '',
    this.aiTargetLang = '简体中文',
    // 集名与标题净化（1.1.9「集名与标题净化」）：只改显示，不影响播放续播。
    this.titleCleanEnabled = false,
    this.titleCleanDetail = true,
    this.titleCleanSearch = true,
    this.titleCleanOnlyNumber = false,
    this.titleCleanUseAi = false,
    this.extra = const {},
  });

  final String themeMode;

  /// 1.1.9「电视模式」三态：auto / on / off。控制焦点紫框是否绘制。
  final String tvMode;
  final String accent;
  final int customAccent;
  final double fontScale;
  /// 用户选中的自定义字体族名；字体文件本身只在本机，不进备份。
  final String customFontFamily;
  /// 资料语言 / 地区：TMDB 等取资料用的 language 参数。
  final String language;
  /// 界面语言：1.1.9 的 Language / 语言，控制 App 自己画的中文文案。
  final String uiLanguage;
  final String platformListLayout;

  /// 1.1.9「聚合搜索」三态：off / emby / tvbox。选中一种资源类型时，把同族
  /// 的其它资源也纳入搜索；emby 对应挂载源，tvbox 对应爬虫源。旧版 bool
  /// 配置在反序列化时迁移：true -> tvbox, false -> off。
  final String aggregateSearchMode;
  final bool autoSwitchKernel;
  final bool autoSwitchSource;
  /// 1.1.9「去除 m3u8 插播广告」：播放时把 HLS 播放列表交给本机 loopback
  /// 过滤掉插播片段；关掉则把原始地址直接交给内核。默认开，对齐原版。
  final bool m3u8AdFilter;
  final String liveSwitchStyle;
  final bool koreanVideoLayout;
  final String browserUA;
  final bool backgroundPlay;
  final bool inheritSystemProxy;
  final double longPressRate;
  final String subtitlePriority;

  /// 1.1.9「播放手势位置」：`volumeLeft` = 左侧音量·右侧亮度，
  /// `brightnessLeft` = 左侧亮度·右侧音量。默认与截图一致。
  final String gesturePosition;

  /// 「上下滑动换集」：画面中央单指纵滑换集。
  final bool verticalEpisodeSwitch;

  /// 「双指滑动换集」：双指纵滑换集（防误触）。是生效值：只有
  /// [verticalEpisodeSwitch] 开启时才可能为 true，关闭上下滑动换集时联动
  /// 置回 false 并在界面上禁用。
  final bool twoFingerEpisodeSwitch;

  /// 用户对「双指滑动换集」的上次偏好：重新打开上下滑动换集时按它联动
  /// 打开/保持关闭；关闭上下滑动换集只清生效值，不改这份偏好。
  final bool twoFingerEpisodeSwitchPreferred;

  /// 1.1.9「老板键 / 摸鱼小窗快捷键」：`label|keyId` 的 [ShortcutBinding]
  /// 存储形式。默认 Ctrl + Alt + H / P，和键盘映射里的旧常量一致。
  final String bossKey;
  final String miniWindowKey;

  final int preloadMaxMinutes;
  final int platformNameLimit;
  final bool badgeInPlayer;
  final bool badgeFollowControls;
  final bool badgeInCards;

  /// 「我的界面」三个 tab 的显示顺序（tab id：0 历史 / 1 收藏 / 2 追剧）。
  final List<int> mineTabOrder;

  /// 「导航栏」四个入口的显示顺序（入口 id：0 媒体 / 1 我的 / 2 资源 / 3 设置）。
  /// 与显隐键 `extra['navEntryMedia']` 等配合：设置入口（3）永远显示。
  final List<int> navOrder;

  /// 关于页的两个开关，按原版默认都是开。
  final bool startupStats;
  final bool startupNotify;
  final bool autoCheckUpdate;
  final String skippedUpdateVersion;
  final bool liquidGlass;
  final bool hideStatusBar;

  /// 1.1.9「轮椅加载动画」开关：首页取片单时用旋转轮椅代替普通转圈。
  final bool wheelchairLoading;
  final bool adaptiveColor;
  final bool homeBannerEnabled;
  final bool skipIntroOutro;

  /// How long the intro and the credits are, in milliseconds, as the viewer
  /// told us once. Zero means "not set" — the app never guesses a cut point,
  /// because the sources do not report one.
  final int introSkipMs;
  final int outroSkipMs;

  /// 每个作品单独设的片头/片尾，按作品名索引：
  /// `{'三体': {'intro': 90000}}`。没在这张表里的作品用上面那一组全局值。
  ///
  /// 只存用户显式改过的那一半——`{'outro': 60000}` 表示片头仍跟随全局。
  /// 保持成原始 JSON 的原因和 [trackPrefs] 一样：模型层不能 import services，
  /// 语义解释（[SkipOverride]）在 `services/skip_rule.dart`。
  final Map<String, Map<String, int>> skipOverrides;

  /// 一集播到自然结尾时是否自动接着放下一集。只对有下一集的剧集生效：
  /// 电影、单集、最后一集一律停在最后一帧，不替用户做决定。
  final bool autoNextEpisode;

  final bool shortDramaPreload;
  final bool secondHome;
  final bool homeCategoryButton;
  final bool homePlatformButton;
  final bool homeSourceButton;
  final String navStyle;
  final String navBehavior;
  final bool tvClassicUi;
  final bool tvKeyboard;

  /// Volume (0-150, default 100) and speed the player opens with. Carried across sessions
  /// because a viewer who muted or slowed the last episode wants the same
  /// again for the next one, not a reset to 100 / 1.0×.
  final int playerVolume;
  final double playerRate;

  /// 画面比例短码（`fit` / `stretch` / `fill` / `fitWidth` / `fitHeight` /
  /// `crop`）。语义在 `services/picture.dart` 的 `AspectMode`，模型层只存短码。
  final String aspectFit;

  /// 画面调节五个量（亮度/对比度/饱和度/色相/伽马），`{'brightness': -20}`，
  /// 值域 -100..100，缺省 = 原始画面。语义在 `services/picture.dart` 的
  /// `PictureAdjust`，模型层只存原始 JSON。
  final Map<String, int> pictureAdjust;

  /// 播放页常驻信息浮层要显示哪些信息（`resolution` / `frameRate` /
  /// `bitrate`），逗号分隔、按此顺序排列。空串 = 不显示浮层。语义在
  /// `services/player_info.dart` 的 `PlayerInfoField`，模型层只存短码串。
  final String playerInfoFields;

  /// 每部作品上次实际能播的线路名，键是 item.id。
  final Map<String, String> playLines;

  /// 信息显示面板里每项的角标位置：off / topLeft / topRight / bottomLeft / bottomRight。
  final Map<String, String> infoPositions;

  /// 播放页最底下的「迷你进度条」：一条常驻细线（蓝=已播、浅蓝=已缓冲），
  /// 不随操作菜单隐藏。原版在设置里叫「迷你进度条」。
  final bool miniProgress;

  /// 默认字幕偏好：`auto` / `zh` / `zh-en` / `multi` / `en` / `ja` / `ko` /
  /// `off`。语义在 `services/track_choice.dart` 的 `SubtitlePref`，模型层只存
  /// 这个短码。
  final String subtitlePref;

  /// 字幕文字大小（逻辑像素）。media_kit 在桌面上把字幕当 Flutter 文本画，
  /// 所以这是一个真实的排版值，不是 mpv 的属性。
  final int subtitleSize;

  /// 次字幕：`off` / `zh` / `en` / `ja` / `ko`。显示在画面上方，和主字幕组成
  /// 双语对照；语义在 `SecondarySubtitle`。
  final String secondarySubtitle;

  /// 这一集挂过的本地字幕文件：`{'<作品id>|ep<集>': 'D:/subs/01.ass'}`。
  ///
  /// 原版的说法是「下载的字幕记在这一集上，下次播这一集会自动挂上」，
  /// 所以这里按集存路径，不按作品。文件被删掉时播放页会当作没记过。
  final Map<String, String> externalSubtitles;

  /// 弹幕总开关。关掉之后播放页不再向弹幕源发请求，画面上也不再叠一层。
  final bool danmakuEnabled;

  /// 屏蔽顶部 / 底部固定弹幕——护住画面下沿的字幕和控制条。滚动弹幕不受影响。
  final bool danmakuBlockTop;
  final bool danmakuBlockBottom;

  /// 弹幕源表：`[{'id': 'mine', 'name': '自建', 'baseUrl': '…'}]`。
  ///
  /// 和 [trackPrefs] 一样保持原始 JSON：模型层不认识 `DanmakuSource`
  /// （`services/danmaku/danmaku_api.dart`），解析与校验都在服务层。
  final List<Map<String, Object?>> danmakuSources;

  /// 每条线路记住的轨道选择：`{'<作品id>|<线路名>': {'audio': '2'}}`。
  ///
  /// 存的是 mpv 的 track id，所以换集/换源之后由播放页核对一遍再用，见
  /// `services/track_choice.dart`。这里保持成原始 JSON，是因为 [AppSettings]
  /// 不依赖 services 层（模型包不能反过来 import 服务）。
  final Map<String, Map<String, String>> trackPrefs;

  /// 媒体规格徽章（4K、HDR10、杜比视界、DTS…）的显示开关与位置。
  /// 识别逻辑在 `services/badge_rule.dart`，这里只存「要不要显示」。
  final bool mediaBadgesEnabled;

  /// 徽章摆在海报的哪个角：`leftTop` / `rightTop` / `leftBottom` / `rightBottom`。
  final String badgeSpot;

  /// 徽章是否带文字（如「杜比视界」），否则只显示短标（如「DV」）。
  final bool badgeText;

  /// 各类规格的细开关：`{'hdr10': false}` 表示不显示 HDR10。缺省的键视为开。
  final Map<String, bool> badgeSpecs;

  /// 自定义页面表，保持原始 JSON：页面/组件区域的语义在
  /// `services/widgets/widget_models.dart`，模型包不反过来 import 服务。
  final List<Map<String, dynamic>> customPages;

  /// 首页当前显示的自定义页面 id。空表示用资源自己的首页。
  final String homePageId;

  /// 导入的组件仓库、组件元数据与本机代理配置，保持原始 JSON：
  /// 语义在 `services/widgets/widget_models.dart`。
  final List<Map<String, dynamic>> widgetRepos;
  final List<Map<String, dynamic>> widgetItems;
  final Map<String, dynamic> widgetProxy;

  /// 用户自己的 TMDB v3 Key，只保存在本机，不进备份（原版明文）。
  final String tmdbApiKey;

  /// 播放底栏的操作按钮显示成文字还是图标（原版 player_buttons）。
  final String playerButtons;

  /// 播放页顶栏 / 底栏按钮的排序与显隐，播放页按这份布局渲染。
  final PlayerButtonLayout playerButtonLayout;

  /// mpv 的硬解 / 软解（hwdec），只作用于当前唯一可用的 mpv 内核。
  final String decoderMode;

  /// 1.1.9「自定义 mpv.conf」：一行一个 key=value，在内置设置之后应用，
  /// 可覆盖它们。只存本机原样文本，解析在应用时做，坏行不阻断播放。
  final String mpvConfig;

  /// 1.1.9「内核设置 → MPV」：最大缓冲大小（MB）与最大缓冲时长（秒），
  /// 开播前写进 mpv 的 demuxer-max-bytes / demuxer-readahead-secs。
  final int mpvMaxBufferMB;
  final int mpvMaxBufferSeconds;

  /// 1.1.9「内核设置 → 视频渲染器」。内置 libmpv 未编入 gpu-next，选它时
  /// 仍按 gpu 渲染并给诚实提示；这里存的是用户偏好值。
  final String mpvRenderer;

  /// 用户自己配的字幕网站表，保持原始 JSON；语义在 services/subtitle/sites.dart。
  final List<Map<String, dynamic>> subtitleSites;

  /// AI 字幕翻译：OpenAI 兼容接口，凭据只在本机、不进备份。
  final String aiBaseUrl;
  final String aiModel;
  final String aiApiKey;
  final String aiTargetLang;

  /// 集名与标题净化：总开关 + 两个作用面 + 只要集数 + 是否用 AI 整理。
  final bool titleCleanEnabled;
  final bool titleCleanDetail;
  final bool titleCleanSearch;
  final bool titleCleanOnlyNumber;
  final bool titleCleanUseAi;

  /// Unmodelled keys carried through unchanged.
  final Map<String, dynamic> extra;

  AppSettings copyWith({
    String? themeMode,
    String? tvMode,
    String? accent,
    int? customAccent,
    double? fontScale,
    String? customFontFamily,
    String? language,
    String? uiLanguage,
    String? platformListLayout,
    String? aggregateSearchMode,
    bool? autoSwitchKernel,
    bool? autoSwitchSource,
    bool? m3u8AdFilter,
    String? liveSwitchStyle,
    bool? koreanVideoLayout,
    String? browserUA,
    bool? backgroundPlay,
    bool? inheritSystemProxy,
    double? longPressRate,
    String? subtitlePriority,
    String? gesturePosition,
    bool? verticalEpisodeSwitch,
    bool? twoFingerEpisodeSwitch,
    bool? twoFingerEpisodeSwitchPreferred,
    String? bossKey,
    String? miniWindowKey,
    int? preloadMaxMinutes,
    int? platformNameLimit,
    bool? badgeInPlayer,
    bool? badgeFollowControls,
    bool? badgeInCards,
    List<int>? mineTabOrder,
    List<int>? navOrder,
    bool? startupStats,
    bool? startupNotify,
    bool? autoCheckUpdate,
    String? skippedUpdateVersion,
    bool? liquidGlass,
    bool? hideStatusBar,
    bool? wheelchairLoading,
    bool? adaptiveColor,
    bool? homeBannerEnabled,
    bool? skipIntroOutro,
    int? introSkipMs,
    int? outroSkipMs,
    Map<String, Map<String, int>>? skipOverrides,
    bool? autoNextEpisode,
    bool? shortDramaPreload,
    bool? secondHome,
    bool? homeCategoryButton,
    bool? homePlatformButton,
    bool? homeSourceButton,
    String? navStyle,
    String? navBehavior,
    bool? tvClassicUi,
    bool? tvKeyboard,
    int? playerVolume,
    double? playerRate,
    String? aspectFit,
    Map<String, int>? pictureAdjust,
    String? playerInfoFields,
    Map<String, String>? playLines,
    Map<String, String>? infoPositions,
    bool? miniProgress,
    String? subtitlePref,
    int? subtitleSize,
    String? secondarySubtitle,
    Map<String, String>? externalSubtitles,
    bool? danmakuEnabled,
    bool? danmakuBlockTop,
    bool? danmakuBlockBottom,
    List<Map<String, Object?>>? danmakuSources,
    Map<String, Map<String, String>>? trackPrefs,
    bool? mediaBadgesEnabled,
    String? badgeSpot,
    bool? badgeText,
    Map<String, bool>? badgeSpecs,
    List<Map<String, dynamic>>? customPages,
    String? homePageId,
    List<Map<String, dynamic>>? widgetRepos,
    List<Map<String, dynamic>>? widgetItems,
    Map<String, dynamic>? widgetProxy,
    String? tmdbApiKey,
    String? playerButtons,
    PlayerButtonLayout? playerButtonLayout,
    String? decoderMode,
    String? mpvConfig,
    int? mpvMaxBufferMB,
    int? mpvMaxBufferSeconds,
    String? mpvRenderer,
    List<Map<String, dynamic>>? subtitleSites,
    String? aiBaseUrl,
    String? aiModel,
    String? aiApiKey,
    String? aiTargetLang,
    bool? titleCleanEnabled,
    bool? titleCleanDetail,
    bool? titleCleanSearch,
    bool? titleCleanOnlyNumber,
    bool? titleCleanUseAi,
    Map<String, dynamic>? extra,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      tvMode: tvMode ?? this.tvMode,
      accent: accent ?? this.accent,
      customAccent: customAccent ?? this.customAccent,
      fontScale: fontScale ?? this.fontScale,
      customFontFamily: customFontFamily ?? this.customFontFamily,
      language: language ?? this.language,
      uiLanguage: uiLanguage ?? this.uiLanguage,
      platformListLayout: platformListLayout ?? this.platformListLayout,
      aggregateSearchMode: aggregateSearchMode ?? this.aggregateSearchMode,
      autoSwitchKernel: autoSwitchKernel ?? this.autoSwitchKernel,
      autoSwitchSource: autoSwitchSource ?? this.autoSwitchSource,
      m3u8AdFilter: m3u8AdFilter ?? this.m3u8AdFilter,
      liveSwitchStyle: liveSwitchStyle ?? this.liveSwitchStyle,
      koreanVideoLayout: koreanVideoLayout ?? this.koreanVideoLayout,
      browserUA: browserUA ?? this.browserUA,
      backgroundPlay: backgroundPlay ?? this.backgroundPlay,
      inheritSystemProxy: inheritSystemProxy ?? this.inheritSystemProxy,
      longPressRate: longPressRate ?? this.longPressRate,
      subtitlePriority: subtitlePriority ?? this.subtitlePriority,
      gesturePosition: gesturePosition ?? this.gesturePosition,
      verticalEpisodeSwitch:
          verticalEpisodeSwitch ?? this.verticalEpisodeSwitch,
      twoFingerEpisodeSwitch:
          twoFingerEpisodeSwitch ?? this.twoFingerEpisodeSwitch,
      twoFingerEpisodeSwitchPreferred:
          twoFingerEpisodeSwitchPreferred ??
          this.twoFingerEpisodeSwitchPreferred,
      bossKey: bossKey ?? this.bossKey,
      miniWindowKey: miniWindowKey ?? this.miniWindowKey,
      preloadMaxMinutes: preloadMaxMinutes ?? this.preloadMaxMinutes,
      platformNameLimit: platformNameLimit ?? this.platformNameLimit,
      badgeInPlayer: badgeInPlayer ?? this.badgeInPlayer,
      badgeFollowControls: badgeFollowControls ?? this.badgeFollowControls,
      badgeInCards: badgeInCards ?? this.badgeInCards,
      mineTabOrder: mineTabOrder ?? this.mineTabOrder,
      navOrder: navOrder ?? this.navOrder,
      startupStats: startupStats ?? this.startupStats,
      startupNotify: startupNotify ?? this.startupNotify,
      autoCheckUpdate: autoCheckUpdate ?? this.autoCheckUpdate,
      skippedUpdateVersion: skippedUpdateVersion ?? this.skippedUpdateVersion,
      liquidGlass: liquidGlass ?? this.liquidGlass,
      hideStatusBar: hideStatusBar ?? this.hideStatusBar,
      wheelchairLoading: wheelchairLoading ?? this.wheelchairLoading,
      adaptiveColor: adaptiveColor ?? this.adaptiveColor,
      homeBannerEnabled: homeBannerEnabled ?? this.homeBannerEnabled,
      skipIntroOutro: skipIntroOutro ?? this.skipIntroOutro,
      introSkipMs: introSkipMs ?? this.introSkipMs,
      outroSkipMs: outroSkipMs ?? this.outroSkipMs,
      skipOverrides: skipOverrides ?? this.skipOverrides,
      autoNextEpisode: autoNextEpisode ?? this.autoNextEpisode,
      shortDramaPreload: shortDramaPreload ?? this.shortDramaPreload,
      secondHome: secondHome ?? this.secondHome,
      homeCategoryButton: homeCategoryButton ?? this.homeCategoryButton,
      homePlatformButton: homePlatformButton ?? this.homePlatformButton,
      homeSourceButton: homeSourceButton ?? this.homeSourceButton,
      navStyle: navStyle ?? this.navStyle,
      navBehavior: navBehavior ?? this.navBehavior,
      tvClassicUi: tvClassicUi ?? this.tvClassicUi,
      tvKeyboard: tvKeyboard ?? this.tvKeyboard,
      playerVolume: playerVolume ?? this.playerVolume,
      playerRate: playerRate ?? this.playerRate,
      aspectFit: aspectFit ?? this.aspectFit,
      pictureAdjust: pictureAdjust ?? this.pictureAdjust,
      playerInfoFields: playerInfoFields ?? this.playerInfoFields,
      playLines: playLines ?? this.playLines,
      infoPositions: infoPositions ?? this.infoPositions,
      miniProgress: miniProgress ?? this.miniProgress,
      subtitlePref: subtitlePref ?? this.subtitlePref,
      subtitleSize: subtitleSize ?? this.subtitleSize,
      secondarySubtitle: secondarySubtitle ?? this.secondarySubtitle,
      externalSubtitles: externalSubtitles ?? this.externalSubtitles,
      danmakuEnabled: danmakuEnabled ?? this.danmakuEnabled,
      danmakuBlockTop: danmakuBlockTop ?? this.danmakuBlockTop,
      danmakuBlockBottom: danmakuBlockBottom ?? this.danmakuBlockBottom,
      danmakuSources: danmakuSources ?? this.danmakuSources,
      trackPrefs: trackPrefs ?? this.trackPrefs,
      mediaBadgesEnabled: mediaBadgesEnabled ?? this.mediaBadgesEnabled,
      badgeSpot: badgeSpot ?? this.badgeSpot,
      badgeText: badgeText ?? this.badgeText,
      badgeSpecs: badgeSpecs ?? this.badgeSpecs,
      customPages: customPages ?? this.customPages,
      homePageId: homePageId ?? this.homePageId,
      widgetRepos: widgetRepos ?? this.widgetRepos,
      widgetItems: widgetItems ?? this.widgetItems,
      widgetProxy: widgetProxy ?? this.widgetProxy,
      tmdbApiKey: tmdbApiKey ?? this.tmdbApiKey,
      playerButtons: playerButtons ?? this.playerButtons,
      playerButtonLayout: playerButtonLayout ?? this.playerButtonLayout,
      decoderMode: decoderMode ?? this.decoderMode,
      mpvConfig: mpvConfig ?? this.mpvConfig,
      mpvMaxBufferMB: mpvMaxBufferMB ?? this.mpvMaxBufferMB,
      mpvMaxBufferSeconds: mpvMaxBufferSeconds ?? this.mpvMaxBufferSeconds,
      mpvRenderer: mpvRenderer ?? this.mpvRenderer,
      subtitleSites: subtitleSites ?? this.subtitleSites,
      aiBaseUrl: aiBaseUrl ?? this.aiBaseUrl,
      aiModel: aiModel ?? this.aiModel,
      aiApiKey: aiApiKey ?? this.aiApiKey,
      aiTargetLang: aiTargetLang ?? this.aiTargetLang,
      titleCleanEnabled: titleCleanEnabled ?? this.titleCleanEnabled,
      titleCleanDetail: titleCleanDetail ?? this.titleCleanDetail,
      titleCleanSearch: titleCleanSearch ?? this.titleCleanSearch,
      titleCleanOnlyNumber: titleCleanOnlyNumber ?? this.titleCleanOnlyNumber,
      titleCleanUseAi: titleCleanUseAi ?? this.titleCleanUseAi,
      extra: extra ?? this.extra,
    );
  }

  Map<String, dynamic> toJson() => {
    ...extra,
    'themeMode': themeMode,
    'tvMode': tvMode,
    'accent': accent,
    'customAccent': customAccent,
    'fontScale': fontScale,
    'customFontFamily': customFontFamily,
    'language': language,
    'uiLanguage': uiLanguage,
    'platformListLayout': platformListLayout,
    'aggregateSearchMode': aggregateSearchMode,
    'autoSwitchKernel': autoSwitchKernel,
    'autoSwitchSource': autoSwitchSource,
    'm3u8AdFilter': m3u8AdFilter,
    'liveSwitchStyle': liveSwitchStyle,
    'koreanVideoLayout': koreanVideoLayout,
    'browserUA': browserUA,
    'backgroundPlay': backgroundPlay,
    'inheritSystemProxy': inheritSystemProxy,
    'longPressRate': longPressRate,
    'subtitlePriority': subtitlePriority,
    'gesturePosition': gesturePosition,
    'verticalEpisodeSwitch': verticalEpisodeSwitch,
    'twoFingerEpisodeSwitch': twoFingerEpisodeSwitch,
    'twoFingerEpisodeSwitchPreferred': twoFingerEpisodeSwitchPreferred,
    'bossKey': bossKey,
    'miniWindowKey': miniWindowKey,
    'preloadMaxMinutes': preloadMaxMinutes,
    'platformNameLimit': platformNameLimit,
    'badgeInPlayer': badgeInPlayer,
    'badgeFollowControls': badgeFollowControls,
    'badgeInCards': badgeInCards,
    'mineTabOrder': mineTabOrder,
    'navOrder': navOrder,
    'startupStats': startupStats,
    'startupNotify': startupNotify,
    'autoCheckUpdate': autoCheckUpdate,
    'skippedUpdateVersion': skippedUpdateVersion,
    'liquidGlass': liquidGlass,
    'hideStatusBar': hideStatusBar,
    'wheelchairLoading': wheelchairLoading,
    'adaptiveColor': adaptiveColor,
    'homeBannerEnabled': homeBannerEnabled,
    'skipIntroOutro': skipIntroOutro,
    'introSkipMs': introSkipMs,
    'outroSkipMs': outroSkipMs,
    'skipOverrides': skipOverrides,
    'autoNextEpisode': autoNextEpisode,
    'shortDramaPreload': shortDramaPreload,
    'secondHome': secondHome,
    'homeCategoryButton': homeCategoryButton,
    'homePlatformButton': homePlatformButton,
    'homeSourceButton': homeSourceButton,
    'navStyle': navStyle,
    'navBehavior': navBehavior,
    'tvClassicUi': tvClassicUi,
    'tvKeyboard': tvKeyboard,
    'playerVolume': playerVolume,
    'playerRate': playerRate,
    'aspectFit': aspectFit,
    'pictureAdjust': pictureAdjust,
    'playerInfoFields': playerInfoFields,
    'playLines': playLines,
    'infoPositions': infoPositions,
    'miniProgress': miniProgress,
    'subtitlePref': subtitlePref,
    'subtitleSize': subtitleSize,
    'secondarySubtitle': secondarySubtitle,
    'externalSubtitles': externalSubtitles,
    'danmakuEnabled': danmakuEnabled,
    'danmakuBlockTop': danmakuBlockTop,
    'danmakuBlockBottom': danmakuBlockBottom,
    'danmakuSources': danmakuSources,
    'trackPrefs': trackPrefs,
    'mediaBadgesEnabled': mediaBadgesEnabled,
    'badgeSpot': badgeSpot,
    'badgeText': badgeText,
    'badgeSpecs': badgeSpecs,
    'customPages': [
      for (final page in customPages) Map<String, dynamic>.from(page),
    ],
    'homePageId': homePageId,
    'widgetRepos': [
      for (final repo in widgetRepos) Map<String, dynamic>.from(repo),
    ],
    'widgetItems': [
      for (final item in widgetItems) Map<String, dynamic>.from(item),
    ],
    'widgetProxy': Map<String, dynamic>.from(widgetProxy),
    'tmdbApiKey': tmdbApiKey,
    'playerButtons': playerButtons,
    'playerButtonLayout': playerButtonLayout.toJson(),
    'decoderMode': decoderMode,
    'mpvConfig': mpvConfig,
    'mpvMaxBufferMB': mpvMaxBufferMB,
    'mpvMaxBufferSeconds': mpvMaxBufferSeconds,
    'mpvRenderer': mpvRenderer,
    'subtitleSites': [
      for (final site in subtitleSites) Map<String, dynamic>.from(site),
    ],
    'aiBaseUrl': aiBaseUrl,
    'aiModel': aiModel,
    'aiApiKey': aiApiKey,
    'aiTargetLang': aiTargetLang,
    'titleCleanEnabled': titleCleanEnabled,
    'titleCleanDetail': titleCleanDetail,
    'titleCleanSearch': titleCleanSearch,
    'titleCleanOnlyNumber': titleCleanOnlyNumber,
    'titleCleanUseAi': titleCleanUseAi,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    // The modelled keys are popped out; everything else survives in [extra].
    final extra = Map<String, dynamic>.from(json);
    T pop<T>(String key, T fallback) {
      if (extra.containsKey(key)) {
        final v = extra.remove(key);
        if (v is T) return v;
        if (v is num && T == double) return v.toDouble() as T;
        if (v is num && T == int) return v.toInt() as T;
      }
      return fallback;
    }

    // 换集两开关有依赖：双指只在上下滑动换集开启时生效。旧数据没有偏好
    // 字段，上下已开时以当时双指的实际值当偏好，避免下次误联动打开。
    final verticalEpisode = pop('verticalEpisodeSwitch', false);
    final twoFingerEpisode = pop('twoFingerEpisodeSwitch', false);
    final twoFingerEpisodePreferred = pop(
      'twoFingerEpisodeSwitchPreferred',
      verticalEpisode ? twoFingerEpisode : true,
    );

    return AppSettings(
      themeMode: pop('themeMode', 'system'),
      // 非法值（类型错 / 不在三态内）回退 auto，避免脏数据让焦点框策略失效。
      tvMode: () {
        final v = pop('tvMode', 'auto');
        return const {'auto', 'on', 'off'}.contains(v) ? v : 'auto';
      }(),
      accent: pop('accent', '自定义'),
      customAccent: pop('customAccent', 0),
      fontScale: pop('fontScale', 1.0),
      customFontFamily: pop('customFontFamily', ''),
      language: pop('language', 'zh'),
      uiLanguage: pop('uiLanguage', 'zh'),
      platformListLayout: pop('platformListLayout', 'preset2'),
      // 旧版 bool aggregateSearch 迁移为三态：true -> tvbox, false -> off。
      aggregateSearchMode: () {
        final mode = extra.remove('aggregateSearchMode');
        if (mode is String && const {'off', 'emby', 'tvbox'}.contains(mode)) {
          extra.remove('aggregateSearch');
          return mode;
        }
        final legacy = extra.remove('aggregateSearch');
        if (legacy is bool) return legacy ? 'tvbox' : 'off';
        return 'off';
      }(),
      autoSwitchKernel: pop('autoSwitchKernel', false),
      autoSwitchSource: pop('autoSwitchSource', false),
      m3u8AdFilter: pop('m3u8AdFilter', true),
      liveSwitchStyle: pop('liveSwitchStyle', 'text'),
      koreanVideoLayout: pop('koreanVideoLayout', false),
      browserUA: pop('browserUA', ''),
      backgroundPlay: pop('backgroundPlay', true),
      inheritSystemProxy: pop('inheritSystemProxy', false),
      longPressRate: pop('longPressRate', 2.0),
      subtitlePriority: pop('subtitlePriority', 'follow'),
      gesturePosition: pop('gesturePosition', 'volumeLeft'),
      verticalEpisodeSwitch: verticalEpisode,
      twoFingerEpisodeSwitch: twoFingerEpisode,
      twoFingerEpisodeSwitchPreferred: twoFingerEpisodePreferred,
      bossKey: pop('bossKey', 'Ctrl + Alt + H|104'),
      miniWindowKey: pop('miniWindowKey', 'P|112'),
      preloadMaxMinutes: pop('preloadMaxMinutes', 5),
      platformNameLimit: _readPlatformNameLimit(extra.remove('platformNameLimit')),
      badgeInPlayer: pop('badgeInPlayer', true),
      badgeFollowControls: pop('badgeFollowControls', true),
      badgeInCards: pop('badgeInCards', true),
      mineTabOrder: _readMineTabOrder(extra.remove('mineTabOrder')),
      navOrder: _readNavOrder(extra.remove('navOrder')),
      startupStats: pop('startupStats', true),
      startupNotify: pop('startupNotify', true),
      autoCheckUpdate: pop('autoCheckUpdate', true),
      skippedUpdateVersion: pop('skippedUpdateVersion', ''),
      liquidGlass: pop('liquidGlass', false),
      hideStatusBar: pop('hideStatusBar', false),
      wheelchairLoading: pop('wheelchairLoading', true),
      adaptiveColor: pop('adaptiveColor', false),
      homeBannerEnabled: pop('homeBannerEnabled', true),
      skipIntroOutro: pop('skipIntroOutro', true),
      introSkipMs: pop('introSkipMs', 0),
      outroSkipMs: pop('outroSkipMs', 0),
      skipOverrides: _readSkipOverrides(extra.remove('skipOverrides')),
      autoNextEpisode: pop('autoNextEpisode', true),
      shortDramaPreload: pop('shortDramaPreload', false),
      secondHome: pop('secondHome', true),
      homeCategoryButton: pop('homeCategoryButton', true),
      homePlatformButton: pop('homePlatformButton', true),
      homeSourceButton: pop('homeSourceButton', true),
      navStyle: pop('navStyle', 'glass'),
      navBehavior: pop('navBehavior', 'always'),
      tvClassicUi: pop('tvClassicUi', false),
      tvKeyboard: pop('tvKeyboard', false),
      playerVolume: pop('playerVolume', 100),
      playerRate: pop('playerRate', 1.0),
      aspectFit: pop('aspectFit', 'fit'),
      pictureAdjust: _readIntMap(extra.remove('pictureAdjust')),
      playerInfoFields: pop('playerInfoFields', ''),
      playLines: _readStringMap(extra.remove('playLines')),
      infoPositions: _readStringMap(extra.remove('infoPositions')),
      miniProgress: pop('miniProgress', false),
      subtitlePref: _readSubtitlePref(extra.remove('subtitlePref')),
      subtitleSize: _readSubtitleSize(extra.remove('subtitleSize')),
      secondarySubtitle: _readSecondarySubtitle(
        extra.remove('secondarySubtitle'),
      ),
      externalSubtitles: _readStringMap(extra.remove('externalSubtitles')),
      danmakuEnabled: pop('danmakuEnabled', false),
      danmakuBlockTop: pop('danmakuBlockTop', false),
      danmakuBlockBottom: pop('danmakuBlockBottom', false),
      danmakuSources: _readDanmakuSources(extra.remove('danmakuSources')),
      trackPrefs: _readTrackPrefs(extra.remove('trackPrefs')),
      mediaBadgesEnabled: pop('mediaBadgesEnabled', true),
      badgeSpot: pop('badgeSpot', 'leftTop'),
      badgeText: pop('badgeText', false),
      badgeSpecs: _readBadgeSpecs(extra.remove('badgeSpecs')),
      customPages: [
        for (final raw in (extra.remove('customPages') as List?) ?? const [])
          if (raw is Map) Map<String, dynamic>.from(raw),
      ],
      homePageId: pop('homePageId', ''),
      widgetRepos: [
        for (final raw in (extra.remove('widgetRepos') as List?) ?? const [])
          if (raw is Map) Map<String, dynamic>.from(raw),
      ],
      widgetItems: [
        for (final raw in (extra.remove('widgetItems') as List?) ?? const [])
          if (raw is Map) Map<String, dynamic>.from(raw),
      ],
      widgetProxy: _readStringMap(extra.remove('widgetProxy')),
      tmdbApiKey: pop('tmdbApiKey', ''),
      playerButtons: pop('playerButtons', 'icon'),
      playerButtonLayout: PlayerButtonLayout.fromJson(
        extra.remove('playerButtonLayout'),
      ),
      decoderMode: pop('decoderMode', 'hardware'),
      mpvConfig: pop('mpvConfig', ''),
      mpvMaxBufferMB: pop('mpvMaxBufferMB', 400),
      mpvMaxBufferSeconds: pop('mpvMaxBufferSeconds', 300),
      mpvRenderer: pop('mpvRenderer', 'gpu'),
      subtitleSites: [
        for (final raw in (extra.remove('subtitleSites') as List?) ?? const [])
          if (raw is Map) Map<String, dynamic>.from(raw),
      ],
      aiBaseUrl: pop('aiBaseUrl', 'https://api.openai.com/v1'),
      aiModel: pop('aiModel', 'gpt-4o-mini'),
      aiApiKey: pop('aiApiKey', ''),
      aiTargetLang: pop('aiTargetLang', '简体中文'),
      titleCleanEnabled: pop('titleCleanEnabled', false),
      titleCleanDetail: pop('titleCleanDetail', true),
      titleCleanSearch: pop('titleCleanSearch', true),
      titleCleanOnlyNumber: pop('titleCleanOnlyNumber', false),
      titleCleanUseAi: pop('titleCleanUseAi', false),
      extra: extra,
    );
  }
}

/// 「我的界面」tab 顺序的合法排列：必须恰好是 0/1/2 各一次。写坏的偏好
/// （重复、缺项、越界、类型不对）退回原版默认顺序，不让一处脏数据拖垮设置页。
List<int> _readMineTabOrder(Object? raw) {
  const defaults = [0, 1, 2];
  if (raw is! List || raw.length != defaults.length) return defaults;
  final ints = raw.whereType<int>().toList();
  if (ints.length != raw.length) return defaults;
  final seen = ints.toSet();
  if (seen.length != defaults.length || !seen.containsAll(defaults)) {
    return defaults;
  }
  return ints;
}

/// 「导航栏」入口顺序的合法排列：必须恰好是 0/1/2/3 各一次（媒体/我的/资源/设置）。
/// 写坏的偏好（重复、缺项、越界、类型不对）退回原版默认顺序。
List<int> _readNavOrder(Object? raw) {
  const defaults = [0, 2, 1, 3];
  if (raw is! List || raw.length != defaults.length) return defaults;
  final ints = raw.whereType<int>().toList();
  if (ints.length != raw.length) return defaults;
  final seen = ints.toSet();
  if (seen.length != defaults.length || !seen.containsAll(defaults)) {
    return defaults;
  }
  return ints;
}

/// 字幕偏好的合法短码。认不出的值退回 `auto`，写坏一个偏好不该拖垮设置。
const _subtitlePrefSlugs = {
  'auto',
  'zh',
  'zh-en',
  'multi',
  'en',
  'ja',
  'ko',
  'off',
};

String _readSubtitlePref(Object? raw) =>
    raw is String && _subtitlePrefSlugs.contains(raw) ? raw : 'auto';

const _secondarySubtitleSlugs = {'off', 'zh', 'en', 'ja', 'ko'};

String _readSecondarySubtitle(Object? raw) =>
    raw is String && _secondarySubtitleSlugs.contains(raw) ? raw : 'off';

/// 只收「键和值都是非空字符串」的条目；一张写坏的表退回空表，而不是让设置
/// 整体加载失败。
Map<String, String> _readStringMap(Object? raw) {
  if (raw is! Map) return const {};
  final out = <String, String>{};
  raw.forEach((k, v) {
    if (k is String && k.isNotEmpty && v is String && v.isNotEmpty) {
      out[k] = v;
    }
  });
  return out;
}

/// `{'brightness': -20}` → 强类型整数表。值钳到 -100..100（画面调节值域），
/// 非数值的键整条丢弃。
Map<String, int> _readIntMap(Object? raw) {
  if (raw is! Map) return const {};
  final out = <String, int>{};
  raw.forEach((k, v) {
    if (k is! String || k.isEmpty || v is! num) return;
    out[k] = v.toInt().clamp(-100, 100);
  });
  return out;
}

/// 字号限制在 16–96 之间：更小的看不清，更大的会盖住半个画面。
int _readSubtitleSize(Object? raw) {
  if (raw is! num) return 32;
  final v = raw.toInt();
  if (v < 16) return 16;
  if (v > 96) return 96;
  return v;
}

/// 首页平台按钮最多显示的字数。允许 0 表示整名显示，上限防止把顶栏撑爆。
int _readPlatformNameLimit(Object? raw) {
  if (raw is! num) return 10;
  final v = raw.toInt();
  if (v < 0) return 0;
  if (v > 40) return 40;
  return v;
}

/// `{'<key>': {'audio': '2'}}` → 强类型。任何一层不是字符串就整条丢掉，
/// 一份坏掉的记忆只该让那条线路回到默认，不该让设置加载失败。
Map<String, Map<String, String>> _readTrackPrefs(Object? raw) {
  if (raw is! Map) return const {};
  final out = <String, Map<String, String>>{};
  raw.forEach((key, value) {
    if (key is! String || key.isEmpty || value is! Map) return;
    final entry = <String, String>{};
    value.forEach((k, v) {
      if (k is! String || k.isEmpty) return;
      if (v is String && v.isNotEmpty) {
        entry[k] = v;
      } else if (v is num) {
        entry[k] = v.toInt().toString();
      }
    });
    if (entry.isNotEmpty) out[key] = entry;
  });
  return out;
}

/// 弹幕源表。只有带 `id` 和 `name` 的条目才算数；`baseUrl` 缺省补官方地址。
/// 一条写坏的源只丢掉自己，不该让整份设置加载失败。
List<Map<String, Object?>> _readDanmakuSources(Object? raw) {
  if (raw is! List) return const [];
  final out = <Map<String, Object?>>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final id = '${item['id'] ?? ''}'.trim();
    final name = '${item['name'] ?? ''}'.trim();
    if (id.isEmpty || name.isEmpty) continue;
    out.add({
      'id': id,
      'name': name,
      'baseUrl': '${item['baseUrl'] ?? ''}',
      'appId': '${item['appId'] ?? ''}',
      'appSecret': '${item['appSecret'] ?? ''}',
      'enabled': item['enabled'] != false,
    });
  }
  return out;
}

/// `{'三体': {'intro': 90000}}` → 强类型。作品名为空、值不是正数、两个字段
/// 都没有的条目整条丢掉——一条坏掉的本剧设置只该让那部剧回到全局值。
Map<String, Map<String, int>> _readSkipOverrides(Object? raw) {
  if (raw is! Map) return const {};
  final out = <String, Map<String, int>>{};
  raw.forEach((key, value) {
    if (key is! String || key.isEmpty || value is! Map) return;
    final entry = <String, int>{};
    for (final field in const ['intro', 'outro']) {
      final v = value[field];
      if (v is num) {
        // 0 is meaningful here: "this work explicitly has no intro", which is
        // different from "inherit the global value".
        final ms = v.toInt();
        if (ms >= 0) entry[field] = ms;
      }
    }
    if (entry.isNotEmpty) out[key] = entry;
  });
  return out;
}

/// `{'hdr10': false}` → 强类型。坏值整条丢掉，一份坏掉的开关只该回到默认
/// 全开，不该让设置加载失败。
Map<String, bool> _readBadgeSpecs(Object? raw) {
  if (raw is! Map) return const {};
  final out = <String, bool>{};
  raw.forEach((key, value) {
    if (key is! String || key.isEmpty) return;
    if (value is bool) {
      out[key] = value;
    }
  });
  return out;
}

// ---------------------------------------------------------------------------
// 追更（Trakt / Bangumi）
// ---------------------------------------------------------------------------

/// 追更平台。原版「追更平台」在 Trakt 与 Bangumi 之间选一个，作品加入时
/// 决定记到哪一边；没有账号时 [none]。
enum FollowPlatform { none, trakt, bangumi }

extension FollowPlatformX on FollowPlatform {
  String get label => switch (this) {
    FollowPlatform.trakt => 'Trakt',
    FollowPlatform.bangumi => 'Bangumi',
    FollowPlatform.none => '',
  };

  String get storageKey => switch (this) {
    FollowPlatform.trakt => 'trakt',
    FollowPlatform.bangumi => 'bangumi',
    FollowPlatform.none => '',
  };

  static FollowPlatform fromStorage(String? raw) => switch (raw) {
    'trakt' => FollowPlatform.trakt,
    'bangumi' => FollowPlatform.bangumi,
    _ => FollowPlatform.none,
  };
}

/// 一个平台的登录凭据。token 只保存在本机，不进备份（和 tmdbApiKey 一样）。
/// [expiresAt] 为 0 表示不过期（Bangumi 个人令牌）。
class FollowAccount {
  const FollowAccount({
    required this.platform,
    required this.accessToken,
    this.refreshToken = '',
    this.expiresAt = 0,
    this.username = '',
    this.clientId = '',
  });

  final FollowPlatform platform;
  final String accessToken;
  final String refreshToken;
  final int expiresAt;
  final String username;

  /// Trakt 设备码流程用的 Client ID（内置常量，两端共用同一 OAuth 应用）。
  /// 老账号里可能存着历史值，缺省时由 FollowClient 回落到内置常量。
  final String clientId;

  bool get isLoggedIn => accessToken.isNotEmpty;

  FollowAccount copyWith({
    String? accessToken,
    String? refreshToken,
    int? expiresAt,
    String? username,
    String? clientId,
  }) => FollowAccount(
    platform: platform,
    accessToken: accessToken ?? this.accessToken,
    refreshToken: refreshToken ?? this.refreshToken,
    expiresAt: expiresAt ?? this.expiresAt,
    username: username ?? this.username,
    clientId: clientId ?? this.clientId,
  );

  Map<String, dynamic> toJson() => {
    'platform': platform.storageKey,
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt,
    'username': username,
    'clientId': clientId,
  };

  factory FollowAccount.fromJson(Map<String, dynamic> json) => FollowAccount(
    platform: FollowPlatformX.fromStorage(json['platform'] as String?),
    accessToken: json['accessToken'] as String? ?? '',
    refreshToken: json['refreshToken'] as String? ?? '',
    expiresAt: json['expiresAt'] as int? ?? 0,
    username: json['username'] as String? ?? '',
    clientId: json['clientId'] as String? ?? '',
  );
}

/// 一个已追更的作品。[key] 是本地稳定 id，[externalId] 是平台侧 id：
/// Trakt 用 trakt id，Bangumi 用 subject id。[tmdbId] 只用于匹配剧照与搜索。
class FollowEntry {
  const FollowEntry({
    required this.key,
    required this.title,
    required this.platform,
    required this.externalId,
    this.tmdbId = '',
    this.poster = '',
    this.addedAt = 0,
  });

  final String key;
  final String title;
  final FollowPlatform platform;
  final String externalId;
  final String tmdbId;
  final String poster;
  final int addedAt;

  FollowEntry copyWith({String? poster, String? title}) => FollowEntry(
    key: key,
    title: title ?? this.title,
    platform: platform,
    externalId: externalId,
    tmdbId: tmdbId,
    poster: poster ?? this.poster,
    addedAt: addedAt,
  );

  Map<String, dynamic> toJson() => {
    'key': key,
    'title': title,
    'platform': platform.storageKey,
    'externalId': externalId,
    'tmdbId': tmdbId,
    'poster': poster,
    'addedAt': addedAt,
  };

  factory FollowEntry.fromJson(Map<String, dynamic> json) => FollowEntry(
    key: json['key'] as String? ?? '',
    title: json['title'] as String? ?? '',
    platform: FollowPlatformX.fromStorage(json['platform'] as String?),
    externalId: json['externalId'] as String? ?? '',
    tmdbId: json['tmdbId'] as String? ?? '',
    poster: json['poster'] as String? ?? '',
    addedAt: json['addedAt'] as int? ?? 0,
  );
}

/// 追剧日历里的一集更新。平台侧的剧集 id 只用来去重，不参与本地存储。
class FollowCalendarEntry {
  const FollowCalendarEntry({
    required this.followKey,
    required this.showTitle,
    required this.episodeTitle,
    required this.season,
    required this.episode,
    required this.airDate,
    this.poster = '',
  });

  final String followKey;
  final String showTitle;
  final String episodeTitle;
  final int season;
  final int episode;
  final String airDate;
  final String poster;

  String get episodeLabel => 'S${season}E$episode';

  Map<String, dynamic> toJson() => {
    'followKey': followKey,
    'showTitle': showTitle,
    'episodeTitle': episodeTitle,
    'season': season,
    'episode': episode,
    'airDate': airDate,
    'poster': poster,
  };

  factory FollowCalendarEntry.fromJson(Map<String, dynamic> json) =>
    FollowCalendarEntry(
      followKey: json['followKey'] as String? ?? '',
      showTitle: json['showTitle'] as String? ?? '',
      episodeTitle: json['episodeTitle'] as String? ?? '',
      season: json['season'] as int? ?? 0,
      episode: json['episode'] as int? ?? 0,
      airDate: json['airDate'] as String? ?? '',
      poster: json['poster'] as String? ?? '',
    );
}
