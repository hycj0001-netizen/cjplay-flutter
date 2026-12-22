// The update dialog's in-app flow: progress, cancel, terminal messages and
// the browser fallback. Uses an injected ReleaseInstaller so no test touches
// the network, a real installer or exit(0).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/core/platform_info.dart';
import 'package:lai_cui_ba/services/app_update.dart';
import 'package:lai_cui_ba/services/release_installer.dart';
import 'package:lai_cui_ba/services/update_downloader.dart';
import 'package:lai_cui_ba/ui/widgets/update_dialog.dart';

void main() {
  const release = AppRelease(
    tag: 'v9.9.9',
    notes: '## 9.9.9\n- 一个新功能',
    pageUrl: 'https://example.com/release',
    assets: [
      'https://github.com/o/r/releases/download/v9.9.9/LaiCuiBa-9.9.9-windows-x64.zip',
    ],
    assetDetails: [
      ReleaseAsset(
        name: 'LaiCuiBa-9.9.9-windows-x64.zip',
        url:
            'https://github.com/o/r/releases/download/v9.9.9/LaiCuiBa-9.9.9-windows-x64.zip',
        digest: 'sha256:abc',
        size: 10,
      ),
      ReleaseAsset(
        name: 'LaiCuiBa-9.9.9-android-arm64-v8a.apk',
        url:
            'https://github.com/o/r/releases/download/v9.9.9/LaiCuiBa-9.9.9-android-arm64-v8a.apk',
        digest: 'sha256:def',
        size: 10,
      ),
    ],
  );
  const result = UpdateCheckResult.available(release);

  group('downloadHintFor', () {
    test('Windows promises automatic restart, Android the system installer', () {
      final windows = downloadHintFor(LcbPlatform.windows);
      final android = downloadHintFor(LcbPlatform.android);
      expect(windows, contains('重启应用'));
      expect(android, contains('系统安装器'));
      // Both still explain the copy-link fallback.
      expect(windows, contains('复制官方下载地址'));
      expect(android, contains('复制官方下载地址'));
    });

    test('unsupported platforms still describe the browser download', () {
      for (final platform in [
        LcbPlatform.macos,
        LcbPlatform.linux,
        LcbPlatform.ios,
        LcbPlatform.web,
      ]) {
        expect(downloadHintFor(platform), contains('浏览器'));
        expect(downloadHintFor(platform), isNot(contains('重启应用')));
      }
    });
  });

  /// Drives the dialog with a scripted installer outcome. The script receives
  /// the progress callback and the cancel-check seam exactly as production
  /// does, so the test exercises the real wiring.
  Future<_FakeInstaller> openDialog(
    WidgetTester tester, {
    required Future<ReleaseInstallOutcome> Function(
      void Function(UpdateDownloadProgress)?,
      bool Function()?,
    ) onInstall,
    Future<void> Function()? onDesktopRestart,
    Future<bool> Function()? onOpenSettings,
    Future<ReleaseInstallOutcome> Function()? onRetry,
    bool reused = false,
    LcbPlatform platform = LcbPlatform.windows,
    Size size = const Size(1100, 720),
  }) async {
    debugPlatformOverride = platform;
    addTearDown(() => debugPlatformOverride = null);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final installer = _FakeInstaller(
      onInstall,
      onOpenSettings: onOpenSettings,
      onRetry: onRetry,
      reused: reused,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showUpdateDialog(
              context,
              result,
              skippedVersion: '',
              onSkip: (_) async {},
              installer: installer,
              onDesktopRestart: onDesktopRestart ?? () async {},
            ),
            child: const Text('打开版本弹框'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开版本弹框'));
    await tester.pumpAndSettle();
    return installer;
  }

  testWidgets('Windows download shows progress then restart message',
      (tester) async {
    var restarted = false;
    await openDialog(
      tester,
      onDesktopRestart: () async {
        restarted = true;
      },
      onInstall: (progress, cancelled) async {
        progress?.call(const UpdateDownloadProgress(5, 10));
        await Future<void>.delayed(Duration.zero);
        return ReleaseInstallOutcome.restarting;
      },
    );

    expect(find.text('下载更新'), findsOneWidget);
    await tester.tap(find.text('下载更新'));
    await tester.pump();
    expect(find.text('正在下载更新…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('下载完成，即将重启完成更新'), findsOneWidget);
    expect(restarted, isTrue, reason: '桌面下载完成后必须触发重启回调');
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancel returns to idle instead of closing the dialog',
      (tester) async {
    var cancelSeen = false;
    await openDialog(
      tester,
      onInstall: (progress, cancelled) async {
        await Future<void>.delayed(Duration.zero);
        cancelSeen = cancelled?.call() ?? false;
        return ReleaseInstallOutcome.cancelled;
      },
    );

    await tester.tap(find.text('下载更新'));
    await tester.pump();
    expect(find.text('取消'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('下载更新'), findsOneWidget,
        reason: '取消后应回到可重试的空闲动作，而不是关掉弹框');
    expect(cancelSeen, isTrue, reason: '取消按钮必须翻转 downloader 轮询的标志');
  });

  testWidgets('Android success shows the installer message', (tester) async {
    await openDialog(
      tester,
      platform: LcbPlatform.android,
      onInstall: (progress, cancelled) async =>
          ReleaseInstallOutcome.installerOpened,
    );

    await tester.tap(find.text('下载更新'));
    await tester.pumpAndSettle();
    expect(find.text('已打开安装器，请按提示完成安装'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cached install says so in the terminal status', (tester) async {
    await openDialog(
      tester,
      platform: LcbPlatform.android,
      reused: true,
      onInstall: (progress, cancelled) async {
        // A cache hit reports completion immediately, no chunk-by-chunk ticks.
        progress?.call(const UpdateDownloadProgress(10, 10));
        await Future<void>.delayed(Duration.zero);
        return ReleaseInstallOutcome.installerOpened;
      },
    );

    await tester.tap(find.text('下载更新'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('已有安装包，已打开安装器'),
      findsOneWidget,
      reason: '跳转安装器后要说明用了本地包，而不是让用户以为没下载',
    );
    expect(find.text('已打开安装器，请按提示完成安装'), findsNothing);
  });

  testWidgets('need-consent opens system settings and offers 继续安装',
      (tester) async {
    var settingsOpened = 0;
    var retries = 0;
    await openDialog(
      tester,
      size: const Size(375, 812),
      platform: LcbPlatform.android,
      onInstall: (progress, cancelled) async =>
          ReleaseInstallOutcome.needConsent,
      onOpenSettings: () async {
        settingsOpened++;
        return true;
      },
      onRetry: () async {
        retries++;
        return ReleaseInstallOutcome.installerOpened;
      },
    );

    await tester.tap(find.text('下载更新'));
    await tester.pumpAndSettle();
    expect(settingsOpened, 1, reason: '不能只给提示，必须真跳系统设置页');
    expect(find.textContaining('未知应用'), findsOneWidget);
    expect(find.text('继续安装'), findsOneWidget);

    await tester.tap(find.text('继续安装'));
    await tester.pumpAndSettle();
    expect(retries, 1, reason: '授权返回后应复用已下载的包继续安装');
    expect(find.textContaining('已打开安装器'), findsOneWidget);
  });

  testWidgets('compact done status sits above the buttons, not beside them',
      (tester) async {
    await openDialog(
      tester,
      size: const Size(375, 812),
      platform: LcbPlatform.android,
      onInstall: (progress, cancelled) async =>
          ReleaseInstallOutcome.needConsent,
      onOpenSettings: () async => true,
    );

    await tester.tap(find.text('下载更新'));
    await tester.pumpAndSettle();

    final status = find.textContaining('未知应用');
    expect(status, findsOneWidget);
    final statusRect = tester.getRect(status);
    final closeRect = tester.getRect(find.text('关闭'));
    expect(
      statusRect.bottom,
      lessThanOrEqualTo(closeRect.top),
      reason: '手机端状态文案必须独占一行，不能和按钮挤在同一行',
    );
  });

  testWidgets('failure keeps the copy-link fallback', (tester) async {
    await openDialog(
      tester,
      onInstall: (progress, cancelled) async => ReleaseInstallOutcome.failed,
    );

    await tester.tap(find.text('下载更新'));
    await tester.pumpAndSettle();
    expect(find.textContaining('更新失败'), findsOneWidget);
    expect(find.text('复制官方下载地址'), findsOneWidget,
        reason: '失败时必须保留手动下载兜底');
  });

  testWidgets('unsupported platform keeps the browser fallback', (tester) async {
    var installed = false;
    await openDialog(
      tester,
      platform: LcbPlatform.macos,
      onInstall: (progress, cancelled) async {
        installed = true;
        return ReleaseInstallOutcome.unsupported;
      },
    );

    // macOS has no matching asset, so the button is 查看下载, which opens the
    // browser instead of invoking the installer.
    expect(find.text('查看下载'), findsOneWidget);
    expect(installed, isFalse);
  });

  testWidgets('assetDetails feed the in-app flow, not the legacy URL list',
      (tester) async {
    var sawAsset = false;
    await openDialog(
      tester,
      platform: LcbPlatform.windows,
      onInstall: (progress, cancelled) async {
        sawAsset = true;
        return ReleaseInstallOutcome.cancelled;
      },
    );
    expect(find.text('下载更新'), findsOneWidget);
    await tester.tap(find.text('下载更新'));
    await tester.pumpAndSettle();
    expect(sawAsset, isTrue, reason: '带 assetDetails 的版本必须走应用内下载');
  });
}

/// Minimal installer stub: records the scripted outcome and never touches I/O.
class _FakeInstaller extends ReleaseInstaller {
  _FakeInstaller(
    this._script, {
    this.onOpenSettings,
    this.onRetry,
    this.reused = false,
  }) : super(platform: LcbPlatform.windows, tempDir: '');

  final Future<ReleaseInstallOutcome> Function(
    void Function(UpdateDownloadProgress)?,
    bool Function()?,
  ) _script;
  final Future<bool> Function()? onOpenSettings;
  final Future<ReleaseInstallOutcome> Function()? onRetry;
  final bool reused;

  @override
  Future<bool> openInstallPermissionSettings() =>
      onOpenSettings?.call() ?? super.openInstallPermissionSettings();

  @override
  Future<ReleaseInstallOutcome> retryInstall() =>
      onRetry?.call() ?? super.retryInstall();

  @override
  Future<ReleaseInstallOutcome> install(
    ReleaseAsset asset, {
    void Function(UpdateDownloadProgress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    lastDownloadReused = reused;
    return _script(onProgress, isCancelled);
  }
}
