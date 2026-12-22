import 'dart:convert';

import 'idna_host.dart' show normalizeUriHost;

/// What the player needs to open one episode: the URL and whatever headers the
/// source requires alongside it.
///
/// Kept as one value rather than two calls because the two answers come from the
/// same place -- a mount's Basic auth, a TVBox source's `header` field -- and
/// resolving them separately would either open the player twice or play the
/// first second without the header the CDN wants.
class PlayTarget {
  PlayTarget({required String url, this.headers = const {}})
    : url = normalizePlayUrl(url);

  final String url;
  final Map<String, String> headers;

  /// Returns [raw] with a Chinese (percent-encoded) host turned into IDNA
  /// punycode, and byte-for-byte identical otherwise.
  ///
  /// A playback address comes straight out of a source's answer, and Dart's
  /// [Uri] keeps a non-ASCII host as `%E9%A5%AD...`; the socket layer reads that
  /// `%` as an IPv6 zone id and refuses to connect, so the episode silently
  /// fails even though the same host works for covers and configs. Every
  /// `PlayTarget` is built here, which makes this the one place the player's
  /// addresses pass through.
  ///
  /// Only the host is rewritten, and only when it needs it: `Uri.toString()`
  /// re-serialises the whole URL, and a CDN's path/query signature must stay
  /// exactly as the source sent it.
  static String normalizePlayUrl(String raw) {
    // Local paths, `magnet:` (no `//`) and live channel ids are not URLs.
    if (!raw.contains('://')) return raw;
    final uri = Uri.tryParse(raw);
    if (uri == null) return raw;
    final fixed = normalizeUriHost(uri);
    // normalizeUriHost returns the very same instance when there is nothing to
    // do, which is the signal to keep the original string untouched.
    return identical(fixed, uri) ? raw : fixed.toString();
  }

  static final RegExp _liveId = RegExp(
    r'^[A-Za-z]+[ _]rid:\d+$',
    caseSensitive: false,
  );

  /// 直播源把频道写成 `<平台>_rid:<房间号>`。它不是地址，只是 `play` 动作的
  /// 入参；直接交给播放器会被当成不存在的本地文件。
  static bool isLiveId(String raw) => _liveId.hasMatch(raw.trim());

  /// 有些路径（历史记录、旧版本收藏）写成 `<平台> rid:…`，源端只认下划线，
  /// 否则会把 id 原样塞回 `url`。
  static String normalizeLiveId(String id) {
    final match = RegExp(
      r'^([A-Za-z]+) rid:(\d+)$',
      caseSensitive: false,
    ).firstMatch(id.trim());
    if (match == null) return id;
    return '${match.group(1)}_rid:${match.group(2)}';
  }

  /// Picks the one address a player can actually open out of a source answer.
  /// Live ids (single string or inside a line list) are never addresses.
  static String playUrl(Object? raw) {
    if (raw is String) {
      final text = raw.trim();
      return isLiveId(text) ? '' : normalizePlayUrl(text);
    }
    if (raw is List) {
      for (final item in raw) {
        if (item is! String) continue;
        final text = item.trim();
        if (text.startsWith('http://') || text.startsWith('https://')) {
          return normalizePlayUrl(text);
        }
      }
    }
    return '';
  }

  /// TVBox 源常把 `header` 写成 JSON 字符串（例如
  /// `'{"User-Agent":"okhttp/4.12.0"}'`），而不是已经解码的对象。播放器只
  /// 接收 Map，所以在这里统一解码；非 JSON 的字符串按「没有请求头」处理。
  static Map<String, String> headersOf(Object? raw) {
    var value = raw;
    if (value is String) {
      final text = value.trim();
      if (!text.startsWith('{') && !text.startsWith('[')) return const {};
      try {
        value = jsonDecode(text);
      } on FormatException {
        return const {};
      }
    }
    if (value is! Map) return const {};
    return {
      for (final entry in value.entries) '${entry.key}': '${entry.value}',
    };
  }
}
