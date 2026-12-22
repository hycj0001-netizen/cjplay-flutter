import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/choice_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/focus_ring.dart';

/// 1.1.9「电视模式」真实接入验证：模型默认三态 + 持久化 round-trip +
/// 设置页点选写盘 + main.dart 把 tvMode 落到全局焦点框策略。
void main() {
  setUp(() => applyTvMode('auto'));
  tearDown(() => applyTvMode('auto'));

  group('AppSettings.tvMode', () {
    test('默认 auto，零回归', () {
      expect(AppSettings.fromJson({}).tvMode, 'auto');
      expect(const AppSettings().tvMode, 'auto');
    });

    test('三态 round-trip', () {
      for (final mode in ['auto', 'on', 'off']) {
        final s = AppSettings.fromJson({'tvMode': mode});
        expect(s.tvMode, mode);
        expect(AppSettings.fromJson(s.toJson()).tvMode, mode);
      }
    });

    test('非法值 / 类型错回退 auto', () {
      expect(AppSettings.fromJson({'tvMode': 'garbage'}).tvMode, 'auto');
      expect(AppSettings.fromJson({'tvMode': 42}).tvMode, 'auto');
    });

    test('copyWith 保持 tvMode，未传则不改', () {
      final on = AppSettings.fromJson({'tvMode': 'on'});
      expect(on.copyWith(themeMode: 'dark').tvMode, 'on');
      expect(on.copyWith(tvMode: 'off').tvMode, 'off');
    });
  });

  Future<AppStore> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    return store;
  }

  Future<void> openTvMode(WidgetTester tester) async {
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('电视模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('电视模式'));
    await tester.pumpAndSettle();
  }

  testWidgets('设置页三态弹框：默认 auto 打勾，当前值显示在行尾', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('电视模式'));
    await tester.pumpAndSettle();
    expect(find.text('自动（非电视）'), findsOneWidget);

    await tester.tap(find.text('电视模式'));
    await tester.pumpAndSettle();
    expect(find.byKey(LcbChoiceDialog.shellKey), findsOneWidget);
    // auto 为当前项（打勾），三个选项都在统一弹框里。
    for (final label in ['自动', '开启', '关闭']) {
      expect(
        find.descendant(
          of: find.byKey(LcbChoiceDialog.optionsKey),
          matching: find.text(label),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('点「开启」写盘且桌面强制画焦点框，重启后保持', (tester) async {
    final store = await pumpApp(tester);
    expect(tvMode, 'auto');
    expect(showFocusRing(null), isFalse); // 默认桌面不画

    await openTvMode(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(LcbChoiceDialog.optionsKey),
        matching: find.text('开启'),
      ),
    );
    await tester.pumpAndSettle();

    expect(store.settings.tvMode, 'on');
    expect(tvMode, 'on', reason: 'main.dart 应把设置同步到全局焦点框策略');
    expect(showFocusRing(null), isTrue, reason: '开启后桌面也应画焦点框');

    // 行尾显示最新值。
    expect(find.text('开启'), findsWidgets);

    // 重新 load：tvMode 落盘保留。
    final reloaded = await AppStore.load();
    expect(reloaded.settings.tvMode, 'on');
  });

  testWidgets('点「关闭」强制不画框；再切回 auto 恢复平台规则', (tester) async {
    final store = await pumpApp(tester);

    await openTvMode(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(LcbChoiceDialog.optionsKey),
        matching: find.text('关闭'),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.settings.tvMode, 'off');
    expect(tvMode, 'off');
    expect(showFocusRing(null), isFalse);

    await openTvMode(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(LcbChoiceDialog.optionsKey),
        matching: find.text('自动'),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.settings.tvMode, 'auto');
    expect(tvMode, 'auto');
    expect(showFocusRing(null), focusRingVisibleByPlatform());
  });
}
