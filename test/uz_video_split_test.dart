import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/site_parser.dart';
import 'package:lai_cui_ba/services/uz_video_split.dart';

/// uzVideo publishes extension catalogues as a bare array of plugin objects.
/// Most entries are private JavaScript this app cannot run; only the plain CMS
/// interfaces and M3U lists are real sources. A TVBox config that happens to
/// be an array must never be split by mistake.
void main() {
  Map<String, dynamic> plugin(
    String name,
    String api, {
    String type = '101',
    bool withMeta = true,
  }) =>
      {
        'name': name,
        'api': api,
        'type': type,
        if (withMeta) ...{'codeID': 'abc123', 'env': 'token##说明'},
      };

  String catalogue(List<Map<String, dynamic>> entries) =>
      jsonEncode(entries);

  test('splits CMS interfaces and M3U lists, skips private plugins', () {
    final text = catalogue([
      plugin('盘 A', 'https://cdn.jsdelivr.net/gh/ouhaibo1980/uzVideo-extensions@main/vod/js/Pan_a.js'),
      plugin('直 B', 'https://cdn.jsdelivr.net/gh/ouhaibo1980/uzVideo-extensions@main/vod/js/Zhi_b.js'),
      plugin('电视直播', 'https://sub.ottiptv.cc/huyayqk.m3u',
          type: '10', withMeta: false),
      plugin('电影天堂', 'http://dyttzyw.com/api.php/provide/vod/',
          type: '0', withMeta: false),
      plugin('弹幕', 'https://cdn.jsdelivr.net/gh/ouhaibo1980/uzVideo-extensions@main/danMu/js/danMu5.txt',
          type: '400'),
    ]);

    final split = UzVideoSplit.fromText(text, idSeed: 'seed');
    expect(split, isNotNull);
    expect(split!.sources, hasLength(2));
    expect(split.skipped, 3);

    final cms = split.sources.singleWhere((s) => s.type == 'cms');
    expect(cms.name, '电影天堂');
    expect(cms.url, 'http://dyttzyw.com/api.php/provide/vod/');
    expect(cms.sites.single.type, 'cms');
    expect(cms.homeSite, cms.sites.single.key);

    final live = split.sources.singleWhere((s) => s.type == 'live');
    expect(live.name, '电视直播');
    expect(live.url, 'https://sub.ottiptv.cc/huyayqk.m3u');
    expect(live.sites, isEmpty);
  });

  test('a bare TVBox array is parsed as sites, not split', () {
    final text = jsonEncode([
      {'key': 'a', 'name': '站点 A', 'api': 'https://a.example/api.php/provide/vod'},
      {'key': 'b', 'name': '站点 B', 'api': 'https://b.example/api.php/provide/vod'},
    ]);
    expect(parseUzVideoBundle(text), isNull);
    expect(UzVideoSplit.fromText(text, idSeed: 'seed'), isNull);
    final parsed = parseConfig(text);
    expect(parsed.ok, isTrue);
    expect(parsed.count, 2);
  });

  test('ids are unique when a seed function is supplied', () {
    final text = catalogue([
      plugin('直播一', 'https://a.example/a.m3u', type: '10', withMeta: false),
      plugin('直播二', 'https://b.example/b.m3u', type: '10', withMeta: false),
      plugin('电影天堂', 'http://dyttzyw.com/api.php/provide/vod/',
          type: '0', withMeta: false),
      plugin('脚本一', 'https://cdn.jsdelivr.net/gh/ouhaibo1980/uzVideo-extensions@main/vod/js/X.js'),
      plugin('脚本二', 'https://cdn.jsdelivr.net/gh/ouhaibo1980/uzVideo-extensions@main/vod/js/Y.js'),
    ]);
    var next = 0;
    final split = UzVideoSplit.fromText(
      text,
      idSeed: 'seed',
      idFor: (_) => 'id-${next++}',
    );
    expect(split!.sources.map((s) => s.id).toSet(), hasLength(3));
    expect(next, 3);
    expect(split.skipped, 2);
  });
}
