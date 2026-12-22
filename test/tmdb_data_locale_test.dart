import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/services/data_locale.dart';
import 'package:lai_cui_ba/services/tmdb.dart';
import 'package:lai_cui_ba/services/tmdb_cache.dart';

/// 资料语言要真的进 TMDB 的 language 参数，切语种后缓存不能串味。
void main() {
  late Directory dir;
  late List<Uri> uris;
  late Future<String> Function(Uri) originalFetch;
  late TmdbCache originalCache;
  late String originalCode;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('lcb-tmdb-locale-');
    uris = [];
    originalFetch = TmdbService.fetchBody;
    originalCache = TmdbService.cache;
    originalCode = DataLocale.currentCode;
    TmdbService.cache = TmdbCache(directoryOverride: dir);
    TmdbService.fetchBody = (uri) async {
      uris.add(uri);
      return '{"results":[{"id":1,"name":"片名"}]}';
    };
  });

  tearDown(() async {
    TmdbService.fetchBody = originalFetch;
    TmdbService.cache = originalCache;
    DataLocale.currentCode = originalCode;
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('取片单用当前资料语言的 language，原文语言不带该参数', () async {
    DataLocale.currentCode = 'zh-TW';
    await TmdbService.collection('key', 'tv-popular');
    expect(uris.single.queryParameters['language'], 'zh-TW');

    uris.clear();
    DataLocale.currentCode = 'original';
    await TmdbService.collection('key', 'tv-popular');
    expect(uris.single.queryParameters.containsKey('language'), isFalse);
  });

  test('切资料语言后重新取，不读另一个语种的缓存', () async {
    DataLocale.currentCode = 'zh';
    await TmdbService.collection('key', 'tv-popular');
    expect(uris, hasLength(1));

    DataLocale.currentCode = 'ja';
    await TmdbService.collection('key', 'tv-popular');
    // 换了 language 就该再发一次请求，而不是命中中文那份缓存。
    expect(uris, hasLength(2));
    expect(uris.last.queryParameters['language'], 'ja-JP');

    // 同一语种第二次才命中缓存。
    await TmdbService.collection('key', 'tv-popular');
    expect(uris, hasLength(2));
  });

  test('搜索匹配仍固定简体中文，不受资料语言影响', () async {
    DataLocale.currentCode = 'ru';
    await TmdbService.search('key', 'query');
    // search 走 fetchBody 但没有缓存，确认 URL 里 language 仍是 zh-CN。
    expect(uris.single.queryParameters['language'], 'zh-CN');
  });
}
