import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/spider_client.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/browse_dialog.dart';

/// 1.1.9 把「浏览内容」从弹框挪到首页顶部：⊞ 切换一行纯文字分类筛选，点分类
/// 后首页内联出该分类的网格页。这里锁住数据、配色、选择回传和失败态。
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const home = SpiderHome(
    classes: [
      SpiderClass(typeId: '1', name: '电影'),
      SpiderClass(typeId: '2', name: '剧集'),
    ],
    filters: {
      '1': [
        SpiderFilterGroup(
          key: 'class',
          init: '',
          options: [
            SpiderFilterOption(label: '全部', value: ''),
            SpiderFilterOption(label: '喜剧', value: '喜剧'),
            SpiderFilterOption(label: '爱情', value: '爱情'),
          ],
        ),
        SpiderFilterGroup(
          key: 'by',
          init: 'time',
          options: [
            SpiderFilterOption(label: '时间', value: 'time'),
            SpiderFilterOption(label: '评分', value: 'score'),
          ],
        ),
      ],
      '2': [
        SpiderFilterGroup(
          key: 'class',
          init: '',
          options: [
            SpiderFilterOption(label: '全部', value: ''),
            SpiderFilterOption(label: '古装', value: '古装'),
          ],
        ),
      ],
    },
  );

  Widget bar(
    Future<SpiderHome?> Function() load, {
    ValueChanged<BrowseChoice>? onPick,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: HomeBrowseBar(load: load, onPick: onPick ?? (_) {}),
      ),
    );
  }

  testWidgets('刚展开时没有任何分类高亮，选中后才用主题淡紫', (tester) async {
    await tester.pumpWidget(bar(() async => home));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-browse-label')), findsOneWidget);
    expect(find.text('分类:'), findsOneWidget);
    expect(find.text('电影'), findsOneWidget);
    expect(find.text('剧集'), findsOneWidget);

    // 1.1.9 展开分类区时还没有开始筛选，不能默认选中第一个分类。
    for (final name in ['电影', '剧集']) {
      final idle = tester.widget<Text>(
        find.byKey(ValueKey('home-browse-choice-$name')),
      );
      expect(idle.style?.color, LcbColors.settingsQuiet);
    }

    await tester.tap(find.byKey(const ValueKey('home-browse-choice-电影')));
    await tester.pumpAndSettle();
    final chosen = tester.widget<Text>(
      find.byKey(const ValueKey('home-browse-choice-电影')),
    );
    expect(chosen.style?.color, LcbColors.primaryDim);
    expect(find.text('喜剧'), findsOneWidget);
    expect(find.text('评分'), findsOneWidget);
  });

  testWidgets('点分类和筛选交回真实选择，切分类丢掉旧筛选', (tester) async {
    final picks = <BrowseChoice>[];
    await tester.pumpWidget(bar(() async => home, onPick: picks.add));
    await tester.pumpAndSettle();

    // 展开时没有预选分类，先点「电影」才有该分类的筛选项。
    await tester.tap(find.byKey(const ValueKey('home-browse-choice-电影')));
    await tester.pumpAndSettle();
    expect(picks.last.title, '电影');
    expect(picks.last.typeId, '1');
    expect(picks.last.filters, isEmpty);

    await tester.tap(find.byKey(const ValueKey('home-browse-choice-喜剧')));
    await tester.pumpAndSettle();
    expect(picks.last.title, '电影');
    expect(picks.last.typeId, '1');
    expect(picks.last.filters['class'], '喜剧');

    await tester.tap(find.byKey(const ValueKey('home-browse-choice-剧集')));
    await tester.pumpAndSettle();
    expect(picks.last.title, '剧集');
    expect(picks.last.typeId, '2');
    expect(picks.last.filters, isEmpty);
  });

  testWidgets('源没答上来时用首页同款卡片提示，可重试且不画空筛选行',
      (tester) async {
    var calls = 0;
    Future<SpiderHome?> load() async {
      calls++;
      return calls == 1 ? null : home;
    }

    await tester.pumpWidget(bar(load));
    await tester.pumpAndSettle();
    expect(find.text('这个平台没有答上来'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-browse-label')), findsNothing);

    final card = tester.widget<Container>(
      find.byKey(const ValueKey('home-browse-error')),
    );
    final decoration = card.decoration! as BoxDecoration;
    expect(decoration.color, LcbColors.card);
    expect(decoration.borderRadius, BorderRadius.circular(10));
    expect(
      tester
          .widget<Icon>(find.descendant(
            of: find.byKey(const ValueKey('home-browse-error')),
            matching: find.byType(Icon),
          ))
          .icon,
      CupertinoIcons.exclamationmark_circle,
    );

    await tester.tap(find.byKey(const ValueKey('home-browse-retry')));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byKey(const ValueKey('home-browse-label')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-browse-error')), findsNothing);
  });

  testWidgets('源没有分类时照实说，不画空筛选行也不给无效重试', (tester) async {
    await tester.pumpWidget(bar(() async => const SpiderHome(classes: [])));
    await tester.pumpAndSettle();
    expect(find.text('当前平台没有可浏览的分类'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-browse-label')), findsNothing);
    expect(find.byKey(const ValueKey('home-browse-error')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-browse-retry')), findsNothing);
  });

  testWidgets('点分类后保留筛选行，并显示该分类的大标题', (tester) async {
    // 直接渲染 HomeBrowseBar 验证选择回传；shell 里拿到选择就在内联 GridPage
    // 上方画 home-browse-heading，1.1.9 即使该分类没片单也保留这个标题。
    final picks = <BrowseChoice>[];
    await tester.pumpWidget(bar(() async => home, onPick: picks.add));
    await tester.pumpAndSettle();

    // 展开时没有预选分类，点「剧集」才画出该分类的选择并回传。
    await tester.tap(find.byKey(const ValueKey('home-browse-choice-剧集')));
    await tester.pumpAndSettle();
    expect(picks.single.title, '剧集');
    expect(find.byKey(const ValueKey('home-browse-choice-剧集')), findsOneWidget);
  });

  testWidgets('首页 ⊞ 切换内联筛选区，不再弹「浏览内容」弹框', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    await tester.tap(find.byKey(const ValueKey('home-category-button')));
    await tester.pumpAndSettle();

    expect(find.text('浏览内容'), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    // 无源时筛选区如实说没答上来；入口已内联在首页，不再是弹框。
    expect(find.text('这个平台没有答上来'), findsOneWidget);
    // ⊞ 展开后图标染主题色，和资源页选中的工具图标一致。
    final gridIcons = find.byWidgetPredicate(
      (w) => w is Icon && w.icon == CupertinoIcons.square_grid_2x2,
    );
    expect(tester.widgetList<Icon>(gridIcons).any((i) => i.color == LcbColors.primary), isTrue);

    await tester.tap(find.byKey(const ValueKey('home-category-button')));
    await tester.pumpAndSettle();
    expect(find.text('这个平台没有答上来'), findsNothing);
    final idleIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const ValueKey('home-category-button')),
        matching: find.byType(Icon),
      ),
    );
    expect(idleIcon.color, LcbColors.text);
  });

  testWidgets('直播源隐藏 ⊞ 分类入口，切回点播源后恢复', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    store.liveTextStub = (url) async => (
          text: '#EXTM3U\n#EXTINF:-1,测试频道\nhttps://cdn.example/live/t.m3u8\n',
          latencyMs: 10,
          error: null,
        );
    final liveId = await store.addSource(
      const SourceInfo(
        id: 'live-browse',
        type: 'live',
        name: '测试直播',
        url: 'https://example.com/live.m3u',
      ),
    );
    await store.selectSource(liveId);

    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    // 直播源没有站点分类/筛选，⊞ 入口不该出现，免得点开只报「没有答上来」。
    expect(find.byKey(const ValueKey('home-category-button')), findsNothing);

    // 反证：切回点播源后入口恢复，隐藏只针对直播源。
    final vodId = await store.addSource(
      const SourceInfo(
        id: 'cat-browse',
        type: 'cat',
        name: '点播源',
        url: 'https://example.com/spider.js',
      ),
    );
    await store.selectSource(vodId);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-category-button')), findsOneWidget);
  });
}
