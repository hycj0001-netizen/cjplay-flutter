import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/source_import.dart';
import 'package:lai_cui_ba/services/source_package.dart';

const catBundleIndexJs = r'''
var demo={meta:{key:"duoduo",name:"\u300C\u76D8\u300D\u591A\u591A",type:3},api:"x"};
''';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('lcb-import-');
  });

  tearDown(() {
    if (root.existsSync()) {
      try {
        root.deleteSync(recursive: true);
      } on FileSystemException {
        // Windows occasionally holds a handle for a moment; %TEMP% is fine.
      }
    }
  });

  File write(String relative, String content) {
    final file = File(
      '${root.path}${Platform.pathSeparator}'
      '${relative.replaceAll('/', Platform.pathSeparator)}',
    );
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
    return file;
  }

  test('a .lcb resource package imports its source', () async {
    final file = write(
      '豆儿猫源.lcb',
      SourcePackage.encode(
        const SourceInfo(
          id: 'from-original',
          type: 'tvbox',
          name: '豆儿猫源',
          url: 'https://example.com/config.js',
          homeSite: 'home',
        ),
      ),
    );

    final outcome = await importPaths([file.path]);

    expect(outcome.count, 1);
    expect(outcome.skipped, isEmpty);
    expect(outcome.sources.single.name, '豆儿猫源');
    expect(outcome.sources.single.url, 'https://example.com/config.js');
  });

  test('a .bcl package from BieCuiLe imports too', () async {
    final file = write(
      '豆儿猫源.bcl',
      SourcePackage.encode(
        const SourceInfo(
          id: 'from-biecuile',
          type: 'tvbox',
          name: '别催了的包',
          url: 'https://example.com/original.js',
        ),
      ),
    );

    final outcome = await importPaths([file.path]);

    expect(outcome.count, 1);
    expect(outcome.skipped, isEmpty);
    expect(outcome.sources.single.name, '别催了的包');
  });

  test('a package carrying a php source keeps it through the restore', () async {
    // The original 1.1.9 runs php spiders, so a package exported there legitimately
    // holds one. Restoring it must not drop part of the user's config; the refusal
    // applies to loose php files (folder / ZIP / picker), not to a package.
    final file = write(
      '老客户端导出.bcl',
      SourcePackage.encode(
        const SourceInfo(
          id: 'old-php',
          type: 'php',
          name: '老 PHP 源',
          url: 'http://example.com/spider.php',
        ),
      ),
    );

    final outcome = await importPaths([file.path]);

    expect(outcome.sources.single.type, 'php');
    expect(outcome.skipped, isEmpty);
  });

  test('a broken .lcb reports why instead of adding nothing silently', () async {
    final file = write('broken.lcb', '{"app":"other","version":1}');

    final outcome = await importPaths([file.path]);

    expect(outcome.isEmpty, isTrue);
    expect(outcome.skipped.single, contains('不是这个版本可识别的资源包'));
  });

  test('a JSON config becomes a source carrying its sites', () async {
    final file = write(
      '我的配置.json',
      jsonEncode({
        'sites': [
          {'key': 'a', 'name': 'A 站', 'type': 3, 'api': 'https://a/api.php'},
          {'key': 'b', 'name': 'B 站', 'type': 1, 'api': 'https://b/api.php'},
        ],
      }),
    );

    final outcome = await importPaths([file.path]);

    expect(outcome.count, 1);
    expect(outcome.skipped, isEmpty);
    final source = outcome.sources.single;
    expect(source.type, 'tvbox');
    expect(source.name, '我的配置');
    expect(source.sites.map((site) => site.name), ['A 站', 'B 站']);
    // The imported source points its home feed at its own first site.
    expect(source.homeSite, 'a');
    // Kept so the card can say where it came from.
    expect(source.url, file.path);
  });

  test('an api_site config is imported as a CMS source', () async {
    final file = write(
      'cms.json',
      jsonEncode({
        'api_site': {
          'a': {'name': 'A 站', 'api': 'https://a.example/api.php/provide/vod'},
          'b': {'name': 'B 站', 'api': 'https://b.example/api.php/provide/vod'},
        },
      }),
    );

    final outcome = await importPaths([file.path]);

    expect(outcome.count, 1);
    expect(outcome.skipped, isEmpty);
    final source = outcome.sources.single;
    expect(source.type, 'cms');
    expect(source.sites.map((site) => site.type), ['cms', 'cms']);
    expect(source.homeSite, 'a');
  });

  test('a one-site-per-line txt is read as a TVBox list, not a live list',
      () async {
    final file = write('手写站点.txt', '甲站\$https://jia/api.php\$ext\n乙站\$https://yi/api.php');

    final outcome = await importPaths([file.path]);

    expect(outcome.count, 1);
    final source = outcome.sources.single;
    expect(source.type, 'tvbox');
    expect(source.sites, hasLength(2));
    expect(source.channelCount, 0);
  });

  test('an m3u list becomes a live source with its channel count', () async {
    final file = write(
      'iptv.m3u',
      '#EXTM3U\n'
      '#EXTINF:-1 tvg-name="CCTV1",CCTV1\nhttp://x/1.m3u8\n'
      '#EXTINF:-1 tvg-name="CCTV2",CCTV2\nhttp://x/2.m3u8\n'
      '#EXTINF:-1 tvg-name="湖南",湖南\nhttp://x/3.m3u8\n',
    );

    final outcome = await importPaths([file.path]);

    expect(outcome.count, 1);
    final source = outcome.sources.single;
    expect(source.type, 'live');
    expect(source.name, 'iptv');
    expect(source.channelCount, 3);
    expect(source.sites, isEmpty);
  });

  test('a plain URL txt counts as a live list too', () async {
    final file = write('频道.txt', 'http://a/1.m3u8\nhttp://a/2.m3u8\n');

    final outcome = await importPaths([file.path]);

    expect(outcome.sources.single.type, 'live');
    expect(outcome.sources.single.channelCount, 2);
  });

  test('a spider file is copied into the data dir and becomes one site',
      () async {
    final file = write('spider/我的源.py', 'class Spider:\n  pass\n');
    final staged = Directory('${root.path}${Platform.pathSeparator}stored');

    final outcome = await importPaths([file.path], scriptDir: staged);

    final source = outcome.sources.single;
    expect(source.type, 'py');
    expect(source.name, '我的源');
    // The runtime reads the app's copy, not the Desktop original.
    expect(source.url, isNot(file.path));
    expect(File(source.url).existsSync(), isTrue);
    expect(source.sites, hasLength(1));
    expect(source.sites.single.key, source.id);
    expect(source.sites.single.api, source.url);
  });

  test('unknown and empty files are reported, not imported', () async {
    final readme = write('readme.md', '# 说明');
    final empty = write('空.json', '');
    final notConfig = write('数据.json', '{"hello": 1}');

    final outcome = await importPaths([readme.path, empty.path, notConfig.path]);

    expect(outcome.sources, isEmpty);
    expect(outcome.skipped, hasLength(3));
    expect(outcome.skipped.first, contains('readme.md'));
    expect(outcome.summary, contains('readme.md'));
    expect(outcome.count, 0);
  });

  test('a folder import walks subdirectories and skips the rest', () async {
    write(
      'conf/config.json',
      jsonEncode({
        'sites': [
          {'key': 'a', 'name': 'A', 'type': 3},
        ],
      }),
    );
    write('live/iptv.m3u', '#EXTM3U\n#EXTINF:-1,A\nhttp://a/1.m3u8\n');
    write('spiders/x.py', 'pass\n');
    write('notes.md', 'ignore me');

    final outcome = await importDirectory(root.path);

    expect(outcome.count, 3);
    expect(
      outcome.sources.map((source) => source.type).toSet(),
      {'tvbox', 'live', 'py'},
    );
    expect(outcome.skipped, isEmpty);
  });

  test('a folder import drops php and says how many it dropped', () async {
    write('spiders/x.py', 'pass\n');
    write('spiders/old.php', '<?php echo 1;\n');
    write('spiders/older.php', '<?php echo 2;\n');

    final outcome = await importDirectory(root.path);

    expect(outcome.sources.map((source) => source.type).toSet(), {'py'});
    final note = outcome.skipped.single;
    expect(note, contains('2 个 php 文件'));
    expect(note, contains('PHP 运行时'));
    // The count is one note, not one skipped entry per file.
    expect(outcome.summary, contains('2 个 php 文件'));
  });

  test('a php path handed straight to the importer is refused', () async {
    final file = write('spider.php', '<?php echo 1;\n');

    final outcome = await importPaths([file.path]);

    expect(outcome.sources, isEmpty);
    expect(outcome.skipped.single, contains('spider.php'));
    expect(outcome.skipped.single, contains('PHP 运行时'));
  });

  test('a catvod bundle becomes one runnable cat source', () async {
    write('猫源/index.js', catBundleIndexJs);
    write('猫源/index.config.js', '({ theme: "dark" })');

    final outcome = await importDirectory(root.path);

    expect(outcome.sources, hasLength(1));
    expect(outcome.skipped, isEmpty);
    final source = outcome.sources.single;
    expect(source.type, 'cat');
    expect(source.name, '猫源');
    expect(source.url, startsWith('file:'));
    expect(source.url, endsWith('/index.js'));
    expect(source.sites, hasLength(1));
    expect(source.homeSite, 'nodejs_duoduo');
  });

  test('two bundles in one folder become two cat sources', () async {
    write('甲/index.js', catBundleIndexJs);
    write('甲/index.config.js', '({})');
    write(
      '乙/index.js',
      'var b={meta:{key:"other",name:"OTHER",type:3},api:"x"};',
    );
    write('乙/index.config.js', '({})');

    final outcome = await importDirectory(root.path);

    expect(outcome.sources.map((s) => s.name).toSet(), {'甲', '乙'});
    expect(outcome.sources.every((s) => s.type == 'cat'), isTrue);
    expect(
      outcome.sources.map((s) => s.homeSite).toSet(),
      {'nodejs_duoduo', 'nodejs_other'},
    );
  });

  test('a picked catvod index.js becomes a cat source', () async {
    final index = write('index.js', catBundleIndexJs);
    write('index.config.js', '({})');

    final outcome = await importPaths([index.path]);

    expect(outcome.sources.single.type, 'cat');
    expect(outcome.skipped, isEmpty);
  });

  test('a plain index.js without a cat bundle is still imported', () async {
    final index = write('index.js', 'function init() { return 1; }\n');

    final outcome = await importPaths([index.path]);

    expect(outcome.sources.single.type, 'js');
    expect(outcome.skipped, isEmpty);
  });

  test('a folder import treats a lone index.js the way a pick does', () async {
    // Both entry points have to agree on what a bundle is. A folder import used
    // to accept any index.js that parsed, so the same file landed as a cat
    // source from the folder button and as a plain js spider from the file
    // picker -- two different cards for one file.
    write('甲/index.js', catBundleIndexJs);

    final fromFolder = await importDirectory(root.path);
    final fromPick = await importPaths([
      '${root.path}${Platform.pathSeparator}甲'
      '${Platform.pathSeparator}index.js',
    ]);

    expect(fromFolder.sources.single.type, 'js');
    expect(fromPick.sources.single.type, 'js');
  });

  test('a bundled helper script is not imported as its own source', () async {
    // Real bundles split code across files it `require`s. Those are not
    // spiders: importing them yields cards that error on open.
    write('甲/index.js', catBundleIndexJs);
    write('甲/index.config.js', '({})');
    write('甲/internal.js', 'module.exports = {};\n');
    write('甲/lib/util.js', 'module.exports = 1;\n');

    final outcome = await importDirectory(root.path);

    expect(outcome.sources, hasLength(1));
    expect(outcome.sources.single.type, 'cat');
    expect(outcome.sources.single.name, '甲');
  });

  test('a catvod ZIP imports its bundle as a cat source', () async {
    final archive = Archive();
    void add(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    add('猫源/index.js', catBundleIndexJs);
    add('猫源/index.config.js', '({})');
    final zip = File('${root.path}${Platform.pathSeparator}猫源.zip')
      ..writeAsBytesSync(ZipEncoder().encode(archive).toList());

    final target = Directory('${root.path}${Platform.pathSeparator}u-cat');
    final outcome = await importZip(zip.path, unpackTo: target);

    expect(outcome.sources.single.type, 'cat');
    expect(outcome.skipped, isEmpty);
    expect(
      File(Uri.parse(outcome.sources.single.url).toFilePath()).existsSync(),
      isTrue,
    );
  });

  test('a missing folder explains itself instead of throwing', () async {
    final outcome = await importDirectory(
      '${root.path}${Platform.pathSeparator}nope',
    );
    expect(outcome.sources, isEmpty);
    expect(outcome.skipped.single, contains('不存在'));
  });

  test('a ZIP is unpacked and imported, and unsafe entries are dropped',
      () async {
    final archive = Archive();
    void add(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    add(
      'pkg/config.json',
      jsonEncode({
        'sites': [
          {'key': 'z', 'name': 'Z 站', 'type': 3},
        ],
      }),
    );
    add('pkg/list.m3u', '#EXTM3U\n#EXTINF:-1,B\nhttp://b/1.m3u8\n');
    add('../escape.json', '{"sites":[]}');

    final zip = File('${root.path}${Platform.pathSeparator}本地包.zip');
    zip.writeAsBytesSync(ZipEncoder().encode(archive).toList());

    // Mirrors production: the package lives under `imported/`, and its staging
    // area is a sibling of that folder rather than a child of it.
    final target = Directory(
      '${root.path}${Platform.pathSeparator}imported'
      '${Platform.pathSeparator}unpacked',
    );
    final outcome = await importZip(zip.path, unpackTo: target);

    expect(outcome.count, 2);
    expect(outcome.sources.map((s) => s.name).toSet(), {'config', 'list'});
    // The `..` entry must not land outside the target directory.
    expect(
      File('${root.path}${Platform.pathSeparator}escape.json').existsSync(),
      isFalse,
    );
    expect(
      File(
        '${target.path}${Platform.pathSeparator}pkg'
        '${Platform.pathSeparator}config.json',
      ).existsSync(),
      isTrue,
    );
  });

  test('a php spider inside a ZIP is unpacked but never imported', () async {
    final archive = Archive();
    void add(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    add(
      'pkg/config.json',
      jsonEncode({
        'sites': [
          {'key': 'p', 'name': 'P 站', 'type': 3},
        ],
      }),
    );
    add('pkg/spider.php', '<?php echo 1;\n');

    final zip = File('${root.path}${Platform.pathSeparator}带php.zip');
    zip.writeAsBytesSync(ZipEncoder().encode(archive).toList());

    final target = Directory('${root.path}${Platform.pathSeparator}u3');
    final outcome = await importZip(zip.path, unpackTo: target);

    expect(outcome.sources.map((source) => source.type).toSet(), {'tvbox'});
    expect(outcome.skipped.single, contains('1 个 php 文件'));
    // Dropped from the import, still unpacked on disk: the archive is the
    // user's own folder and we do not silently rewrite its contents.
    expect(
      File('${target.path}${Platform.pathSeparator}pkg'
              '${Platform.pathSeparator}spider.php')
          .existsSync(),
      isTrue,
    );
  });

  test('a non-zip file reports instead of crashing', () async {
    final target = Directory(
      '${root.path}${Platform.pathSeparator}imported'
      '${Platform.pathSeparator}u2',
    );
    target.createSync(recursive: true);
    final kept = File('${target.path}${Platform.pathSeparator}keep.json')
      ..writeAsStringSync('{"sites":[]}');
    final fake = write('假的.zip', 'not a zip at all');

    final outcome = await importZip(fake.path, unpackTo: target);

    expect(outcome.sources, isEmpty);
    expect(outcome.skipped.single, contains('ZIP'));
    // Validate before touching the disk: the package imported under this name
    // stays exactly as it was.
    expect(kept.existsSync(), isTrue);
  });

  test('a half-written archive leaves the previous package intact', () async {
    final target = Directory(
      '${root.path}${Platform.pathSeparator}imported'
      '${Platform.pathSeparator}pkg',
    );
    target.createSync(recursive: true);
    final kept = File('${target.path}${Platform.pathSeparator}old.json')
      ..writeAsStringSync('{"sites":[]}');

    // `x` lands as a file, so `x/y` cannot create its parent: extraction dies
    // half way, which is what a truncated or re-packed archive looks like.
    final archive = Archive();
    for (final name in <String>['x', 'x/y']) {
      archive.addFile(ArchiveFile(name, 2, utf8.encode('{}')));
    }
    final zip = File('${root.path}${Platform.pathSeparator}broken.zip')
      ..writeAsBytesSync(ZipEncoder().encode(archive).toList());

    final outcome = await importZip(zip.path, unpackTo: target);

    expect(outcome.sources, isEmpty);
    expect(outcome.skipped.single, contains('解压'));
    expect(kept.existsSync(), isTrue);
    expect(
      Directory('${root.path}${Platform.pathSeparator}imported__staging__pkg')
          .existsSync(),
      isFalse,
      reason: '暂存目录不能留残骸',
    );
  });

  test('re-importing a package replaces it instead of merging into it',
      () async {
    final target = Directory(
      '${root.path}${Platform.pathSeparator}imported'
      '${Platform.pathSeparator}pkg',
    );
    const config = '{"sites":[{"key":"a","name":"A","type":3}]}';

    Future<void> pack(String name, Map<String, String> files) async {
      final archive = Archive();
      files.forEach((path, content) {
        final bytes = utf8.encode(content);
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
      });
      final zip = File('${root.path}${Platform.pathSeparator}$name')
        ..writeAsBytesSync(ZipEncoder().encode(archive).toList());
      final outcome = await importZip(zip.path, unpackTo: target);
      expect(outcome.skipped, isEmpty);
    }

    await pack('v1.zip', {'a.json': config, 'b.json': config});
    expect(
      File('${target.path}${Platform.pathSeparator}b.json').existsSync(),
      isTrue,
    );

    await pack('v2.zip', {'a.json': config});
    // A file the new package no longer ships must not survive the swap.
    expect(
      File('${target.path}${Platform.pathSeparator}b.json').existsSync(),
      isFalse,
    );
    expect(
      File('${target.path}${Platform.pathSeparator}a.json').existsSync(),
      isTrue,
    );
  });

  test('an archive with nothing importable keeps the old package too',
      () async {
    final target = Directory(
      '${root.path}${Platform.pathSeparator}imported'
      '${Platform.pathSeparator}pkg',
    );
    target.createSync(recursive: true);
    final kept = File('${target.path}${Platform.pathSeparator}old.json')
      ..writeAsStringSync('{"sites":[]}');

    final archive = Archive();
    final bytes = utf8.encode('{"sites":[]}');
    archive.addFile(ArchiveFile('../escape.json', bytes.length, bytes));
    final zip = File('${root.path}${Platform.pathSeparator}escape.zip')
      ..writeAsBytesSync(ZipEncoder().encode(archive).toList());

    final outcome = await importZip(zip.path, unpackTo: target);

    expect(outcome.sources, isEmpty);
    expect(outcome.skipped.single, contains('没有可导入的文件'));
    expect(kept.existsSync(), isTrue);
  });

  test('channel counting prefers EXTINF over bare urls', () {
    expect(countLiveChannels(''), 0);
    expect(countLiveChannels('#EXTM3U\n'), 0);
    expect(
      countLiveChannels('#EXTM3U\n#EXTINF:-1,A\nhttp://a\n#EXTINF:-1,B\nhttp://b\n'),
      2,
    );
    expect(countLiveChannels('http://a\nhttp://b\nhttp://c\n'), 3);
  });

  group('unpack folder name', () {
    test('a name made of dots never becomes the parent directory', () {
      // 包名来自文件名，市场里下载的 zip 名字还会被百分号解码：
      // `%2E%2E%2E.zip` → `...zip` → 去掉扩展名后正好是 `..`。
      // 解包前会先删目标目录，`imported/..` 就是整个 app 数据目录。
      expect(sanitizeImportSegment('..'), 'package');
      expect(sanitizeImportSegment('.'), 'package');
      expect(sanitizeImportSegment('...'), 'package');
      expect(sanitizeImportSegment(' .. '), 'package');
      expect(sanitizeImportSegment(''), 'package');
      expect(sanitizeImportSegment('   '), 'package');
      // 只裁掉结尾的点，正常的名字要保住。
      expect(sanitizeImportSegment('小虎斑_20261208'), '小虎斑_20261208');
      expect(sanitizeImportSegment('pkg.v2'), 'pkg.v2');
      expect(sanitizeImportSegment('pkg.v2...'), 'pkg.v2');
    });

    test('路径分隔符和 Windows 设备名都被收敛成一个目录名', () {
      expect(sanitizeImportSegment('a/b'), 'a_b');
      expect(sanitizeImportSegment(r'a\b'), 'a_b');
      expect(sanitizeImportSegment('C:evil'), 'C_evil');
      expect(sanitizeImportSegment('con'), '_con');
      expect(sanitizeImportSegment('LPT1'), '_LPT1');
    });
  });
}
