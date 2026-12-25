import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/arcane_cache_page.dart';

Future<void> _openStorage(WidgetTester tester) async {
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
}

void main() {
  testWidgets('数据与存储按 1.1.9 摆七行，自己实现的功能收进更多', (tester) async {
    await _openStorage(tester);

    for (final title in [
      '备份与恢复',
      '下载管理',
      '下载设置',
      '源图标包',
      '清除图片缓存',
      '清理 TMDB 缓存',
      '清空观看历史',
    ]) {
      expect(find.text(title), findsOneWidget, reason: '缺少 $title');
    }
    expect(find.text('更多'), findsOneWidget);
    expect(find.text('播放日志'), findsOneWidget);
    // TMDB API Key 与本机数据都和别处重复：前者在「账号管理」，后者在
    // 「备份与恢复」逐类展开里逐项显示真实字节数。
    expect(find.text('填写 TMDB API Key'), findsNothing);
    expect(find.text('本机数据'), findsNothing);
    expect(find.text('0 条'), findsOneWidget);
  });

  testWidgets('备份与恢复是子页，七类开关与 WebDAV 行都按原版摆出', (tester) async {
    await _openStorage(tester);
    await tester.tap(find.text('备份与恢复'));
    await tester.pumpAndSettle();

    for (final title in [
      '资源',
      '弹幕源',
      'Trakt 追更',
      '收藏',
      '观看历史',
      '组件',
      '外观与播放设置',
    ]) {
      // 侧栏也有「资源」，只要求卡片里那一行存在。
      expect(find.text(title), findsWidgets, reason: '缺少 $title');
    }
    expect(find.text('导出备份'), findsOneWidget);
    expect(find.text('选择备份文件'), findsOneWidget);
    expect(find.text('服务器配置'), findsOneWidget);
    expect(find.text('未配置'), findsOneWidget);
    expect(find.text('网盘凭据备份'), findsOneWidget);
    expect(find.text('自动同步观看历史'), findsOneWidget);
  });

  testWidgets('下载管理接真实队列并可直达缓存，下载设置列真实参数', (tester) async {
    await _openStorage(tester);
    await tester.tap(find.text('下载管理'));
    await tester.pumpAndSettle();

    // 本版已有真实下载引擎：下载管理不再写空态说明，而是把队列交给缓存页。
    expect(find.text('下载队列'), findsOneWidget);
    expect(find.text('打开缓存页'), findsOneWidget);
    expect(find.text('任务统计'), findsOneWidget);
    expect(find.textContaining('下载在详情页发起'), findsOneWidget);

    await tester.tap(find.byIcon(CupertinoIcons.slider_horizontal_3));
    await tester.pumpAndSettle();
    // 下载设置只列真实生效的参数，不画假滑块。
    expect(find.text('同时下载数'), findsOneWidget);
    expect(find.text('仅 WiFi 下载'), findsOneWidget);
    expect(find.text('复制播放地址'), findsOneWidget);
    // 限速已真实生效，说明改成只承认线程数与分片仍未实现。
    expect(find.text('下载限速'), findsOneWidget);
    expect(find.text('不限速'), findsOneWidget);
    // 自动重试也是真实开关，不是写死的说明。
    expect(find.text('失败自动重试'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-download-auto-retry')), findsOneWidget);
    expect(
      find.textContaining('线程数与分片大小本版没有实现'),
      findsOneWidget,
    );
  });

  testWidgets('下载管理点打开缓存页直达缓存列表', (tester) async {
    await _openStorage(tester);
    await tester.tap(find.text('下载管理'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-download-open-cache')));
    await tester.pumpAndSettle();
    expect(find.byType(ArcaneCachePage), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-cache-list')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('清空观看历史弹框用统一外壳与红按钮', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await store.putHistory(
      const HistoryEntry(
        key: 'alignment-test',
        sourceId: 'src',
        title: '测试片',
        poster: '',
        episode: '第1集',
        episodeIndex: 0,
        positionMs: 1000,
        durationMs: 10000,
        updatedAt: 0,
        siteKey: 'site',
      ),
    );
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

    await tester.tap(find.text('清空观看历史'));
    await tester.pumpAndSettle();
    expect(find.text('清空观看历史？'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('清空'), findsOneWidget);
  });
}
