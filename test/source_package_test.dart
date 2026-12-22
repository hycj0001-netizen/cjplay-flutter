import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/source_package.dart';

/// A package exported by the real BieCuiLe 1.1.9 Windows build (captured from
/// 编辑资源 → 导出 / 分享这个源 → 保存资源包). Keeping it verbatim here pins the
/// format we promised to stay interoperable with.
const originalSample = '''
{
  "app": "langhuan",
  "version": 1,
  "sources": [
    {
      "id": "1794457036493149",
      "type": "tvbox",
      "name": "豆儿猫源",
      "url": "https://gh-proxy.com/raw.githubusercontent.com/Darklessing/catvod/refs/heads/main/douer/index.js.md5",
      "username": "",
      "password": "",
      "token": "",
      "userId": "user-1",
      "latencyMs": 11,
      "movieCount": 58,
      "showCount": 56,
      "checkedAt": 1795854261929,
      "homeSite": "nodejs_jianpian",
      "tmdbHome": false,
      "icon": "cat"
    }
  ],
  "sourcePackages": {},
  "exportedAt": "2026-12-03T17:31:37.122946"
}
''';

SourceInfo sampleSource() => const SourceInfo(
      id: 's1',
      type: 'tvbox',
      name: '豆儿猫源',
      url: 'https://example.com/config.js',
      token: 'secret-token',
      tokenUserId: 'emby-user',
      latencyMs: 11,
      movieCount: 58,
      showCount: 56,
      checkedAt: 1795854261929,
      homeSite: 'nodejs_jianpian',
      groupName: '常用',
      channelCount: 0,
      iconId: 'cat',
      sites: [
        SiteInfo(key: 'nodejs_jianpian', name: '首页', api: 'api'),
      ],
    );

void main() {
  test('our extension is .lcb and the original .bcl stays readable', () {
    expect(SourcePackage.defaultExtension, 'lcb');
    expect(SourcePackage.extensions, ['lcb', 'bcl']);
  });

  test('bundle uses the original envelope and field names', () {
    final bundle = SourcePackage.bundle(
      sampleSource(),
      exportedAt: DateTime.parse('2026-12-03T17:31:37.122946'),
    );

    expect(bundle['app'], 'langhuan');
    expect(bundle['version'], 1);
    expect(bundle['exportedAt'], '2026-12-03T17:31:37.122946');
    expect(bundle['sourcePackages'], isEmpty);
    final source = (bundle['sources'] as List).single as Map<String, dynamic>;
    expect(source['userId'], 'emby-user');
    expect(source['icon'], 'cat');
    expect(source['homeSite'], 'nodejs_jianpian');
    // Our fields travel along for a lossless round trip; the original ignores
    // keys it does not know.
    expect(source['groupName'], '常用');
    expect(source['sites'], isNotEmpty);
    // Ours is called tokenUserId, the original's is userId; do not write both.
    expect(source.containsKey('tokenUserId'), isFalse);
  });

  test('reads a package exported by the original', () {
    final sources = SourcePackage.decode(originalSample);

    expect(sources, hasLength(1));
    final source = sources.single;
    expect(source.id, '1794457036493149');
    expect(source.name, '豆儿猫源');
    expect(source.tokenUserId, 'user-1');
    expect(source.iconId, 'cat');
    expect(source.homeSite, 'nodejs_jianpian');
  });

  test('export/import round trip keeps our own fields', () {
    final encoded = SourcePackage.encode(sampleSource());
    final restored = SourcePackage.decode(encoded).single;

    expect(restored.tokenUserId, 'emby-user');
    expect(restored.iconId, 'cat');
    expect(restored.groupName, '常用');
    expect(restored.sites.single.key, 'nodejs_jianpian');
    expect(restored.token, 'secret-token');
  });

  test('rejects a file that is not a resource package', () {
    expect(
      () => SourcePackage.decode(jsonEncode({'app': 'other', 'version': 1})),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => SourcePackage.decode(jsonEncode({'app': 'langhuan', 'version': 1})),
      throwsA(isA<FormatException>()),
    );
  });

  test('writes a .lcb file the original decoder can read back', () async {
    final dir = Directory.systemTemp.createTempSync('lcb-package-');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final path = '${dir.path}${Platform.pathSeparator}豆儿猫源.lcb';

    final written = await SourcePackage.write(sampleSource(), path);

    expect(written.existsSync(), isTrue);
    expect(
      jsonDecode(await written.readAsString())['app'],
      'langhuan',
    );
    expect(SourcePackage.decode(await written.readAsString()), hasLength(1));
  });
}
