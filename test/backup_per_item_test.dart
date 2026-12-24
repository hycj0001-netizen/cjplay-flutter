import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/backup.dart';
import 'package:lai_cui_ba/services/store.dart';

Future<void> _openBackup(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 1040);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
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
  await tester.tap(find.text('备份与恢复'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    AppStore.seedSampleUserData = true;
    AppStore.seedSampleSource = true;
  });

  late Directory scratch;
  setUp(() {
    scratch = Directory.systemTemp.createTempSync('lcb-per-item-');
    LcbBackup.overrideDirectory = scratch;
  });
  tearDown(() {
    LcbBackup.overrideDirectory = null;
    if (scratch.existsSync()) scratch.deleteSync(recursive: true);
  });

  testWidgets('分类可展开，子项显示真实名称与字节数', (tester) async {
    await _openBackup(tester);

    expect(find.text('导出到文件'), findsNothing);
    expect(find.textContaining('导出到文件 · 约'), findsOneWidget);
    expect(find.text('去掉全部'), findsNothing);

    await tester.tap(find.text('资源').last);
    await tester.pumpAndSettle();
    expect(find.text('去掉全部'), findsOneWidget);
    expect(find.text('全部保留'), findsNothing);

    final store = await AppStore.load();
    final source = store.sources.single;
    final item = LcbBackup.items(store, 'sources').single;
    expect(find.text(source.name), findsWidgets);
    expect(find.text(item.sizeLabel), findsWidgets);

    // 观看历史展开后带集数明细，和原版「540 B · 第40集」同一形态。
    await tester.tap(find.text('观看历史'));
    await tester.pumpAndSettle();
    final historyItem = LcbBackup.items(store, 'history').single;
    expect(find.text(historyItem.title), findsWidgets);
    expect(
      find.text('${historyItem.sizeLabel} · ${historyItem.detail}'),
      findsOneWidget,
    );
  });

  testWidgets('逐项去掉更新「已去掉 1 项」与批量保留行', (tester) async {
    await _openBackup(tester);
    await tester.tap(find.text('资源').last);
    await tester.pumpAndSettle();

    final store = await AppStore.load();
    final item = LcbBackup.items(store, 'sources').single;
    await tester.tap(find.text(item.title));
    await tester.pumpAndSettle();

    expect(find.textContaining('已去掉 1 项'), findsOneWidget);
    expect(find.text('全部保留'), findsOneWidget);
    expect(find.text('去掉全部'), findsNothing);

    // 批量「全部保留」把这一类所有子项放回去。
    await tester.tap(find.text('全部保留'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已去掉 1 项'), findsNothing);
    expect(find.text('去掉全部'), findsOneWidget);
  });

  test('勾掉的子项真的不进导出文件，追更条目随备份往返', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final source = store.sources.single;
    final item = LcbBackup.items(store, 'sources').single;

    final full = await LcbBackup.write(store);
    final fullRaw = jsonDecode(File(full.path).readAsStringSync())
        as Map<String, dynamic>;
    expect(fullRaw['sources'], hasLength(1));
    expect(fullRaw['follows'], isA<List>());

    final filtered = await LcbBackup.write(
      store,
      excluded: {item.key},
    );
    final raw = jsonDecode(File(filtered.path).readAsStringSync())
        as Map<String, dynamic>;
    expect(raw['sources'], isEmpty);
    expect(raw['current'], isNull);
    expect(filtered.bytes, lessThan(full.bytes));
    expect(source.name, isNotEmpty);

    // 设置类整类去掉时不丢组件仓库。
    final withoutSettings = await LcbBackup.write(
      store,
      categories: {
        'sources',
        'favorites',
        'history',
        'trakt',
        'pages',
        'danmaku',
      },
    );
    final settingsRaw = jsonDecode(
      File(withoutSettings.path).readAsStringSync(),
    ) as Map<String, dynamic>;
    final settings = settingsRaw['settings'] as Map<String, dynamic>;
    expect(settings.containsKey('themeMode'), isFalse);
    expect(settings.containsKey('widgetRepos'), isTrue);
  });

  testWidgets('逐项按钮图标存在，设置分类可展开成一行', (tester) async {
    await _openBackup(tester);
    await tester.tap(find.text('外观与播放设置'));
    await tester.pumpAndSettle();
    expect(find.text('全部保留'), findsNothing);
    expect(find.text('去掉全部'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.check_mark_circled_solid), findsOneWidget);

    await tester.tap(find.text('外观与播放设置').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('已去掉 1 项'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.circle), findsOneWidget);
  });
}
