import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/config_fetcher.dart';
import 'package:lai_cui_ba/services/network_settings.dart';

/// The setting is a process-wide snapshot, so these tests exercise the real
/// socket path: a deliberately dead proxy proves the checkbox changes the
/// connection, and a loopback server reads back the exact UA we sent.
void main() {
  HttpServer? server;
  late String base;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server!.port}';
    server!.listen((request) {
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'sites': [
              {
                'key': 'a',
                'name': 'A 站',
                'type': 3,
                'api': 'https://a/api.php',
              },
            ],
          }),
        );
      request.response.close();
    });
  });

  tearDown(() async {
    NetworkSettings.inheritSystemProxy = false;
    NetworkSettings.browserUA = '';
    await server?.close(force: true);
    server = null;
  });

  test('proxy off ignores a dead proxy, proxy on honours it', () async {
    final deadProxy = {'http_proxy': '127.0.0.1:1', 'no_proxy': ''};

    NetworkSettings.inheritSystemProxy = false;
    final direct = NetworkSettings.createHttpClient(
      proxyEnvironment: deadProxy,
    );
    try {
      final response = await direct
          .getUrl(Uri.parse('$base/config.json'))
          .then((request) => request.close());
      expect(response.statusCode, HttpStatus.ok);
      await response.drain<void>();
    } finally {
      direct.close(force: true);
    }

    NetworkSettings.inheritSystemProxy = true;
    final proxied = NetworkSettings.createHttpClient(
      proxyEnvironment: deadProxy,
    );
    try {
      await expectLater(
        proxied
            .getUrl(Uri.parse('$base/config.json'))
            .then((request) => request.close()),
        throwsA(isA<SocketException>()),
      );
    } finally {
      proxied.close(force: true);
    }
  });

  test(
    'custom browser UA replaces the hardcoded one, empty restores it',
    () async {
      final seen = <String?>[];
      await server!.close(force: true);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = 'http://127.0.0.1:${server!.port}';
      server!.listen((request) {
        seen.add(request.headers.value(HttpHeaders.userAgentHeader));
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'sites': [
                {
                  'key': 'a',
                  'name': 'A 站',
                  'type': 3,
                  'api': 'https://a/api.php',
                },
              ],
            }),
          );
        request.response.close();
      });

      NetworkSettings.browserUA = 'LcbUA/9.9';
      expect((await fetchConfig('$base/config.json')).ok, isTrue);
      expect(seen.single, 'LcbUA/9.9');

      seen.clear();
      NetworkSettings.browserUA = '';
      expect((await fetchConfig('$base/config.json')).ok, isTrue);
      // Config subscriptions default to OkHttp's UA: UA-split providers such
      // as 饭太硬 only hand over the real config to an okhttp client.
      expect(seen.single, 'okhttp/3.14.9');
    },
  );
}
