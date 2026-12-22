import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/site_parser.dart';

/// Minimal Base58 encoder, mirroring the relay's `format=2` output.
String _base58Encode(List<int> bytes) {
  const alphabet = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';
  var value = BigInt.zero;
  for (final byte in bytes) {
    value = value * BigInt.from(256) + BigInt.from(byte);
  }
  final out = StringBuffer();
  while (value > BigInt.zero) {
    out.write(alphabet[(value % BigInt.from(58)).toInt()]);
    value ~/= BigInt.from(58);
  }
  var zeros = 0;
  while (zeros < bytes.length && bytes[zeros] == 0) {
    zeros++;
  }
  for (var i = 0; i < zeros; i++) {
    out.write('1');
  }
  return out.toString().split('').reversed.join();
}

void main() {
  group('parseConfig', () {
    test('reads a standard catvod config', () {
      const config = '''
{
  "sites": [
    {"key": "wanou", "name": "玩偶", "type": 3, "api": "csp_WanOu", "searchable": 1},
    {"key": "muou", "name": "木偶", "type": 3, "api": "csp_MuOu"}
  ],
  "lives": [{"name": "央视", "url": "http://example.com/live.txt"}]
}
''';
      final result = parseConfig(config);
      expect(result.ok, isTrue, reason: result.error);
      expect(result.count, 2);
      expect(result.sites.map((s) => s.name), ['玩偶', '木偶']);
      expect(result.sites.first.key, 'wanou');
      // `type` arrives as an int in the document and is kept as text.
      expect(result.sites.first.type, '3');
      expect(result.sites.every((s) => s.enabled), isTrue);
    });

    test('accepts a bare site array', () {
      const config = '[{"key":"a","name":"甲"},{"key":"b","name":"乙"}]';
      final result = parseConfig(config);
      expect(result.ok, isTrue, reason: result.error);
      expect(result.count, 2);
    });

    test('an object ext is re-encoded as standard JSON, not Dart toString', () {
      // Real shape from a 小虎斑 config: `ext` is a JSON object whose values are
      // `http://…` addresses. Interpolating that Map gave `{tyitoken: http://…}`
      // -- no quotes -- so a Gson-based spider read `//` as a line comment,
      // failed to parse, and NPE'd on `ext.get("site").getAsString()`. Every
      // such source then loaded nothing at all.
      const config = '''
{
  "sites": [
    {
      "key": "guazi",
      "name": "瓜子|4k网盘",
      "type": 3,
      "api": "csp_MoggCAT",
      "ext": {
        "tyitoken": "http://127.0.0.1:9978/file/TVBox/tyitoken.txt",
        "site": "http://38.76.197.172:16969/"
      }
    }
  ]
}
''';
      final result = parseConfig(config);
      expect(result.ok, isTrue, reason: result.error);

      final ext = result.sites.single.ext;
      // Must be parseable JSON, and must still carry both keys.
      final decoded = jsonDecode(ext) as Map<String, dynamic>;
      expect(decoded['site'], 'http://38.76.197.172:16969/');
      expect(decoded['tyitoken'], startsWith('http://'));
      // The exact defect: Dart's Map.toString would have produced this.
      expect(ext, isNot(contains('tyitoken: http')));
    });

    test('a string ext passes through untouched', () {
      // `$`-line and fork-pre-encoded configs hand over a string; it is already
      // the ext, so it must not be re-quoted or escaped.
      const config =
          '[{"key":"a","name":"甲","api":"csp_X","ext":"{\\"site\\":\\"http://x/\\"}"}]';
      final result = parseConfig(config);
      expect(result.sites.single.ext, '{"site":"http://x/"}');
    });

    test('accepts a nested document', () {
      const config = '{"config":{"sites":[{"key":"a","name":"甲"}]}}';
      final result = parseConfig(config);
      expect(result.ok, isTrue, reason: result.error);
      expect(result.count, 1);
    });

    test('keeps searchable:0 sites but marks them disabled', () {
      const config = '''
{"sites":[
  {"key":"a","name":"甲"},
  {"key":"b","name":"乙","searchable":0}
]}
''';
      final result = parseConfig(config);
      expect(result.count, 2, reason: 'silenced sites stay visible in the editor');
      expect(result.silenced, 1);
      expect(result.enabledCount, 1);
      expect(result.sites.last.enabled, isFalse);
    });

    test('parses one site per line in the name\$url form', () {
      const text = '玩偶\$https://a.example/api.php\$ext-one\n\n# 注释\n木偶\$https://b.example/api.php';
      final result = parseConfig(text);
      expect(result.ok, isTrue, reason: result.error);
      expect(result.count, 2);
      expect(result.sites.first.name, '玩偶');
      expect(result.sites.first.api, 'https://a.example/api.php');
      expect(result.sites.first.ext, 'ext-one');
      expect(result.sites.last.ext, isEmpty);
    });

    test('parses one site per line in JSON form', () {
      const text =
          '{"key":"a","name":"甲","api":"x"}\n{"key":"b","name":"乙","api":"y"}';
      final result = parseConfig(text);
      expect(result.ok, isTrue, reason: result.error);
      expect(result.count, 2);
    });

    test('drops duplicate keys so the chip row does not double count', () {
      const config = '[{"key":"a","name":"甲"},{"key":"a","name":"甲二"}]';
      final result = parseConfig(config);
      expect(result.count, 1);
      expect(result.invalid, 1);
    });

    test('derives a stable key when the entry only has a name', () {
      const config = '[{"name":"玩偶哥哥"}]';
      final result = parseConfig(config);
      expect(result.ok, isTrue, reason: result.error);
      expect(result.sites.single.key, isNotEmpty);
      // Two parses of the same document must agree.
      expect(parseConfig(config).sites.single.key, result.sites.single.key);
    });

    test('strips a byte order mark', () {
      const config = '\uFEFF{"sites":[{"key":"a","name":"甲"}]}';
      final result = parseConfig(config);
      expect(result.ok, isTrue, reason: result.error);
      expect(result.count, 1);
    });

    test('accepts a config written with unquoted keys', () {
      // Gson's lenient reader takes this; the strict parse fails first and the
      // JSONC retry is what has to quote the keys.
      const config = '''
\uFEFF  // hand-written
{
  sites: [
    {key: "a", name: "甲", type: 3, api: "https://a.example/api"},
  ],
}''';
      final result = parseConfig(config);
      expect(result.ok, isTrue, reason: result.error);
      expect(result.sites.single.name, '甲');
      expect(result.sites.single.api, 'https://a.example/api');
    });

    test('explains the common failure modes', () {
      expect(parseConfig('').error, '配置为空');
      expect(parseConfig('   ').error, '配置为空');
      expect(parseConfig('https://example.com/config.json').error, '这是网址，不是配置内容');
      expect(parseConfig('随便写点什么').ok, isFalse);
      expect(parseConfig('{"sites":[]}').error, hasLength(greaterThan(0)));
      expect(
        parseConfig('{"urls":[{"url":"https://a/b"}]}').error,
        '这是多仓聚合地址，请贴单个仓库的配置',
      );
    });

    test('reads a MoonTV api_site config as CMS sites', () {
      const config = '''
{
  "cache_time": 3600,
  "api_site": {
    "api_1": {"name":"TV-1080资源","api":"https://api.1080zyku.com/inc/api_mac10.php","detail":"https://api.1080zyku.com"},
    "api_2": {"name":"AV-155资源","api":"https://155api.com/api.php/provide/vod"}
  }
}
''';
      final result = parseConfig(config);
      expect(result.ok, isTrue, reason: result.error);
      expect(result.count, 2);
      expect(result.sites.map((s) => s.key), ['api_1', 'api_2']);
      expect(result.sites.first.name, 'TV-1080资源');
      expect(result.sites.first.type, 'cms');
      expect(result.sites.first.api, contains('api_mac10.php'));
    });

    test('api_site keeps stable ids and skips entries without an http api', () {
      const config = '''
{"api_site":{
  "good":{"name":"好站","api":"https://a.example/api.php/provide/vod"},
  "bad":{"name":"坏站","api":"not a url"},
  "api_1":{"name":"另一个","api":"https://b.example/api.php/provide/vod"}
}}
''';
      final result = parseConfig(config);
      expect(result.count, 2);
      expect(result.invalid, 1);
      expect(result.sites.map((s) => s.key), ['good', 'api_1']);
    });

    test('entry with neither name nor key is skipped, not fatal', () {
      const config = '[{"key":"a","name":"甲"},{"type":3,"api":"x"}]';
      final result = parseConfig(config);
      expect(result.ok, isTrue);
      expect(result.count, 1);
      expect(result.invalid, 1);
    });

    test('reads a Base58-encoded config (relay format=2)', () {
      const config = '''
{"cache_time":7200,"api_site":{
  "iqiyizyapi.com":{"name":"爱奇艺","api":"https://iqiyizyapi.com/api.php/provide/vod"},
  "dbzy.tv":{"name":"豆瓣资源","api":"https://caiji.dbzy5.com/api.php/provide/vod"}
}}
''';
      final encoded = _base58Encode(utf8.encode(config));
      final result = parseConfig(encoded);
      expect(result.ok, isTrue, reason: result.error);
      expect(result.count, 2);
      expect(result.sites.map((s) => s.key), ['iqiyizyapi.com', 'dbzy.tv']);
      expect(result.sites.first.type, 'cms');
      expect(result.isPureCms, isTrue);
    });

    test('Base58 that decodes to non-JSON falls back to the line parser', () {
      // '1' * 40 decodes to zero bytes -- valid Base58, not a document.
      final result = parseConfig('1' * 40);
      expect(result.ok, isFalse);
      expect(result.error, isNot('Base58 解出来的内容不是合法 JSON'));
    });

    test('isPureCms distinguishes api_site from a mixed spider config', () {
      const cms = '{"api_site":{"a":{"name":"甲","api":"https://a.example/x"}}}';
      const mixed = '{"sites":[{"key":"a","name":"甲","api":"x"}],'
          '"api_site":{"b":{"name":"乙","api":"https://b.example/x"}}}';
      const spider = '{"sites":[{"key":"a","name":"甲","api":"x"}]}';
      expect(parseConfig(cms).isPureCms, isTrue);
      expect(parseConfig(mixed).isPureCms, isFalse);
      expect(parseConfig(spider).isPureCms, isFalse);
      // The pure-CMS source gets its own group and stays searchable in Chinese.
      expect(sourceTypeLabelOf('cms'), 'CMS');
      expect(sourceTypeSearchAliases['cms'], '影视接口');
    });

    test('a 饭太硬 config yields its five live playlists', () {
      // The five lives from 饭太硬 /tv, verbatim in shape (the feed marks all
      // of them type:0 although every url is an m3u / iptv.php list).
      const raw = '''
{"sites":[{"key":"荐片","name":"荐片","api":"csp_JPJGuard"}],
 "lives":[
  {"name":"综合","type":0,"url":"http://193.123.86.190:14888/TV/iptv.php","ua":"bingcha/1.1 (mianfeifenxiang)","playerType":2},
  {"name":"Kimentanm","type":0,"url":"https://ghproxy.net/https://raw.githubusercontent.com/Kimentanm/aptv/master/m3u/iptv.m3u","playerType":2},
  {"name":"虎牙一起看","type":0,"url":"https://sub.ottiptv.cc/huyayqk.m3u","playerType":2,"timeout":10},
  {"name":"斗鱼一起看","type":0,"url":"https://sub.ottiptv.cc/douyuyqk.m3u","playerType":2,"timeout":10},
  {"name":"YY轮播","type":0,"url":"https://sub.ottiptv.cc/yylunbo.m3u","playerType":2,"timeout":10}
 ]}''';
      final result = parseConfig(raw);
      expect(result.ok, isTrue);
      expect(result.lives.length, 5);
      expect(
        result.lives.map((e) => e.name).toList(),
        ['综合', 'Kimentanm', '虎牙一起看', '斗鱼一起看', 'YY轮播'],
      );
      expect(
        result.lives.first.url,
        'http://193.123.86.190:14888/TV/iptv.php',
      );
      expect(result.lives.first.ua, contains('bingcha'));
      expect(result.lives.first.playerType, 2);
      // The feed type is unreliable (all zero here); what matters is the url.
      expect(result.lives.every((e) => e.url.isNotEmpty), isTrue);
    });

    test('a lives-only config is valid and keeps ua / timeout', () {
      const raw =
          '{"lives":[{"name":"央视","url":"https://x.example/a.m3u",'
          '"ua":"okHttp/1.2","timeout":10},'
          '{"name":"","url":"https://x.example/bad.m3u"}]}';
      final result = parseConfig(raw);
      expect(result.ok, isTrue);
      expect(result.sites, isEmpty);
      expect(result.lives.length, 1);
      expect(result.lives.single.name, '央视');
      expect(result.lives.single.ua, 'okHttp/1.2');
      expect(result.lives.single.timeout, 10);
    });
  });

  test('a real 饭太硬 JSONC config yields every site, not line-parser garbage', () {
    final raw = File('test/fixtures/fty_config.jsonc').readAsStringSync();
    final result = parseConfig(raw);
    expect(result.ok, isTrue, reason: result.error);
    expect(result.count, greaterThanOrEqualTo(48));
    expect(result.invalid, 0);
    expect(result.sites.firstWhere((s) => s.key == '玩偶').api, 'csp_WoGGGuard');
    // The jar every csp_ site needs is carried from the config's `spider` field.
    expect(result.spider, contains('.jpg;md5;'));
    expect(result.spider, contains('260ed9feb9da3e76147be7ee9e017005'));
  });

  test('a config opened by a disclaimer comment still parses every site', () {
    // Many encrypted TVBox subscriptions (南风 etc.) decrypt to a // comment
    // line above the JSON object. The JSONC retry must accept that head,
    // otherwise the document falls into the $ line parser and yields garbage.
    const raw = '''
// 免费分享，请勿用于违法用途
{
  "spider": "https://x/jar.jpg;md5;abc",
  "sites": [
    {"key":"a","name":"甲","api":"csp_A","type":3},
    {"key":"b","name":"乙","api":"csp_B","type":3}
  ]
}''';
    final result = parseConfig(raw);
    expect(result.ok, isTrue, reason: result.error);
    expect(result.count, 2);
    expect(result.invalid, 0);
    expect(result.sites.map((s) => s.key), ['a', 'b']);
  });

  test('a config with no spider field reports an empty jar address', () {
    final result = parseConfig('{"sites":[{"key":"a","name":"甲","api":"https://a/x"}]}');
    expect(result.ok, isTrue);
    expect(result.spider, '');
  });

  test('SourceInfo keeps the jar address across a JSON round-trip', () {
    const source = SourceInfo(
      id: 's',
      type: 'tvbox',
      name: 'x',
      url: '',
      spider: 'https://x/spider.jpg;md5;abc',
    );
    final restored = SourceInfo.fromJson(source.toJson());
    expect(restored.spider, 'https://x/spider.jpg;md5;abc');
    expect(source.copyWith(name: 'y').spider, source.spider);
  });
}
