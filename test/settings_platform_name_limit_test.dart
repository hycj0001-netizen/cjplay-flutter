import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/shell.dart' show clipPlatformName;

void main() {
  group('截断函数', () {
    test('0 表示整名，不截断', () {
      expect(clipPlatformName('推荐大片平台', 0), '推荐大片平台');
    });

    test('超出上限按 rune 截断并加省略号', () {
      expect(clipPlatformName('推荐大片平台', 3), '推荐大…');
    });

    test('不超限的原样返回', () {
      expect(clipPlatformName('荐片', 10), '荐片');
    });
  });

  group('持久化', () {
    test('默认值 10，写进 json 再读回保持', () {
      const settings = AppSettings();
      expect(settings.platformNameLimit, 10);
      final restored = AppSettings.fromJson(settings.toJson());
      expect(restored.platformNameLimit, 10);
    });

    test('非法与越界值被钳制', () {
      AppSettings fromRaw(Object? raw) => AppSettings.fromJson(<String, dynamic>{
        'platformNameLimit': raw,
      });
      expect(fromRaw(-5).platformNameLimit, 0);
      expect(fromRaw(99).platformNameLimit, 40);
      expect(fromRaw('x').platformNameLimit, 10);
    });
  });

  testWidgets('设置页输入字数上限，写进 store 并立即反映到顶栏', (tester) async {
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
    await tester.tap(find.text('首页与导航'));
    await tester.pumpAndSettle();

    expect(find.text('10 字'), findsOneWidget);
    await tester.ensureVisible(find.text('首页平台字数限制'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页平台字数限制'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '3');
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    expect(store.settings.platformNameLimit, 3);
    expect(find.text('3 字'), findsOneWidget);

    // The helper that the home header actually uses honours the stored value.
    expect(clipPlatformName('推荐大片平台', store.settings.platformNameLimit),
        '推荐大…');
  });
}
