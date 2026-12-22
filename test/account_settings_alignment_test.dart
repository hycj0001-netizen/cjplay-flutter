import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/ui_locale.dart';

Future<void> _pumpApp(WidgetTester tester) async {
  UiLocale.debugReset();
  tester.view.physicalSize = const Size(1920, 1040);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
}

Future<void> _openAccount(WidgetTester tester) async {
  await tester.tap(find.text('设置').first);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('账号管理'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('账号管理'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('账号管理按原版两组八行摆开，文案与右侧状态一致', (tester) async {
    await _pumpApp(tester);
    await _openAccount(tester);

    for (final title in [
      '资料与网络',
      'TMDB',
      '服务代理',
      '字幕网站',
      'MDBList 评分',
      '影视服务',
      '短剧追更',
      'Trakt 追更',
      'Bangumi',
      '豆瓣',
    ]) {
      expect(find.text(title), findsOneWidget, reason: '缺少 $title');
    }
    expect(
      find.text('影片资料、海报与推荐'),
      findsOneWidget,
    );
    expect(
      find.text('TMDB、Trakt、Bangumi 各自的 HTTP / SOCKS5 代理'),
      findsOneWidget,
    );
    expect(
      find.text('播放页搜索在线字幕用的 SubHD、射手网、OpenSubtitles'),
      findsOneWidget,
    );
    expect(
      find.text('填了 API Key 后评分那一排多出 IMDb、烂番茄、爆米花、Metacritic'),
      findsOneWidget,
    );
    expect(find.text('云预约开通码、连接检测与后台更新'), findsOneWidget);
    expect(find.text('追剧列表与剧集更新日历'), findsOneWidget);
    expect(find.text('番剧计划、讨论、收藏（以后）'), findsOneWidget);
    expect(find.text('豆瓣短评（登录后可看最新短评）'), findsOneWidget);

    // 未配置 / 未登录 / 未开通是真实状态，不冒充已经连上。
    expect(find.text('未配置'), findsOneWidget);
    expect(find.text('未填写'), findsOneWidget);
    expect(find.text('未开通'), findsOneWidget);
    expect(find.text('未登录'), findsNWidgets(3));
  });

  testWidgets('MDBList 是弹框，保存后真的写进本机设置并回显已填写', (tester) async {
    await _pumpApp(tester);
    await _openAccount(tester);
    await tester.tap(find.text('MDBList 评分'));
    await tester.pumpAndSettle();

    expect(find.text('MDBList API Key'), findsOneWidget);
    expect(find.textContaining('评分那一排免设置就有 TMDB、Trakt、豆瓣'), findsOneWidget);
    expect(find.text('API Key（留空保存即清除）'), findsOneWidget);
    final field = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.hintText == 'API Key（留空保存即清除）',
    );
    expect(field, findsOneWidget);
    await tester.enterText(field, 'mdblist-key');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    expect(store.settings.extra['mdblistApiKey'], 'mdblist-key');
    expect(find.text('已填写'), findsOneWidget);
  });

  testWidgets('服务代理是子页：三段开关展开后是协议、地址、账号、密码与保存', (tester) async {
    await _pumpApp(tester);
    await _openAccount(tester);
    await tester.tap(find.text('服务代理'));
    await tester.pumpAndSettle();

    expect(find.text('海报、简介、分集等资料'), findsOneWidget);
    expect(find.text('追更、日历'), findsOneWidget);
    expect(find.text('追更、评论'), findsOneWidget);
    expect(find.text('使用代理'), findsNWidgets(3));
    expect(find.text('代理地址'), findsNothing);

    final tmdbToggle = find.ancestor(
      of: find.text('使用代理').first,
      matching: find.bySubtype<GestureDetector>(),
    );
    await tester.tap(tmdbToggle.last);
    await tester.pumpAndSettle();

    expect(find.text('HTTP'), findsOneWidget);
    expect(find.text('HTTPS'), findsOneWidget);
    expect(find.text('SOCKS5'), findsOneWidget);
    final hostField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.hintText == '代理地址',
    );
    expect(hostField, findsOneWidget);
    await tester.enterText(hostField, '127.0.0.1');
    await tester.tap(find.text('保存').first);
    await tester.pumpAndSettle();

    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    final proxies = store.settings.extra['serviceProxies'] as Map;
    expect((proxies['tmdb'] as Map)['enabled'], true);
    expect((proxies['tmdb'] as Map)['host'], '127.0.0.1');
  });

  testWidgets('字幕网站是子页，三段服务文案与保存按钮按原版摆开', (tester) async {
    await _pumpApp(tester);
    await _openAccount(tester);
    await tester.tap(find.text('字幕网站'));
    await tester.pumpAndSettle();

    expect(find.text('使用 SubHD'), findsOneWidget);
    expect(find.text('中文字幕最多，不用账号'), findsOneWidget);
    expect(find.text('射手网（伪）assrt.net'), findsOneWidget);
    expect(find.text('使用射手网'), findsOneWidget);
    expect(find.text('使用 OpenSubtitles'), findsOneWidget);
    expect(find.text('外文字幕最全'), findsOneWidget);
    expect(find.text('保存'), findsNWidgets(2));
    expect(find.textContaining('在 assrt.net 注册登录后'), findsOneWidget);
    expect(find.textContaining('到个人资料 → API Consumers 新建一个'), findsOneWidget);

    final tokenField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.hintText == 'API Token',
    );
    await tester.enterText(tokenField, 'assrt-token');
    await tester.tap(find.text('保存').first);
    await tester.pumpAndSettle();

    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    final sites = store.settings.extra['subtitleAccounts'] as Map;
    expect((sites['assrt'] as Map)['token'], 'assrt-token');
  });

  testWidgets('短剧追更子页状态如实未开通，开通码只写本机且检测给诚实提示', (tester) async {
    await _pumpApp(tester);
    await _openAccount(tester);
    await tester.tap(find.text('短剧追更'));
    await tester.pumpAndSettle();

    expect(find.text('短剧之家云预约'), findsOneWidget);
    expect(find.text('云预约状态'), findsOneWidget);
    expect(find.text('领取开通码'), findsOneWidget);
    expect(find.text('t.me/duanjuzhijia · 发送 /getbook'), findsOneWidget);
    expect(find.text('开通本设备'), findsOneWidget);
    expect(find.text('检测连接'), findsOneWidget);
    expect(find.text('立即检查短剧更新'), findsOneWidget);
    expect(find.text('未开通'), findsOneWidget);

    final codeField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.hintText == '填写新领取的临时开通码',
    );
    await tester.enterText(codeField, 'temp-code');
    await tester.pumpAndSettle();
    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    expect(store.settings.extra['shortDramaCode'], 'temp-code');

    await tester.tap(find.text('检测连接'));
    await tester.pumpAndSettle();
    expect(find.textContaining('尚未接入'), findsOneWidget);
  });

  testWidgets('Trakt 入口是弹框，只有登录行和授权说明', (tester) async {
    await _pumpApp(tester);
    await _openAccount(tester);
    await tester.tap(find.text('Trakt 追更'));
    await tester.pumpAndSettle();

    expect(find.text('登录到 Trakt'), findsOneWidget);
    expect(find.textContaining('会打开浏览器的 Trakt 授权页'), findsOneWidget);
    expect(find.textContaining('已授权的应用可在 Trakt'), findsOneWidget);
    expect(find.text('保存'), findsNothing);
  });

  testWidgets('Bangumi 入口是带令牌输入框的双按钮弹框', (tester) async {
    await _pumpApp(tester);
    await _openAccount(tester);
    await tester.tap(find.text('Bangumi'));
    await tester.pumpAndSettle();

    expect(find.text('登录 Bangumi'), findsOneWidget);
    expect(find.textContaining('点“获取令牌”'), findsOneWidget);
    expect(find.textContaining('读取评论不需要登录。'), findsOneWidget);
    final tokenField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.hintText == '粘贴 Access Token',
    );
    expect(tokenField, findsOneWidget);
    expect(find.text('获取令牌'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
  });

  testWidgets('豆瓣入口是取消 / 去登录确认弹框', (tester) async {
    await _pumpApp(tester);
    await _openAccount(tester);
    await tester.tap(find.text('豆瓣'));
    await tester.pumpAndSettle();

    expect(find.text('登录豆瓣'), findsOneWidget);
    expect(find.textContaining('将打开豆瓣官方登录页'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('去登录'), findsOneWidget);
  });
}
