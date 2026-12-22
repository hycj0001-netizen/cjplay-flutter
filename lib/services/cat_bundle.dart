import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;

import '../models/models.dart';
import 'github_mirrors.dart';
import 'idna_host.dart';
import 'network_settings.dart';

/// The `meta:{key,name,type}` block each spider module in a catvod bundle opens
/// with. The runtime reads these straight from the bundle a user adds, including
/// the `\uXXXX` / `\xNN` escapes the names carry.
final RegExp _catMetaRe = RegExp(
  r'meta:\{key:"([^"]+)",name:"((?:[^"]|\\.)*)",type:([0-9]+)',
);
final RegExp _catEscapeRe = RegExp(
  r'\\(u\{[0-9A-Fa-f]+\}|u[0-9A-Fa-f]{4}|x[0-9A-Fa-f]{2}|.)',
);

/// A `.md5` document is exactly the 32 hex digits of an MD5. Anything else is a
/// proxy error page or a truncated body, never a checksum.
final RegExp _md5HexRe = RegExp(r'^[0-9a-f]{32}$');

/// The 「设」config panel and the type-7 网页入口 are not content sites.
const Set<String> _catNonSites = {'baseset', 'webpage'};

String _decodeCatName(String raw) => raw.replaceAllMapped(
  _catEscapeRe,
  (m) {
    final token = m.group(1)!;
    if (token.startsWith(r'u{') && token.endsWith('}')) {
      // ES6 brace form `\u{1F349}`: variable length, and emoji codepoints
      // exceed 0xFFFF so fromCharCode would throw -- fromCharCodes emits the
      // surrogate pair correctly.
      //
      // Bounded by hand: the escape comes from a downloaded file, and both
      // `int.parse` and `fromCharCodes` throw on a malformed one, which would
      // take the whole site list down. A character we cannot decode is dropped.
      final cp = int.tryParse(token.substring(2, token.length - 1), radix: 16);
      if (cp == null || cp > 0x10FFFF) return '';
      return String.fromCharCodes([cp]);
    }
    if (token.startsWith('u') || token.startsWith('x')) {
      final code = int.tryParse(token.substring(1), radix: 16);
      // `\u` not followed by hex is not an escape; keep what was written.
      return code == null ? token : String.fromCharCode(code);
    }
    return token;
  },
);

/// Reads the sites declared by a catvod `index.js`, in bundle order.
///
/// Used when a source is added by subscription address only: it has no sites
/// yet, and 检测 must fetch them before it can run anything. Keys get the host's
/// `nodejs_` prefix, matching the keys the runtime stores for that source.
List<SiteInfo> parseCatSites(String indexJs) {
  final sites = <SiteInfo>[];
  final seen = <String>{};
  for (final match in _catMetaRe.allMatches(indexJs)) {
    final key = match.group(1)!;
    if (_catNonSites.contains(key) || !seen.add(key)) continue;
    sites.add(
      SiteInfo(
        key: 'nodejs_$key',
        name: _decodeCatName(match.group(2)!),
        type: match.group(3)!,
        api: 'nodejs_$key',
      ),
    );
  }
  return sites;
}

/// Downloads and stages a catvod (猫源) bundle, mirroring the original's
/// subscription model.
///
/// A bundle is a directory holding `index.js` (the spider code) plus
/// `index.config.js` (theme/config). The subscription URL points at a `.md5`
/// file whose body is the checksum of the real `index.js`; the bundle is only
/// re-downloaded when that checksum changes, so the app does not re-fetch 9 MB
/// every launch.
///
/// Everything is inert and never throws: failures come back as a result with a
/// message the caller can show.
class CatBundle {
  CatBundle({
    required this.rootDir,
    HttpClient? client,
    List<String> Function(String url)? candidates,
  }) : _client =
           client ??
           NetworkSettings.createHttpClient(
             connectionTimeout: const Duration(seconds: 20),
           ),
       _candidates = candidates ?? GitHubMirrors.documentUrls;

  /// Where bundles live, e.g. `<appdata>/LaiCuiBa/LaiCuiBa/cat`.
  final Directory rootDir;
  final HttpClient _client;

  /// Candidate addresses to try for one document, in order. Defaults to the
  /// shared GitHub mirror list; injectable so tests can drive the fallback
  /// without depending on a public proxy being up.
  final List<String> Function(String url) _candidates;

  static const _maxBytes = 16 * 1024 * 1024;

  /// Resolves (and downloads if needed) the bundle for [md5Url], returning the
  /// directory that now holds `index.js`. Idempotent: a matching cached copy
  /// is reused without network.
  Future<BundleResult> ensure(String md5Url) async {
    // A locally imported bundle is already on disk. Never fetch a .md5 or
    // copy it into the cache: the ZIP importer froze its extraction path and
    // the runtime only needs that directory to contain index.js.
    final local = _localBundleDir(md5Url);
    if (local != null) {
      final index = File(p.join(local, 'index.js'));
      if (!index.existsSync()) {
        return const BundleResult.failure('本地猫源包缺少 index.js');
      }
      return BundleResult(local, note: '本地猫源包');
    }

    final base = _stripMd5(md5Url);
    final id = _bundleId(base);
    final dir = Directory(p.join(rootDir.path, id));

    final indexJs = File(p.join(dir.path, 'index.js'));
    final configJs = File(p.join(dir.path, 'index.config.js'));

    final remoteMd5 = await _fetchText(md5Url);
    if (remoteMd5.error != null) {
      // If we already have a cached bundle, a transient md5 failure should not
      // block playback: reuse what is on disk.
      if (indexJs.existsSync()) {
        return BundleResult(dir.path, note: 'md5 拉取失败，用本地缓存（${remoteMd5.error}）');
      }
      return BundleResult.failure(remoteMd5.error!);
    }
    final want = remoteMd5.text!.trim().toLowerCase();
    if (want.isEmpty) return const BundleResult.failure('订阅地址返回空 md5');
    // A mirror answering with its own error page still sends 200, and that body
    // would be taken for the checksum -- the download then fails as "checksum
    // mismatch", pointing at the wrong culprit. Anything that is not 32 hex
    // digits means the document never arrived.
    if (!_md5HexRe.hasMatch(want)) {
      if (indexJs.existsSync()) {
        return BundleResult(dir.path, note: 'md5 无效，用本地缓存');
      }
      return const BundleResult.failure('订阅地址返回的不是 md5');
    }

    if (indexJs.existsSync()) {
      final have = _md5Of(indexJs);
      if (have == want) return BundleResult(dir.path);
    }

    // Download the bundle into a temp dir, then swap it in.
    await dir.create(recursive: true);
    final tmp = Directory(p.join(dir.path, '.tmp-${DateTime.now().millisecondsSinceEpoch}'));
    await tmp.create(recursive: true);
    final js = await _fetchBytes('$base/index.js');
    final cfg = await _fetchBytes('$base/index.config.js');
    if (js.error != null) {
      await tmp.delete(recursive: true);
      if (indexJs.existsSync()) {
        return BundleResult(dir.path, note: '下载失败，用本地缓存（${js.error}）');
      }
      return BundleResult.failure(js.error!);
    }
    await File(p.join(tmp.path, 'index.js')).writeAsBytes(js.bytes!);
    if (cfg.error == null) {
      await File(p.join(tmp.path, 'index.config.js')).writeAsBytes(cfg.bytes!);
    }
    // Verify the download matches the advertised checksum before swapping.
    if (_md5Of(File(p.join(tmp.path, 'index.js'))) != want) {
      await tmp.delete(recursive: true);
      return const BundleResult.failure('下载的 index.js 校验和不匹配');
    }
    if (indexJs.existsSync()) await indexJs.delete();
    if (configJs.existsSync()) await configJs.delete();
    await File(p.join(tmp.path, 'index.js')).rename(indexJs.path);
    final tmpCfg = File(p.join(tmp.path, 'index.config.js'));
    if (tmpCfg.existsSync()) await tmpCfg.rename(configJs.path);
    await tmp.delete(recursive: true);
    return BundleResult(dir.path);
  }

  /// Resolves the site list a subscription declares, fetching the bundle only
  /// if it is not cached yet. This is what breaks the "no sites -> cannot probe
  /// -> no sites" deadlock when a cat source is added by address alone.
  ///
  /// Inert like [ensure]: a dead subscription returns an empty list, never an
  /// exception. [note] says why when the bundle came from cache or the parse
  /// found nothing.
  Future<CatSitesResult> resolveSites(String md5Url) async {
    final resolved = await ensure(md5Url);
    if (!resolved.ok) {
      return CatSitesResult(const [], error: resolved.error);
    }
    final indexJs = File(p.join(resolved.dir, 'index.js'));
    if (!indexJs.existsSync()) {
      return const CatSitesResult([], error: 'bundle 里没有 index.js');
    }
    final sites = parseCatSites(indexJs.readAsStringSync());
    if (sites.isEmpty) {
      return const CatSitesResult([], error: '没有解析到站点');
    }
    return CatSitesResult(sites, note: resolved.note);
  }

  /// A stable directory name for a bundle URL, hashing the host+path.
  String _bundleId(String base) {
    final bytes = utf8.encode(base);
    var hash = 0x811c9dc5;
    for (final b in bytes) {
      hash ^= b;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  /// The bundle's directory URL, derived from a subscription address.
  ///
  /// A catvod subscription points at `.../index.js.md5` (the checksum of the
  /// real `index.js`) or, failing that, at `.../index.js` directly. Both name a
  /// file inside the bundle directory, so this strips the `.md5` suffix and the
  /// trailing `/index.js` segment to leave `.../douer`, which [ensure] then
  /// joins with `/index.js` and `/index.config.js`.
  static String _stripMd5(String url) {
    var base = url.toLowerCase().endsWith('.md5')
        ? url.substring(0, url.length - 4)
        : url;
    const marker = '/index.js';
    if (base.toLowerCase().endsWith(marker)) {
      base = base.substring(0, base.length - marker.length);
    }
    return base;
  }

  /// Turns a staged local `file:///.../index.js` address into its directory.
  /// Returns null for remote subscriptions so the normal md5/download path is
  /// untouched.
  String? _localBundleDir(String address) {
    final trimmed = address.trim();
    if (!trimmed.toLowerCase().startsWith('file:')) return null;
    try {
      final base = _stripMd5(trimmed);
      final path = Uri.parse(base).toFilePath();
      return path.isEmpty ? null : p.normalize(path);
    } on Object {
      return null;
    }
  }

  /// Fetches [url], trying the shared GitHub mirror list first when the address
  /// is a raw.githubusercontent.com/ file. `raw.githubusercontent.com` is
  /// routinely unreachable here while gh-proxy mirrors answer in ~2s, and
  /// every other GitHub download in the app already goes through [GitHubMirrors].
  /// The md5 check downstream guarantees a mirror cannot swap the bytes.
  /// Non-GitHub addresses (local servers, the Android emulator) are fetched
  /// exactly once, untouched.
  Future<_Bytes> _fetchBytes(String url) async {
    final candidates = _candidates(url);
    _Bytes? failure;
    for (var i = 0; i < candidates.length; i++) {
      // A mirror that hangs costs a third of the budget instead of a full
      // minute. The last candidate is the original address, which keeps the
      // long timeout: it is the one that has to carry when no mirror does.
      final isLast = i == candidates.length - 1;
      final result = await _fetchOne(
        candidates[i],
        timeout: Duration(seconds: isLast ? 60 : 20),
      );
      if (result.error == null) return result;
      failure = result;
    }
    return failure ?? const _Bytes(error: '没有可用的下载地址');
  }

  Future<_Bytes> _fetchOne(
    String url, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    try {
      final uri = normalizeUriHost(Uri.parse(url));
      final request = await _client.getUrl(uri).timeout(timeout);
      request.headers.set(
        HttpHeaders.userAgentHeader,
        NetworkSettings.userAgent(
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) LaiCuiBa/0.1',
        ),
      );
      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        return _Bytes(error: 'HTTP ${response.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(timeout)) {
        bytes.addAll(chunk);
        if (bytes.length > _maxBytes) {
          return const _Bytes(error: '内容过大');
        }
      }
      return _Bytes(bytes: bytes);
    } on TimeoutException {
      return const _Bytes(error: '下载超时');
    } on SocketException catch (e) {
      return _Bytes(error: '连不上：${e.osError?.message ?? e.message}');
    } on Object catch (e) {
      return _Bytes(error: '下载失败：$e');
    }
  }

  Future<_Bytes> _fetchText(String url) async {
    final result = await _fetchBytes(url);
    if (result.error != null) return result;
    return _Bytes(text: utf8.decode(result.bytes!, allowMalformed: true).trim());
  }

  /// MD5 over the file bytes, hex-encoded (32 hex chars), matching the source's
  /// `.md5` checksum file.
  static String _md5Of(File file) =>
      crypto.md5.convert(file.readAsBytesSync()).toString();
}

class CatSitesResult {
  const CatSitesResult(this.sites, {this.note, this.error});

  final List<SiteInfo> sites;
  final String? note;
  final String? error;

  bool get ok => error == null && sites.isNotEmpty;
}

class BundleResult {
  const BundleResult(this.dir, {this.note, this.error});

  const BundleResult.failure(String message)
    : dir = '',
      note = null,
      error = message;

  final String dir;
  final String? note;
  final String? error;

  bool get ok => error == null && dir.isNotEmpty;
}

class _Bytes {
  const _Bytes({this.bytes, this.text, this.error});

  final List<int>? bytes;
  final String? text;
  final String? error;
}
