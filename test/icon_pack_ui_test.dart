import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/app_icons.dart' show loadAppIcons;
import 'package:lai_cui_ba/services/icon_packs.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/settings_page.dart'
    show
        iconPackNameCloseKey,
        iconPackNameConfirmKey,
        iconPackNameFieldKey,
        iconPackNameShellKey;
import 'package:lai_cui_ba/ui/widgets/source_icon_picker.dart';

Directory _dir() => Directory.systemTemp.createTempSync('lcb_iconui_');

final List<int> _png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

Future<IconPack> _pack(Directory dir, String name) async {
  IconPacks.directoryOverride = dir;
  final archive = Archive();
  final manifest = utf8.encode(jsonEncode({'id': 'pack_ui', 'name': name}));
  archive.addFile(ArchiveFile('icon-pack.json', manifest.length, manifest));
  archive.addFile(ArchiveFile('cat.webp', _png.length, _png));
  final zip = File('${dir.path}${Platform.pathSeparator}pack.zip');
  await zip.writeAsBytes(ZipEncoder().encode(archive));
  return IconPacks.importZip(zip.path);
}

/// Widget tests run in a fake-async zone, so real file I/O has to be pumped
/// through the real event loop before the page can see what was written.
Future<void> _flush(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 20)),
  );
  await tester.pumpAndSettle();
}

Future<void> _openIconPacksPage(WidgetTester tester, AppStore store) async {
  tester.view.physicalSize = const Size(1920, 1040);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
  await tester.tap(find.text('设置').first);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
      find.text('数据与存储'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
  await tester.pumpAndSettle();
  await tester.tap(find.text('数据与存储'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('源图标包'));
  await tester.pumpAndSettle();
  await _flush(tester);
}

void main() {
  late Directory dir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = _dir();
  });

  tearDown(() {
    IconPacks.directoryOverride = null;
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } on Object {
      // Windows may still hold the last file handle for a moment; a temp
      // folder leak is preferable to flaking the whole suite.
    }
  });

  testWidgets('内置派大星图标包按 1.1.9 列在首位，导入入口在页头', (tester) async {
    IconPacks.directoryOverride = dir;
    final store = await AppStore.load();
    await _openIconPacksPage(tester, store);

    expect(find.text('派大星图标包'), findsOneWidget);
    expect(find.text('39 个图标 · 内置'), findsOneWidget);
    expect(find.text('还没有图标包'), findsNothing);
    expect(
      find.text('ZIP 图标保存在本机，链接图标按需联网加载，编辑资源时选“图标包”即可使用。'),
      findsOneWidget,
    );
    // 1.1.9 把导入收进页头「+」，先弹本地 ZIP / JSON 链接二选一。
    await tester.tap(find.byIcon(CupertinoIcons.plus));
    await tester.pumpAndSettle();
    expect(find.text('导入源图标包'), findsOneWidget);
    expect(find.text('从本地 ZIP 导入'), findsOneWidget);
    expect(find.text('从 JSON 链接导入'), findsOneWidget);
  });

  testWidgets('内置图标包是只读行，点击和长按都不会改名或删除', (tester) async {
    IconPacks.directoryOverride = dir;
    final store = await AppStore.load();
    await _openIconPacksPage(tester, store);

    await tester.tap(find.text('派大星图标包'));
    await tester.pumpAndSettle();
    expect(find.text('图标包名称'), findsNothing);
    expect(find.text('删除图标包'), findsNothing);

    await tester.longPress(find.text('派大星图标包'));
    await tester.pumpAndSettle();
    expect(find.text('图标包名称'), findsNothing);
    expect(find.text('删除图标包'), findsNothing);
    expect(find.text('派大星图标包'), findsOneWidget);
  });

  testWidgets('源图标包列表能命名，也能删：删除前先说清影响面', (tester) async {
    final pack = await tester.runAsync(() => _pack(dir, '猫咪'));
    expect(pack!.id, 'pack_ui');
    final store = await AppStore.load();
    await _openIconPacksPage(tester, store);

    expect(find.text('猫咪'), findsOneWidget);
    expect(find.text('1 个图标 · 本机'), findsOneWidget);

    await tester.tap(find.text('猫咪'));
    await tester.pumpAndSettle();
    expect(find.text('图标包名称'), findsOneWidget);
    // 命名弹框走统一外壳：558 白卡 + 右上关闭钮 + 49px 输入框 + 整条 50px 保存。
    expect(find.byKey(iconPackNameShellKey), findsOneWidget);
    expect(find.byKey(iconPackNameCloseKey), findsOneWidget);
    expect(
      tester.widget<Container>(find.byKey(iconPackNameShellKey))
          .constraints?.maxWidth,
      558,
    );
    expect(tester.getRect(find.byKey(iconPackNameFieldKey)).height, 49);
    expect(tester.getRect(find.byKey(iconPackNameConfirmKey)).height, 50);
    expect(find.widgetWithText(TextButton, '取消'), findsNothing);
    await tester.enterText(find.byType(TextField).last, '我的猫');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await _flush(tester);
    expect(find.text('我的猫'), findsOneWidget);
    expect(IconPacks.load().single.name, '我的猫');

    await tester.longPress(find.text('我的猫'));
    await tester.pumpAndSettle();
    expect(find.textContaining('将删除这个图标包的 1 个图标'), findsOneWidget);
    expect(
      find.textContaining('已经设置到资源上的图标已单独保存，不受影响'),
      findsOneWidget,
    );
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    await _flush(tester);
    expect(find.text('图标包已删除'), findsOneWidget);
    expect(find.text('猫咪'), findsNothing);
    // 内置包不随用户导入包一起消失。
    expect(find.text('派大星图标包'), findsOneWidget);
  });

  testWidgets('编辑资源源图标复用页面图标选择器，只有标题不同', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() => _pack(dir, '猫咪'));
    final store = await AppStore.load();
    const source = SourceInfo(
      id: 's1',
      type: 'tvbox',
      name: '甲源',
      url: 'https://example.com',
    );
    await store.addSource(source);

    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showSourceIconPicker(context, source),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await _flush(tester);

    expect(find.text('自定义源图标'), findsOneWidget);
    for (final label in ['图标包', '从相册选择', '从文件选择']) {
      expect(find.text(label), findsOneWidget);
    }
    // 原版三项弹框里没有旧的搜索 / 分组 / 默认图标 / 选择文件行。
    expect(find.text('搜索图标名称'), findsNothing);
    expect(find.text('内置图标'), findsNothing);
    expect(find.text('使用默认图标'), findsNothing);
    expect(find.text('选择图标文件'), findsNothing);

    await tester.tap(find.text('图标包'));
    await tester.pumpAndSettle();
    await _flush(tester);

    expect(find.text('派大星图标包'), findsOneWidget);
    expect(find.text('搜索图标名称'), findsOneWidget);
    final icons = await loadAppIcons();
    expect(icons, isNotEmpty);
    expect(find.text(icons.first.name), findsOneWidget);

    await tester.tap(find.text(icons.first.name));
    await _flush(tester);
    final saved = store.sources.firstWhere((item) => item.id == source.id);
    expect(saved.iconId, icons.first.id);
    expect(saved.iconPath, isEmpty);
  });
}
