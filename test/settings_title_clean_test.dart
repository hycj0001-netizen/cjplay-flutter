import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';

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

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('设置').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('播放'));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.text('集名与标题净化'),
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('集名与标题净化'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('集名与标题净化子页可达，开关真实写回设置', (tester) async {
    final store = await _pumpApp(tester);
    await _open(tester);

    // 原版说明文案与五个作用项都在。
    expect(find.textContaining('网盘资源常把剧名写乱来躲审核'), findsOneWidget);
    expect(find.text('集名乱时自动整理'), findsOneWidget);
    expect(find.text('详情页集名净化'), findsOneWidget);
    expect(find.text('搜索结果标题净化'), findsOneWidget);
    expect(find.text('只要集数（第12集）'), findsOneWidget);
    expect(find.text('使用 AI 整理'), findsOneWidget);
    expect(find.textContaining('没有配置大模型，当前按本地规则整理'), findsOneWidget);

    // 打开总开关写回 store。
    expect(store.settings.titleCleanEnabled, isFalse);
    await tester.tap(find.text('集名乱时自动整理'));
    await tester.pumpAndSettle();
    expect(store.settings.titleCleanEnabled, isTrue);
  });

  testWidgets('设置搜索能搜到集名净化入口', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-search-trigger')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('settings-search-field')),
      '集名',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('集名与标题净化'), findsWidgets);
  });
}
