import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/tmdb_cache.dart';

Future<void> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 1040);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
}

Future<void> _openStorage(WidgetTester tester) async {
  await tester.tap(find.text('设置').first);
  await tester.pumpAndSettle();
  // 1.1.9 的「第三方环境插件配置」把这组挤到首屏下方。
  await tester.scrollUntilVisible(
      find.text('数据与存储'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
  await tester.pumpAndSettle();
  await tester.tap(find.text('数据与存储'));
  await tester.pumpAndSettle();
}

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('lcb_settings_tmdb_test');
    TmdbCache.testDirectory = tmp;
  });
  tearDown(() {
    TmdbCache.testDirectory = null;
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  testWidgets('TMDB 缓存行显示真实文件数，确认后真清且数值归零', (tester) async {
    // 造两份真实缓存，设置页必须显示真实占用而不是写死 0 KB。
    final cache = TmdbCache();
    cache.write('k', 'movie', 1, '{"results":[]}');
    cache.write('k', 'tv', 1, '{"results":[]}');
    expect(cache.stats().files, 2);

    await _pumpApp(tester);
    await _openStorage(tester);

    expect(find.text('1 KB'), findsOneWidget);
    await tester.ensureVisible(find.text('清理 TMDB 缓存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清理 TMDB 缓存'));
    await tester.pumpAndSettle();

    expect(find.text('清理 TMDB 缓存？'), findsOneWidget);
    await tester.tap(find.text('清理'));
    await tester.pumpAndSettle();

    expect(find.text('TMDB 缓存已清理'), findsOneWidget);
    expect(find.text('0 KB'), findsWidgets);
    expect(cache.stats().files, 0, reason: '确认清理后磁盘上的缓存文件必须真删掉');
  });
}
