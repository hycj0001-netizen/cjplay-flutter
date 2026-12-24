import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/arcane_home_picker.dart';

const _sites = [
  SiteInfo(key: 'y', name: '[影]甲站', api: 'csp_A'),
  SiteInfo(key: 'k', name: '[4K]乙站', api: 'csp_B'),
  SiteInfo(key: 'p', name: '[盘]丙站', api: 'csp_C'),
  SiteInfo(key: 's', name: '[短]丁站', api: 'csp_D'),
  SiteInfo(key: 'm', name: '[漫]戊站', api: 'csp_E'),
  SiteInfo(key: 'z', name: '[直]己站', api: 'csp_F'),
  SiteInfo(key: 'n', name: '普通站', api: 'csp_G'),
  SiteInfo(key: 'py1', name: '脚本甲', api: 'https://example.test/a.py'),
  SiteInfo(
    key: 'py2',
    name: '脚本乙',
    api: 'https://example.test/get_file.py?download_url=b.py',
  ),
];

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await store.addSource(
    const SourceInfo(
      id: 'pick-src',
      type: 'tvbox',
      name: '测试资源',
      url: '',
      homeSite: 'y',
      sites: _sites,
    ),
  );
  await store.selectSource('pick-src');
  return store;
}

Future<AppStore> _pumpPhone(WidgetTester tester, {Size? size}) async {
  tester.view.physicalSize = size ?? const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final store = await _store();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
  return store;
}

Finder _inPicker(String text) => find.descendant(
  of: find.byKey(const ValueKey('arcane-home-picker')),
  matching: find.text(text),
);

void main() {
  test('站名分组识别与安卓原版一致', () {
    expect(arcaneHomeGroupOf('[影]甲站'), '影');
    expect(arcaneHomeGroupOf('[4K]乙站'), '4K');
    expect(arcaneHomeGroupOf('【盘】丙站'), '盘');
    expect(arcaneHomeGroupOf('[短]丁站'), '短');
    expect(arcaneHomeGroupOf('[漫]戊站'), '漫');
    expect(arcaneHomeGroupOf('[直]己站'), '直');
    expect(arcaneHomeGroupOf('普通站'), '默认');
  });

  testWidgets('手机首页点击站源芯片打开安卓版选择首页面板并可选站', (tester) async {
    final store = await _pumpPhone(tester);
    await tester.tap(find.byKey(const ValueKey('home-source-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('arcane-home-picker')), findsOneWidget);
    expect(find.text('选择首页'), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-picker-search')), findsOneWidget);
    expect(find.text('全部 9'), findsOneWidget);
    expect(find.text('HTTP 7'), findsOneWidget);
    expect(find.text('Python 2'), findsOneWidget);
    // 网格两列。
    final grid = tester.widget<GridView>(
      find.byKey(const ValueKey('arcane-picker-grid')),
    );
    final delegate =
        grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(delegate.crossAxisCount, 2);
    expect(find.byKey(const ValueKey('arcane-picker-top')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-picker-bottom')), findsOneWidget);

    // 切到 Python 只留 .py 脚本（含带查询参数的地址）。
    await tester.tap(find.byKey(const ValueKey('arcane-picker-seg-python')));
    await tester.pumpAndSettle();
    expect(_inPicker('脚本甲'), findsOneWidget);
    expect(_inPicker('脚本乙'), findsOneWidget);
    expect(_inPicker('[4K]乙站'), findsNothing);

    // 回到全部，再按 4K 分组只留 4K 站。
    await tester.tap(find.byKey(const ValueKey('arcane-picker-seg-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('arcane-picker-group-4K')));
    await tester.pumpAndSettle();
    expect(_inPicker('[4K]乙站'), findsOneWidget);
    expect(_inPicker('[影]甲站'), findsNothing);
    expect(find.byKey(const ValueKey('arcane-picker-site-k')), findsOneWidget);

    // 点选后关闭面板并真正切换当前首页站源。
    await tester.tap(find.byKey(const ValueKey('arcane-picker-site-k')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-home-picker')), findsNothing);
    expect(store.homeSite?.key, 'k');
    expect(tester.takeException(), isNull);
  });

  testWidgets('搜索过滤、定位/回到按钮与站源设置入口', (tester) async {
    final store = await _pumpPhone(tester);
    await tester.tap(find.byKey(const ValueKey('home-platform-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-home-picker')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('arcane-picker-search')),
      '脚本甲',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('arcane-picker-site-py1')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('arcane-picker-site-k')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('arcane-picker-clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-picker-site-k')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('arcane-picker-bottom')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('arcane-picker-top')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('arcane-picker-locate')));
    await tester.pumpAndSettle();

    // 右上角齿轮返回既有详细站源弹框。
    await tester.tap(find.byKey(const ValueKey('arcane-picker-settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-home-picker')), findsNothing);
    expect(find.byKey(const ValueKey('source-switch-shell')), findsOneWidget);
    expect(find.text('切换平台'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('source-switch-close')));
    await tester.pumpAndSettle();
    expect(store.homeSite?.key, 'y');
    expect(tester.takeException(), isNull);
  });

  testWidgets('320 宽小屏打开选择首页不溢出', (tester) async {
    await _pumpPhone(tester, size: const Size(320, 640));
    await tester.tap(find.byKey(const ValueKey('home-source-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-home-picker')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
