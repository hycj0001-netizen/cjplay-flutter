import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';

Future<void> _openBadgePage(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
  await tester.tap(find.text('设置').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('媒体徽章'));
  await tester.pumpAndSettle();
}

Finder get _headerPlus => find.byWidgetPredicate(
      (w) =>
          w is Icon &&
          w.icon == CupertinoIcons.plus &&
          w.semanticLabel == '添加徽章包',
    );

void main() {
  testWidgets('内置徽章仍是原有入口，点标题进逐枚开关子页且无额外行', (
    tester,
  ) async {
    await _openBadgePage(tester);

    final entry = find.byKey(const Key('lcb_badge_rules_entry'));
    expect(entry, findsOneWidget);
    expect(find.descendant(of: entry, matching: find.text('内置徽章')), findsOneWidget);
    expect(
      find.text('点右上角 + 用链接导入徽章包；长按导入的徽章包可以更新或删除。'),
      findsOneWidget,
    );
    expect(find.text('逐枚开关'), findsNothing);
    expect(find.textContaining('超越项'), findsNothing);

    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('内置徽章'));
    await tester.pumpAndSettle();
    expect(find.text('分辨率'), findsOneWidget);
    expect(find.text('杜比视界'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('启用媒体徽章'), findsOneWidget);
  });

  testWidgets('关掉杜比视界后，效果预览也不再画 DV', (tester) async {
    await _openBadgePage(tester);
    expect(find.byKey(const ValueKey('badge-image-dolbyVision')), findsWidgets);

    await tester.ensureVisible(find.text('内置徽章'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('内置徽章'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('杜比视界'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('杜比视界'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('badge-image-dolbyVision')), findsNothing);
    expect(find.byKey(const ValueKey('badge-image-uhd')), findsWidgets);
  });

  testWidgets('效果预览是三张卡片，画出规则表真能识别的徽章', (tester) async {
    await _openBadgePage(tester);

    expect(find.text('28.00 GB · 25.0 Mbps'), findsOneWidget);
    expect(find.text('1.00 GB · 8.0 Mbps'), findsOneWidget);
    expect(find.text('76.00 GB · 88.0 Mbps'), findsOneWidget);
    // 这些图片来自 BadgeRule.all 真能识别的规格；规则表没有的标记不伪造。
    expect(find.byKey(const ValueKey('badge-image-uhd')), findsWidgets);
    expect(find.byKey(const ValueKey('badge-image-hdr10')), findsWidgets);
    expect(find.byKey(const ValueKey('badge-image-dolbyVision')), findsWidgets);
    expect(find.byKey(const ValueKey('badge-image-q720')), findsOneWidget);
  });

  testWidgets('导入徽章包弹框按原版形态与校验给诚实提示', (tester) async {
    await _openBadgePage(tester);

    expect(_headerPlus, findsOneWidget);
    await tester.tap(_headerPlus);
    await tester.pumpAndSettle();

    expect(find.text('导入徽章包'), findsOneWidget);
    expect(find.text('徽章包链接（.json）'), findsOneWidget);
    expect(find.text('导入'), findsOneWidget);

    final confirm = find.byKey(const Key('lcb_badge_pack_import_confirm'));
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('请填写徽章包的链接'), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('lcb_badge_pack_import_field')),
        matching: find.byType(EditableText),
      ),
      'not-a-json-url',
    );
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('链接返回的不是徽章包（JSON）'), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('lcb_badge_pack_import_field')),
        matching: find.byType(EditableText),
      ),
      'https://example.com/badges.json',
    );
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('导入徽章包'), findsNothing);
    expect(find.textContaining('徽章包导入尚未接入'), findsOneWidget);
  });
}
