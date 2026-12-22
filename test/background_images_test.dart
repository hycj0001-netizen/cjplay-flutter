import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/services/background_images.dart';
import 'package:lai_cui_ba/services/store.dart';

void main() {
  group('BackgroundConfig', () {
    test('默认零回归：两张图都空，遮挡/模糊为合理默认', () {
      const c = BackgroundConfig();
      expect(c.hasMain, isFalse);
      expect(c.hasSidebar, isFalse);
      expect(c.mainOverlay, 0.55);
      expect(c.sidebarOverlay, 0.45);
      expect(c.blur, 0);
    });

    test('round-trip 保留全部字段', () {
      const c = BackgroundConfig(
        mainFile: 'main.png',
        sidebarFile: 'sidebar.jpg',
        mainOverlay: 0.3,
        sidebarOverlay: 0.7,
        blur: 8,
      );
      final back = BackgroundConfig.fromJson(jsonDecode(jsonEncode(c.toJson())));
      expect(back.mainFile, 'main.png');
      expect(back.sidebarFile, 'sidebar.jpg');
      expect(back.mainOverlay, 0.3);
      expect(back.sidebarOverlay, 0.7);
      expect(back.blur, 8);
    });

    test('强度越界被 clamp 到合法区间', () {
      final c = BackgroundConfig.fromJson({
        'mainOverlay': 5,
        'sidebarOverlay': -2,
        'blur': 99,
      });
      expect(c.mainOverlay, 1);
      expect(c.sidebarOverlay, 0);
      expect(c.blur, 20);
    });

    test('类型错 / 路径形式的脏文件名回退为空（防越界路径）', () {
      final c = BackgroundConfig.fromJson({
        'mainFile': '../../etc/passwd',
        'sidebarFile': 42,
        'mainOverlay': 'bad',
      });
      expect(c.mainFile, '');
      expect(c.sidebarFile, '');
      expect(c.mainOverlay, 0.55);
    });

    test('copyWith 只改指定字段', () {
      const c = BackgroundConfig(mainFile: 'main.png', blur: 3);
      expect(c.copyWith(blur: 9).mainFile, 'main.png');
      expect(c.copyWith(mainFile: '').blur, 3);
    });
  });

  group('BackgroundStore 落盘（注入临时目录）', () {
    late Directory dir;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('lcb-bg-test-');
    });
    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('importImage 复制文件并用槽位命名', () async {
      final store = BackgroundStore(directoryOverride: dir);
      final src = File('${dir.path}/picked.png')..writeAsBytesSync([1, 2, 3]);
      final name = await store.importImage(src.path, slot: 'main');
      expect(name, 'main.png');
      expect(File(store.pathOf(name)).existsSync(), isTrue);
    });

    test('remove 删除私有目录文件', () async {
      final store = BackgroundStore(directoryOverride: dir);
      final src = File('${dir.path}/picked.jpg')..writeAsBytesSync([4, 5]);
      final name = await store.importImage(src.path, slot: 'sidebar');
      expect(name, 'sidebar.jpg');
      await store.remove(name);
      expect(File(store.pathOf(name)).existsSync(), isFalse);
    });

    test('readConfig 对坏 JSON 回退默认', () {
      final store = BackgroundStore(directoryOverride: dir);
      expect(store.readConfig('not json').hasMain, isFalse);
      expect(store.readConfig('').blur, 0);
    });
  });

  group('AppStore 背景配置持久化与备份隔离', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('默认未设置，更新后落盘并保持', () async {
      final store = await AppStore.load();
      expect(store.backgroundConfig.hasMain, isFalse);

      await store.updateBackgroundConfig(
        const BackgroundConfig(mainFile: 'main.png', mainOverlay: 0.4),
      );
      expect(store.backgroundConfig.mainFile, 'main.png');
      expect(store.backgroundConfig.mainOverlay, 0.4);

      final reloaded = await AppStore.load();
      expect(reloaded.backgroundConfig.mainFile, 'main.png');
      expect(reloaded.backgroundConfig.mainOverlay, 0.4);
    });

    test('清除槽位只清该槽，另一槽保留', () async {
      final store = await AppStore.load();
      await store.updateBackgroundConfig(
        const BackgroundConfig(mainFile: 'main.png', sidebarFile: 'sidebar.jpg'),
      );
      await store.clearBackgroundImage('main');
      expect(store.backgroundConfig.hasMain, isFalse);
      expect(store.backgroundConfig.sidebarFile, 'sidebar.jpg');
    });

    test('背景配置不进 exportBundle 的 settings（不随备份带走）', () async {
      final store = await AppStore.load();
      await store.updateBackgroundConfig(
        const BackgroundConfig(mainFile: 'main.png', blur: 5),
      );
      final bundle = store.exportBundle();
      final settings = bundle['settings'] as Map<String, dynamic>;
      expect(settings.containsKey('customBackground'), isFalse);
      expect(settings.containsKey('mainFile'), isFalse);
      expect(jsonEncode(bundle).contains('main.png'), isFalse);
    });
  });
}
