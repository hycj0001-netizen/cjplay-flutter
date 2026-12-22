import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/short_drama_preload.dart';

void main() {
  late Directory scratch;
  HttpServer? server;
  late String base;
  var hits = 0;
  late List<int> bodyBytes;
  var failWithStatus = false;

  setUp(() async {
    scratch = await Directory.systemTemp.createTemp('lcb-preload-');
    ShortDramaPreloader.testDirectory = scratch;
    hits = 0;
    bodyBytes = <int>[1, 2, 3, 4, 5];
    failWithStatus = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server!.port}';
    server!.listen((request) {
      hits++;
      request.response
        ..statusCode = failWithStatus ? HttpStatus.internalServerError : HttpStatus.ok
        ..headers.contentType = ContentType.parse('video/mp4')
        ..add(bodyBytes);
      request.response.close();
    });
  });

  tearDown(() async {
    ShortDramaPreloader.testDirectory = null;
    await server?.close(force: true);
    server = null;
    if (scratch.existsSync()) scratch.deleteSync(recursive: true);
  });

  test('only short episodes with a real duration qualify', () {
    const max = Duration(minutes: 5);
    expect(
      ShortDramaPreloader.shouldPreload(
        enabled: false,
        current: const Duration(minutes: 2),
        max: max,
      ),
      isFalse,
    );
    expect(
      ShortDramaPreloader.shouldPreload(
        enabled: true,
        current: Duration.zero,
        max: max,
      ),
      isFalse,
    );
    expect(
      ShortDramaPreloader.shouldPreload(
        enabled: true,
        current: const Duration(minutes: 6),
        max: max,
      ),
      isFalse,
    );
    expect(
      ShortDramaPreloader.shouldPreload(
        enabled: true,
        current: const Duration(minutes: 4, seconds: 59),
        max: max,
      ),
      isTrue,
    );
  });

  test(
    'a direct video is downloaded once, played from disk and cleared',
    () async {
      final preloader = ShortDramaPreloader();
      const current = Duration(minutes: 3);
      const max = Duration(minutes: 5);
      final url = '$base/ep02.mp4';

      expect(preloader.cachedPathFor(url), isNull);
      expect(
        await preloader.preload(
          url,
          currentDuration: current,
          maxDuration: max,
        ),
        isTrue,
      );
      final cached = preloader.cachedPathFor(url);
      expect(cached, isNotNull);
      expect(File(cached!).readAsBytesSync(), <int>[1, 2, 3, 4, 5]);

      // A second episode change must reuse the file instead of hitting the CDN.
      expect(
        await preloader.preload(
          url,
          currentDuration: current,
          maxDuration: max,
        ),
        isFalse,
      );
      expect(hits, 1);
      expect(preloader.stats().files, 1);
      expect(preloader.stats().bytes, 5);

      expect(await preloader.clear(), 1);
      expect(preloader.stats(), (files: 0, bytes: 0));
      expect(preloader.cachedPathFor(url), isNull);
    },
  );

  test('m3u8 playlists and overlong episodes are never fetched', () async {
    final preloader = ShortDramaPreloader();
    expect(ShortDramaPreloader.isDirectVideo('$base/index.m3u8'), isFalse);
    expect(
      await preloader.preload(
        '$base/index.m3u8',
        currentDuration: const Duration(minutes: 2),
        maxDuration: const Duration(minutes: 5),
      ),
      isFalse,
    );
    expect(
      await preloader.preload(
        '$base/ep02.mp4',
        currentDuration: const Duration(minutes: 8),
        maxDuration: const Duration(minutes: 5),
      ),
      isFalse,
    );
    expect(hits, 0);
  });

  test('preloadDetailed 区分成功、已缓存、不是短剧、超上限与失败', () async {
    final preloader = ShortDramaPreloader();
    const current = Duration(minutes: 3);
    const max = Duration(minutes: 5);
    final url = '$base/ep02.mp4';

    expect(
      await preloader.preloadDetailed(
        url,
        currentDuration: current,
        maxDuration: max,
      ),
      PreloadOutcome.success,
    );
    expect(
      await preloader.preloadDetailed(
        url,
        currentDuration: current,
        maxDuration: max,
      ),
      PreloadOutcome.alreadyCached,
    );
    expect(
      await preloader.preloadDetailed(
        '$base/index.m3u8',
        currentDuration: current,
        maxDuration: max,
      ),
      PreloadOutcome.notDirectVideo,
    );
    expect(
      await preloader.preloadDetailed(
        '$base/ep03.mp4',
        currentDuration: const Duration(minutes: 8),
        maxDuration: max,
      ),
      PreloadOutcome.notDirectVideo,
    );

    // 超过单集字节上限：把上限压到 2 字节，5 字节的响应体必然超限。
    expect(
      await preloader.preloadDetailed(
        '$base/ep05.mp4',
        currentDuration: current,
        maxDuration: max,
        maxBytesOverride: 2,
      ),
      PreloadOutcome.tooLarge,
    );

    // HTTP 失败算网络失败，可重试。
    failWithStatus = true;
    expect(
      await preloader.preloadDetailed(
        '$base/ep04.mp4',
        currentDuration: current,
        maxDuration: max,
      ),
      PreloadOutcome.failed,
    );
  });
}
