import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/local_script_store.dart';
import 'package:lai_cui_ba/services/store.dart';

void main() {
  group('Android data root paths', () {
    test('both legacy roots are derived from systemTemp (code_cache)', () {
      expect(
        androidDataRootFromSystemTemp('/data/user/0/app.laicuiba/code_cache'),
        '/data/user/0/app.laicuiba/files/lcb_data',
      );
      expect(
        legacyAndroidDataRootFromSystemTemp(
            '/data/user/0/app.laicuiba/code_cache'),
        '/data/user/0/app.laicuiba/code_cache/lcb_data',
      );
    });

    test('a bare root does not produce a doubled separator', () {
      expect(androidDataRootFromSystemTemp('/tmp'), '/files/lcb_data');
    });

    test('appDataRoot is the string view of the single appDataDirectory', () {
      // On the desktop test host there is no Android branch, but both helpers
      // must still resolve to exactly one directory -- that is the whole point
      // of the refactor (two drifting definitions caused the lost py sources).
      expect(appDataRoot(), appDataDirectory().path);
      expect(localScriptDirectory().path,
          p.join(appDataDirectory().path, 'pysrc', 'local'));
    });
  });

  group('resolveDataDirectory', () {
    test('Android is an explicit branch, not a HOME-is-empty fallback', () {
      // HOME 在 Android 上恒为空；这里把它彻底断开（传 null），仍必须算出
      // files/.config/lai_cui_ba —— 数据根不再依赖「回落到 cwd」这条链。
      expect(
        resolveDataDirectory(
          isAndroid: true,
          isWindows: false,
          currentDirectory: '/data/user/0/app.laicuiba/files',
          appData: null,
          xdgConfigHome: null,
          home: null,
          separator: '/',
        ),
        '/data/user/0/app.laicuiba/files/.config/lai_cui_ba',
      );
    });

    test('Android falls back to systemTemp when cwd is the filesystem root', () {
      // MuMu 等模拟器上进程 cwd 是 `/`：直接拼会得到 `//.config/lai_cui_ba`，
      // 根分区只读，所有落盘当场失败。系统注入的 systemTemp 才是可信来源。
      expect(
        resolveDataDirectory(
          isAndroid: true,
          isWindows: false,
          currentDirectory: '/',
          appData: null,
          xdgConfigHome: null,
          home: null,
          systemTemp: '/data/user/0/app.laicuiba/cache',
          separator: '/',
        ),
        '/data/user/0/app.laicuiba/files/.config/lai_cui_ba',
      );
    });

    test('Android keeps the cwd when systemTemp is not an app dir', () {
      // adb 把 TMPDIR 指到宿主目录时，推导出来的不是应用目录：宁可回落到
      // cwd，也不要把数据写到 `/data/local` 下。
      expect(
        resolveDataDirectory(
          isAndroid: true,
          isWindows: false,
          currentDirectory: '/data/user/0/app.laicuiba/files',
          appData: null,
          xdgConfigHome: null,
          home: null,
          systemTemp: '/data/local/tmp',
          separator: '/',
        ),
        '/data/user/0/app.laicuiba/files/.config/lai_cui_ba',
      );
    });

    test('Windows keeps %APPDATA% and falls back to cwd without it', () {
      expect(
        resolveDataDirectory(
          isAndroid: false,
          isWindows: true,
          currentDirectory: r'C:\app',
          appData: r'C:\Users\x\AppData\Roaming',
          xdgConfigHome: null,
          home: r'C:\Users\x',
          separator: r'\',
        ),
        r'C:\Users\x\AppData\Roaming\LaiCuiBa\LaiCuiBa',
      );
      expect(
        resolveDataDirectory(
          isAndroid: false,
          isWindows: true,
          currentDirectory: r'C:\app',
          appData: null,
          xdgConfigHome: null,
          home: null,
          separator: r'\',
        ),
        r'C:\app\LaiCuiBa\LaiCuiBa',
      );
    });

    test('Linux / macOS keep the XDG contract', () {
      expect(
        resolveDataDirectory(
          isAndroid: false,
          isWindows: false,
          currentDirectory: '/opt/app',
          appData: null,
          xdgConfigHome: '/xdg',
          home: '/home/x',
          separator: '/',
        ),
        '/xdg/lai_cui_ba',
      );
      expect(
        resolveDataDirectory(
          isAndroid: false,
          isWindows: false,
          currentDirectory: '/opt/app',
          appData: null,
          xdgConfigHome: null,
          home: '/home/x',
          separator: '/',
        ),
        '/home/x/.config/lai_cui_ba',
      );
    });
  });

  group('dataRootPlacementProblem', () {
    test('passes when the data root sits inside the app-private files dir', () {
      expect(
        dataRootPlacementProblem(
          isAndroid: true,
          dataRoot: '/data/user/0/app.laicuiba/files/.config/lai_cui_ba',
          currentDirectory: '/data/user/0/app.laicuiba/files',
        ),
        isNull,
      );
      expect(
        dataRootPlacementProblem(
          isAndroid: true,
          dataRoot: '/data/user/0/app.laicuiba/files',
          currentDirectory: '/data/user/0/app.laicuiba/files/',
        ),
        isNull,
        reason: '数据根就是 files 本身时也算在内（尾斜杠要归一化）',
      );
    });

    test('reports a data root outside the app-private dir', () {
      expect(
        dataRootPlacementProblem(
          isAndroid: true,
          dataRoot: '/data/local/tmp/.config/lai_cui_ba',
          currentDirectory: '/data/user/0/app.laicuiba/files',
        ),
        contains('outside the app-private files dir'),
      );
      expect(
        dataRootPlacementProblem(
          isAndroid: true,
          dataRoot: '/data/user/0/app.laicuiba/files/.config/lai_cui_ba',
          currentDirectory: '',
        ),
        contains('Directory.current is empty'),
      );
    });

    test('reports the filesystem root instead of trusting the doubled slash', () {
      // 拼错的 `//.config/lai_cui_ba` 以 `//` 开头，旧实现用 base=`/` 比较时
      // 变成 `startsWith('//')`，会把坏路径误判成「在私有目录内」——模拟器上
      // 错误刷屏却没有任何告警，就是这里漏掉的。
      expect(
        dataRootPlacementProblem(
          isAndroid: true,
          dataRoot: '//.config/lai_cui_ba',
          currentDirectory: '/',
        ),
        contains('filesystem root'),
      );
    });

    test('resolves the base through systemTemp, so a valid root passes', () {
      // cwd 是 `/` 但 systemTemp 可用：数据根其实是对的，自检不能误报。
      expect(
        dataRootPlacementProblem(
          isAndroid: true,
          dataRoot: '/data/user/0/app.laicuiba/files/.config/lai_cui_ba',
          currentDirectory: '/',
          systemTemp: '/data/user/0/app.laicuiba/cache',
        ),
        isNull,
      );
    });

    test('imposes nothing on the desktop layouts', () {
      expect(
        dataRootPlacementProblem(
          isAndroid: false,
          dataRoot: '/xdg/lai_cui_ba',
          currentDirectory: '/opt/app',
        ),
        isNull,
      );
    });
  });

  group('relocateDataRootPath', () {
    const oldRoot = '/data/user/0/app.laicuiba/code_cache/lcb_data';
    const newRoot = '/data/user/0/app.laicuiba/files/.config/lai_cui_ba';

    test('rewrites staged script paths', () {
      expect(
        AppStore.relocateDataRootPath(
            '$oldRoot/pysrc/local/剧迷_64fa514b.py', oldRoot, newRoot),
        '$newRoot/pysrc/local/剧迷_64fa514b.py',
      );
    });

    test('leaves remote urls, desktop paths and lookalike roots untouched', () {
      expect(
        AppStore.relocateDataRootPath(
            'https://example.com/a.py', oldRoot, newRoot),
        'https://example.com/a.py',
      );
      expect(
        AppStore.relocateDataRootPath('C:/Users/x/a.py', oldRoot, newRoot),
        'C:/Users/x/a.py',
      );
      expect(
        AppStore.relocateDataRootPath('${oldRoot}_old/a.py', oldRoot, newRoot),
        '${oldRoot}_old/a.py',
      );
    });

    test('normalizes backslashes so desktop-hosted tests can exercise it', () {
      expect(
        AppStore.relocateDataRootPath(
            'C:\\temp\\old\\pysrc\\a.py', 'C:\\temp\\old', 'C:\\temp\\new'),
        'C:/temp/new/pysrc/a.py',
      );
    });

    test('rewrites both an old code_cache and an intermediate files root', () {
      const intermediate = '/data/user/0/app.laicuiba/files/lcb_data';
      expect(
        AppStore.relocateDataRootPath(
            '$intermediate/pysrc/local/a.py', intermediate, newRoot),
        '$newRoot/pysrc/local/a.py',
      );
    });
  });

  group('migrateAndroidDataRoots', () {
    late Directory temp;
    late String codeCacheRoot;
    late String intermediateRoot;
    late String newRoot;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('lcb_root_test_');
      codeCacheRoot = p.join(temp.path, 'code_cache', 'lcb_data');
      intermediateRoot = p.join(temp.path, 'files', 'lcb_data');
      newRoot = p.join(temp.path, 'files', '.config', 'lai_cui_ba');
      SharedPreferences.setMockInitialValues({});
    });

    tearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
      SharedPreferences.setMockInitialValues({});
    });

    Future<File> seedScript(String root, String name, String content) {
      final file = File(p.join(root, 'pysrc', 'local', name));
      file.createSync(recursive: true);
      return file.writeAsString(content);
    }

    List<String> legacyRoots() => [intermediateRoot, codeCacheRoot];

    SourceInfo sourceFor(String url, [String? api]) => SourceInfo(
          id: 'ju-mi',
          type: 'py',
          name: '剧迷',
          url: url,
          sites: [
            SiteInfo(key: 'ju-mi', name: '剧迷', api: api ?? url),
          ],
        );

    test('rescues a code_cache root and rewrites source and site paths',
        () async {
      final script =
          await seedScript(codeCacheRoot, '剧迷_64fa514b.py', '# spider\n');
      final sources = [sourceFor(script.path)];
      final prefs = await SharedPreferences.getInstance();

      final changed = await AppStore.migrateAndroidDataRoots(
        sources: sources,
        prefs: prefs,
        legacyRoots: legacyRoots(),
        newRoot: newRoot,
      );

      expect(changed, isTrue);
      final migrated =
          File(p.join(newRoot, 'pysrc', 'local', '剧迷_64fa514b.py'));
      expect(migrated.existsSync(), isTrue);
      expect(migrated.readAsStringSync(), '# spider\n');
      expect(sources.single.url, contains('.config'));
      expect(sources.single.url, isNot(contains('code_cache')));
      expect(File(sources.single.url).existsSync(), isTrue);
      expect(sources.single.sites.single.api, sources.single.url);
      expect(script.path, isNot(sources.single.url));
      expect(Directory(codeCacheRoot).existsSync(), isFalse,
          reason: '搬到位后旧根要清掉，否则同一批源在磁盘上留两份');
    });

    test('rescues the intermediate files/lcb_data root from the previous fix',
        () async {
      final script = await seedScript(intermediateRoot, 'a.py', '# a\n');
      final sources = [sourceFor(script.path)];
      final prefs = await SharedPreferences.getInstance();

      final changed = await AppStore.migrateAndroidDataRoots(
        sources: sources,
        prefs: prefs,
        legacyRoots: legacyRoots(),
        newRoot: newRoot,
      );

      expect(changed, isTrue);
      expect(sources.single.url,
          p.join(newRoot, 'pysrc', 'local', 'a.py').replaceAll(r'\', '/'));
      expect(File(sources.single.url).readAsStringSync(), '# a\n');
    });

    test('migrates both roots at once, keeping the newer intermediate copy',
        () async {
      await seedScript(codeCacheRoot, 'a.py', '# older\n');
      await seedScript(intermediateRoot, 'a.py', '# newer\n');
      final sources = [sourceFor(p.join(intermediateRoot, 'pysrc', 'local', 'a.py'))];
      final prefs = await SharedPreferences.getInstance();

      final changed = await AppStore.migrateAndroidDataRoots(
        sources: sources,
        prefs: prefs,
        legacyRoots: legacyRoots(),
        newRoot: newRoot,
      );

      expect(changed, isTrue);
      // The intermediate root is listed first, so it wins the same-name slot.
      expect(File(p.join(newRoot, 'pysrc', 'local', 'a.py')).readAsStringSync(),
          '# newer\n');
    });

    test('is idempotent and never overwrites a newer staged file', () async {
      final script = await seedScript(codeCacheRoot, 'a.py', '# original\n');
      final sources = [sourceFor(script.path)];
      final prefs = await SharedPreferences.getInstance();

      final first = await AppStore.migrateAndroidDataRoots(
        sources: sources,
        prefs: prefs,
        legacyRoots: legacyRoots(),
        newRoot: newRoot,
      );
      final path = sources.single.url;
      await File(path).writeAsString('newer\n');
      // 旧根已被清理，重新铺一份更旧的同名文件，模拟「标记之后再出现旧副本」。
      await seedScript(codeCacheRoot, 'a.py', 'old\n');

      final sourcesAgain = [sourceFor(script.path)];
      final second = await AppStore.migrateAndroidDataRoots(
        sources: sourcesAgain,
        prefs: prefs,
        legacyRoots: legacyRoots(),
        newRoot: newRoot,
      );

      expect(first, isTrue);
      expect(second, isFalse, reason: '标记已置位后不应重复迁移');
      expect(File(path).readAsStringSync(), 'newer\n');
    });

    test('uses a fresh marker so devices already migrated by the old key run',
        () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('androidDataRootMigrated', true);
      final script = await seedScript(intermediateRoot, 'a.py', '# a\n');
      final sources = [sourceFor(script.path)];

      final changed = await AppStore.migrateAndroidDataRoots(
        sources: sources,
        prefs: prefs,
        legacyRoots: legacyRoots(),
        newRoot: newRoot,
      );

      expect(changed, isTrue,
          reason: '上一版置位过旧 key 的设备仍必须迁到统一目录');
      expect(sources.single.url,
          p.join(newRoot, 'pysrc', 'local', 'a.py').replaceAll(r'\', '/'));
      expect(prefs.getBool('appDataDirectoryMigrated'), isTrue);
    });

    test('a failed copy keeps the old paths and leaves the marker clear',
        () async {
      final script = await seedScript(codeCacheRoot, 'a.py', '# a\n');
      // A plain file where the copy needs a directory fails the way a full disk
      // or a locked file does, without depending on real permissions.
      File(p.join(newRoot, 'pysrc')).createSync(recursive: true);
      final sources = [sourceFor(script.path)];
      final prefs = await SharedPreferences.getInstance();

      final changed = await AppStore.migrateAndroidDataRoots(
        sources: sources,
        prefs: prefs,
        legacyRoots: [codeCacheRoot],
        newRoot: newRoot,
      );

      expect(changed, isFalse);
      expect(sources.single.url, script.path,
          reason: '文件没搬进去就不能把路径指到新目录');
      expect(prefs.getBool('appDataDirectoryMigrated'), isNull,
          reason: '没搬完不置位，下次启动还要再试');

      // Once the obstruction is gone the retry copies the file and only then
      // rewrites the path.
      File(p.join(newRoot, 'pysrc')).deleteSync();
      final retried = await AppStore.migrateAndroidDataRoots(
        sources: sources,
        prefs: prefs,
        legacyRoots: [codeCacheRoot],
        newRoot: newRoot,
      );

      expect(retried, isTrue);
      expect(File(sources.single.url).readAsStringSync(), '# a\n');
      expect(prefs.getBool('appDataDirectoryMigrated'), isTrue);
    });

    test('drops the old root only once every file landed', () async {
      final script = await seedScript(codeCacheRoot, 'a.py', '# a\n');
      File(p.join(newRoot, 'pysrc')).createSync(recursive: true);
      final prefs = await SharedPreferences.getInstance();
      final sources = [sourceFor(script.path)];

      final failed = await AppStore.migrateAndroidDataRoots(
        sources: sources,
        prefs: prefs,
        legacyRoots: [codeCacheRoot],
        newRoot: newRoot,
      );
      expect(failed, isFalse);
      expect(File(script.path).existsSync(), isTrue,
          reason: '没搬完就删旧根＝删掉唯一副本');

      File(p.join(newRoot, 'pysrc')).deleteSync();
      final retried = await AppStore.migrateAndroidDataRoots(
        sources: sources,
        prefs: prefs,
        legacyRoots: [codeCacheRoot],
        newRoot: newRoot,
      );

      expect(retried, isTrue);
      expect(File(sources.single.url).readAsStringSync(), '# a\n');
      expect(Directory(codeCacheRoot).existsSync(), isFalse,
          reason: '搬到位后旧根是纯冗余，留着只会让排查分不清在读哪一份');
    });

    test('drops an empty old root without touching its siblings', () async {
      Directory(codeCacheRoot).createSync(recursive: true);
      final sibling = File(p.join(temp.path, 'files', 'keep.txt'))
        ..createSync(recursive: true);
      final prefs = await SharedPreferences.getInstance();

      final changed = await AppStore.migrateAndroidDataRoots(
        sources: const [],
        prefs: prefs,
        legacyRoots: [codeCacheRoot],
        newRoot: newRoot,
      );

      expect(changed, isFalse);
      expect(Directory(codeCacheRoot).existsSync(), isFalse);
      expect(sibling.existsSync(), isTrue,
          reason: '只删旧根本身，不能连带它的兄弟目录');
    });

    test('marks the migration done when both old roots were already wiped',
        () async {
      final prefs = await SharedPreferences.getInstance();
      final sources = [
        const SourceInfo(
          id: 'remote',
          type: 'py',
          name: 'remote',
          url: 'https://example.com/a.py',
        ),
      ];

      final changed = await AppStore.migrateAndroidDataRoots(
        sources: sources,
        prefs: prefs,
        legacyRoots: legacyRoots(),
        newRoot: newRoot,
      );

      expect(changed, isFalse);
      expect(sources.single.url, 'https://example.com/a.py');
      expect(prefs.getBool('appDataDirectoryMigrated'), isTrue);
    });
  });
}
