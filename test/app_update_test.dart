import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/core/build_channel.dart';
import 'package:lai_cui_ba/services/app_update.dart';
import 'package:lai_cui_ba/services/network_settings.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/ui/widgets/update_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/shell_bottom_nav.dart';

void main() {
  group('compareAppVersion', () {
    test('compares dotted numeric versions and ignores a leading v', () {
      expect(compareAppVersion('0.1.9', '0.1.8'), 1);
      expect(compareAppVersion('v0.1.9', '0.1.9'), 0);
      expect(compareAppVersion('0.1.9', '0.2.0'), -1);
      expect(compareAppVersion('1.0', '1.0.0'), 0);
      expect(compareAppVersion('0.10.0', '0.9.9'), 1);
    });

    test('pub_semver orders pre-releases below the stable build', () {
      expect(compareAppVersion('v1.2.0-beta', '1.2.0'), -1);
      expect(compareAppVersion('1.3.0', 'v1.2.9'), 1);
    });
  });

  group('AppUpdateChecker', () {
    test('release endpoints put one proxy before direct GitHub', () {
      final endpoints = AppUpdateChecker(
        channel: LcbBuildChannel.release,
      ).endpoints();
      expect(endpoints, hasLength(2));
      expect(endpoints[0].host, 'gh-proxy.org');
      expect(endpoints[1].host, 'api.github.com');
      expect(endpoints[1].path, endsWith('/releases/latest'));
    });

    test('develop endpoints read the pre-release list instead of latest', () {
      final endpoints = AppUpdateChecker(
        channel: LcbBuildChannel.develop,
      ).endpoints();
      expect(endpoints, hasLength(2));
      expect(endpoints[0].host, 'gh-proxy.org');
      expect(endpoints[1].host, 'api.github.com');
      expect(endpoints[1].path, endsWith('/releases'));
      expect(endpoints[1].queryParameters['per_page'], '100');
    });

    late HttpServer server;
    late Map<String, dynamic> payload;
    late List<Map<String, dynamic>> devPayload;
    late int status;

    setUp(() async {
      status = 200;
      devPayload = [
        {
          'tag_name': 'v0.5.6-dev.1',
          'prerelease': true,
          'draft': false,
          'body': '第一个内测版',
          'html_url': 'https://github.com/zhujinrun/LaiCuiBa/releases/tag/v0.5.6-dev.1',
          'assets': [],
        },
        {
          'tag_name': 'v0.5.6-dev.2',
          'prerelease': true,
          'draft': false,
          'body': '第二个内测版',
          'html_url': 'https://github.com/zhujinrun/LaiCuiBa/releases/tag/v0.5.6-dev.2',
          'assets': [
            {
              'name': 'LaiCuiBa-0.5.6-dev.2-windows-x64.zip',
              'browser_download_url': 'https://example.test/dev-win.zip',
            },
          ],
        },
        // Higher stable release and non-prerelease/malformed entries must not
        // leak into the develop channel.
        {
          'tag_name': 'v0.5.7',
          'prerelease': false,
          'draft': false,
          'body': '正式版',
          'html_url': 'https://github.com/zhujinrun/LaiCuiBa/releases/tag/v0.5.7',
          'assets': [],
        },
        {
          'tag_name': 'v0.5.6-dev.9',
          'prerelease': false,
          'draft': false,
          'body': '不是预发布',
          'html_url': 'https://example.test/dev9',
          'assets': [],
        },
        {
          'tag_name': 'v0.5.6-dev.99',
          'prerelease': true,
          'draft': true,
          'body': '草稿',
          'html_url': 'https://example.test/dev99',
          'assets': [],
        },
      ];
      payload = {
        'tag_name': 'v9.9.9',
        'body': '## 9.9.9\n- 一个新功能',
        'html_url': 'https://github.com/zhujinrun/LaiCuiBa/releases/tag/v9.9.9',
        'assets': [
          {
            'name': 'LaiCuiBa-9.9.9-windows-x64.zip',
            'browser_download_url': 'https://example.test/win.zip',
          },
          {
            'name': 'LaiCuiBa-9.9.9-android-arm64-v8a.apk',
            'browser_download_url': 'https://example.test/arm64.apk',
          },
        ],
      };
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (request.uri.path == '/bad') {
          request.response
            ..statusCode = 200
            ..headers.contentType = ContentType.text
            ..write('not json')
            ..close();
          return;
        }
        final body = request.uri.path == '/dev' ? devPayload : payload;
        request.response
          ..statusCode = request.uri.path == '/first' ? 500 : status
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(body))
          ..close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
    });

    AppUpdateChecker checker() => AppUpdateChecker(
      dio: NetworkSettings.createDio(),
      currentVersion: '0.1.9',
      channel: LcbBuildChannel.release,
      endpointOverride: Uri.parse(
        'http://127.0.0.1:${server.port}/releases/latest',
      ),
    );

    AppUpdateChecker devChecker({String currentVersion = '0.5.6-dev.1'}) =>
        AppUpdateChecker(
          dio: NetworkSettings.createDio(),
          currentVersion: currentVersion,
          channel: LcbBuildChannel.develop,
          endpointOverride: Uri.parse('http://127.0.0.1:${server.port}/dev'),
        );

    test('parses a newer release from real HTTP JSON', () async {
      final result = await checker().check();
      expect(result.ok, isTrue);
      expect(result.hasUpdate, isTrue);
      expect(result.release!.version, '9.9.9');
      expect(result.release!.notes, contains('一个新功能'));
      expect(result.release!.assets, hasLength(2));
      expect(result.release!.assets.first, 'https://example.test/win.zip');
    });

    test('a same-version release is reported up to date', () async {
      payload['tag_name'] = 'v0.1.9';
      final result = await checker().check();
      expect(result.ok, isTrue);
      expect(result.hasUpdate, isFalse);
      expect(result.release!.version, '0.1.9');
    });

    test('an older release is not an update', () async {
      payload['tag_name'] = 'v0.1.8';
      final result = await checker().check();
      expect(result.hasUpdate, isFalse);
    });

    test('HTTP failure comes back as an error, never throws', () async {
      status = 500;
      final result = await checker().check();
      expect(result.ok, isFalse);
      expect(result.error, contains('HTTP 500'));
    });

    test('malformed JSON and unreachable host come back as errors', () async {
      final bad = await AppUpdateChecker(
        dio: NetworkSettings.createDio(),
        endpointOverride: Uri.parse('http://127.0.0.1:${server.port}/bad'),
      ).check();
      expect(bad.ok, isFalse);
      expect(bad.error, contains('检查失败'));

      final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close();
      final unreachable = await AppUpdateChecker(
        dio: NetworkSettings.createDio(),
        endpointOverride: Uri.parse('http://127.0.0.1:$port/unreachable'),
        timeout: const Duration(seconds: 1),
      ).check();
      expect(unreachable.ok, isFalse);
      expect(unreachable.error, isNotNull);
    });

    test('falls back to the next endpoint when the proxy is blocked', () async {
      final result = await AppUpdateChecker(
        dio: NetworkSettings.createDio(),
        currentVersion: '0.1.9',
        endpoints: [
          Uri.parse('http://127.0.0.1:${server.port}/first'),
          Uri.parse('http://127.0.0.1:${server.port}/second'),
        ],
      ).check();
      expect(result.ok, isTrue, reason: '代理 500 后必须继续试直连');
      expect(result.hasUpdate, isTrue);
      expect(result.release!.version, '9.9.9');
    });

    test('reports failure only when every endpoint fails', () async {
      final result = await AppUpdateChecker(
        dio: NetworkSettings.createDio(),
        currentVersion: '0.1.9',
        endpoints: [
          Uri.parse('http://127.0.0.1:${server.port}/first'),
          Uri.parse('http://127.0.0.1:${server.port}/first'),
        ],
      ).check();
      expect(result.ok, isFalse);
      expect(result.error, contains('HTTP 500'));
    });

    test('develop channel picks the newest pre-release and reports it', () async {
      final result = await devChecker().check();
      expect(result.ok, isTrue);
      expect(result.hasUpdate, isTrue);
      expect(result.release!.version, '0.5.6-dev.2');
      expect(result.release!.notes, contains('第二个内测版'));
      expect(result.release!.assets.single, 'https://example.test/dev-win.zip');
    });

    test('develop channel treats the installed pre-release as up to date', () async {
      final result = await devChecker(currentVersion: '0.5.6-dev.2').check();
      expect(result.ok, isTrue);
      expect(result.hasUpdate, isFalse);
      expect(result.release!.version, '0.5.6-dev.2');
    });

    test('develop channel never treats a stable release as an update', () async {
      final result = await devChecker(currentVersion: '0.5.6-dev.2').check();
      expect(result.release!.version, isNot('0.5.7'));
      final official = await devChecker(currentVersion: '0.5.6').check();
      expect(official.hasUpdate, isFalse);
    });

    test('develop channel fails clearly when no pre-release exists', () async {
      devPayload = [];
      final result = await devChecker().check();
      expect(result.ok, isFalse);
      expect(result.error, contains('还没有内测版本'));
    });
  });

  group('pickReleaseAsset', () {
    // Mirrors the real CI asset order and versioned file names: APKs first,
    // Windows zip last. The version must not affect platform matching.
    const assets = [
      'https://github.com/o/r/releases/download/v0.1.9/LaiCuiBa-0.1.9-android-arm64-v8a.apk',
      'https://github.com/o/r/releases/download/v0.1.9/LaiCuiBa-0.1.9-android-armeabi-v7a.apk',
      'https://github.com/o/r/releases/download/v0.1.9/LaiCuiBa-0.1.9-windows-x64.zip',
    ];

    test('a different version in the file name still matches the platform', () {
      const next = [
        'https://github.com/o/r/releases/download/v0.2.0/LaiCuiBa-0.2.0-android-arm64-v8a.apk',
        'https://github.com/o/r/releases/download/v0.2.0/LaiCuiBa-0.2.0-windows-x64.zip',
      ];
      expect(
        pickReleaseAsset(next, isAndroid: false, isWindows: true),
        next[1],
      );
      expect(
        pickReleaseAsset(next, isAndroid: true, isWindows: false),
        next[0],
      );
    });

    test('older unversioned releases still match', () {
      const legacy = [
        'https://github.com/o/r/releases/download/v0.1.0/LaiCuiBa-android-arm64-v8a.apk',
        'https://github.com/o/r/releases/download/v0.1.0/LaiCuiBa-windows-x64.zip',
      ];
      expect(
        pickReleaseAsset(legacy, isAndroid: false, isWindows: true),
        legacy[1],
      );
    });

    test('Windows never gets the first asset (an APK)', () {
      final picked = pickReleaseAsset(
        assets,
        isAndroid: false,
        isWindows: true,
      );
      expect(picked, contains('windows-x64.zip'));
      expect(picked, isNot(contains('.apk')));
    });

    test('Android prefers arm64 and falls back to armv7', () {
      expect(
        pickReleaseAsset(assets, isAndroid: true, isWindows: false),
        contains('arm64-v8a.apk'),
      );
      expect(
        pickReleaseAsset([assets[1], assets[2]],
            isAndroid: true, isWindows: false),
        contains('armeabi-v7a.apk'),
      );
    });

    test('no matching build returns null and other platforms are not guessed', () {
      expect(
        pickReleaseAsset(assets, isAndroid: false, isWindows: false),
        isNull,
      );
      expect(
        pickReleaseAsset(const ['https://x/something.dmg'],
            isAndroid: false, isWindows: true),
        isNull,
      );
    });

    test('asset order does not matter', () {
      final reversed = assets.reversed.toList();
      expect(
        pickReleaseAsset(reversed, isAndroid: false, isWindows: true),
        contains('windows-x64.zip'),
      );
    });

    test('pickReleaseAssetDetail keeps digest and size with the picked URL', () {
      final details = [
        ReleaseAsset(
          name: 'arm64.apk',
          url: assets[0],
          digest: 'sha256:arm',
          size: 1,
        ),
        ReleaseAsset(
          name: 'windows.zip',
          url: assets[2],
          digest: 'sha256:win',
          size: 2,
        ),
      ];
      final win = pickReleaseAssetDetail(
        details,
        isAndroid: false,
        isWindows: true,
      );
      expect(win?.url, assets[2]);
      expect(win?.digest, 'sha256:win');
      expect(win?.sha256, isNotNull);
      expect(win?.size, 2);
      expect(
        pickReleaseAssetDetail(details, isAndroid: true, isWindows: false)
            ?.digest,
        'sha256:arm',
      );
      expect(
        pickReleaseAssetDetail(details, isAndroid: false, isWindows: false),
        isNull,
      );
    });
  });

  group('AppSettings update fields', () {
    test('persist and toggle through copyWith', () {
      const settings = AppSettings();
      expect(settings.autoCheckUpdate, isTrue);
      expect(settings.skippedUpdateVersion, '');

      final next = settings.copyWith(
        autoCheckUpdate: false,
        skippedUpdateVersion: '0.2.0',
      );
      expect(next.autoCheckUpdate, isFalse);
      expect(next.skippedUpdateVersion, '0.2.0');

      final roundTrip = AppSettings.fromJson(next.toJson());
      expect(roundTrip.autoCheckUpdate, isFalse);
      expect(roundTrip.skippedUpdateVersion, '0.2.0');
      // Original settings are unchanged.
      expect(settings.autoCheckUpdate, isTrue);
    });
  });

  group('update dialog width follows the site picker', () {
    test('phone widths get the full-width dialog with stacked actions', () {
      // A 375px phone viewport is compact, so the update dialog uses the
      // same 12px gutters and double.maxFinite content as the site picker.
      expect(updateDialogIsCompact(375), isTrue);
      expect(updateDialogIsCompact(375), shellUsesBottomNav(375));
      expect(updateDialogIsCompact(599), isTrue);
    });

    test('desktop widths keep the fixed 591px card and original row', () {
      expect(updateDialogIsCompact(600), isFalse);
      expect(updateDialogIsCompact(1920), isFalse);
    });
  });

}
