import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/common_pages.dart';

Future<AppStore> _storeWithPy() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await store.addSource(
    const SourceInfo(
      id: 'extra-live-source',
      type: 'live',
      name: '测试直播列表',
      url: 'https://example.test/live.m3u',
      channelCount: 12,
    ),
  );
  await store.addSource(
    const SourceInfo(
      id: 'extra-py-source',
      type: 'py',
      name: '额外 Python 源',
      url: 'https://example.test/extra.py',
    ),
  );
  return store;
}

Future<AppStore> _pumpPhone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final store = await _storeWithPy();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
  await tester.tap(find.byKey(const ValueKey('shell-nav-item-settings')));
  await tester.pumpAndSettle();
  return store;
}

Future<void> _openSourceManager(WidgetTester tester) async {
  await tester.tap(find.text('站源管理'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('手机设置根页顶部有内容分组，站源管理子页三类卡显示真实数量', (tester) async {
    final store = await _pumpPhone(tester);
    expect(find.text('内容'), findsOneWidget);
    expect(find.text('站源管理'), findsOneWidget);
    expect(find.text('TMDB 设置'), findsOneWidget);
    expect(find.text('直播管理'), findsOneWidget);
    await _openSourceManager(tester);
    expect(find.text('站源类型'), findsOneWidget);
    expect(find.text('站源订阅'), findsOneWidget);
    expect(find.text('Python 站源'), findsOneWidget);
    expect(find.text('Webhome 站源'), findsOneWidget);
    final pyCount = store.sources.where((s) => s.type == 'py').length;
    expect(pyCount, greaterThanOrEqualTo(1));
    expect(
      find.text('${store.sources.length} 个订阅 · 链接或本地包'),
      findsOneWidget,
    );
    expect(find.text('$pyCount 个脚本 · 链接或 .py 文件'), findsOneWidget);
    expect(find.text('0 个主页 · 链接或 HTML 文件'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('直播管理：根页显示真实直播源数，子页列出直播列表与频道数', (tester) async {
    final store = await _pumpPhone(tester);
    expect(
      find.text(
        '${store.sources.where((s) => s.type == 'live').length} 个直播源',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('直播管理'));
    await tester.pumpAndSettle();
    expect(find.text('直播源'), findsOneWidget);
    // 直播源行 + 频道浏览区的分组标题都会写这个源名，两处都算正常。
    expect(find.text('测试直播列表'), findsWidgets);
    expect(find.text('12 个频道 · 直播列表'), findsOneWidget);
    // 频道浏览区在同一个子页里（真实频道解析走网络，测试只核对区域存在）。
    expect(find.text('频道'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('站源管理：站源订阅卡跳转到真实资源页', (tester) async {
    await _pumpPhone(tester);
    await _openSourceManager(tester);
    await tester.tap(find.text('站源订阅'));
    await tester.pumpAndSettle();
    expect(find.byType(ResourcesPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('站源管理：Webhome 站源保留入口并如实说明当前实现状态', (tester) async {
    await _pumpPhone(tester);
    await _openSourceManager(tester);
    await tester.tap(find.text('Webhome 站源'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Webhome 站源的位置先保留在这里'),
      findsOneWidget,
    );
    expect(find.textContaining('可以先用“站源订阅”或“Python 站源”'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机「首页与导航」不再显示只影响桌面侧栏的导航栏编辑入口', (tester) async {
    await _pumpPhone(tester);
    final entry = find.text('首页与导航').last;
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('导航栏'), findsNothing);
    expect(find.text('首页布局'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面宽屏「首页与导航」仍保留导航栏排序与显隐编辑入口', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _storeWithPy();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页与导航'));
    await tester.pumpAndSettle();
    expect(find.text('导航栏'), findsOneWidget);
    expect(find.text('首页布局'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
