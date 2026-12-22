import 'dart:convert';

import '../models/models.dart';
import 'jsonc.dart';

/// Turns a TVBox / catvod config document into the site list a source carries.
///
/// This is pure local parsing -- no network, no spider, no runtime. That matters
/// because it is the only part of "adding a source" that can be made genuinely
/// real today: the original pulls the same JSON over HTTP, but the shape it
/// parses is exactly what a user can paste in by hand or import from a file.
///
/// Accepted inputs:
///   * a full config object        `{"sites": [ ... ], "lives": [ ... ]}`
///   * a bare site array           `[{ "key": "x", "name": "x", ... }]`
///   * one site per line, JSON     `{"key":"x","name":"x","api":"..."}`
///   * one site per line, `$` form `站点名$https://example.com/api.php$ext`
///
/// Everything else (a URL, an empty paste) comes back as a [SiteParseFailure]
/// so the caller can say what went wrong instead of silently storing nothing.
/// One entry from a config's top-level `lives` array: a live playlist the
/// original breaks out into its own 直播 source beside the VOD sites.
///
/// FongMi reads `name` / `url` / `ua` / `playerType` / `timeout` here; the
/// `type` field is unreliable (饭太硬 marks every one as 0 although each URL
/// is an m3u), so it is deliberately not stored.
class LiveEntry {
  const LiveEntry({
    required this.name,
    required this.url,
    this.ua = '',
    this.playerType = 0,
    this.timeout = 0,
  });

  final String name;
  final String url;
  final String ua;
  final int playerType;
  final int timeout;

  bool get valid => name.isNotEmpty && url.isNotEmpty;
}

class SiteParseResult {
  const SiteParseResult({
    required this.sites,
    this.lives = const [],
    this.spider = '',
    this.silenced = 0,
    this.invalid = 0,
    this.error,
  });

  const SiteParseResult.failure(String message)
    : sites = const [],
      lives = const [],
      spider = '',
      silenced = 0,
      invalid = 0,
      error = message;

  final List<SiteInfo> sites;

  /// Live playlists declared alongside the sites. FongMi turns each into a
  /// separate 直播 source; 饭太硬 /tv ships five of them.
  final List<LiveEntry> lives;

  SiteParseResult withLives(List<LiveEntry> entries) => SiteParseResult(
    sites: sites,
    lives: entries,
    spider: spider,
    silenced: silenced,
    invalid: invalid,
    error: error,
  );

  /// The config's top-level `spider` address (a jar for `csp_*` sites). Empty
  /// when the document does not ship one. Parsed alongside [sites] so a single
  /// `parseConfig` call hands the caller everything needed to boot the config.
  final String spider;

  SiteParseResult withSpider(String address) => SiteParseResult(
    sites: sites,
    lives: lives,
    spider: address,
    silenced: silenced,
    invalid: invalid,
    error: error,
  );

  /// Entries that declared `searchable: 0`. They are kept in [sites] with
  /// [SiteInfo.enabled] false so the editor can switch them back on, and
  /// counted here so the UI can explain a chip row shorter than the file.
  final int silenced;

  /// Entries that carried no usable name and were dropped.
  final int invalid;

  /// Non-null when nothing could be parsed.
  final String? error;

  bool get ok => error == null;
  int get count => sites.length;
  int get enabledCount => sites.where((site) => site.enabled).length;

  /// True when every parsed site speaks the CMS JSON protocol (an `api_site`
  /// document). Such a source needs no spider runtime, so it gets its own
  /// type instead of pretending to be a TVBox config.
  bool get isPureCms => sites.isNotEmpty && sites.every((s) => s.type == 'cms');
}

/// A site declared by an uzVideo extension list that this app can actually
/// serve: either a plain CMS interface (`type: 0`) or a live M3U playlist
/// (`type: 10`). The rest of that format is uzVideo-private JavaScript and is
/// deliberately left out -- see [UzVideoBundle].
class UzVideoSite {
  const UzVideoSite({
    required this.name,
    required this.api,
    required this.kind,
  });

  /// `cms` for a `api.php/provide/vod` interface, `live` for an M3U playlist.
  final String kind;
  final String name;
  final String api;
}

/// uzVideo publishes extension catalogues as a bare array of plugin objects:
/// `{name, api, type, codeID, env, …}`. Most entries are private uzVideo
/// JavaScript (`import uzVideo.js`, `WebApiBase`, `getClassList`, …) that no
/// TVBox runtime here can execute. Only two type codes use open protocols:
/// `0` is a plain CMS interface and `10` is an M3U channel list. Split those
/// out as real sources and report how many plugins were skipped, instead of
/// mistaking the whole list for a TVBox site config and failing every check.
class UzVideoBundle {
  const UzVideoBundle({
    required this.sites,
    required this.skipped,
  });

  final List<UzVideoSite> sites;
  final int skipped;

  bool get isEmpty => sites.isEmpty;
  int get cmsCount => sites.where((s) => s.kind == 'cms').length;
  int get liveCount => sites.where((s) => s.kind == 'live').length;
}

/// Recognises an uzVideo extension catalogue in [decoded] text.
///
/// Returns null for ordinary TVBox/CMS configs. The marker is a bare array
/// whose entries carry uzVideo's `codeID`/`env` metadata alongside `api` and a
/// numeric `type` -- a shape no TVBox site list uses.
UzVideoBundle? parseUzVideoBundle(String raw) {
  Object? decoded;
  try {
    decoded = jsonDecode(raw.trim());
  } on FormatException {
    return null;
  }
  if (decoded is! List || decoded.isEmpty) return null;

  var marked = 0;
  for (final entry in decoded) {
    if (entry is! Map) continue;
    final api = '${entry['api'] ?? ''}'.toLowerCase();
    // uzVideo plugins carry `codeID` (encrypted payload id) or `env` (user
    // cookies/tokens), and their api points at a plugin script directory.
    // Live entries drop the metadata. TVBox sites use `key` + `api` with a CMS
    // or spider address and never have any of these, so the two shapes cannot
    // be confused. Match on the format itself, not a particular host, so a
    // self-hosted catalogue is recognised too.
    final isPluginScript =
        api.contains('/vod/js/') || api.contains('/pantools/js/') ||
        api.contains('/danmu/js/') || api.contains('/recommend/js/');
    if (isPluginScript ||
        entry.containsKey('codeID') ||
        entry.containsKey('env')) {
      marked++;
    }
  }
  // One stray plugin among real sites is not a catalogue; require the shape
  // to dominate so a hand-written TVBox config is never split by mistake.
  if (marked < decoded.length ~/ 2) return null;

  final sites = <UzVideoSite>[];
  var skipped = 0;
  for (final entry in decoded) {
    if (entry is! Map) {
      skipped++;
      continue;
    }
    final map = Map<String, dynamic>.from(entry);
    final name = _firstString(map, _nameKeys);
    final api = _firstString(map, const ['api', 'url']);
    if (name == null || name.isEmpty || api == null || api.isEmpty) {
      skipped++;
      continue;
    }
    final type = '${map['type'] ?? ''}';
    if (type == '0' && _isHttp(api)) {
      sites.add(UzVideoSite(name: name, api: api, kind: 'cms'));
    } else if (type == '10' && _isHttp(api)) {
      sites.add(UzVideoSite(name: name, api: api, kind: 'live'));
    } else {
      skipped++;
    }
  }
  return UzVideoBundle(sites: sites, skipped: skipped);
}

/// Keys the various TVBox forks use for the same concept, most specific first.
const _nameKeys = ['name', 'title', 'siteName', 'show'];

/// Parses [raw] into sites. Never throws.
SiteParseResult parseConfig(String raw) {
  var text = raw.trim();
  if (text.isEmpty) {
    return const SiteParseResult.failure('配置为空');
  }
  // Windows clipboard and imported .json files both arrive with a BOM often
  // enough that stripping it is cheaper than debugging it later.
  if (text.codeUnitAt(0) == 0xFEFF) text = text.substring(1);
  if (text.isEmpty) {
    return const SiteParseResult.failure('配置为空');
  }

  // A URL is the most common mistake: the field wants the document, not its
  // address. Say so instead of reporting invalid JSON.
  final lower = text.toLowerCase();
  if (!lower.startsWith('{') && !lower.startsWith('[') &&
      (lower.startsWith('http://') || lower.startsWith('https://'))) {
    return const SiteParseResult.failure('这是网址，不是配置内容');
  }

  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    // TVBox subscriptions are parsed by Gson's lenient JsonParser upstream,
    // which accepts `//` / `/* */` comments and trailing commas. Dart is
    // strict, so retry with JSONC comment/comma stripping before giving up on
    // the document and dropping into the per-line `$` fallback. Without this,
    // a config with commented-out sites degrades into a couple of garbage
    // sites instead of the real list.
    // A leading // or /* */ comment is legal JSONC and real subscriptions
    // open with one (e.g. a disclaimer line above the object). Accept those
    // too, otherwise the comment-stripping retry is skipped entirely and a
    // full config degrades into the per-line garbage fallback.
    final strippedHead = stripJsoncComments(text).trimLeft();
    if (text.startsWith('{') || text.startsWith('[') ||
        strippedHead.startsWith('{') || strippedHead.startsWith('[')) {
      final lenient = jsoncToJson(text);
      if (lenient != text) {
        try {
          decoded = jsonDecode(lenient);
        } on FormatException {
          // fall through to base58 / line parser
        }
      }
    }
    if (decoded == null) {
      final base58 = _decodeBase58Json(text);
      if (base58 != null) {
        try {
          return _fromDecoded(jsonDecode(base58));
        } on FormatException {
          return const SiteParseResult.failure('Base58 解出来的内容不是合法 JSON');
        }
      }
      return _parseLines(text);
    }
  }

  return _fromDecoded(decoded);
}

/// Some config relays publish Base58-encoded JSON (`?format=2` on an API
/// proxy, for instance). Decode it before falling back to the line format so a
/// subscription link works no matter which representation the relay picked.
/// Returns null for anything that is not a long Base58 token wrapping JSON.
String? _decodeBase58Json(String text) {
  // Real configs are far longer than a name, and Base58 excludes 0/O/I/l.
  if (text.length < 32) return null;
  if (!RegExp(r'^[1-9A-HJ-NP-Za-km-z]+$').hasMatch(text)) return null;

  const alphabet = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';
  var value = BigInt.zero;
  const base = 58;
  for (var i = 0; i < text.length; i++) {
    final digit = alphabet.indexOf(text[i]);
    if (digit < 0) return null;
    value = value * BigInt.from(base) + BigInt.from(digit);
  }

  // Each leading '1' encodes a leading zero byte; BigInt drops those.
  var leadingZeros = 0;
  while (leadingZeros < text.length && text[leadingZeros] == '1') {
    leadingZeros++;
  }
  // BigInt yields the least-significant byte first; JSON bytes must be big-
  // endian after the leading zeros that Base58 encoded as '1'.
  final tail = <int>[];
  while (value > BigInt.zero) {
    tail.add((value % BigInt.from(256)).toInt());
    value ~/= BigInt.from(256);
  }
  final bytes = <int>[
    for (var i = 0; i < leadingZeros; i++) 0,
    ...tail.reversed,
  ];

  String decoded;
  try {
    decoded = utf8.decode(bytes);
  } on FormatException {
    return null;
  }
  final head = decoded.trimLeft();
  return head.startsWith('{') || head.startsWith('[') ? decoded : null;
}

/// Handles both real JSON and the `name$api$ext` one-per-line shorthand.
SiteParseResult _parseLines(String text) {
  final sites = <SiteInfo>[];
  var skipped = 0;
  for (final line in const LineSplitter().convert(text)) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;

    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
      try {
        final one = jsonDecode(trimmed);
        final parsed = _siteFromMap(one);
        if (parsed == null) {
          skipped++;
        } else {
          sites.add(parsed);
        }
        continue;
      } on FormatException {
        // fall through to the $-form check
      }
    }

    final parts = trimmed.split(r'$');
    if (parts.length >= 2 && parts.first.trim().isNotEmpty) {
      final name = parts[0].trim();
      final api = parts[1].trim();
      if (api.isEmpty) {
        skipped++;
        continue;
      }
      sites.add(
        SiteInfo(
          key: _slug(name),
          name: name,
          api: api,
          ext: parts.length > 2 ? parts[2].trim() : '',
        ),
      );
      continue;
    }
    skipped++;
  }

  if (sites.isEmpty) {
    return const SiteParseResult.failure('不是合法的 JSON 或站点定义');
  }
  return SiteParseResult(sites: sites, invalid: skipped);
}

SiteParseResult _fromDecoded(Object? decoded) {
  if (decoded is List) {
    return _collect(decoded);
  }
  if (decoded is Map) {
    final map = Map<String, dynamic>.from(decoded);
    final lives = _collectLives(map['lives']);
    // One jar per config: FongMi reads the top-level `spider` field and uses it
    // for every `csp_*` site. Carry it alongside the sites so the runtime can
    // dex the jar once instead of treating `csp_X` as a broken file path.
    final spider = map['spider'] is String ? (map['spider'] as String).trim() : '';
    final sites = map['sites'];
    if (sites is List) {
      final result = _collect(sites);
      if (result.sites.isNotEmpty || result.invalid > 0) {
        return result.withLives(lives).withSpider(spider);
      }
    }

    // A config that only declares `lives` (no playable sites) is still a
    // valid live subscription -- hand it back so the caller can split it.
    if (lives.isNotEmpty) {
      return SiteParseResult(sites: const [], lives: lives, spider: spider);
    }

    // MoonTV-style configs publish CMS interfaces as an `api_site` map keyed
    // by a stable id rather than a `sites` array. They are real, playable
    // sites: the URLs answer the standard `api.php/provide/vod` JSON protocol,
    // so hand them to the CMS runtime instead of rejecting the document.
    final apiSite = map['api_site'];
    if (apiSite is Map && apiSite.isNotEmpty) {
      final result = _collectApiSites(apiSite);
      if (result.sites.isNotEmpty) return result;
    }

    // Some forks wrap the real document one level down (`{"config": {...}}`),
    // and a multi-repo config points at further documents we cannot fetch here.
    for (final nested in ['config', 'data', 'result']) {
      final inner = map[nested];
      if (inner is Map) {
        final sub = Map<String, dynamic>.from(inner);
        if (sub['sites'] is List) {
          final result = _collect(sub['sites'] as List);
          if (result.sites.isNotEmpty) {
            final innerSpider = sub['spider'] is String
                ? (sub['spider'] as String).trim()
                : spider;
            return result.withSpider(innerSpider);
          }
        }
      }
    }

    if ((sites is! List) && map.containsKey('urls')) {
      return const SiteParseResult.failure('这是多仓聚合地址，请贴单个仓库的配置');
    }

    // A single site object pasted on its own.
    final single = _siteFromMap(map);
    if (single != null) {
      return SiteParseResult(sites: [single]);
    }
    return const SiteParseResult.failure('配置里没有找到站点列表');
  }
  return const SiteParseResult.failure('不是合法的 JSON 或站点定义');
}

/// Reads the config's `lives` array into [LiveEntry] rows. FongMi stores
/// each playlist's address under `url`, often with a custom `ua`; malformed
/// rows are skipped so one bad entry cannot hide the rest.
List<LiveEntry> _collectLives(Object? raw) {
  if (raw is! List) return const [];
  final out = <LiveEntry>[];
  for (final entry in raw) {
    if (entry is! Map) continue;
    final map = Map<String, dynamic>.from(entry);
    final name = (_firstString(map, const ['name', 'title', 'key']) ?? '').trim();
    final url = (_firstString(map, const ['url', 'api', 'address']) ?? '').trim();
    if (name.isEmpty || url.isEmpty) continue;
    final ua = (_firstString(map, const ['ua', 'userAgent', 'user_agent']) ?? '')
        .trim();
    final playerType = map['playerType'] is num
        ? (map['playerType'] as num).toInt()
        : 0;
    final timeout = map['timeout'] is num ? (map['timeout'] as num).toInt() : 0;
    out.add(
      LiveEntry(
        name: name,
        url: url,
        ua: ua,
        playerType: playerType,
        timeout: timeout,
      ),
    );
  }
  return out;
}

/// Parses an `api_site` map (`{api_1: {name, api}, …}`) into CMS sites.
///
/// Keys stay as-is: they are the source's own stable ids, so history and the
/// home-site choice survive a re-import. The `detail` field is a site homepage
/// rather than a spider extension, so it is not copied into `ext`.
SiteParseResult _collectApiSites(Map raw) {
  final sites = <SiteInfo>[];
  final seen = <String>{};
  var invalid = 0;
  for (final entry in raw.entries) {
    final id = '${entry.key}'.trim();
    final value = entry.value;
    String? name;
    String? api;
    if (value is Map) {
      final map = Map<String, dynamic>.from(value);
      name = _firstString(map, _nameKeys) ?? (id.isEmpty ? null : id);
      api = _firstString(map, const ['api', 'url', 'api_url']);
    } else if (value is String) {
      name = id.isEmpty ? null : id;
      api = value.trim();
    }
    if (name == null || name.isEmpty || api == null || !_isHttp(api)) {
      invalid++;
      continue;
    }
    final key = id.isEmpty ? _slug(name) : id;
    if (!seen.add(key)) {
      invalid++;
      continue;
    }
    sites.add(SiteInfo(key: key, name: name, api: api, type: 'cms'));
  }
  if (sites.isEmpty) {
    return SiteParseResult(
      sites: const [],
      invalid: invalid,
      error: 'api_site 里没有可用的 CMS 接口',
    );
  }
  return SiteParseResult(sites: sites, invalid: invalid);
}

bool _isHttp(String value) {
  final uri = Uri.tryParse(value.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

SiteParseResult _collect(List raw) {
  final sites = <SiteInfo>[];
  final seen = <String>{};
  var invalid = 0;
  var silenced = 0;
  for (final entry in raw) {
    final site = _siteFromMap(entry);
    if (site == null) {
      invalid++;
      continue;
    }
    // catvod requires keys to be unique; a config with duplicates would show
    // two identical chips and count the same rows twice.
    if (!seen.add(site.key)) {
      invalid++;
      continue;
    }
    if (!site.enabled) silenced++;
    sites.add(site);
  }
  if (sites.isEmpty) {
    return SiteParseResult(
      sites: const [],
      invalid: invalid,
      error: raw.isEmpty ? '配置里的站点列表是空的' : '站点条目都缺少名称',
    );
  }
  return SiteParseResult(sites: sites, silenced: silenced, invalid: invalid);
}

/// Reads one config entry, or null when it carries no usable name.
SiteInfo? _siteFromMap(Object? entry) {
  if (entry is! Map) return null;
  final map = Map<String, dynamic>.from(entry);

  final name = _firstString(map, _nameKeys);
  final key = _firstString(map, const ['key', 'id']);
  if (name == null && key == null) return null;
  final display = name ?? key!;

  // `searchable: 0` means "not in search" in catvod; such sites still appear in
  // the config, they just never answer a query. Dropping them here keeps the
  // chip row honest, and the count is reported so nothing vanishes silently.
  final searchable = map['searchable'];
  final isSearchable = searchable == null || searchable == true || '$searchable' != '0';
  if (!isSearchable) {
    return SiteInfo(
      key: key ?? _slug(display),
      name: display,
      type: '${map['type'] ?? ''}',
      api: '${map['api'] ?? ''}',
      ext: _extText(map['ext']),
      enabled: false,
    );
  }

  return SiteInfo(
    key: key ?? _slug(display),
    name: display,
    type: '${map['type'] ?? ''}',
    api: '${map['api'] ?? ''}',
    ext: _extText(map['ext']),
  );
}

/// The `ext` a site carries, as the string a spider's `init` will receive.
///
/// TVBox configs write `ext` in two shapes: most often a JSON **object**
/// (`"ext": {"site": "http://…"}`), occasionally a plain string (a `$`-line
/// config, or a fork that pre-encodes it). A string is passed through
/// untouched -- it already *is* the ext. Anything else has to be re-encoded as
/// standard JSON: `'${map['ext']}'` would call `Map.toString()`, yielding
/// `{site: http://…}` with no quotes at all, and a Gson-based spider then reads
/// `//` as a line comment, fails to parse, ends up with an empty object and
/// NPEs on `ext.get("site").getAsString()`. That is a silent whole-source
/// failure, so the encoding has to be explicit here.
String _extText(Object? raw) {
  if (raw == null) return '';
  if (raw is String) return raw;
  if (raw is Map || raw is List) return jsonEncode(raw);
  return '$raw';
}

String? _firstString(Map<String, dynamic> map, List<String> keys) {
  for (final key in keys) {
    final value = map[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return null;
}

/// Stable, ASCII-safe key for entries that only carry a display name.
String _slug(String value) {
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    if (_isAsciiWord(rune)) {
      buffer.writeCharCode(rune);
    } else {
      // Non-ASCII names would collide once stripped, so encode the code unit.
      buffer.write('u${rune.toRadixString(16)}');
    }
  }
  return buffer.isEmpty ? 'site' : buffer.toString();
}

bool _isAsciiWord(int rune) =>
    (rune >= 0x30 && rune <= 0x39) ||
    (rune >= 0x41 && rune <= 0x5A) ||
    (rune >= 0x61 && rune <= 0x7A) ||
    rune == 0x5F;
