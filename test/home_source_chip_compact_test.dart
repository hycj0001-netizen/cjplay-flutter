import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';

/// 手机端首页保留页面标题，源与平台入口都显示当前值（带截断的紧凑
/// chip），分类入口隐藏；两个 chip 受宽度上限约束，320dp 窄屏不溢出。
void main() {
  Future<AppStore> storeWithLongSource() async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await store.addSource(
      const SourceInfo(
        id: 'long-name-source',
        type: 'tvbox',
        name: '超级无敌长的测试影视源',
        url: '',
        homeSite: 'jianpian',
        sites: [
          SiteInfo(key: 'jianpian', name: '「直」荐片'),
        ],
      ),
    );
    await store.selectSource('long-name-source');
    return store;
  }

  Future<void> pumpApp(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await storeWithLongSource();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
  }

  testWidgets('手机端首页源和平台入口显示当前值并按上限截断', (tester) async {
    await pumpApp(tester, const Size(360, 780));

    final sourceChip = find.byKey(const ValueKey('home-source-button'));
    expect(sourceChip, findsOneWidget);
    expect(find.text('首页'), findsWidgets);
    expect(
      find.descendant(of: sourceChip, matching: find.text('超级无敌长的测试影视源')),
      findsOneWidget,
    );
    final label = tester.widget<Text>(
      find.descendant(of: sourceChip, matching: find.byType(Text)),
    );
    expect(label.maxLines, 1);
    expect(label.overflow, TextOverflow.ellipsis);
    expect(tester.getRect(sourceChip).left, greaterThan(16));
    expect(tester.getRect(sourceChip).width, lessThanOrEqualTo(144));
    expect(tester.getRect(sourceChip).height, 32);

    final platformChip = find.byKey(const ValueKey('home-platform-button'));
    expect(platformChip, findsOneWidget);
    expect(
      find.descendant(of: platformChip, matching: find.text('「直」荐片')),
      findsOneWidget,
    );
    expect(tester.getRect(platformChip).width, lessThanOrEqualTo(144));

    // 手机端分类入口隐藏，仍可从资源页进入。
    expect(find.byKey(const ValueKey('home-category-button')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320dp 窄屏首页顶栏不溢出', (tester) async {
    await pumpApp(tester, const Size(320, 640));

    final sourceChip = find.byKey(const ValueKey('home-source-button'));
    final platformChip = find.byKey(const ValueKey('home-platform-button'));
    expect(sourceChip, findsOneWidget);
    expect(platformChip, findsOneWidget);
    expect(tester.getRect(sourceChip).left, greaterThan(16));
    expect(tester.getRect(sourceChip).width, lessThanOrEqualTo(122));
    expect(tester.getRect(platformChip).width, lessThanOrEqualTo(122));
    expect(find.byKey(const ValueKey('home-category-button')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
