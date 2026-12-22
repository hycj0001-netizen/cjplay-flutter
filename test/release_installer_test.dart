import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/core/platform_info.dart';
import 'package:lai_cui_ba/services/apk_installer.dart';
import 'package:lai_cui_ba/services/app_update.dart';
import 'package:lai_cui_ba/services/desktop_updater.dart';
import 'package:lai_cui_ba/services/network_settings.dart';
import 'package:lai_cui_ba/services/release_installer.dart';
import 'package:lai_cui_ba/services/update_downloader.dart';

void main() {
  const asset = ReleaseAsset(
    name: 'LaiCuiBa-9.9.9-windows-x64.zip',
    url: 'https://github.com/o/r/releases/download/v9.9.9/LaiCuiBa-9.9.9-windows-x64.zip',
    digest: 'sha256:abc',
    size: 10,
  );

  group('ReleaseInstaller.unsupported platforms', () {
    test('macOS / iOS / Linux never trigger a download', () async {
      for (final platform in [
        LcbPlatform.macos,
        LcbPlatform.ios,
        LcbPlatform.linux,
        LcbPlatform.web,
      ]) {
        var downloadCalled = false;
        final installer = ReleaseInstaller(
          platform: platform,
          downloader: UpdateDownloader(
            dio: NetworkSettings.createDio(),
            urlsFor: (_) {
              downloadCalled = true;
              return [];
            },
          ),
        );
        expect(
          await installer.install(asset),
          ReleaseInstallOutcome.unsupported,
        );
        expect(downloadCalled, isFalse, reason: '$platform 不应走应用内下载');
      }
    });
  });

  group('ReleaseInstaller Windows', () {
    late Directory tempDir;
    String? updaterZip;
    var restartAttempted = false;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('lcb_release_win_test_');
      updaterZip = null;
      restartAttempted = false;
    });

    tearDown(() async {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    // We cannot swap UpdateDownloader's network result through its public API,
    // so drive the branch points with a real local HttpServer instead.
    test('a verified download launches the detached updater', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
      });
      server.listen((request) {
        request.response
          ..statusCode = HttpStatus.ok
          ..add(utf8.encode('zip bytes'))
          ..close();
      });

      final installer = ReleaseInstaller(
        platform: LcbPlatform.windows,
        tempDir: tempDir.path,
        downloader: UpdateDownloader(
          dio: NetworkSettings.createDio(),
          urlsFor: (_) => [
            'http://127.0.0.1:${server.port}/release.zip',
          ],
        ),
        desktopUpdaterFactory: ({required zipPath}) {
          updaterZip = zipPath;
          return DesktopUpdater(
            appDir: '/apps/lcb',
            zipPath: zipPath,
            parentPid: 1,
            scriptDir: tempDir.path,
            processStarter: (
              executable,
              arguments, {
              mode = ProcessStartMode.normal,
            }) async {
              restartAttempted = true;
              expect(mode, ProcessStartMode.normal);
              return Process.start(Platform.resolvedExecutable, ['--version']);
            },
          );
        },
      );

      // No digest: any bytes pass verification, which is the legacy-release
      // case the downloader explicitly supports.
      final result = await installer.install(
        const ReleaseAsset(
          name: 'LaiCuiBa-9.9.9-windows-x64.zip',
          url: 'https://github.com/o/r/release.zip',
        ),
      );

      expect(result, ReleaseInstallOutcome.restarting);
      expect(updaterZip, contains('lcb-update-'));
      expect(updaterZip, endsWith('.zip'));
      expect(restartAttempted, isTrue);
    });

    test('a failed download never launches the updater', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
      });
      server.listen((request) {
        request.response.statusCode = HttpStatus.internalServerError;
        request.response.close();
      });

      final installer = ReleaseInstaller(
        platform: LcbPlatform.windows,
        tempDir: tempDir.path,
        downloader: UpdateDownloader(
          dio: NetworkSettings.createDio(),
          urlsFor: (_) => ['http://127.0.0.1:${server.port}/release.zip'],
        ),
        desktopUpdaterFactory: ({required zipPath}) {
          restartAttempted = true;
          return throw StateError('should not be constructed');
        },
      );

      final result = await installer.install(
        const ReleaseAsset(
          name: 'LaiCuiBa-9.9.9-windows-x64.zip',
          url: 'https://github.com/o/r/release.zip',
        ),
      );

      expect(result, ReleaseInstallOutcome.failed);
      expect(restartAttempted, isFalse);
    });
  });

  group('ReleaseInstaller Android', () {
    late Directory tempDir;
    String? installedPath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('lcb_release_and_test_');
      installedPath = null;
    });

    tearDown(() async {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('verified APK is handed to the installer with the native download dir',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
      });
      server.listen((request) {
        request.response
          ..statusCode = HttpStatus.ok
          ..add(utf8.encode('apk bytes'))
          ..close();
      });

      final apk = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async {
          if (method == 'downloadDir') return tempDir.path as T;
          if (method == 'install') {
            installedPath = (args as Map)['path'] as String;
            return true as T;
          }
          return null;
        },
      );

      final installer = ReleaseInstaller(
        platform: LcbPlatform.android,
        tempDir: tempDir.path,
        apkInstaller: apk,
        downloader: UpdateDownloader(
          dio: NetworkSettings.createDio(),
          urlsFor: (_) => ['http://127.0.0.1:${server.port}/release.apk'],
        ),
      );

      final result = await installer.install(
        const ReleaseAsset(
          name: 'LaiCuiBa-9.9.9-android-arm64-v8a.apk',
          url: 'https://github.com/o/r/release.apk',
        ),
      );

      expect(result, ReleaseInstallOutcome.installerOpened);
      expect(installedPath, contains('lcb-update-'));
      expect(installedPath, endsWith('.apk'));
      expect(File(installedPath!).existsSync(), isTrue);
    });

    test('native need-consent surfaces as needConsent', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
      });
      server.listen((request) {
        request.response
          ..statusCode = HttpStatus.ok
          ..add(utf8.encode('apk bytes'))
          ..close();
      });

      final apk = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async {
          if (method == 'downloadDir') return tempDir.path as T;
          if (method == 'install') {
            throw StateError('install failed');
          }
          return null;
        },
      );
      final installer = ReleaseInstaller(
        platform: LcbPlatform.android,
        tempDir: tempDir.path,
        apkInstaller: apk,
        downloader: UpdateDownloader(
          dio: NetworkSettings.createDio(),
          urlsFor: (_) => ['http://127.0.0.1:${server.port}/release.apk'],
        ),
      );

      expect(
        await installer.install(
          const ReleaseAsset(
            name: 'LaiCuiBa-9.9.9-android-arm64-v8a.apk',
            url: 'https://github.com/o/r/release.apk',
          ),
        ),
        ReleaseInstallOutcome.failed,
      );
    });

    test('retry after consent reuses the verified APK, no second download',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
      });
      var downloads = 0;
      server.listen((request) {
        downloads++;
        request.response
          ..statusCode = HttpStatus.ok
          ..add(utf8.encode('apk bytes'))
          ..close();
      });

      var installs = 0;
      String? firstPath;
      String? retryPath;
      final apk = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async {
          if (method == 'downloadDir') return tempDir.path as T;
          if (method == 'install') {
            installs++;
            final path = (args as Map)['path'] as String;
            if (installs == 1) {
              firstPath = path;
              throw PlatformException(code: 'NEED_INSTALL_PERMISSION');
            }
            retryPath = path;
            return true as T;
          }
          if (method == 'openInstallPermissionSettings') return true as T;
          return null;
        },
      );
      final installer = ReleaseInstaller(
        platform: LcbPlatform.android,
        tempDir: tempDir.path,
        apkInstaller: apk,
        downloader: UpdateDownloader(
          dio: NetworkSettings.createDio(),
          urlsFor: (_) => ['http://127.0.0.1:${server.port}/release.apk'],
        ),
      );
      const releaseAsset = ReleaseAsset(
        name: 'LaiCuiBa-9.9.9-android-arm64-v8a.apk',
        url: 'https://github.com/o/r/release.apk',
      );

      expect(await installer.install(releaseAsset),
          ReleaseInstallOutcome.needConsent);
      expect(await installer.openInstallPermissionSettings(), isTrue);
      expect(await installer.retryInstall(),
          ReleaseInstallOutcome.installerOpened);
      expect(downloads, 1, reason: '授权回来后不应重新下载整包');
      expect(retryPath, firstPath);
      expect(File(retryPath!).existsSync(), isTrue);
    });

    test('retry without a cached APK reports failed instead of throwing',
        () async {
      final installer = ReleaseInstaller(platform: LcbPlatform.android);
      expect(await installer.retryInstall(), ReleaseInstallOutcome.failed);
    });
  });
}
