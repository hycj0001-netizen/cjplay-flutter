import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/cat_panel.dart';

void main() {
  group('catPanelUri', () {
    test('running source maps to the loopback /website panel', () {
      expect(
        catPanelUri(2333).toString(),
        'http://127.0.0.1:2333/website',
      );
    });

    test('missing or invalid port never produces a blank page URL', () {
      for (final port in <int?>[null, 0, -1, 65536]) {
        expect(catPanelUri(port), isNull, reason: 'port=$port');
      }
    });
  });

  group('resolveCatPanelTarget', () {
    test('reuses an already running panel without booting the source', () async {
      var booted = 0;
      final target = await resolveCatPanelTarget(
        sourcePort: () => 41234,
        sourceId: null,
        subscriptionUrl: null,
        ensureLoaded: (_, __) async {
          booted++;
          return true;
        },
      );

      expect(target.ok, isTrue);
      expect(target.uri.toString(), 'http://127.0.0.1:41234/website');
      expect(booted, 0);
    });

    test('boots the current subscription once when no panel is running', () async {
      var port = 0;
      final calls = <(String, String)>[];
      final target = await resolveCatPanelTarget(
        sourcePort: () => port == 0 ? null : port,
        sourceId: 'douer',
        subscriptionUrl: 'https://example.com/douer/index.js.md5',
        ensureLoaded: (id, url) async {
          calls.add((id, url));
          port = 45678;
          return true;
        },
      );

      expect(target.ok, isTrue);
      expect(target.uri.toString(), 'http://127.0.0.1:45678/website');
      expect(calls, hasLength(1));
      expect(calls.single.$1, 'douer');
      expect(calls.single.$2, 'https://example.com/douer/index.js.md5');
    });

    test('a running panel for another source is not reused', () async {
      var port = 41234;
      var loaded = 'old-source';
      final target = await resolveCatPanelTarget(
        sourcePort: () => port,
        loadedId: () => loaded,
        sourceId: 'new-source',
        subscriptionUrl: 'https://example.com/new/index.js.md5',
        ensureLoaded: (id, url) async {
          loaded = id;
          port = 45678;
          return true;
        },
      );

      expect(target.uri.toString(), 'http://127.0.0.1:45678/website');
      expect(loaded, 'new-source');
    });

    test('a running panel for the picked source is reused', () async {
      var booted = 0;
      final target = await resolveCatPanelTarget(
        sourcePort: () => 41234,
        loadedId: () => 'douer',
        sourceId: 'douer',
        subscriptionUrl: 'https://example.com/douer/index.js.md5',
        ensureLoaded: (_, __) async {
          booted++;
          return true;
        },
      );

      expect(target.uri.toString(), 'http://127.0.0.1:41234/website');
      expect(booted, 0);
    });

    test('no source and no running panel gives an honest reason', () async {
      var booted = false;
      final target = await resolveCatPanelTarget(
        sourcePort: () => null,
        sourceId: null,
        subscriptionUrl: null,
        ensureLoaded: (_, __) async {
          booted = true;
          return true;
        },
      );

      expect(target.ok, isFalse);
      expect(target.reason, contains('没有已加载的猫源'));
      expect(booted, isFalse);
    });

    test('failed boot surfaces the real failure instead of a blank page', () async {
      final target = await resolveCatPanelTarget(
        sourcePort: () => null,
        sourceId: 'douer',
        subscriptionUrl: 'https://example.com/douer/index.js.md5',
        ensureLoaded: (_, __) async => false,
        failureMessage: () => '猫源启动失败，请检查网络后重试',
      );

      expect(target.ok, isFalse);
      expect(target.uri, isNull);
      expect(target.reason, '猫源启动失败，请检查网络后重试');
    });
  });
}
