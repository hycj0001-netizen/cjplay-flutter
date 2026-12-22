import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/badge_rule.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/media_badges.dart';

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

Future<void> _openBuiltinBadges(WidgetTester tester) async {
  await tester.tap(find.text('设置').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('媒体徽章'));
  await tester.pumpAndSettle();
  // 逐枚开关仍在「内置徽章」原有入口里，点标题进入子页。
  await tester.ensureVisible(find.text('内置徽章'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('内置徽章'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('媒体徽章 → 内置徽章二级可达，逐级返回', (tester) async {
    await _pumpApp(tester);
    await _openBuiltinBadges(tester);

    // 20 枚内置徽章按分组列出；分组标题与规格名都是真实规则表里的文本。
    expect(find.text('分辨率'), findsOneWidget);
    // 「HDR」既是分组标题，也是一枚徽章名（标题与短标同名）。
    expect(find.text('HDR'), findsNWidgets(3));
    expect(find.text('杜比视界'), findsOneWidget);
    expect(find.text('杜比全景声'), findsOneWidget);

    // 有图的规格在右侧画真实 PNG（与效果预览同一套），没图的保留短标文字。
    expect(find.byKey(const ValueKey('badge-image-uhd')), findsOneWidget);
    expect(find.byKey(const ValueKey('badge-image-dolbyVision')), findsOneWidget);
    // 「8K」内置包没图：标题 + 右侧短标各一处。
    expect(find.text('8K'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('badge-image-q8k')), findsNothing);

    // 徽章底给白图留一圈边距：图高 14 + 上下各 2 = 整枚 18px。
    final imageFinder = find.byKey(const ValueKey('badge-image-uhd'));
    final png = tester.widget<Image>(imageFinder);
    expect(png.height, 14);
    // 外层深灰底：#3D3D3F、圆角 4、水平 6 / 垂直 2 内边距。
    final shells = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).color == const Color(0xFF3D3D3F) &&
          w.padding == const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    );
    // 子页里有图的规格都该有这种留白外壳（数量随图片加载时序变动，不断定具体值）。
    expect(shells, findsWidgets);
    // 测试环境加载不到真实 PNG，errorBuilder 会画文字胶囊，这里只验证
    // 留白内边距存在且外壳确实包裹住内容。
    expect(
      tester.getSize(shells.first).width,
      greaterThan(tester.getSize(imageFinder).width),
      reason: '左右 6px 内边距必须让底比白图宽',
    );

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('启用媒体徽章'), findsOneWidget);
  });

  testWidgets('逐枚关开内置徽章写回 badgeSpecs 并改变识别结果', (tester) async {
    final store = await _pumpApp(tester);
    await _openBuiltinBadges(tester);

    const item = MediaItem(
      id: 'x',
      title: 'Movie 2024 Dolby Vision HDR10',
    );
    expect(
      MediaBadgeRow.badgesFor(item, store.settings).map((b) => b.slug),
      contains('dolbyVision'),
    );

    await tester.ensureVisible(find.text('杜比视界'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('杜比视界'));
    await tester.pumpAndSettle();

    expect(store.settings.badgeSpecs['dolbyVision'], isFalse);
    final after = MediaBadgeRow.badgesFor(item, store.settings);
    expect(after.map((b) => b.slug), isNot(contains('dolbyVision')));
    expect(after.map((b) => b.slug), contains('hdr10'));

    await tester.tap(find.text('杜比视界'));
    await tester.pumpAndSettle();
    expect(store.settings.badgeSpecs.containsKey('dolbyVision'), isFalse);
    expect(
      MediaBadgeRow.badgesFor(item, store.settings).map((b) => b.slug),
      contains('dolbyVision'),
    );
  });

  testWidgets('媒体徽章入口显示真实启用数，关闭一枚即递减', (tester) async {
    final store = await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('媒体徽章'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('内置徽章'));
    await tester.pumpAndSettle();

    final total = BadgeRule.all.length;
    expect(find.text('$total/$total'), findsOneWidget);

    await tester.tap(find.text('内置徽章'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('杜比视界'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('杜比视界'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(store.settings.badgeSpecs['dolbyVision'], isFalse);
    expect(find.text('${total - 1}/$total'), findsOneWidget);
  });
}
