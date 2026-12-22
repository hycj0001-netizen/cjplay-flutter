import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/core/platform_info.dart';
import 'package:lai_cui_ba/services/apk_installer.dart';

void main() {
  group('ApkInstaller', () {
    test('maps native success to opened', () async {
      final installer = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async => true as T,
      );
      final result = await installer.install('/data/app/release.apk');
      expect(result.outcome, ApkInstallOutcome.opened);
      expect(result.ok, isTrue);
    });

    test('need-consent error is distinct from a generic failure', () async {
      final installer = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async {
          throw PlatformException(
            code: 'NEED_INSTALL_PERMISSION',
            message: '需要允许安装未知应用',
          );
        },
      );
      final result = await installer.install('/data/app/release.apk');
      expect(result.outcome, ApkInstallOutcome.needConsent);
      expect(result.message, contains('未知应用'));
    });

    test('bad path and unknown errors become failed, never throw', () async {
      final badPath = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async {
          throw PlatformException(code: 'BAD_PATH', message: 'no path');
        },
      );
      expect(
        (await badPath.install('/x.apk')).outcome,
        ApkInstallOutcome.failed,
      );

      final generic = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async {
          throw PlatformException(code: 'INSTALL_FAILED', message: 'boom');
        },
      );
      final result = await generic.install('/x.apk');
      expect(result.outcome, ApkInstallOutcome.failed);
      expect(result.message, 'boom');
    });

    test('a transport error is reported as failed, never throws', () async {
      final installer = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async => throw StateError('channel gone'),
      );
      final result = await installer.install('/x.apk');
      expect(result.outcome, ApkInstallOutcome.failed);
      expect(result.message, contains('channel gone'));
    });

    test('non-Android platforms never touch the channel', () async {
      var called = false;
      final installer = ApkInstaller(
        platform: LcbPlatform.windows,
        invoke: <T>(method, [args]) async {
          called = true;
          return null;
        },
      );
      expect(installer.supported, isFalse);
      expect(
        (await installer.install('/x.apk')).outcome,
        ApkInstallOutcome.unsupported,
      );
      expect(await installer.downloadDir(), isNull);
      expect(await installer.hasInstallPermission(), isFalse);
      expect(await installer.openInstallPermissionSettings(), isFalse);
      expect(called, isFalse);
    });

    test('opens the exact consent settings page and reports a dead intent',
        () async {
      final called = <String>[];
      final installer = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async {
          called.add(method);
          return true as T;
        },
      );
      expect(await installer.hasInstallPermission(), isTrue);
      expect(await installer.openInstallPermissionSettings(), isTrue);
      expect(called, [
        'hasInstallPermission',
        'openInstallPermissionSettings',
      ]);

      final broken = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async => throw StateError('no activity'),
      );
      expect(await broken.hasInstallPermission(), isFalse);
      expect(await broken.openInstallPermissionSettings(), isFalse);
    });

    test('downloadDir returns the native path or null when absent', () async {
      final withPath = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async =>
            '/storage/emulated/0/Android/data/app.laicuiba/files/Download' as T,
      );
      expect(await withPath.downloadDir(), contains('app.laicuiba'));

      final empty = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async => null,
      );
      expect(await empty.downloadDir(), isNull);

      final broken = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async => throw StateError('no channel'),
      );
      expect(await broken.downloadDir(), isNull);
    });

    test('install passes the APK path as a map argument', () async {
      Object? captured;
      final installer = ApkInstaller(
        platform: LcbPlatform.android,
        invoke: <T>(method, [args]) async {
          expect(method, 'install');
          captured = args;
          return true as T;
        },
      );
      await installer.install('/x.apk');
      expect(captured, {'path': '/x.apk'});
    });
  });
}
