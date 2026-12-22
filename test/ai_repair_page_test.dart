import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/ai_repair_page.dart';
import 'package:lai_cui_ba/ui/widgets/source_dialogs.dart';

/// 界面只呈现真能做的事：没配大模型、源码不在本机都要说实话；
/// 「AI 修复完善」只出现在本地 Py 源的菜单里，不对着远端子弹空壳。
void main() {
  Future<AppStore> store({bool configured = false}) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    if (configured) {
      await store.updateSettings(
        store.settings.copyWith(
          aiBaseUrl: 'https://api.example.com/v1',
          aiModel: 'test-model',
          aiApiKey: 'test-key',
        ),
      );
    }
    return store;
  }

  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> pumpPage(
    WidgetTester tester,
    AppStore store,
    SourceInfo source,
  ) async {
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(home: AiRepairPage(source: source)),
      ),
    );
  }

  const pySource = SourceInfo(
    id: 'py-source',
    type: 'py',
    name: '本地 Py 源',
    url: 'C:/does/not/exist/spider.py',
  );

  testWidgets('without a model the page says so instead of offering a start button',
      (tester) async {
    viewport(tester);
    await pumpPage(tester, await store(), pySource);

    expect(find.text('AI 修复完善'), findsOneWidget);
    expect(
      find.text('还没有配置大模型。在 设置 → AI 大模型 里填好后再来。'),
      findsOneWidget,
    );
    expect(find.text('开始修复'), findsNothing);
  });

  testWidgets('a remote source is told honestly that its code is not local',
      (tester) async {
    viewport(tester);
    await pumpPage(
      tester,
      await store(configured: true),
      const SourceInfo(
        id: 'remote-py',
        type: 'py',
        name: '远程 Py 源',
        url: 'https://example.com/spider.py',
      ),
    );

    expect(
      find.text('这个源的源码不在本机，AI 修复需要本地 Py 源文件。'),
      findsOneWidget,
    );
    expect(find.text('开始修复'), findsNothing);
  });

  testWidgets('the menu offers AI repair only for local Py sources',
      (tester) async {
    viewport(tester);
    final appStore = await store();
    await tester.pumpWidget(
      StoreScope(
        store: appStore,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Center(
              child: Column(
                children: [
                  TextButton(
                    onPressed: () => showSourceMenu(context, pySource),
                    child: const Text('open py'),
                  ),
                  TextButton(
                    onPressed: () => showSourceMenu(
                      context,
                      const SourceInfo(
                        id: 'js-source',
                        type: 'js',
                        name: '猫源',
                        url: 'https://example.com/config.js',
                      ),
                    ),
                    child: const Text('open js'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open py'));
    await tester.pumpAndSettle();
    expect(find.text('AI 修复完善'), findsOneWidget);

    // Close the sheet and check a JS source has no repair row.
    await tester.tapAt(const Offset(30, 30));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open js'));
    await tester.pumpAndSettle();
    expect(find.text('AI 修复完善'), findsNothing);
  });
}
