import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';

void main() {
  late Directory temp;
  late Directory scripts;

  setUp(() async {
    AppStore.seedSampleUserData = false;
    temp = await Directory.systemTemp.createTemp('lcb_migrate_test_');
    scripts = Directory('${temp.path}${Platform.pathSeparator}stored');
    AppStore.localScriptDirOverride = scripts;
  });

  tearDown(() {
    AppStore.localScriptDirOverride = null;
    AppStore.seedSampleUserData = true;
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  Future<void> seed(List<SourceInfo> sources) async {
    SharedPreferences.setMockInitialValues({
      'seeded': true,
      'sources': jsonEncode(sources.map((s) => s.toJson()).toList()),
    });
  }

  Future<File> onDesktop(String name, String body) =>
      File('${temp.path}${Platform.pathSeparator}$name')
          .writeAsBytes(utf8.encode(body));

  test('an old Desktop py source is copied and gets a site written back',
      () async {
    final desktop = await onDesktop('影探4K.py', '# spider\n');
    await seed([
      SourceInfo(
        id: 'py-old',
        type: 'py',
        name: '影探4K',
        url: desktop.path,
      ),
    ]);

    final store = await AppStore.load();
    final source = store.sources.single;

    expect(source.url, contains('stored'), reason: '配置应指向数据目录副本');
    expect(File(source.url).existsSync(), isTrue);
    expect(source.sites, hasLength(1));
    expect(source.sites.single.key, 'py-old');
    expect(source.sites.single.api, source.url);
  });

  test('deleting the Desktop original after migration leaves the source intact',
      () async {
    final desktop = await onDesktop('del.py', 'v = 1\n');
    await seed([
      SourceInfo(id: 'py-del', type: 'py', name: 'del', url: desktop.path),
    ]);

    final first = await AppStore.load();
    final staged = first.sources.single.url;
    desktop.deleteSync();

    final reloaded = await AppStore.load();
    expect(reloaded.sources.single.url, staged);
    expect(File(reloaded.sources.single.url).existsSync(), isTrue);
  });

  test('migration is idempotent across reloads', () async {
    final desktop = await onDesktop('idem.py', 'x\n');
    await seed([
      SourceInfo(id: 'py-idem', type: 'py', name: 'idem', url: desktop.path),
    ]);

    final first = await AppStore.load();
    final second = await AppStore.load();
    expect(second.sources.single.url, first.sources.single.url);
    expect(second.sources.single.sites, hasLength(1));
  });

  test('a source with existing sites keeps them; only url changes', () async {
    final desktop = await onDesktop('keep.py', 'y\n');
    await seed([
      SourceInfo(
        id: 'py-keep',
        type: 'py',
        name: 'keep',
        url: desktop.path,
        sites: const [
          SiteInfo(key: 'custom-key', name: '自定义平台', api: 'custom-key'),
        ],
      ),
    ]);

    final source = (await AppStore.load()).sources.single;
    expect(source.url, contains('stored'));
    expect(source.sites.single.key, 'custom-key');
    expect(source.sites.single.api, 'custom-key');
  });

  test('remote .py urls and non-script sources are not staged', () async {
    await seed([
      const SourceInfo(
        id: 'py-remote',
        type: 'py',
        name: 'remote',
        url: 'https://example.com/main.py',
      ),
      const SourceInfo(
        id: 'tv-1',
        type: 'tvbox',
        name: 'config',
        url: 'https://example.com/cfg.json',
      ),
    ]);

    final sources = (await AppStore.load()).sources;
    expect(sources.first.url, 'https://example.com/main.py');
    expect(sources.first.sites, isEmpty);
    expect(sources.last.url, 'https://example.com/cfg.json');
  });
}
