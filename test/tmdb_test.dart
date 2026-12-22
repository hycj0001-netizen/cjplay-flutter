import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/tmdb.dart';
import 'package:lai_cui_ba/services/tmdb_cache.dart';
import 'package:lai_cui_ba/services/widgets/widget_models.dart';
import 'package:lai_cui_ba/ui/custom/section_data.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('TMDB 结果按真字段映射，缺图就留空而不是编一张', () {
    final items = TmdbService.parseTrending({
      'results': [
        {
          'id': 123,
          'title': '一部电影',
          'overview': '简介',
          'poster_path': '/abc.webp',
          'release_date': '2024-03-01',
          'vote_average': 8.5,
        },
        {'id': 456, 'name': '没有海报的剧'},
        {'id': null, 'title': '没有 id'},
      ],
    });
    expect(items.length, 2);
    expect(items.first.id, 'tmdb-123');
    expect(items.first.image, '${TmdbService.imageBase}/abc.webp');
    expect(items.first.year, 2024);
    expect(items.first.score, 8.5);
    expect(items.last.image, isNull);
    expect(items.last.tag, 'TMDB');
  });

  test('没有 TMDB Key 时说明原因，不塞假片单', () async {
    final store = await AppStore.load();
    final data = await SectionDataLoader.load(
      store,
      const PageSection(id: 's', source: SectionSource.tmdb),
    );
    expect(data.error, '请先到设置配置 TMDB API Key');
  });

  test('TMDB Key 不进备份', () async {
    final store = await AppStore.load();
    await store.updateSettings(
      store.settings.copyWith(tmdbApiKey: 'secret-key'),
    );
    expect(store.settings.tmdbApiKey, 'secret-key');
    expect(
      store.exportBundle()['settings'].containsKey('tmdbApiKey'),
      isFalse,
    );
  });

  test('分集剧照只取 TMDB 的 still_path，空值不造图', () {
    final stills = TmdbService.parseEpisodeStills({
      'episodes': [
        {'episode_number': 1, 'still_path': '/a.jpg'},
        {'episode_number': 2, 'still_path': null},
        {'episode_number': 3, 'still_path': '/b.jpg'},
        {'episode_number': '4', 'still_path': '/c.jpg'},
      ],
    });
    expect(stills, hasLength(2));
    expect(stills[1], '${TmdbService.stillImageBase}/a.jpg');
    expect(stills[2], isNull);
    expect(stills[3], '${TmdbService.stillImageBase}/b.jpg');
    expect(TmdbService.parseEpisodeStills({'episodes': 'oops'}), isEmpty);
  });

  test('片单预设走各自真实 TMDB 路径，缓存按 slug 隔开', () async {
    final dir = await Directory.systemTemp.createTemp('lcb-tmdb-preset-');
    addTearDown(() => dir.delete(recursive: true));
    final originalCache = TmdbService.cache;
    final originalFetch = TmdbService.fetchBody;
    TmdbService.cache = TmdbCache(directoryOverride: dir);
    final paths = <String>[];
    TmdbService.fetchBody = (uri) async {
      paths.add(uri.path);
      return '{"results":[{"id":7,"name":"高分剧","first_air_date":"2025-01-01"}]}';
    };
    addTearDown(() {
      TmdbService.cache = originalCache;
      TmdbService.fetchBody = originalFetch;
    });

    final first = await TmdbService.collection('KEY', 'tv-top');
    final second = await TmdbService.collection('KEY', 'tv-top');
    expect(first.single.id, 'tmdb-7');
    expect(second.single.id, 'tmdb-7');
    // 第二次命中磁盘缓存，不再发请求。
    expect(paths, ['/3/tv/top_rated']);

    await TmdbService.collection('KEY', 'movie-popular');
    expect(paths, ['/3/tv/top_rated', '/3/movie/popular']);
  });

  test('追更匹配按片名搜索 TMDB，缺 Key 不请求', () async {
    final original = TmdbService.fetchBody;
    Uri? requested;
    TmdbService.fetchBody = (uri) async {
      requested = uri;
      return '{"results":[{"id":42,"name":"某剧","first_air_date":"2025-01-01"}]}';
    };
    addTearDown(() => TmdbService.fetchBody = original);

    final items = await TmdbService.search('KEY', '某剧');
    expect(items, hasLength(1));
    expect(items.single.id, 'tmdb-42');
    expect(requested!.path, '/3/search/tv');
    expect(requested!.queryParameters['query'], '某剧');

    requested = null;
    expect(await TmdbService.search('', '某剧'), isEmpty);
    expect(requested, isNull);
  });
}
