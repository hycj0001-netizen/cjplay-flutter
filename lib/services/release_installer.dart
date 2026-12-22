import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/platform_info.dart';
import 'apk_installer.dart';
import 'app_update.dart';
import 'desktop_updater.dart';
import 'update_downloader.dart';

/// Terminal state of an in-app update attempt. The dialog maps each one to a
/// Chinese message; keeping it an enum avoids string sniffing in the UI.
enum ReleaseInstallOutcome {
  /// Desktop updater launched; the main app is about to exit and restart.
  restarting,

  /// Android system installer opened; the user completes the install there.
  installerOpened,

  /// Android needs the one-time 未知应用 permission first.
  needConsent,

  cancelled,
  failed,
  unsupported,
}

/// Coordinates download -> SHA-256 verification -> platform handoff.
///
/// All collaborators are injectable so widget tests can drive the whole flow
/// with a fake downloader and never touch the network, a real installer, or
/// `exit(0)`. Production wiring is done by [ReleaseInstaller.platformDefault].
class ReleaseInstaller {
  ReleaseInstaller({
    required this.platform,
    UpdateDownloader? downloader,
    this._desktopUpdaterFactory,
    ApkInstaller? apkInstaller,
    String? tempDir,
  })  : _downloader = downloader ?? UpdateDownloader(),
        _apkInstaller = apkInstaller ?? ApkInstaller(),
        _tempDir = tempDir ?? Directory.systemTemp.path;

  final LcbPlatform platform;
  final UpdateDownloader _downloader;
  final DesktopUpdater Function({required String zipPath})? _desktopUpdaterFactory;
  final ApkInstaller _apkInstaller;
  final String _tempDir;

  /// The SHA-256-verified APK from the last Android attempt. Kept so granting
  /// the install-consent permission can retry without downloading 60MB again.
  String? _downloadedApkPath;

  /// Whether the last [install] reused an already verified local file instead
  /// of transferring it again. The dialog uses this to explain the missing
  /// download progress so it does not look stuck.
  bool lastDownloadReused = false;

  static const exeName = 'LaiCuiBa.exe';

  /// The install directory of the running app (desktop only). Kept as a
  /// separate seam so tests never resolve the real executable path.
  static String defaultAppDir() => File(Platform.resolvedExecutable).parent.path;

  bool get supportsInAppInstall =>
      platform == LcbPlatform.windows || platform == LcbPlatform.android;

  /// Opens the system page for 安装未知应用 consent. The dialog calls this
  /// as soon as [ReleaseInstallOutcome.needConsent] comes back, so the user
  /// is taken to the toggle instead of being told to find it themselves.
  Future<bool> openInstallPermissionSettings() =>
      _apkInstaller.openInstallPermissionSettings();

  Future<bool> hasInstallPermission() =>
      _apkInstaller.hasInstallPermission();

  /// Retries the already downloaded and verified APK after consent was
  /// granted. Returns failed when there is no cached APK (e.g. after a
  /// restart), in which case the caller should start a fresh [install].
  Future<ReleaseInstallOutcome> retryInstall() async {
    if (platform != LcbPlatform.android) {
      return ReleaseInstallOutcome.unsupported;
    }
    final path = _downloadedApkPath;
    if (path == null) return ReleaseInstallOutcome.failed;
    return _mapApkOutcome(await _apkInstaller.install(path));
  }

  Future<ReleaseInstallOutcome> install(
    ReleaseAsset asset, {
    void Function(UpdateDownloadProgress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    lastDownloadReused = false;
    if (!supportsInAppInstall) {
      return ReleaseInstallOutcome.unsupported;
    }
    if (platform == LcbPlatform.windows) {
      return _installWindows(asset, onProgress: onProgress, isCancelled: isCancelled);
    }
    return _installAndroid(asset, onProgress: onProgress, isCancelled: isCancelled);
  }

  Future<ReleaseInstallOutcome> _installWindows(
    ReleaseAsset asset, {
    void Function(UpdateDownloadProgress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final zipPath = p.join(_tempDir, 'lcb-update-${asset.versionLabel}.zip');
    final downloaded = await _downloader.download(
      asset,
      targetPath: zipPath,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
    lastDownloadReused = downloaded.reused;
    if (downloaded.failure == UpdateDownloadFailure.cancelled) {
      return ReleaseInstallOutcome.cancelled;
    }
    if (!downloaded.ok) return ReleaseInstallOutcome.failed;

    final factory = _desktopUpdaterFactory ??
        ({required zipPath}) => DesktopUpdater(
              appDir: defaultAppDir(),
              zipPath: zipPath,
              exeName: exeName,
            );
    final updater = factory(zipPath: zipPath);
    final launched = await updater.applyAndRestart(
      // The real app closes its window and exits; injectable through the
      // factory so no test ever terminates the test runner.
      onRestart: () async {},
    );
    return launched
        ? ReleaseInstallOutcome.restarting
        : ReleaseInstallOutcome.failed;
  }

  Future<ReleaseInstallOutcome> _installAndroid(
    ReleaseAsset asset, {
    void Function(UpdateDownloadProgress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final downloadDir = await _apkInstaller.downloadDir() ?? _tempDir;
    final apkPath = p.join(downloadDir, 'lcb-update-${asset.versionLabel}.apk');
    final downloaded = await _downloader.download(
      asset,
      targetPath: apkPath,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
    lastDownloadReused = downloaded.reused;
    if (downloaded.failure == UpdateDownloadFailure.cancelled) {
      return ReleaseInstallOutcome.cancelled;
    }
    if (!downloaded.ok) return ReleaseInstallOutcome.failed;

    _downloadedApkPath = apkPath;
    return _mapApkOutcome(await _apkInstaller.install(apkPath));
  }

  ReleaseInstallOutcome _mapApkOutcome(ApkInstallResult installed) {
    switch (installed.outcome) {
      case ApkInstallOutcome.opened:
        return ReleaseInstallOutcome.installerOpened;
      case ApkInstallOutcome.needConsent:
        return ReleaseInstallOutcome.needConsent;
      case ApkInstallOutcome.failed:
      case ApkInstallOutcome.unsupported:
        return ReleaseInstallOutcome.failed;
    }
  }
}

/// Stable, filesystem-safe suffix derived from the asset name/url. Release
/// assets are named `LaiCuiBa-<version>-<platform>.<ext>`; when a test uses a
/// bare URL the digest still gives a unique file name.
extension ReleaseAssetNaming on ReleaseAsset {
  String get versionLabel {
    final name = p.basename(url).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    if (name.isNotEmpty && name.toLowerCase().contains('laicuiba')) return name;
    return 'release$sha256Suffix';
  }

  String get sha256Suffix {
    final hex = sha256;
    if (hex == null || hex.length < 8) return '';
    return '_${hex.substring(0, 8)}';
  }
}
