import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/models.dart';
import 'config_decoder.dart';
import 'github_mirrors.dart';
import 'idna_host.dart';
import 'network_settings.dart';
import 'site_parser.dart';

/// Result of pulling a config address over HTTP.
class FetchResult {
  const FetchResult({
    this.sites = const [],
    this.lives = const [],
    this.spider = '',
    this.latencyMs = 0,
    this.error,
    this.note,
    this.raw,
  });

  const FetchResult.failure(String message, {this.latencyMs = 0})
    : sites = const [],
      lives = const [],
      spider = '',
      error = message,
      note = null,
      raw = null;

  final List<SiteInfo> sites;

  /// Live playlists from the same config document. FongMi breaks these into
  /// separate 直播 sources; carried here so the caller can do the same without
  /// fetching the address twice.
  final List<LiveEntry> lives;
  /// The config's top-level `spider` jar address for `csp_*` sites.
  final String spider;

  /// The fetched document before parsing. Kept so a caller that recognises a
  /// different kind of subscription (an uzVideo extension catalogue, say) can
  /// split it without pulling the same bytes a second time.
  final String? raw;

  /// Round-trip time of the request that produced [sites].
  final int latencyMs;

  /// Non-null when nothing usable came back.
  final String? error;

  /// Extra context worth showing even on success ("这是 js 源…").
  final String? note;

  bool get ok => error == null && sites.isNotEmpty;

  /// True when the document had no VOD sites but did declare live playlists.
  bool get isLiveOnly => error == null && sites.isEmpty && lives.isNotEmpty;

  /// True when the fetched document was a pure `api_site` CMS config.
  bool get isPureCms => sites.isNotEmpty && sites.every((s) => s.type == 'cms');
}

/// A 32- or 64-char hex file is an `.md5` checksum, not the config itself.
final _checksum = RegExp(r'^[0-9a-fA-F]{32}$|^[0-9a-fA-F]{64}$');

const _maxBytes = 8 * 1024 * 1024;

/// FongMi/TV identifies to every subscription as OkHttp's default UA. Some
/// providers (饭太硬 among them) split on it: the same /tv address returns a
/// disguised config to an okhttp client but a browser navigation portal to a
/// Mozilla UA. Our own UA got us the portal and a phantom "let id =" site.
/// A user-supplied UA in settings still overrides this, as everywhere else.
const _configUserAgent = 'okhttp/3.14.9';

/// Fetches a TVBox / catvod config and parses it into sites.
///
/// This is the networked half of 添加资源 that the paste form could not do: the
/// original pulls the same document over HTTP. Two shapes are handled honestly:
///
///   * a JSON document (or a per-line `名称$地址` text) is parsed straight into
///     sites, exactly like a paste;
///   * an `.md5` address returns only a checksum -- the config itself sits at the
///     same URL without the suffix, so one retry is made;
///   * a JS bundle (the `js` source type) cannot be parsed here: its sites are
///     `meta:{…}` blocks that only a spider host can enumerate. That is reported
///     as a note rather than as a failure of the source.
///
/// Never throws: every problem comes back as [FetchResult.error].
Future<FetchResult> fetchConfig(
  String url, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final target = url.trim();
  if (target.isEmpty) return const FetchResult.failure('地址为空');

  var latency = 0;
  String? lastError;
  String? text;
  // Config documents are served from raw.githubusercontent.com more often than
  // not, and that host is unreliable here even when the bytes are fine through
  // a mirror. Try the registered candidates in order and stop at the first
  // answer; a local or ordinary HTTP address has exactly one candidate.
  for (final candidate in GitHubMirrors.documentUrls(target)) {
    final response = await _get(
      candidate,
      timeout: timeout,
      userAgent: _configUserAgent,
    );
    latency += response.latencyMs;
    if (response.error == null && response.body != null) {
      text = response.body;
      break;
    }
    lastError = response.error ?? '没有读到内容';
  }
  if (text == null) {
    return FetchResult.failure(lastError ?? '没有读到内容', latencyMs: latency);
  }

  var body = text;
  final trimmed = body.trim();

  // `.md5` endpoints return the hash of the real config. Try the URL once more
  // without the suffix, which is where the document lives.
  if (_checksum.hasMatch(trimmed) && target.toLowerCase().endsWith('.md5')) {
    final real = target.substring(0, target.length - 4);
    String? secondText;
    for (final candidate in GitHubMirrors.documentUrls(real)) {
      final response = await _get(
        candidate,
        timeout: timeout,
        userAgent: _configUserAgent,
      );
      latency += response.latencyMs;
      if (response.error == null && response.body != null) {
        secondText = response.body;
        break;
      }
      lastError = response.error ?? '没有读到内容';
    }
    if (secondText == null) {
      return FetchResult.failure(
        '$lastError（地址是 .md5 校验文件，去后缀再试也失败）',
        latencyMs: latency,
      );
    }
    body = secondText;
  }

  // TVBox subscriptions often hide the document behind a JPEG header and a
  // base64 payload (饭太硬 /tv) or a CBC wrapper. Decode before any structural
  // check so the JSONC parser sees the real document, not binary junk.
  body = decodeConfigBody(body);

  final parsed = parseConfig(body);
  if (parsed.ok && parsed.count > 0) {
    return FetchResult(
      sites: parsed.sites,
      lives: parsed.lives,
      spider: parsed.spider,
      latencyMs: latency,
      note: parsed.silenced > 0 ? '其中 ${parsed.silenced} 个默认不参与搜索' : null,
      raw: body,
    );
  }
  // A subscription that only carries `lives` is still a valid source: the
  // caller splits it into live cards just like a mixed config.
  if (parsed.ok && parsed.lives.isNotEmpty) {
    return FetchResult(
      lives: parsed.lives,
      spider: parsed.spider,
      latencyMs: latency,
      raw: body,
    );
  }

  if (_looksLikeJs(body)) {
    return FetchResult(
      latencyMs: latency,
      note: '这是 js 源（站点写在脚本里），需要 spider 宿主才能列出站点',
      raw: body,
    );
  }

  return FetchResult.failure(
    parsed.error ?? '没有解析到站点',
    latencyMs: latency,
  );
}

/// Pulls a plain-text document -- a live list (m3u / txt) rather than a config.
///
/// A live list is not a config: it has no `sites`, so [fetchConfig] would report
/// "没有解析到站点" for a file that is perfectly good. Same transport, same
/// errors, just the body handed back for the caller to count channels in.
Future<({String? text, int latencyMs, String? error})> fetchPlainText(
  String url, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final target = url.trim();
  if (target.isEmpty) {
    return (text: null, latencyMs: 0, error: '地址为空');
  }
  var latency = 0;
  String? lastError;
  // A raw.githubusercontent.com live list is unreliable from here even though
  // the same bytes are fine through a mirror; try the registered candidates in
  // order and stop at the first answer. Non-GitHub URLs have exactly one
  // candidate, so the common case stays a single request.
  for (final candidate in GitHubMirrors.documentUrls(target)) {
    final response = await _get(candidate, timeout: timeout);
    latency += response.latencyMs;
    if (response.error == null && response.body != null) {
      return (text: response.body, latencyMs: latency, error: null);
    }
    lastError = response.error ?? '没有读到内容';
  }
  return (text: null, latencyMs: latency, error: lastError);
}

class _Response {
  const _Response({this.body, this.error, this.latencyMs = 0});

  final String? body;
  final String? error;
  final int latencyMs;
}

Future<_Response> _get(
  String url, {
  required Duration timeout,
  String? userAgent,
}) async {
  final parsed = Uri.tryParse(url);
  if (parsed == null || !parsed.hasScheme) {
    return const _Response(error: '地址格式不对');
  }
  if (parsed.scheme != 'http' && parsed.scheme != 'https') {
    return const _Response(error: '只支持 http / https 地址');
  }
  // Dart percent-encodes non-ASCII hosts (中文域名 → %E9...), but the socket
  // layer rejects a host with '%' unless it is an IPv6 link-local address.
  // Convert those labels to IDNA punycode before connecting.
  final uri = normalizeUriHost(parsed);

  final client = NetworkSettings.createHttpClient(connectionTimeout: timeout);
  final watch = Stopwatch()..start();
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    request.headers.set(
      HttpHeaders.userAgentHeader,
      NetworkSettings.userAgent(
        userAgent ?? 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) LaiCuiBa/0.1',
      ),
    );
    request.headers.set(HttpHeaders.acceptHeader, '*/*');
    final response = await request.close().timeout(timeout);

    if (response.statusCode != HttpStatus.ok) {
      return _Response(
        error: 'HTTP ${response.statusCode}',
        latencyMs: watch.elapsedMilliseconds,
      );
    }

    final bytes = <int>[];
    await for (final chunk in response.timeout(timeout)) {
      bytes.addAll(chunk);
      if (bytes.length > _maxBytes) {
        return _Response(
          error: '内容超过 ${_maxBytes ~/ (1024 * 1024)} MB，不像配置文档',
          latencyMs: watch.elapsedMilliseconds,
        );
      }
    }
    return _Response(
      body: _decode(bytes),
      latencyMs: watch.elapsedMilliseconds,
    );
  } on TimeoutException {
    return _Response(
      error: '请求超时（${timeout.inSeconds} 秒）',
      latencyMs: watch.elapsedMilliseconds,
    );
  } on SocketException catch (error) {
    return _Response(
      error: '连不上：${error.osError?.message ?? error.message}',
      latencyMs: watch.elapsedMilliseconds,
    );
  } on Object catch (error) {
    return _Response(
      error: '请求失败：$error',
      latencyMs: watch.elapsedMilliseconds,
    );
  } finally {
    client.close(force: true);
  }
}

/// UTF-8 first (configs are usually JSON), GB18030-ish bytes fall back to
/// latin1 so the structural characters stay readable for the parser.
String _decode(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

bool _looksLikeJs(String text) {
  final head = text.trimLeft();
  if (head.startsWith('{') || head.startsWith('[')) return false;
  return head.contains('meta:{') ||
      head.contains('function') ||
      head.contains('require(') ||
      head.contains('module.exports');
}
