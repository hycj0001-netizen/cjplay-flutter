import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/source_import.dart';
import 'package:lai_cui_ba/services/zip_package.dart';

/// Builds a zip on disk from `name -> content` entries inside a temp dir.
Future<File> makeZip(Map<String, String> files, String name) async {
  final dir = await Directory.systemTemp.createTemp('zip_pkg_test_');
  final archive = Archive();
  files.forEach((path, content) {
    archive.addFile(
      ArchiveFile(path, utf8.encode(content).length, utf8.encode(content)),
    );
  });
  final List<int> bytes = ZipEncoder().encode(archive);
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await file.writeAsBytes(bytes);
  return file;
}

const configWithDeps = r'''
{
  "spider": "./custom_spider.jar",
  "sites": [
    {"key": "jar1", "name": "jar 站", "type": 3, "api": "csp_Demo", "ext": "./lib/demo.json"},
    {"key": "js1", "name": "js 站", "type": 3, "api": "./lib/spider.js", "ext": ""}
  ],
  "lives": [{"name": "直播A", "url": "http://x/live.m3u"}]
}
''';

void main() {
  group('scanZipConfigs', () {
    test('识别含站点的 json 为配置、依赖 json 不算配置', () async {
      final zip = await makeZip({
        'tvbox/tvbox.json': configWithDeps,
        'tvbox/lib/demo.json': '{"data": []}', // no sites -> dependency
        'tvbox/lib/spider.js': 'function x(){}',
        'tvbox/custom_spider.jar': 'JARBYTES',
      }, '小虎斑.zip');

      final scan = await scanZipConfigs(zip.path);
      expect(scan.ok, isTrue);
      expect(scan.configs.length, 1);
      expect(scan.configs.first.label, 'tvbox · tvbox');
      expect(scan.configs.first.path, 'tvbox/tvbox.json');
      expect(scan.configs.first.siteCount, 2);
      expect(scan.configs.first.spider, './custom_spider.jar');
      expect(scan.totalFiles, 4);
      expect(scan.dependencyCount, 3);
    });

    test('两份配置都列出，依赖文件不列', () async {
      final zip = await makeZip({
        'pkg/a.json': configWithDeps,
        'pkg/b.json': configWithDeps,
        'pkg/lib/dep.js': 'x',
      }, 'two.zip');
      final scan = await scanZipConfigs(zip.path);
      expect(scan.configs.length, 2);
      expect(scan.configs.map((c) => c.label), ['pkg · a', 'pkg · b']);
    });

    test('坏包与无配置的包给出错误、 configs 为空', () async {
      final bad = await makeZip({'readme.txt': 'hi'}, 'bad.zip');
      final scan = await scanZipConfigs(bad.path);
      expect(scan.ok, isFalse);
      expect(scan.configs, isEmpty);
      expect(scan.error, contains('没有找到可导入的配置'));

      final missing = await scanZipConfigs(
        '${bad.parent.path}${Platform.pathSeparator}nope.zip',
      );
      expect(missing.ok, isFalse);
      expect(missing.error, contains('不存在'));
    });

    test('一个 ZIP 里的两个猫源包各列一行', () async {
      final zip = await makeZip({
        '猫源/甲/index.js': r'var a={meta:{key:"a",name:"A",type:3},api:"x"};',
        '猫源/甲/index.config.js': '({})',
        '猫源/乙/index.js': r'var b={meta:{key:"b",name:"B",type:3},api:"y"};',
        '猫源/乙/index.config.js': '({})',
      }, '猫源.zip');

      final scan = await scanZipConfigs(zip.path);

      expect(scan.ok, isTrue);
      expect(scan.configs, hasLength(2));
      expect(
        scan.configs.map((c) => c.path),
        ['猫源/甲/index.js', '猫源/乙/index.js'],
      );
      // 名字取包目录，不重复路径——弹框下一行本来就显示完整路径。
      expect(scan.configs.map((c) => c.label), ['猫源 · 甲', '猫源 · 乙']);
      expect(scan.configs.map((c) => c.siteCount), [1, 1]);
    });

    test('包名取 zip 文件名去掉扩展名，并还原百分号编码的中文', () {
      expect(zipPackageName(r'C:\x\小虎斑_20261208.zip'), '小虎斑_20261208');
      expect(
        zipPackageName(r'C:\x\%E5%B0%8F%E8%99%8E%E6%96%91.zip'),
        '小虎斑',
      );
    });
  });

  test('扫描与解压都不留住 ZIP 句柄，同一路径可立刻覆盖', () async {
    // Streaming replaces readAsBytes, which is easy to get wrong: a stream left
    // open locks the ZIP on Windows, so re-downloading to the same path fails
    // until the app exits. Overwriting that very path proves it was released.
    final zip = await makeZip({'pkg/a.json': configWithDeps}, 'pkg.zip');
    expect((await scanZipConfigs(zip.path)).configs.length, 1);

    final unpack = await Directory.systemTemp.createTemp('zip_pkg_out_');
    addTearDown(() {
      try {
        unpack.deleteSync(recursive: true);
      } on Object {
        // Temp dir on Windows; a leftover costs nothing.
      }
    });
    final imported = await importZipConfigs(
      zip.path,
      ['pkg/a.json'],
      packageName: 'pkg',
      unpackTo: unpack,
    );
    expect(imported.count, 2); // 一份配置 + 它拆出来的一个直播源

    await zip.writeAsBytes(utf8.encode('not a zip'), flush: true);
    final rescan = await scanZipConfigs(zip.path);
    expect(rescan.ok, isFalse);
  });

  group('importZipConfigs', () {
    test('解压保结构、固化相对路径、按包名分组、拆直播', () async {
      final zip = await makeZip({
        'tvbox/tvbox.json': configWithDeps,
        'tvbox/lib/demo.json': '{"data": []}',
        'tvbox/lib/spider.js': 'function x(){return 1}',
        'tvbox/custom_spider.jar': 'JARBYTES',
      }, '小虎斑.zip');
      final unpack = await Directory.systemTemp.createTemp('zip_unpack_');

      final outcome = await importZipConfigs(
        zip.path,
        ['tvbox/tvbox.json'],
        packageName: '小虎斑',
        unpackTo: unpack,
      );

      // One tvbox source + one split live source; 45-style deps never become sources.
      expect(outcome.sources.length, 2);
      final source = outcome.sources.first;
      expect(source.type, 'tvbox');
      expect(source.name, 'tvbox');
      expect(source.groupName, '小虎斑');
      expect(source.sites.length, 2);
      // FongMi/TVBox jar address is frozen to a file:// URI, not a bare path.
      expect(source.spider, startsWith('file://'));
      expect(source.spider, endsWith('custom_spider.jar'));
      // Literal Chinese path, not percent-encoded (Path.local never decodes).
      expect(source.spider, isNot(contains('%')));
      expect(File(source.spider.substring('file://'.length)).existsSync(), isTrue);
      // Dependencies extracted next to the config.
      expect(
        File('${unpack.path}${Platform.pathSeparator}tvbox'
            '${Platform.pathSeparator}custom_spider.jar').existsSync(),
        isTrue,
      );
      // Relative jar ext and js api frozen to real absolute paths.
      final ext = source.sites.firstWhere((s) => s.key == 'jar1').ext;
      final api = source.sites.firstWhere((s) => s.key == 'js1').api;
      expect(File(ext).existsSync(), isTrue);
      expect(File(api).existsSync(), isTrue);
      expect(api, contains('lib'));
      // Live split joins the package group, not the config file name.
      expect(outcome.sources.last.type, 'live');
      expect(outcome.sources.last.name, '直播A');
      expect(outcome.sources.last.groupName, '小虎斑 直播');
    });

    test('只导入勾选的配置，未勾选的不生成源', () async {
      final zip = await makeZip({
        'pkg/a.json': configWithDeps,
        'pkg/b.json': configWithDeps,
        'pkg/lib/demo.json': '{}',
      }, 'two.zip');
      final unpack = await Directory.systemTemp.createTemp('zip_unpack_');
      final outcome = await importZipConfigs(
        zip.path,
        ['pkg/b.json'],
        packageName: 'two',
        unpackTo: unpack,
      );
      // one config source + one live, all from b.json only.
      expect(outcome.sources.where((s) => s.type == 'tvbox').length, 1);
      expect(outcome.sources.first.name, 'b');
      expect(outcome.skipped, isEmpty);
    });

    test('勾选两个猫源包生成两张 cat 卡片', () async {
      final zip = await makeZip({
        '猫源/甲/index.js': r'var a={meta:{key:"a",name:"A",type:3},api:"x"};',
        '猫源/甲/index.config.js': '({})',
        '猫源/乙/index.js': r'var b={meta:{key:"b",name:"B",type:3},api:"y"};',
        '猫源/乙/index.config.js': '({})',
      }, 'two-cat.zip');
      final unpack = await Directory.systemTemp.createTemp('zip_unpack_cat_');

      final outcome = await importZipConfigs(
        zip.path,
        ['猫源/甲/index.js', '猫源/乙/index.js'],
        packageName: 'two-cat',
        unpackTo: unpack,
      );

      expect(outcome.sources.map((s) => s.type), ['cat', 'cat']);
      expect(outcome.sources.map((s) => s.name), ['甲', '乙']);
      expect(
        outcome.sources.map((s) => s.homeSite),
        ['nodejs_a', 'nodejs_b'],
      );
      expect(outcome.sources.every((s) => s.url.startsWith('file:')), isTrue);
      expect(outcome.skipped, isEmpty);
    });

    test('根目录的猫源包用包名命名', () async {
      final zip = await makeZip({
        'index.js': r'var a={meta:{key:"a",name:"A",type:3},api:"x"};',
        'index.config.js': '({})',
      }, '我的猫源.zip');
      final unpack = await Directory.systemTemp.createTemp('zip_unpack_root_');

      final outcome = await importZipConfigs(
        zip.path,
        ['index.js'],
        packageName: '我的猫源',
        unpackTo: unpack,
      );

      expect(outcome.sources.single.type, 'cat');
      expect(outcome.sources.single.name, '我的猫源');
      expect(outcome.sources.single.groupName, '我的猫源');
    });

    test('伪造的选择路径不会指向包外文件', () async {
      final zip = await makeZip({
        'pkg/a.json': configWithDeps,
      }, 'one.zip');
      final unpack = await Directory.systemTemp.createTemp('zip_unpack_');
      final outcome = await importZipConfigs(
        zip.path,
        ['../outside.json'],
        packageName: 'one',
        unpackTo: unpack,
      );
      expect(outcome.isEmpty, isTrue);
    });

    test('坏包不会删掉上一次导入的同名包，也不留暂存目录', () async {
      final base = await Directory.systemTemp.createTemp('zip_unpack_');
      final unpack = Directory(
        '${base.path}${Platform.pathSeparator}imported'
        '${Platform.pathSeparator}小虎斑',
      );
      unpack.createSync(recursive: true);
      final kept = File('${unpack.path}${Platform.pathSeparator}old.json')
        ..writeAsStringSync('{"sites":[]}');

      final broken = File('${base.path}${Platform.pathSeparator}broken.zip')
        ..writeAsStringSync('not a zip');

      final outcome = await importZipConfigs(
        broken.path,
        ['old.json'],
        packageName: '小虎斑',
        unpackTo: unpack,
      );

      expect(outcome.isEmpty, isTrue);
      expect(outcome.skipped.single, contains('ZIP'));
      // 先验证再动盘：同名包原样保留。
      expect(kept.existsSync(), isTrue);
      expect(
        Directory(
          '${base.path}${Platform.pathSeparator}imported__staging__小虎斑',
        ).existsSync(),
        isFalse,
      );
    });
  });
}
