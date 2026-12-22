import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:lai_cui_ba/services/local_script_store.dart';
import 'package:lai_cui_ba/services/source_import.dart';

void main() {
  late Directory temp;
  late Directory scripts;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lcb_script_test_');
    scripts = Directory('${temp.path}${Platform.pathSeparator}stored');
    await scripts.create(recursive: true);
  });

  tearDown(() async {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  Future<File> writeScript(String name, String body) =>
      File('${temp.path}${Platform.pathSeparator}$name')
          .writeAsBytes(utf8.encode(body));

  group('stageLocalScript', () {
    test('copies a local .py into the data dir with a readable staged name',
        () async {
      final original = await writeScript('影探4K.py', 'def home(): pass\n');
      final result = await stageLocalScript(original.path, directory: scripts);

      expect(result.copied, isTrue);
      expect(result.path, contains('stored'));
      expect(p.basename(result.path), startsWith('影探4K_'));
      expect(p.extension(result.path), '.py');
      expect(File(result.path).existsSync(), isTrue);
      expect(File(result.path).readAsStringSync(), 'def home(): pass\n');
    });

    test('deleting the original does not remove the staged copy', () async {
      final original = await writeScript('tmp.py', 'x = 1\n');
      final result = await stageLocalScript(original.path, directory: scripts);
      original.deleteSync();

      expect(File(result.path).existsSync(), isTrue);
      expect(isStagedLocalScript(result.path), isTrue);
      expect(isStagedLocalScript(original.path), isFalse);
    });

    test('re-staging unchanged content is a no-op', () async {
      final original = await writeScript('same.py', 'print("hi")\n');
      final first = await stageLocalScript(original.path, directory: scripts);
      final second = await stageLocalScript(original.path, directory: scripts);

      expect(first.copied, isTrue);
      expect(second.copied, isFalse);
      expect(second.path, first.path);
    });

    test('edited script overwrites the same staged file', () async {
      final original = await writeScript('edit.py', 'v = 1\n');
      final first = await stageLocalScript(original.path, directory: scripts);
      await original.writeAsString('v = 2\n');
      final second = await stageLocalScript(original.path, directory: scripts);

      expect(second.copied, isTrue);
      expect(second.path, first.path);
      expect(File(second.path).readAsStringSync(), 'v = 2\n');
    });

    test('same basename from another folder gets a hash suffix', () async {
      final one = await writeScript('main.py', 'ONE\n');
      final other = Directory('${temp.path}${Platform.pathSeparator}other')
        ..createSync(recursive: true);
      final two = File('${other.path}${Platform.pathSeparator}main.py')
        ..writeAsStringSync('TWO\n');

      final a = await stageLocalScript(one.path, directory: scripts);
      final b = await stageLocalScript(two.path, directory: scripts);

      expect(a.path, isNot(b.path));
      expect(File(a.path).readAsStringSync(), 'ONE\n');
      expect(File(b.path).readAsStringSync(), 'TWO\n');
    });

    test('missing file and remote url are left untouched', () async {
      final missing = '${temp.path}${Platform.pathSeparator}nope.py';
      final missingResult = await stageLocalScript(missing, directory: scripts);
      expect(missingResult.copied, isFalse);
      expect(missingResult.path, missing);

      const remote = 'https://example.com/main.py';
      final remoteResult = await stageLocalScript(remote, directory: scripts);
      expect(remoteResult.copied, isFalse);
      expect(remoteResult.path, remote);
      expect(isStagedLocalScript(remote), isFalse);
    });
  });

  group('importPaths local python', () {
    test('import writes a site whose api points at the staged copy', () async {
      final original = await writeScript('影探4K.py', '# spider\n');
      final outcome = await importPaths([original.path], scriptDir: scripts);

      expect(outcome.count, 1);
      final source = outcome.sources.single;
      expect(source.type, 'py');
      expect(source.url, contains('stored'));
      expect(source.sites, hasLength(1));
      expect(source.sites.single.key, source.id);
      expect(source.sites.single.api, source.url);
      expect(File(source.url).existsSync(), isTrue);
    });
  });
}
