import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:pub_semver/pub_semver.dart';

import '../core/app_info.dart';
import '../core/build_channel.dart';
import 'github_mirrors.dart';
import 'network_settings.dart';

/// One downloadable file in a GitHub release, with the metadata needed to
/// verify it after an in-app download. GitHub publishes `digest` as
/// `sha256:<hex>` and `size` in bytes; older releases may omit both.
class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.url,
    this.digest,
    this.size,
  });

  final String name;
  final String url;

  /// Raw `sha256:<hex>` string from the API, or null when absent.
  final String? digest;

  final int? size;

  /// Normalized hex digest, or null when the release gives no checksum.
  String? get sha256 => normalizeSha256(digest);
}

/// Accepts GitHub's `sha256:<hex>` form, a bare hex string, and the base64
/// form used by some registries; returns 64 lowercase hex chars or null.
/// Unknown formats are returned lowercased so verification simply fails
/// instead of silently accepting unverified bytes.
String? normalizeSha256(String? raw) {
  var text = raw?.trim();
  if (text == null || text.isEmpty) return null;
  final prefixed = RegExp(
    r'^sha256\s*[:=]\s*(\S+)$',
    caseSensitive: false,
  ).firstMatch(text);
  if (prefixed != null) text = prefixed.group(1) ?? text;
  if (RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(text)) {
    return text.toLowerCase();
  }
  try {
    final decoded = base64.decode(text);
    if (decoded.length == 32) {
      return decoded
          .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
          .join();
    }
  } catch (_) {
    // Not base64; fall through to the lowercased raw value.
  }
  return text.toLowerCase();
}

/// A published release, reduced to what the update dialog actually shows.
class AppRelease {
  const AppRelease({
    required this.tag,
    required this.notes,
    required this.pageUrl,
    required this.assets,
    this.assetDetails = const [],
  });

  /// Raw tag, e.g. `v0.1.9`.
  final String tag;

  /// Release body (CHANGELOG section) shown as the update notes.
  final String notes;

  /// Human-facing release page on GitHub.
  final String pageUrl;

  /// Direct download links, Windows zip and Android APKs included.
  ///
  /// Kept as a plain string list for the existing surface (release page and
  /// browser fallback); use [assetDetails] when the bytes are downloaded and
  /// verified in-app.
  final List<String> assets;

  /// Same assets as [assets] but carrying digest/size metadata.
  final List<ReleaseAsset> assetDetails;

  /// Tag with a leading `v`/`V` removed, e.g. `0.1.9`.
  String get version => tag.replaceFirst(RegExp(r'^[vV]'), '');
}

/// Never throws: network and parse failures come back as [error].
class UpdateCheckResult {
  const UpdateCheckResult._({
    this.release,
    this.error,
    required this.hasUpdate,
  });

  const UpdateCheckResult.failure(String message)
    : this._(error: message, hasUpdate: false);

  const UpdateCheckResult.upToDate(AppRelease release)
    : this._(release: release, hasUpdate: false);

  const UpdateCheckResult.available(AppRelease release)
    : this._(release: release, hasUpdate: true);

  final AppRelease? release;
  final String? error;
  final bool hasUpdate;
  bool get ok => error == null;
}

/// Normalizes a release tag into a real semantic version.
///
/// Tags are `vX.Y.Z`; older/short tags may omit a patch part. Anything that
/// cannot be parsed becomes 0.0.0 so a malformed remote tag can never look
/// newer than the installed build.
Version _appVersion(String raw) {
  var text = raw.trim();
  if (text.startsWith('v') || text.startsWith('V')) {
    text = text.substring(1);
  }
  final match = RegExp(r'^(\d+)(?:\.(\d+))?(?:\.(\d+))?(.*)$').firstMatch(text);
  if (match == null) return Version(0, 0, 0);
  final suffix = match.group(4) ?? '';
  try {
    return Version.parse(
      '${match.group(1)}.${match.group(2) ?? '0'}.${match.group(3) ?? '0'}$suffix',
    );
  } on FormatException {
    return Version(0, 0, 0);
  }
}

/// Compares versions with pub's mature semver implementation.
/// Returns -1 when [a] < [b], 0 when equal, 1 when [a] > [b].
int compareAppVersion(String a, String b) =>
    _appVersion(a).compareTo(_appVersion(b));

/// Picks the release asset built for the current device.
///
/// CI publishes exactly three assets, in this order: arm64 APK, armv7 APK,
/// Windows zip. Taking `assets.first` therefore hands Windows users an APK.
/// Names are `LaiCuiBa-<version>-<platform>.<ext>` (older releases omit the
/// version). Android prefers arm64 and falls back to armv7; other platforms
/// get null so the caller can fall back to the release page. Matching is by
/// platform substring in the file name, never by position or version, so a
/// reordered or versioned release stays correct.
String? pickReleaseAsset(
  List<String> assets, {
  required bool isAndroid,
  required bool isWindows,
}) {
  String? match(String needle) {
    for (final url in assets) {
      final name = url.split('/').last.toLowerCase();
      if (name.contains(needle)) return url;
    }
    return null;
  }

  if (isAndroid) return match('arm64-v8a') ?? match('armeabi-v7a');
  if (isWindows) return match('windows-x64');
  return null;
}

/// Same platform matching as [pickReleaseAsset], returning the full asset so
/// callers can verify the download against its published digest.
ReleaseAsset? pickReleaseAssetDetail(
  List<ReleaseAsset> assets, {
  required bool isAndroid,
  required bool isWindows,
}) {
  final url = pickReleaseAsset(
    assets.map((asset) => asset.url).toList(),
    isAndroid: isAndroid,
    isWindows: isWindows,
  );
  if (url == null) return null;
  for (final asset in assets) {
    if (asset.url == url) return asset;
  }
  return null;
}

/// Checks the project's GitHub Releases for a newer version.
///
/// Release builds read `/releases/latest`, which never returns a pre-release.
/// Develop builds read the releases list and pick the newest `vX.Y.Z-dev.N`
/// pre-release instead; mixing the two would make SemVer treat a dev build as
/// older than the official release it descends from.
///
/// Endpoint candidates come from [GitHubMirrors], which keeps the API list
/// separate from downloads: ghfast works for release files but returns 403
/// for api.github.com. A blocked first route silently falls through.
/// [dio] and [endpoints] are injectable so tests use a local HttpServer.
class AppUpdateChecker {
  AppUpdateChecker({
    Dio? dio,
    this.repo = 'zhujinrun/LaiCuiBa',
    this.currentVersion = LcbAppInfo.version,
    this.channel = LcbBuildChannel.name,
    Uri? endpointOverride,
    List<Uri>? endpoints,
    Duration? timeout,
  })  : _dio = dio ??
            NetworkSettings.createDio(
              connectTimeout: timeout ?? const Duration(seconds: 8),
              receiveTimeout: timeout ?? const Duration(seconds: 8),
            ),
        _endpointOverrides = endpoints ??
            (endpointOverride == null ? null : [endpointOverride]);

  final Dio _dio;
  final String repo;
  final String currentVersion;
  final String channel;
  final List<Uri>? _endpointOverrides;

  bool get _isDevelop => channel == LcbBuildChannel.develop;

  List<Uri> endpoints() =>
      _endpointOverrides ??
      GitHubMirrors.apiEndpoints(
        _isDevelop
            ? 'https://api.github.com/repos/$repo/releases?per_page=100'
            : 'https://api.github.com/repos/$repo/releases/latest',
      );

  /// Tries every endpoint in order; only a total failure becomes an error,
  /// so a blocked proxy never hides a reachable release.
  Future<UpdateCheckResult> check() async {
    UpdateCheckResult? last;
    for (final endpoint in endpoints()) {
      last = await _checkOne(endpoint);
      if (last.ok || last.release != null) return last;
    }
    return last ?? const UpdateCheckResult.failure('检查失败：没有可用线路');
  }

  Future<UpdateCheckResult> _checkOne(Uri endpoint) async {
    late final Response<dynamic> response;
    try {
      response = await _dio.getUri<dynamic>(
        endpoint,
        options: Options(
          headers: {
            'Accept': 'application/vnd.github+json',
            'User-Agent': 'LaiCuiBa/${LcbAppInfo.version}',
          },
        ),
      );
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status != null) {
        return UpdateCheckResult.failure('检查失败：HTTP $status');
      }
      return UpdateCheckResult.failure(
        '检查失败：${error.message ?? error.error}',
      );
    } on Object catch (error) {
      return UpdateCheckResult.failure('检查失败：$error');
    }

    if (response.statusCode != 200) {
      return UpdateCheckResult.failure('检查失败：HTTP ${response.statusCode}');
    }
    try {
      final data = response.data;
      final json = data is String ? jsonDecode(data) : data;
      final release = _isDevelop
          ? _latestDevRelease(json)
          : _releaseFromJson(json);
      if (release == null) {
        return UpdateCheckResult.failure(
          _isDevelop ? '检查失败：还没有内测版本' : '检查失败：没有版本号',
        );
      }
      return compareAppVersion(release.version, currentVersion) > 0
          ? UpdateCheckResult.available(release)
          : UpdateCheckResult.upToDate(release);
    } on Object catch (error) {
      return UpdateCheckResult.failure('检查失败：$error');
    }
  }

  static final _devTag = RegExp(r'^v\d+\.\d+\.\d+-dev\.\d+$');

  AppRelease? _latestDevRelease(Object? json) {
    if (json is! List) return null;
    AppRelease? best;
    for (final item in json) {
      if (item is! Map<String, dynamic>) continue;
      if (item['draft'] == true || item['prerelease'] != true) continue;
      final tag = item['tag_name'];
      if (tag is! String || !_devTag.hasMatch(tag.trim())) continue;
      final release = _releaseFromJson(item);
      if (release == null) continue;
      if (best == null ||
          compareAppVersion(release.version, best.version) > 0) {
        best = release;
      }
    }
    return best;
  }

  AppRelease? _releaseFromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final tag = json['tag_name'];
    if (tag is! String || tag.trim().isEmpty) return null;
    final notes = json['body'] is String ? json['body'] as String : '';
    final pageUrl = json['html_url'] is String
        ? json['html_url'] as String
        : 'https://github.com/$repo/releases';
    final rawAssets = json['assets'];
    final assets = <String>[];
    final assetDetails = <ReleaseAsset>[];
    if (rawAssets is List) {
      for (final item in rawAssets) {
        if (item is Map && item['browser_download_url'] is String) {
          final url = item['browser_download_url'] as String;
          assets.add(url);
          assetDetails.add(
            ReleaseAsset(
              name: item['name'] is String ? item['name'] as String : '',
              url: url,
              digest:
                  item['digest'] is String ? item['digest'] as String : null,
              size: item['size'] is int ? item['size'] as int : null,
            ),
          );
        }
      }
    }
    return AppRelease(
      tag: tag.trim(),
      notes: notes.trim(),
      pageUrl: pageUrl,
      assets: List.unmodifiable(assets),
      assetDetails: List.unmodifiable(assetDetails),
    );
  }
}
