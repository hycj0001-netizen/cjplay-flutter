import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/download_manager.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/arcane_cache_page.dart';

void main() {
  late Directory tempDir;
  final manager = DownloadManager.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('cjplay_settings_cache_');
    await manager.resetForTests(directory: tempDir);
  });

  tearDown(() async {
    await manager.resetForTests(directory: null);
    try {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    } on Object {
      // 清理临时目录失败不影响结论。
    }
  });

  Future<AppStore> pumpSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await AppStore.load();
    await tester.runAsync(() async {
      await tester.pumpWidget(LcbApp(store: store));
      await tester.pump(const Duration(milliseconds: 900));
    });
    await tester.tap(find.byKey(const ValueKey('shell-nav-item-settings')));
    await tester.pumpAndSettle();
    // 缓存占用是异步读盘：等它落地再断言。
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pumpAndSettle();
    return store;
  }

  Future<Finder> visibleCacheRow(WidgetTester tester) async {
    final row = find.byKey(const ValueKey('settings-cache-row'));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    return row;
  }

  test('已完成缓存占用按磁盘真实文件统计，不拿任务字节字段估算', () async {
    final file = File('${tempDir.path}${Platform.pathSeparator}manual.bin');
    await file.writeAsBytes(List<int>.filled(4096, 7));
    final task = DownloadTask(
      id: 'manual-done',
      title: '手工缓存片',
      episode: '正片',
      url: 'http://127.0.0.1/none.mp4',
      filePath: file.path,
      status: DownloadStatus.completed,
      // 故意写一个和真实文件不一致的字节数，验证统计走磁盘。
      receivedBytes: 999999,
      totalBytes: 999999,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await manager.resetForTests(directory: tempDir, tasks: [task]);
    final stats = await manager.completedStats();
    expect(stats.files, 1);
    expect(stats.bytes, 4096, reason: '应以磁盘文件大小为准');

    // 文件被删掉后不再计入。
    await file.delete();
    final afterDelete = await manager.completedStats();
    expect(afterDelete.files, 0);
    expect(afterDelete.bytes, 0);
  });

  testWidgets('设置「数据」组有缓存行：无文件时如实显示暂无缓存', (tester) async {
    await pumpSettings(tester);
    final row = await visibleCacheRow(tester);
    expect(row, findsOneWidget);
    expect(
      find.descendant(
        of: row,
        matching: find.text('下载缓存的任务与本地文件，点进去管理'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('暂无缓存')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('统计中')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('点设置里的缓存行直接进入缓存页', (tester) async {
    await pumpSettings(tester);
    final row = await visibleCacheRow(tester);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(ArcaneCachePage), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-cache-list')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('arcane-cache-wifi-switch')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
