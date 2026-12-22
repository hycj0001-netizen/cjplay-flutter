import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/app_update.dart';
import 'package:lai_cui_ba/services/network_settings.dart';
import 'package:lai_cui_ba/services/update_downloader.dart';

void main() {
  group('normalizeSha256', () {
    test('accepts GitHub sha256 hex, bare hex and base64', () {
      const hex =
          'f42bbb6a0ea841da3c7c2b5fe9d96f07c2b7851b02bf8597e74de82b10e63e8d';
      expect(normalizeSha256('sha256:$hex'), hex);
      expect(normalizeSha256(hex.toUpperCase()), hex);
      final raw = List<int>.generate(32, (index) => index);
      final b64 = base64.encode(raw);
      expect(
        normalizeSha256('sha256:$b64'),
        raw.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
      );
    });

    test('missing digest stays null and garbage never verifies', () {
      expect(normalizeSha256(null), isNull);
      expect(normalizeSha256('  '), isNull);
      expect(normalizeSha256('not-a-digest'), 'not-a-digest');
    });
  });

  group('verifySha256Bytes', () {
    final bytes = utf8.encode('release payload');
    final digest = 'sha256:${sha256.convert(bytes)}';

    test('accepts matching bytes and rejects tampered bytes', () {
      expect(verifySha256Bytes(bytes, digest), isTrue);
      expect(verifySha256Bytes(utf8.encode('other payload'), digest), isFalse);
    });

    test('a release without a digest is still updatable', () {
      expect(verifySha256Bytes(bytes, null), isTrue);
    });
  });

  group('UpdateDownloader', () {
    late HttpServer server;
    late Directory tempDir;
    late List<int> goodBytes;
    late String goodDigest;

    setUp(() async {
      goodBytes = utf8.encode('correct release bytes');
      goodDigest = 'sha256:${sha256.convert(goodBytes)}';
      tempDir = await Directory.systemTemp.createTemp('lcb_update_test_');
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        switch (request.uri.path) {
          case '/ok':
            request.response
              ..statusCode = HttpStatus.ok
              ..headers.contentLength = goodBytes.length
              ..add(goodBytes)
              ..close();
          case '/bad':
            request.response
              ..statusCode = HttpStatus.ok
              ..headers.contentLength = 3
              ..add(utf8.encode('bad'))
              ..close();
          default:
            request.response
              ..statusCode = HttpStatus.internalServerError
              ..close();
        }
      });
    });

    tearDown(() async {
      await server.close(force: true);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    String pathOf(String name) => '${tempDir.path}${Platform.pathSeparator}$name';

    UpdateDownloader downloader(List<String> paths) => UpdateDownloader(
      dio: NetworkSettings.createDio(),
      urlsFor: (_) => [
        for (final path in paths) 'http://127.0.0.1:${server.port}$path',
      ],
      timeout: const Duration(seconds: 5),
    );

    ReleaseAsset makeAsset() => ReleaseAsset(
      name: 'LaiCuiBa-test-windows-x64.zip',
      url: 'https://github.com/o/r/releases/download/v9.9.9/test.zip',
      digest: goodDigest,
      size: goodBytes.length,
    );

    test('reuses a verified local file without touching the network', () async {
      final target = pathOf('reuse.zip');
      await File(target).writeAsBytes(goodBytes);
      var requests = 0;
      final d = UpdateDownloader(
        dio: NetworkSettings.createDio(),
        urlsFor: (_) {
          requests++;
          return ['http://127.0.0.1:${server.port}/fail'];
        },
        timeout: const Duration(seconds: 5),
      );
      final progress = <double>[];
      final result = await d.download(
        makeAsset(),
        targetPath: target,
        onProgress: (p) => progress.add(p.fraction),
      );

      expect(result.ok, isTrue);
      expect(result.reused, isTrue);
      expect(requests, 0, reason: '命中缓存时不应构造任何下载地址');
      expect(progress, [1.0], reason: '复用也要报告一次完成进度，避免界面停在 0%');
      expect(await File(target).readAsBytes(), goodBytes);
    });

    test('a stale local file is overwritten by a fresh download', () async {
      final target = pathOf('stale.zip');
      await File(target).writeAsBytes(utf8.encode('old broken bytes'));

      final result = await downloader(['/ok']).download(
        makeAsset(),
        targetPath: target,
      );

      expect(result.ok, isTrue);
      expect(result.reused, isFalse);
      expect(await File(target).readAsBytes(), goodBytes);
    });

    test('an asset without a digest never reuses a local file', () async {
      final target = pathOf('nodigest.zip');
      await File(target).writeAsBytes(goodBytes);
      const asset = ReleaseAsset(
        name: 'LaiCuiBa-test-windows-x64.zip',
        url: 'https://github.com/o/r/releases/download/v9.9.9/test.zip',
      );

      final result = await downloader(['/ok']).download(
        asset,
        targetPath: target,
      );

      expect(result.ok, isTrue);
      expect(result.reused, isFalse);
    });

    test('downloads from the first candidate and verifies the digest', () async {
      final result = await downloader(['/ok', '/fail']).download(
        makeAsset(),
        targetPath: pathOf('win.zip'),
      );
      expect(result.ok, isTrue, reason: result.message ?? '');
      expect(result.file!.readAsBytesSync(), goodBytes);
    });

    test('falls back to the next candidate on HTTP 500', () async {
      final result = await downloader(['/fail', '/ok']).download(
        makeAsset(),
        targetPath: pathOf('win.zip'),
      );
      expect(result.ok, isTrue, reason: result.message ?? '');
      expect(result.file!.readAsBytesSync(), goodBytes);
    });

    test('a checksum mismatch discards the file instead of installing it',
        () async {
      final result = await downloader(['/bad']).download(
        makeAsset(),
        targetPath: pathOf('win.zip'),
      );
      expect(result.ok, isFalse);
      expect(result.failure, UpdateDownloadFailure.checksum);
      expect(File(pathOf('win.zip')).existsSync(), isFalse);
    });

    test('falls back after a candidate serves tampered bytes', () async {
      final result = await downloader(['/bad', '/ok']).download(
        makeAsset(),
        targetPath: pathOf('win.zip'),
      );
      expect(result.ok, isTrue, reason: result.message ?? '');
      expect(result.file!.readAsBytesSync(), goodBytes);
    });

    test('fails only when every candidate fails', () async {
      final result = await downloader(['/fail', '/fail']).download(
        makeAsset(),
        targetPath: pathOf('win.zip'),
      );
      expect(result.ok, isFalse);
      expect(result.failure, UpdateDownloadFailure.httpStatus);
      expect(result.message, contains('HTTP 500'));
    });

    test('empty candidate list is a clean failure', () async {
      final result = await downloader([]).download(
        makeAsset(),
        targetPath: pathOf('win.zip'),
      );
      expect(result.failure, UpdateDownloadFailure.noCandidate);
    });

    test('cancellation leaves no partial file', () async {
      final result = await downloader(['/ok']).download(
        makeAsset(),
        targetPath: pathOf('win.zip'),
        isCancelled: () => true,
      );
      expect(result.failure, UpdateDownloadFailure.cancelled);
      expect(File(pathOf('win.zip')).existsSync(), isFalse);
    });

    test('progress reports received bytes and a bounded fraction', () async {
      final progress = <UpdateDownloadProgress>[];
      final result = await downloader(['/ok']).download(
        makeAsset(),
        targetPath: pathOf('win.zip'),
        onProgress: progress.add,
      );
      expect(result.ok, isTrue, reason: result.message ?? '');
      expect(progress, isNotEmpty);
      final last = progress.last;
      expect(last.received, goodBytes.length);
      expect(last.total, goodBytes.length);
      expect(last.fraction, 1.0);
      expect(progress.every((p) => p.fraction >= 0 && p.fraction <= 1), isTrue);
    });
  });
}
