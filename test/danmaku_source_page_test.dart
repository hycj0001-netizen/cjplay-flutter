import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/ui_locale.dart';

Future<void> _pumpApp(WidgetTester tester) async {
  UiLocale.debugReset();
  tester.view.physicalSize = const Size(1920, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
}

Future<void> _openDanmakuSource(WidgetTester tester) async {
  await tester.tap(find.text('设置').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('播放'));
  await tester.pumpAndSettle();
  // 弹幕源入口按 1.1.9 留在播放设置里，不再从「弹幕」子页绕一层。
  await tester.ensureVisible(find.text('弹幕源'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('弹幕源'));
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, Key field, String text) async {
  await tester.enterText(
    find.descendant(of: find.byKey(field), matching: find.byType(EditableText)),
    text,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('弹幕源空态与三选一添加入口按 1.1.9 对齐', (tester) async {
    await _pumpApp(tester);
    await _openDanmakuSource(tester);

    expect(find.text('还没有弹幕源'), findsOneWidget);
    expect(
      find.text(
        '可以填自己部署的 LogVar 弹幕 API 地址、弹弹play 开放平台的应用凭证，或者下载一个弹幕插件直接在本机运行。播放时会按片名和集数自动匹配弹幕。',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('danmaku_source_empty_add')), findsOneWidget);
    // 页头「+」和空态按钮都能进同一个添加入口。
    expect(find.byIcon(CupertinoIcons.plus), findsOneWidget);

    await tester.tap(find.byKey(const Key('danmaku_source_empty_add')));
    await tester.pumpAndSettle();
    expect(find.text('添加弹幕源'), findsWidgets);
    for (final label in [
      'LogVar 弹幕服务器',
      '弹弹play 开放平台',
      '本机弹幕插件（JS）',
    ]) {
      expect(find.text(label), findsOneWidget, reason: '添加弹幕源缺少 $label');
    }
  });

  testWidgets('LogVar 表单保存真实地址，名称和说明逐字对齐', (tester) async {
    await _pumpApp(tester);
    await _openDanmakuSource(tester);
    await tester.tap(find.byKey(const Key('danmaku_source_empty_add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('LogVar 弹幕服务器'));
    await tester.pumpAndSettle();

    expect(find.text('添加弹幕服务器'), findsOneWidget);
    expect(
      find.text('填写到 token 为止的根地址，不要带 /api/v2。保存前会试搜一次确认可用。'),
      findsOneWidget,
    );
    const url = 'http://192.168.1.2:9321/87654321';
    expect(find.text(url), findsOneWidget);

    await _enter(tester, const Key('danmaku_logvar_name'), '我的 LogVar');
    await _enter(tester, const Key('danmaku_logvar_url'), url);
    await tester.tap(find.byKey(const Key('danmaku_logvar_save')));
    await tester.pumpAndSettle();

    expect(find.text('还没有弹幕源'), findsNothing);
    expect(find.text('我的 LogVar'), findsOneWidget);
    expect(find.text(url), findsOneWidget);
    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    expect(
      store.danmakuSources.any((s) => s.name == '我的 LogVar' && s.baseUrl == url),
      isTrue,
    );
  });

  testWidgets('弹弹play 表单必填校验与保存后回显', (tester) async {
    await _pumpApp(tester);
    await _openDanmakuSource(tester);
    await tester.tap(find.byIcon(CupertinoIcons.plus));
    await tester.pumpAndSettle();
    await tester.tap(find.text('弹弹play 开放平台'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        '弹弹play 的接口要用开发者自己的应用凭证：在弹弹play 开放平台开发者中心注册并创建应用后得到 AppId 和 AppSecret。凭证只保存在本机，备份和同步不会带走 AppSecret。保存前会试搜一次。',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('danmaku_dandan_save')));
    await tester.pumpAndSettle();
    expect(find.text('请填写 AppId 和 AppSecret'), findsOneWidget);

    await _enter(tester, const Key('danmaku_dandan_app_id'), 'app');
    await _enter(tester, const Key('danmaku_dandan_secret'), 'sec');
    await tester.tap(find.byKey(const Key('danmaku_dandan_save')));
    await tester.pumpAndSettle();

    expect(find.text('弹弹play'), findsOneWidget);
    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    expect(
      store.danmakuSources.any(
        (s) => s.isBuiltin && s.appId == 'app' && s.appSecret == 'sec',
      ),
      isTrue,
    );
  });

  testWidgets('本机弹幕插件表单按原版文案摆行，按钮诚实占位', (tester) async {
    await _pumpApp(tester);
    await _openDanmakuSource(tester);
    await tester.tap(find.byIcon(CupertinoIcons.plus));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本机弹幕插件（JS）'));
    await tester.pumpAndSettle();

    expect(find.text('本机弹幕插件'), findsOneWidget);
    expect(
      find.textContaining('默认是 LogVar 弹幕的插件版：不用自己搭服务器'),
      findsOneWidget,
    );
    const pluginUrl =
        'https://raw.githubusercontent.com/huangxd-/ForwardWidgets/refs/heads/main/widgets/danmu_auto.js';
    final pluginField = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(const Key('danmaku_plugin_url')),
        matching: find.byType(EditableText),
      ),
    );
    expect(pluginField.controller.text, pluginUrl);
    await tester.tap(find.byKey(const Key('danmaku_plugin_download')));
    await tester.pumpAndSettle();
    expect(find.text('本机弹幕插件下载尚未接入'), findsOneWidget);
  });
}
