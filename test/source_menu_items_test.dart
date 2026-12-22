import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/source_dialogs.dart';

/// 更换图标 / 放进分组 已经收进编辑弹框，资源卡片的 ⋯ 不再重复入口；
/// 各自独立的分组表单也不该再能从菜单打开。
void main() {
  const source = SourceInfo(
    id: 'menu-source',
    type: 'tvbox',
    name: '豆儿猫源',
    url: 'https://example.com/config.json',
  );

  Future<AppStore> loadStore() async {
    SharedPreferences.setMockInitialValues({});
    return AppStore.load();
  }

  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> openMenu(WidgetTester tester, AppStore store) async {
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showSourceMenu(context, source),
                child: const Text('打开菜单'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开菜单'));
    await tester.pumpAndSettle();
  }

  testWidgets('资源菜单不再出现更换图标与放进分组', (tester) async {
    viewport(tester);
    await openMenu(tester, await loadStore());

    for (final label in ['设为当前资源', '重新检测', '编辑', '删除']) {
      expect(find.text(label), findsOneWidget, reason: '$label 应保留在菜单里');
    }
    expect(find.text('更换图标'), findsNothing);
    expect(find.text('放进分组'), findsNothing);
  });

  testWidgets('图标与分组能力仍由编辑弹框提供', (tester) async {
    viewport(tester);
    await openMenu(tester, await loadStore());

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();

    expect(find.text('源图标'), findsOneWidget);
    expect(
      find.text('分组（不填按类型自动分组）'),
      findsOneWidget,
      reason: '分组入口应在编辑弹框里，而不是独立表单',
    );
  });
}
