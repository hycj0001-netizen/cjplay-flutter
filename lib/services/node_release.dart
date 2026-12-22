import 'dart:io';

import 'package:path/path.dart' as p;

import 'github_mirrors.dart';
import 'network_settings.dart';
import 'node_channel.dart';

/// One-click install of the Node runtime used by 猫源.
///
/// The APK intentionally ships no libnode.so (mirroring the original); this
/// downloads the OFFICIAL nodejs-mobile v18.20.4 Android release zip through
/// an HTTP proxy prefix, then hands the file to [NodeChannel.install], which
/// extracts the entry for this device's ABI and verifies its SHA256 against
/// the two hashes pinned from the original APK. This class never accepts a
/// download on faith: the native layer is the single source of truth, so a
/// proxy that returns an error page or a tampered zip fails the hash check.
///
/// Kept separate from [NodeChannel] so the URL/proxy list and download logic
/// are pure Dart and testable on the desktop without a MethodChannel.
class NodeRelease {
  NodeRelease({
    HttpClient? client,
    List<String>? urls,
    required this.install,
    this.controller,
    this.onProgress,
    this.onInstalling,
  })  : _urls = urls ?? NodeRelease.urls(),
      _client =
          client ??
          NetworkSettings.createHttpClient(
            connectionTimeout: const Duration(seconds: 20),
          );

  static const version = '18.20.4';
  static const asset = 'nodejs-mobile-v18.20.4-android.zip';
  static const upstream =
      'https://github.com/nodejs-mobile/nodejs-mobile/releases/download/'
      'v$version/$asset';

  /// Candidate download URLs, most likely to work in mainland China first.
  ///
  /// Mirrors are centralised in [GitHubMirrors]; both prefixes were verified
  /// on 2026-11-29 to serve the exact same 54.63 MB zip whose libnode.so hashes
  /// match [NodeRuntime]'s pinned values. No fake/mirror-only hosts are used.
  static List<String> urls() => GitHubMirrors.downloadUrls(upstream);

  final HttpClient _client;
  final List<String> _urls;

  /// Callback that receives a downloaded zip path and returns the resulting
  /// state. In production this is [NodeChannel.install]; tests inject a fake
  /// so no native host is needed.
  final Future<NodeState> Function(String path) install;

  /// User-initiated cancellation. Checked between streamed chunks so a tap on
  /// 取消下载 stops the 55 MB transfer instead of leaving the UI frozen.
  final NodeDownloadController? controller;

  /// Receives bytes written so far and the server-reported total (null when
  /// the proxy omits Content-Length). Called at the start and after each
  /// chunk; the final call reports a completed transfer at 100%.
  final void Function(int received, int? total)? onProgress;

  /// Called once the zip is complete, just before native verification starts.
  /// The UI switches from a cancellable progress row to 安装中 here.
  final Future<void> Function()? onInstalling;

  /// Downloads the release zip and installs it. Returns the new state from
  /// [install]. Throws [NodeReleaseException] with the last real error if no
  /// candidate succeeds.
  Future<NodeState> downloadAndInstall({required String targetDir}) async {
    final dir = Directory(targetDir);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final target = File(p.join(dir.path, asset));

    Object? lastError;
    for (final url in _urls) {
      try {
        if (target.existsSync()) target.deleteSync();
        await _download(url, target);
        // A cancel that lands between the last chunk and the handoff still
        // wins: never start native verification after the user gave up.
        if (controller?.cancelled == true) throw const NodeDownloadCancelled();
        if (onInstalling != null) await onInstalling!();
        // Hand off to native: it extracts <abi>/libnode.so and checks SHA256.
        // A verify failure is a real error and must not be retried on another
        // proxy (that would hide a tampered/broken package).
        return await install(target.path);
      } on NodeDownloadCancelled {
        if (target.existsSync()) target.deleteSync();
        rethrow;
      } on NodeChannelException {
        rethrow;
      } on Object catch (e) {
        lastError = e;
        if (target.existsSync()) target.deleteSync();
      }
    }
    throw NodeReleaseException(
      lastError == null ? '下载失败：没有可用的下载地址' : '下载失败：$lastError',
    );
  }

  Future<void> _download(String url, File target) async {
    final uri = Uri.parse(url);
    final request = await _client
        .getUrl(uri)
        .timeout(const Duration(seconds: 30));
    request.headers.set(
      HttpHeaders.userAgentHeader,
      NetworkSettings.userAgent('LaiCuiBa/1.0'),
    );
    final response = await request.close().timeout(const Duration(seconds: 60));
    if (response.statusCode != HttpStatus.ok) {
      response.drain();
      throw 'HTTP ${response.statusCode}';
    }
    // Stream to disk: the zip is ~55 MB and must never be held in memory.
    // `pipe` has no progress hook, so drain chunks manually and report after
    // each write. Cancellation is checked here, between chunks.
    final declaredTotal = response.contentLength;
    var received = 0;
    onProgress?.call(0, declaredTotal > 0 ? declaredTotal : null);
    final sink = target.openWrite();
    try {
      await for (final chunk in response) {
        if (controller?.cancelled == true) {
          throw const NodeDownloadCancelled();
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(
          received,
          declaredTotal > 0 ? declaredTotal : null,
        );
      }
    } finally {
      await sink.close();
    }
    if (controller?.cancelled == true) throw const NodeDownloadCancelled();
    // Guarantees a 100% tick even when the proxy omitted Content-Length.
    onProgress?.call(received, received);
    if (target.lengthSync() < 1024) {
      throw '下载内容过小，不是有效的安装包';
    }
  }
}

/// Cancellation flag handed to [NodeRelease.downloadAndInstall]. It does not
/// own an isolate: cancellation is observed between streamed HTTP chunks and
/// before native verification, so no zip can be half-installed.
class NodeDownloadController {
  bool _cancelled = false;

  bool get cancelled => _cancelled;

  void cancel() => _cancelled = true;
}

/// Thrown when [NodeDownloadController.cancel] stops an in-flight download.
/// Distinct from failures: the UI restores its idle row without an error.
class NodeDownloadCancelled implements Exception {
  const NodeDownloadCancelled();
}

class NodeReleaseException implements Exception {
  const NodeReleaseException(this.message);

  final String message;

  @override
  String toString() => message;
}
