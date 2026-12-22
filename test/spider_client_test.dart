import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/spider_client.dart';

/// Exercises the spider client against a loopback server that mimics the
/// catvod `POST /spider/:key/:type/:action` routes, so the vod mapping and the
/// `nodejs_` prefix strip are checked without the Node runtime.
void main() {
  test('spiderKey strips the nodejs_ prefix and keeps the bare key', () {
    expect(SpiderClient.spiderKey('nodejs_jianpian'), 'jianpian');
    expect(SpiderClient.spiderKey('duoduo'), 'duoduo');
    expect(SpiderClient.spiderKey(''), '');
  });

  HttpServer? server;
  late int port;

  // Captured request body, set inside each handler for later assertion.
  String? bodyCache;

  Future<void> serve(
    FutureOr<void> Function(HttpRequest) handler,
  ) async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    port = server!.port;
    server!.listen(handler);
  }

  tearDown(() async {
    await server?.close(force: true);
    server = null;
  });

  test('search maps vod rows onto MediaItem and strips the prefix', () async {
    await serve((request) async {
      // The client strips nodejs_ before building the URL.
      expect(request.uri.path, '/spider/jianpian/3/search');
      bodyCache = await utf8.decodeStream(request);
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'page': 1,
          'pagecount': 2,
          'total': 9762,
          'list': [
            {
              'vod_id': '575857',
              'vod_name': '尚公主',
              'vod_pic': 'https://img.example/1.webp',
              'vod_remarks': '第40集',
            },
          ],
        }),
      );
      await request.response.close();
    });

    final client = SpiderClient(port);
    final result = await client.search('nodejs_jianpian', '3', '尚公主');

    expect(result.total, 9762);
    expect(result.items, hasLength(1));
    final item = result.items.first;
    expect(item.id, '575857');
    expect(item.title, '尚公主');
    expect(item.image, 'https://img.example/1.webp');
    expect(item.tag, '第40集');
    expect(item.latest, '第40集');
    // The request body carried the keyword.
    expect(bodyCache, contains('尚公主'));
  });

  test('detail uses the singular id and fills full fields', () async {
    await serve((request) async {
      expect(request.uri.path, '/spider/jianpian/3/detail');
      bodyCache = await utf8.decodeStream(request);
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'list': [
            {
              'vod_id': '575857',
              'vod_name': '尚公主',
              'vod_pic': 'https://img.example/1.webp',
              'type_name': '剧情/爱情/古装',
              'vod_year': '2026',
              'vod_area': '中国大陆',
              'vod_remarks': '第40集',
              'vod_actor': '孟子义/李昀锐',
              'vod_director': '秦榛',
              'vod_content': '不甘命运的天家嫡女',
            },
          ],
        }),
      );
      await request.response.close();
    });

    final client = SpiderClient(port);
    final item = await client.detail('nodejs_jianpian', '3', '575857');

    expect(item, isNotNull);
    expect(item!.year, 2026);
    expect(item.area, '中国大陆');
    expect(item.categories, ['剧情', '爱情', '古装']);
    expect(item.actors, ['孟子义', '李昀锐']);
    expect(item.overview, '不甘命运的天家嫡女');
    expect(item.siteKey, 'nodejs_jianpian');
    expect(bodyCache, contains('"id":"575857"'));
  });

  test('comma-joined type and actor fields split into one entry each', () {
    // Some catvod sources use commas instead of the usual slash. The detail
    // page must show four genre chips, not one "剧情,喜剧,爱情,同性" chip.
    final item = SpiderClient.vodToItem({
      'vod_id': 'comma',
      'vod_name': '测试片',
      'type_name': '剧情,喜剧,爱情,同性',
      'vod_actor': 'SkyKawa,李昀锐，孟子义',
    }, null);

    expect(item.categories, ['剧情', '喜剧', '爱情', '同性']);
    expect(item.actors, ['SkyKawa', '李昀锐', '孟子义']);
  });

  test('market action is kept from either catvod key, trimmed', () {
    final fromAction = SpiderClient.vodToItem({
      'vod_id': 'm1',
      'vod_name': '小虎斑本地更新',
      'action': '  http://host/a.zip  ',
    }, null);
    expect(fromAction.action, 'http://host/a.zip');

    final fromVodAction = SpiderClient.vodToItem({
      'vod_id': 'm2',
      'vod_name': '资源分享',
      'vod_action': '说明-https://hb.xn--yet24tmq1a.site/',
    }, null);
    expect(fromVodAction.action, '说明-https://hb.xn--yet24tmq1a.site/');

    final ordinary = SpiderClient.vodToItem({
      'vod_id': 'm3',
      'vod_name': '普通电影',
    }, null);
    expect(ordinary.action, isNull);
  });

  test('vod_tag=folder marks a directory card decided at parse time', () {
    // 糖豆「名师」下的卡片带 vod_tag=folder：detail 只回空壳，必须点开
    // 直接列出子视频。这个语义在解析时确定，不依赖点击后的试探。
    final folder = SpiderClient.vodToItem({
      'vod_id': '1471603305',
      'vod_name': '杨丽萍老师',
      'vod_tag': 'folder',
    }, 'nodejs_musicaitangdou');
    expect(folder.isDirectory, isTrue);
    expect(folder.isFolder, isTrue);
    expect(folder.siteKey, 'nodejs_musicaitangdou');

    // 子列表里的真实视频没有 vod_tag，仍是普通可播放卡片。
    final video = SpiderClient.vodToItem({
      'vod_id': '20000014559699',
      'vod_name': '杨丽萍《冬天都来了你还不来》热歌时尚流行舞',
    }, 'nodejs_musicaitangdou');
    expect(video.isDirectory, isFalse);

    // 大小写/空格容忍，且副本构造保留标记（缓存重载后仍可判定）。
    final spaced = SpiderClient.vodToItem({
      'vod_id': 'f2',
      'vod_name': '合集',
      'vod_tag': ' Folder ',
    }, null);
    expect(spaced.isDirectory, isTrue);
    expect(spaced.withSiteKey('k').isDirectory, isTrue);
    expect(
      MediaItem.fromJson(spaced.toJson()).isDirectory,
      isTrue,
    );

    // 个别源把 vod_tag 写成数字或布尔：不能因类型转换抛错，按普通卡片处理。
    final numericTag = SpiderClient.vodToItem({
      'vod_id': 'f3',
      'vod_name': '数字标记',
      'vod_tag': 1,
    }, null);
    expect(numericTag.isDirectory, isFalse);
    final boolTag = SpiderClient.vodToItem({
      'vod_id': 'f4',
      'vod_name': '布尔标记',
      'vod_tag': true,
    }, null);
    expect(boolTag.isDirectory, isFalse);
  });

  test('space-separated Chinese actors split; Latin full names stay whole', () {
    // 饭太硬/玩偶等源把中文演员用空格隔开；此前分隔符只有 [/,,，、]，
    // 于是「虞书欣 张凌赫」被当成一个演员，两人共用一个头像。
    final item = SpiderClient.vodToItem({
      'vod_id': 'spaces',
      'vod_name': '云初令',
      'vod_actor': '虞书欣 张凌赫 丁禹兮',
    }, null);
    expect(item.actors, ['虞书欣', '张凌赫', '丁禹兮']);

    // 英文名中间的空格是姓名的一部分，不能拦腰截断。
    final western = SpiderClient.vodToItem({
      'vod_id': 'western',
      'vod_name': 'Test',
      'vod_actor': 'Tom Hanks, Tim Robbins',
    }, null);
    expect(western.actors, ['Tom Hanks', 'Tim Robbins']);

    // 中文与英文混排：中文之间的空格拆，英文名整体保留。
    final mixed = SpiderClient.vodToItem({
      'vod_id': 'mixed',
      'vod_name': 'Test',
      'vod_actor': '虞书欣 Tom Hanks',
    }, null);
    expect(mixed.actors, ['虞书欣', 'Tom Hanks']);

    // 分类字段同样用空格分隔：「动作 动画 奇幻」应是三个 chip，不是一个。
    final cats = SpiderClient.vodToItem({
      'vod_id': 'cats',
      'vod_name': '斗破苍穹剧场版 双帝之战',
      'type_name': '动作 动画 奇幻',
    }, null);
    expect(cats.categories, ['动作', '动画', '奇幻']);
  });

  test('HTML markup in actor/category fields never becomes a chip', () {
    // 有的源直接把网页里抠出来的 HTML 塞进 vod_actor：URL 里的 `/` 会被当成
    // 分隔符，`id=` / `42">吴京</a>` 这类标签碎片曾被人当成演员名画成头像。
    final item = SpiderClient.vodToItem({
      'vod_id': 'html',
      'vod_name': '标签源',
      'type_name': '<span class="t">剧情</span> / 爱情',
      'vod_actor':
          '<a href="/v/?id=42">吴京</a>/<a href="/v/?id=43">章子怡 甄子丹</a>',
    }, null);

    expect(item.categories, ['剧情', '爱情']);
    expect(item.actors, ['吴京', '章子怡', '甄子丹']);
  });

  test('truncated tags, bracket placeholders and entities are dropped', () {
    // 标签被截断时保留其后的中文名，独立的 id= / [xxx] / &nbsp; 碎片整片丢弃。
    final item = SpiderClient.vodToItem({
      'vod_id': 'debris',
      'vod_name': '碎片源',
      'vod_actor': 'id=42">吴京</a> / class=actor] 章子怡 / &nbsp; / [广告]',
    }, null);

    expect(item.actors, ['吴京', '章子怡']);
    // 全被清成空时宁可没有演员，也不画一个标点碎片当头像。
    final onlyDebris = SpiderClient.vodToItem({
      'vod_id': 'only-debris',
      'vod_name': '只有碎片',
      'vod_actor': 'id= / class= / [广告] / &nbsp;',
    }, null);
    expect(onlyDebris.actors, isEmpty);
  });

  test('JSON actor array yields the real names, not markup fragments', () {
    // 真机《无敌浩克》（荐片 csp_JPJGuard）的 vod_actor 是一段 JSON 数组，
    // 旧逻辑按逗号/斜杠切开后把 {"id":..} / "name":.. / ]爱德华·诺 当成人名。
    final item = SpiderClient.vodToItem({
      'vod_id': '13471',
      'vod_name': '无敌浩克',
      'vod_actor':
          '[{"a":"cr","id":11549,"pg":"oXX.jpg","name":"爱德华·诺顿"},'
          '{"a":"cr","id":12482,"pg":"oYY.jpg","name":"丽芙·泰勒"},'
          '{"a":"cr","id":13651,"pg":"oZZ.jpg","name":"蒂姆·罗斯"},'
          '{"a":"cr","id":14012,"pg":"oQQ.jpg","name":"威廉·赫特"}]',
    }, null);

    expect(item.actors, [
      '爱德华·诺顿',
      '丽芙·泰勒',
      '蒂姆·罗斯',
      '威廉·赫特',
    ]);

    // 真机上数组外还有一层 `a:cr:` 前缀，严格 jsonDecode 会失败，
    // 仍要从 "name":"..." 里把人名抠出来。
    final wrapped = SpiderClient.vodToItem({
      'vod_id': '13471',
      'vod_name': '无敌浩克',
      'vod_actor':
          '[a:cr:{"id":1,"pg":"x","name":"爱德华·诺顿"},'
          '{"id":2,"pg":"y","name":"丽芙·泰勒"}]',
    }, null);
    expect(wrapped.actors, ['爱德华·诺顿', '丽芙·泰勒']);
  });

  test('home maps the class list to SpiderClass rows', () async {
    await serve((request) async {
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'class': [
            {'type_id': '1', 'type_name': '电影'},
            {'type_id': '2', 'type_name': '电视剧'},
          ],
        }),
      );
      await request.response.close();
    });

    final client = SpiderClient(port);
    final classes = await client.home('nodejs_jianpian', '3');

    expect(classes, hasLength(2));
    expect(classes![0].typeId, '1');
    expect(classes[0].name, '电影');
  });

  test('an empty category list is not an error', () async {
    await serve((request) async {
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({'page': 1, 'pagecount': 1, 'limit': 20, 'total': 0, 'list': []}),
      );
      await request.response.close();
    });

    final client = SpiderClient(port);
    final result = await client.category('nodejs_jianpian', '3', tid: '1');

    expect(result.items, isEmpty);
    expect(result.total, 0);
  });

  test('category asks with id and page, the names the source reads', () async {
    // The live source answers `{id, page}`. TVBox's `{tid, pg}` is not an
    // error either -- it just returns an empty list, which is how every rail
    // stayed dry while the original filled them.
    await serve((request) async {
      expect(request.uri.path, '/spider/jianpian/3/category');
      bodyCache = await utf8.decodeStream(request);
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({'page': 3, 'pagecount': 9, 'total': 144, 'list': []}),
      );
      await request.response.close();
    });

    final client = SpiderClient(port);
    final result = await client.category('nodejs_jianpian', '3', tid: '24', page: '3');

    expect(result.page, 3);
    expect(result.pageCount, 9);
    final body = jsonDecode(bodyCache!) as Map<String, dynamic>;
    expect(body['id'], '24');
    expect(body['page'], '3');
    expect(body.containsKey('tid'), isFalse);
    expect(body.containsKey('pg'), isFalse);
  });

  test('play resolves a single-url response', () async {
    await serve((request) async {
      expect(request.uri.path, '/spider/jianpian/3/play');
      bodyCache = await utf8.decodeStream(request);
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'parse': 0,
          'url': 'https://cdn.example/ep1.m3u8',
        }),
      );
      await request.response.close();
    });

    final client = SpiderClient(port);
    final url = await client.play('nodejs_jianpian', '3', '575857', flag: 'LZ线路', nid: 1);

    expect(url, 'https://cdn.example/ep1.m3u8');
    expect(bodyCache, contains('"flag":"LZ线路"'));
    expect(bodyCache, contains('"nid":1'));
  });

  test('play resolves a list-form response', () async {
    await serve((request) async {
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'list': [
            {'url': 'https://cdn.example/ep1.m3u8'},
          ],
        }),
      );
      await request.response.close();
    });

    final client = SpiderClient(port);
    final url = await client.play('nodejs_jianpian', '3', '575857');

    expect(url, 'https://cdn.example/ep1.m3u8');
  });

  test('play returns null when the source has nothing', () async {
    await serve((request) async {
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({}));
      await request.response.close();
    });

    final client = SpiderClient(port);
    expect(await client.play('nodejs_jianpian', '3', '575857'), isNull);
  });

  test('play normalizes a spaced live id before asking the source', () async {
    await serve((request) async {
      bodyCache = await utf8.decodeStream(request);
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({'parse': 0, 'url': 'https://cdn.example/huya.flv'}),
      );
      await request.response.close();
    });

    final client = SpiderClient(port);
    expect(
      await client.play('nodejs_live', '3', 'huya rid:52647'),
      'https://cdn.example/huya.flv',
    );
    expect(bodyCache, contains('"id":"huya_rid:52647"'));
  });

  test('play refuses a rid echoed by the source', () async {
    await serve((request) async {
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({'parse': 0, 'url': 'huya rid:52647'}),
      );
      await request.response.close();
    });

    final client = SpiderClient(port);
    expect(await client.play('nodejs_live', '3', 'huya_rid:52647'), isNull);
  });

  test('playTarget picks the first stream and keeps source headers', () async {
    await serve((request) async {
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'parse': 0,
          'url': [
            '原画',
            'https://cdn.example/bili.m3u8',
            '超清',
            'https://cdn.example/bili-hd.m3u8',
          ],
          'header': {'User-Agent': 'ua', 'Referer': 'https://live.example/'},
        }),
      );
      await request.response.close();
    });

    final client = SpiderClient(port);
    final target = await client.playTarget('nodejs_live', '3', 'bili_rid:1');
    expect(target, isNotNull);
    expect(target!.url, 'https://cdn.example/bili.m3u8');
    expect(target.headers['Referer'], 'https://live.example/');
    expect(target.headers['User-Agent'], 'ua');
  });

  test('parsePlayLines splits lines and episodes on the catvod separators', () {
    final lines = SpiderClient.parsePlayLines(
      r'LZ线路$$$盘夸克',
      r'第1集$https://a/1.m3u8#第2集$https://a/2.m3u8'
      r'$$$'
      r'正片$https://b/1.m3u8',
    );

    expect(lines, hasLength(2));
    expect(lines[0].name, 'LZ线路');
    expect(lines[0].episodes, hasLength(2));
    expect(lines[0].episodes[0].label, '第1集');
    expect(lines[0].episodes[0].url, 'https://a/1.m3u8');
    expect(lines[0].episodes[1].label, '第2集');
    expect(lines[0].episodes[1].url, 'https://a/2.m3u8');
    expect(lines[1].name, '盘夸克');
    expect(lines[1].episodes.single.label, '正片');
    expect(lines[1].episodes.single.url, 'https://b/1.m3u8');
  });

  test('parsePlayLines keeps a dollar sign inside the URL', () {
    final lines = SpiderClient.parsePlayLines(
      'LZ',
      r'第1集$https://a/sig=$x$y',
    );
    expect(lines.single.episodes.single.url, 'https://a/sig=\$x\$y');
  });

  test('parsePlayLines tolerates an empty from/url pair', () {
    expect(SpiderClient.parsePlayLines(null, null), isEmpty);
    expect(SpiderClient.parsePlayLines('', ''), isEmpty);
  });

  test('home keeps the per-category filter groups', () async {
    await serve((request) async {
      expect(request.uri.path, '/spider/jianpian/3/home');
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'class': [
            {'type_id': '1', 'type_name': '电影'},
            {'type_id': '2', 'type_name': '剧集'},
          ],
          'filters': {
            '1': [
              {
                'key': 'class',
                'init': '',
                'value': [
                  {'n': '全部', 'v': ''},
                  {'n': '喜剧', 'v': '喜剧'},
                ],
              },
              {
                'key': 'by',
                'init': 'time',
                'value': [
                  {'n': '时间', 'v': 'time'},
                  {'n': '评分', 'v': 'score'},
                ],
              },
            ],
          },
        }),
      );
      await request.response.close();
    });

    final home = await SpiderClient(port).homeFull('nodejs_jianpian', '3');

    expect(home, isNotNull);
    expect(home!.classes.map((c) => c.name), ['电影', '剧集']);
    final groups = home.groupsFor('1');
    expect(groups.map((g) => g.key), ['class', 'by']);
    expect(groups.first.options.map((o) => o.label), ['全部', '喜剧']);
    // The source's by group really has no 全部 -- the panel adds one, so this
    // records the absence rather than pretending the source declared it.
    expect(groups[1].options.any((o) => o.value.isEmpty), isFalse);
    expect(groups[1].init, 'time');
    expect(home.groupsFor('2'), isEmpty);
  });

  test('category sends the browse picks under filters', () async {
    String? seen;
    await serve((request) async {
      seen = await utf8.decodeStream(request);
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({'page': 1, 'pagecount': 1, 'total': 0, 'list': []}),
      );
      await request.response.close();
    });

    await SpiderClient(port).category(
      'nodejs_jianpian',
      '3',
      tid: '1',
      filters: {'class': '喜剧', 'by': 'score'},
    );
    expect(jsonDecode(seen!), {
      'id': '1',
      'page': '1',
      'filters': {'class': '喜剧', 'by': 'score'},
    });

    // No picks: the key is left out entirely, so a plain category request is
    // byte-for-byte what it was before the panel existed.
    await SpiderClient(port).category('nodejs_jianpian', '3', tid: '1');
    expect(jsonDecode(seen!), {'id': '1', 'page': '1'});
  });
}
