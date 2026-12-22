import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/tmdb.dart';
import 'package:lai_cui_ba/services/tmdb_cache.dart';

void main() {
  late Directory tmp;
  late int fetchCount;
  late String body;
  final originalFetch = TmdbService.fetchBody;
  final originalCache = TmdbService.cache;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('lcb_tmdb_cache_test');
    TmdbService.cache = TmdbCache(directoryOverride: tmp);
    fetchCount = 0;
    body = jsonEncode({
      'results': [
        {
          'id': 1,
          'title': '缓存里的电影',
          'poster_path': '/a.webp',
          'release_date': '2024-01-01',
        },
      ],
    });
    TmdbService.fetchBody = (uri) async {
      fetchCount++;
      return body;
    };
  });

  tearDown(() {
    TmdbService.fetchBody = originalFetch;
    TmdbService.cache = originalCache;
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test('首次取网并落盘，第二次命中缓存不再取网', () async {
    final first = await TmdbService.trending('key', kind: 'movie');
    expect(fetchCount, 1);
    expect(first.single.title, '缓存里的电影');

    final second = await TmdbService.trending('key', kind: 'movie');
    expect(fetchCount, 1, reason: '缓存命中就不该再发网络请求');
    expect(second.single.title, '缓存里的电影');
  });

  test('Key / 类型 / 页码不同不串片单', () async {
    await TmdbService.trending('key-a', kind: 'movie');
    await TmdbService.trending('key-b', kind: 'movie');
    await TmdbService.trending('key-a', kind: 'tv');
    await TmdbService.trending('key-a', kind: 'movie', page: 2);
    expect(fetchCount, 4);
    expect(TmdbService.cache.stats().files, 4);
  });

  test('失败响应不落盘，下次仍取网', () async {
    TmdbService.fetchBody = (uri) async {
      fetchCount++;
      throw const FormatException('TMDB API Key 无效');
    };
    await expectLater(
      TmdbService.trending('bad-key'),
      throwsA(isA<FormatException>()),
    );
    expect(TmdbService.cache.stats().files, 0);

    TmdbService.fetchBody = (uri) async {
      fetchCount++;
      return body;
    };
    await TmdbService.trending('bad-key');
    expect(fetchCount, 2);
  });

  test('clear 真删文件，stats 反映真实占用', () async {
    await TmdbService.trending('key', kind: 'movie');
    final stats = TmdbService.cache.stats();
    expect(stats.files, 1);
    expect(stats.bytes, greaterThan(0));

    final removed = TmdbService.cache.clear();
    expect(removed, 1);
    expect(TmdbService.cache.stats().files, 0);
    expect(TmdbService.cache.stats().bytes, 0);
  });
}
