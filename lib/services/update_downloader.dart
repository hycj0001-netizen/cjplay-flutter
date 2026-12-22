import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../core/app_info.dart';
import 'app_update.dart';
import 'github_mirrors.dart';
import 'network_settings.dart';

/// Why a download stopped. Kept as an enum so the UI can map it to a Chinese
/// message without parsing free-form error strings.
enum UpdateDownloadFailure {
  none,
  noCandidate,
  network,
  httpStatus,
  checksum,
  cancelled,
  write,
}

/// Streaming progress for one download attempt. [total] is 0 when the server
/// sends no content length and the release has no recorded size.
class UpdateDownloadProgress {
  const UpdateDownloadProgress(this.received, this.total);

  final int received;
  final int total;

  double get fraction => total > 0
      ? (received / total).clamp(0.0, 1.0).toDouble()
      : 0.0;
}

/// Result of an in-app release download. A file is only returned after the
/// release's published SHA-256 digest has been verified (when one exists).
class UpdateDownloadResult {
  const UpdateDownloadResult._({
    this.file,
    this.failure = UpdateDownloadFailure.none,
    this.message,
    this.reused = false,
  });

  factory UpdateDownloadResult.success(File file) =>
      UpdateDownloadResult._(file: file);

  /// A verified file already on disk; no network transfer was needed.
  factory UpdateDownloadResult.cacheHit(File file) =>
      UpdateDownloadResult._(file: file, reused: true);

  factory UpdateDownloadResult.failure(
    UpdateDownloadFailure failure,
    String message,
  ) => UpdateDownloadResult._(failure: failure, message: message);

  final File? file;
  final UpdateDownloadFailure failure;
  final String? message;

  /// True when a previously verified file was reused instead of downloaded.
  final bool reused;

  bool get ok => file != null;
}

/// Verifies bytes against a release digest. A release without a digest is
/// accepted: old builds predate the API field and must stay updatable.
bool verifySha256Bytes(List<int> bytes, String? digest) {
  final expected = normalizeSha256(digest);
  if (expected == null) return true;
  return sha256.convert(bytes).toString() == expected;
}

bool verifySha256File(File file, String? digest) =>
    verifySha256Bytes(file.readAsBytesSync(), digest);

/// Downloads a release asset through the registered mirrors, verifies it, and
/// leaves the verified file at [targetPath].
///
/// All I/O seams are injectable: [http] for tests, [urlsFor] to replace the
/// mirror list with a local server, and [isCancelled] polled between chunks so
/// a user pressing 取消 stops promptly without leaking a partial file.
class UpdateDownloader {
  UpdateDownloader({
    Dio? dio,
    List<String> Function(String url)? urlsFor,
    Duration? timeout,
    String Function()? userAgent,
  })  : _dio = dio ??
            NetworkSettings.createDio(
              connectTimeout: timeout ?? const Duration(seconds: 30),
              receiveTimeout: timeout ?? const Duration(seconds: 30),
            ),
        _urlsFor = urlsFor ?? GitHubMirrors.downloadUrls,
        _timeout = timeout ?? const Duration(seconds: 30),
        _userAgent =
            userAgent ?? (() => NetworkSettings.userAgent(defaultUserAgent));

  static const defaultUserAgent = 'LaiCuiBa/${LcbAppInfo.version}';

  final Dio _dio;
  final List<String> Function(String url) _urlsFor;
  final Duration _timeout;
  final String Function() _userAgent;

  Future<UpdateDownloadResult> download(
    ReleaseAsset asset, {
    required String targetPath,
    void Function(UpdateDownloadProgress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() ?? false) {
      return UpdateDownloadResult.failure(
        UpdateDownloadFailure.cancelled,
        '已取消下载',
      );
    }
    // Reuse a verified file left by an earlier attempt. Only assets with a
    // published digest can be reused: without one there is no way to prove a
    // local file is the real release, so those always download afresh.
    final cached = File(targetPath);
    if (normalizeSha256(asset.digest) != null && cached.existsSync()) {
      if (verifySha256File(cached, asset.digest)) {
        final length = cached.lengthSync();
        onProgress?.call(UpdateDownloadProgress(length, length));
        return UpdateDownloadResult.cacheHit(cached);
      }
      // A stale/mismatched file is left in place: the download below truncates
      // the same path, so there is no need to delete it separately.
    }

    final candidates = _urlsFor(asset.url);
    if (candidates.isEmpty) {
      return UpdateDownloadResult.failure(
        UpdateDownloadFailure.noCandidate,
        '没有可用的下载地址',
      );
    }

    final cancelToken = CancelToken();
    Timer? poll;
    if (isCancelled != null) {
      // The UI flips a boolean; Dio needs a CancelToken. Polling keeps the
      // familiar seam while letting Dio own the connection cleanup.
      poll = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (isCancelled()) cancelToken.cancel('cancelled');
      });
    }

    try {
      UpdateDownloadResult last = UpdateDownloadResult.failure(
        UpdateDownloadFailure.noCandidate,
        '没有可用的下载地址',
      );
      for (final url in candidates) {
        if (isCancelled?.call() ?? false) {
          return UpdateDownloadResult.failure(
            UpdateDownloadFailure.cancelled,
            '已取消下载',
          );
        }
        last = await _downloadOne(
          url,
          asset,
          targetPath,
          cancelToken,
          onProgress: onProgress,
        );
        if (last.ok || last.failure == UpdateDownloadFailure.cancelled) {
          return last;
        }
      }
      return last;
    } finally {
      poll?.cancel();
      if (!cancelToken.isCancelled) cancelToken.cancel('done');
    }
  }

  Future<UpdateDownloadResult> _downloadOne(
    String url,
    ReleaseAsset asset,
    String targetPath,
    CancelToken cancelToken, {
    void Function(UpdateDownloadProgress)? onProgress,
  }) async {
    final file = File(targetPath);
    try {
      await _dio.downloadUri(
        Uri.parse(url),
        targetPath,
        cancelToken: cancelToken,
        deleteOnError: true,
        options: Options(
          headers: {HttpHeaders.userAgentHeader: _userAgent()},
          receiveTimeout: _timeout,
        ),
        onReceiveProgress: (received, total) {
          final resolved = total > 0
              ? total
              : (asset.size != null && asset.size! > 0 ? asset.size! : 0);
          onProgress?.call(UpdateDownloadProgress(received, resolved));
        },
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) {
        _discard(file);
        return UpdateDownloadResult.failure(
          UpdateDownloadFailure.cancelled,
          '已取消下载',
        );
      }
      final status = error.response?.statusCode;
      if (status != null) {
        return UpdateDownloadResult.failure(
          UpdateDownloadFailure.httpStatus,
          'HTTP $status',
        );
      }
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return UpdateDownloadResult.failure(
            UpdateDownloadFailure.network,
            '下载超时',
          );
        case DioExceptionType.connectionError:
          return UpdateDownloadResult.failure(
            UpdateDownloadFailure.network,
            '连不上：${error.message ?? error.error}',
          );
        default:
          return UpdateDownloadResult.failure(
            UpdateDownloadFailure.write,
            '下载失败：${error.message ?? error.error}',
          );
      }
    } on Object catch (error) {
      return UpdateDownloadResult.failure(
        UpdateDownloadFailure.write,
        '下载失败：$error',
      );
    }

    if (!verifySha256File(file, asset.digest)) {
      _discard(file);
      return UpdateDownloadResult.failure(
        UpdateDownloadFailure.checksum,
        '下载文件校验失败',
      );
    }
    return UpdateDownloadResult.success(file);
  }
}

void _discard(File file) {
  try {
    if (file.existsSync()) file.deleteSync();
  } catch (_) {
    // Best effort: a leftover temp file is harmless, it is never installed.
  }
}
