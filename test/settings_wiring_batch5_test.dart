import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/image_cache_stats.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/glass_surface.dart';

// 1x1 PNG. Decoding it populates the real Flutter image cache without a network
// request, so the settings row has a non-zero number to report and clear.
const _onePixelPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==';

Future<AppStore> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 1040);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
  return store;
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.text('设置').first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('清除图片缓存显示真实占用，确认后真的清空', (tester) async {
    await _pumpApp(tester);
    final context = tester.element(find.byType(MaterialApp).first);
    await tester.runAsync(
      () => precacheImage(
        MemoryImage(Uint8List.fromList(base64Decode(_onePixelPng))),
        context,
      ),
    );
    await tester.pump();
    addTearDown(() => PaintingBinding.instance.imageCache.clear());

    // The settings row reports ImageCacheStats (memory imageCache + poster
    // disk cache), not just the in-memory bytes. Compute the label the same
    // way so the assertion holds regardless of disk entries left by other
    // tests sharing the app data directory.
    final stats = ImageCacheStats();
    final bytes = stats.bytes;
    expect(bytes, greaterThan(0));
    final label = bytes < 1024 * 1024
        ? '${(bytes / 1024).ceil()} KB'
        : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

    await _openSettings(tester);
    await tester.scrollUntilVisible(
      find.text('数据与存储'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('数据与存储'));
    await tester.pumpAndSettle();
    expect(find.text(label), findsWidgets);

    await tester.tap(find.text('清除图片缓存'));
    await tester.pumpAndSettle();
    expect(find.text('清除图片缓存？'), findsOneWidget);
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();

    expect(PaintingBinding.instance.imageCache.currentSizeBytes, 0);
    expect(stats.bytes, 0, reason: '内存与磁盘海报缓存都要清掉');
    expect(find.text('图片缓存已清除'), findsOneWidget);
  });

  testWidgets('液态玻璃开关写入并让表面使用背景模糊', (tester) async {
    final store = await _pumpApp(tester);
    await _openSettings(tester);
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('液态玻璃'));
    await tester.pumpAndSettle();
    expect(store.settings.liquidGlass, isTrue);

    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          home: Scaffold(
            body: LcbGlassSurface(
              color: const Color(0xCC1A1A20),
              borderRadius: BorderRadius.circular(14),
              child: const SizedBox(width: 40, height: 40),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((w) => w is BackdropFilter),
      findsOneWidget,
    );

    await store.updateSettings(store.settings.copyWith(liquidGlass: false));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((w) => w is BackdropFilter),
      findsNothing,
    );
  });
}
