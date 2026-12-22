import 'package:flutter/services.dart';

import '../core/platform_info.dart';

/// How an APK handoff ended. The native installer owns the actual install UI
/// and its outcome; Dart only knows whether it successfully opened the
/// installer, needs the one-time 未知应用 consent, or failed to trigger it.
enum ApkInstallOutcome {
  opened,
  needConsent,
  failed,
  unsupported,
}

class ApkInstallResult {
  const ApkInstallResult(this.outcome, {this.message});

  final ApkInstallOutcome outcome;
  final String? message;

  bool get ok => outcome == ApkInstallOutcome.opened;
}

/// Dart client for the Android `app.laicuiba/installer` MethodChannel.
///
/// [invoke] is injectable so the mapping from native error codes to outcomes
/// is testable on the desktop; production uses the real platform channel.
/// Non-Android platforms resolve to [ApkInstallOutcome.unsupported] without
/// touching the channel (which would throw MissingPluginException).
class ApkInstaller {
  ApkInstaller({
    Future<T?> Function<T>(String method, [Object? args])? invoke,
    LcbPlatform? platform,
  })  : _invoke = invoke ?? _platformInvoke,
        _platform = platform ?? detectLcbPlatform();

  static const channel = MethodChannel('app.laicuiba/installer');

  final Future<T?> Function<T>(String method, [Object? args]) _invoke;
  final LcbPlatform _platform;

  static Future<T?> _platformInvoke<T>(String method, [Object? args]) =>
      channel.invokeMethod<T>(method, args);

  bool get supported => _platform == LcbPlatform.android;

  /// The app-owned downloads directory reported by native. Returns null when
  /// unsupported or when the channel cannot answer.
  Future<String?> downloadDir() async {
    if (!supported) return null;
    try {
      final value = await _invoke<String>('downloadDir');
      return (value != null && value.isNotEmpty) ? value : null;
    } on Object {
      return null;
    }
  }

  /// Whether the system currently allows this app to install APKs. Pre-O
  /// Android always returns true because there is no per-app consent gate.
  Future<bool> hasInstallPermission() async {
    if (!supported) return false;
    try {
      return await _invoke<bool>('hasInstallPermission') ?? false;
    } on Object {
      return false;
    }
  }

  /// Opens the exact system page where the user can grant 安装未知应用 for
  /// this app. Returns false when the intent cannot be resolved, so the caller
  /// can fall back to a manual instruction instead of a dead button.
  Future<bool> openInstallPermissionSettings() async {
    if (!supported) return false;
    try {
      return await _invoke<bool>('openInstallPermissionSettings') ?? false;
    } on Object {
      return false;
    }
  }

  /// Hands [path] to the system installer. Never throws: every failure maps
  /// to an [ApkInstallOutcome] so the dialog can show a deterministic message.
  Future<ApkInstallResult> install(String path) async {
    if (!supported) {
      return const ApkInstallResult(
        ApkInstallOutcome.unsupported,
        message: '当前平台不支持应用内安装',
      );
    }
    try {
      await _invoke<bool>('install', {'path': path});
      return const ApkInstallResult(ApkInstallOutcome.opened);
    } on PlatformException catch (error) {
      switch (error.code) {
        case 'NEED_INSTALL_PERMISSION':
          return ApkInstallResult(
            ApkInstallOutcome.needConsent,
            message: error.message ?? '需要允许安装未知应用',
          );
        case 'BAD_PATH':
          return const ApkInstallResult(
            ApkInstallOutcome.failed,
            message: '安装包路径无效',
          );
        default:
          return ApkInstallResult(
            ApkInstallOutcome.failed,
            message: error.message ?? '无法打开安装器',
          );
      }
    } on Object catch (error) {
      return ApkInstallResult(
        ApkInstallOutcome.failed,
        message: '$error',
      );
    }
  }
}
