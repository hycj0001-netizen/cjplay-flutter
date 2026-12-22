import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/search_page.dart';

/// 1.1.9 取证的像素基线（1360×859 客户区实测，弹框是固定像素、不随窗口缩放）：
/// 卡片 558×561；pill 与资源行左距 16；标题旁搜索圆钮 32；资源行高 68、图标方块 36。
/// 这些值都不该在后续重构里漂移。
void main() {
  setUpAll(() => AppStore.seedSampleSource = true);
  tearDownAll(() => AppStore.seedSampleSource = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> openSheet(WidgetTester tester, {AppStore? store}) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(LcbApp(store: store ?? await AppStore.load()));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('搜索...'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search-sources-fab')));
    await tester.pumpAndSettle();
  }

  testWidgets('搜索哪些资源弹框是 558×561 的固定卡片', (tester) async {
    await openSheet(tester);
    final sheet = tester.widget<SizedBox>(
      find.byKey(const ValueKey('search-sources-sheet')),
    );
    expect(sheet.width, 558);
    expect(sheet.height, 561);
    expect(find.text('搜索哪些资源'), findsOneWidget);
    expect(find.text('取消全部'), findsOneWidget);
  });

  testWidgets('搜索页选源悬浮按钮与首页分类按钮共用主题色镂空样式', (tester) async {
    await openSheet(tester);
    final fab = find.byKey(const ValueKey('search-sources-fab'));
    final decoration =
        tester.widget<Container>(fab).decoration! as BoxDecoration;
    expect(decoration.shape, BoxShape.circle);
    expect(decoration.color!.a, lessThanOrEqualTo(0.10));
    expect(decoration.color, isNot(LcbColors.card));
    expect(decoration.border!.top.color, LcbColors.primary);
    expect(decoration.border!.top.width, 1.8);
    final icon = tester.widget<Icon>(
      find.descendant(of: fab, matching: find.byType(Icon)),
    );
    expect(icon.color, LcbColors.primary);
    // 锚在搜索页右下角：距右、距底均为 24。
    final page = tester.getRect(find.byType(SearchPage));
    final rect = tester.getRect(fab);
    expect(rect.width, 48);
    expect(page.right - rect.right, 24.0);
    expect(page.bottom - rect.bottom, 24.0);
  });

  testWidgets('资源行高 68、图标方块 36，对齐 1.1.9', (tester) async {
    await openSheet(tester);
    final row = tester.getSize(find.byKey(const ValueKey('search-source-row')));
    expect(row.height, 68);
    final icon = tester.getSize(find.byKey(const ValueKey('search-source-icon')));
    expect(icon.width, 36);
    expect(icon.height, 36);
  });

  testWidgets('标题右侧只留关闭钮，不放会引起歧义的搜索图标', (tester) async {
    await openSheet(tester);
    expect(find.byKey(const ValueKey('search-sources-search-button')), findsNothing);
    expect(find.byIcon(CupertinoIcons.xmark), findsOneWidget);
  });

  testWidgets('直播源不出现在搜索源列表里，影视源仍可勾选', (tester) async {
    SharedPreferences.setMockInitialValues({'seeded': true});
    final store = await AppStore.load();
    await store.addSource(
      const SourceInfo(
        id: 'iptv-test',
        type: 'live',
        name: '自家 IPTV',
        url: 'http://example.com/live.m3u',
        channelCount: 12,
      ),
    );
    await store.addSource(
      const SourceInfo(
        id: 'vod-test',
        type: 'cat',
        name: '测试影视源',
        url: 'http://example.com/cat.json',
        sites: [SiteInfo(key: 'a', name: '甲站', api: 'a.py')],
      ),
    );

    expect(store.searchableSources.map((s) => s.id), contains('vod-test'));
    expect(store.searchableSources.map((s) => s.id), isNot(contains('iptv-test')));

    await openSheet(tester, store: store);
    expect(find.text('自家 IPTV'), findsNothing);
    expect(find.text('测试影视源'), findsOneWidget);
    // 文案也不能再宣称直播能单独搜索。
    expect(find.textContaining('直播、网络挂载'), findsNothing);
  });

  testWidgets('只有直播源时给诚实空态，不摆空的勾选列表', (tester) async {
    SharedPreferences.setMockInitialValues({'seeded': true});
    final store = await AppStore.load();
    await store.addSource(
      const SourceInfo(
        id: 'iptv-only',
        type: 'live',
        name: '仅有的直播源',
        url: 'http://example.com/live.m3u',
        channelCount: 8,
      ),
    );
    expect(store.searchableSources, isEmpty);

    await openSheet(tester, store: store);
    expect(find.byKey(const ValueKey('search-source-row')), findsNothing);
    expect(find.text('取消全部'), findsNothing);
    expect(find.text('还没有可搜索的影视资源'), findsOneWidget);
    expect(
      find.text('直播频道不支持按片名搜索，请先添加影视资源。'),
      findsOneWidget,
    );
  });

  testWidgets('取消全部保留第一个，pill 互斥切换，最后一个源不许取消', (
    tester,
  ) async {
    final store = await AppStore.load();
    for (var i = 0; i < 2; i++) {
      await store.addSource(
        SourceInfo(
          id: 'extra-src-$i',
          type: 'cat',
          name: '追加源$i',
          url: 'http://example.com/$i',
          sites: const [SiteInfo(key: 'a', name: '甲站', api: 'a.py')],
        ),
      );
    }
    final count = store.sources.length;
    expect(count, greaterThanOrEqualTo(2));
    await openSheet(tester, store: store);

    final tick = find.byIcon(CupertinoIcons.checkmark_alt);
    final clearAll = find.text('取消全部');
    final selectAll = find.text('选择全部');
    final rows = find.byKey(const ValueKey('search-source-row'));

    // 初始全部勾选，pill 是「取消全部」
    expect(tick, findsNWidgets(count));
    expect(clearAll, findsOneWidget);
    expect(selectAll, findsNothing);
    expect(find.byIcon(CupertinoIcons.minus_circle), findsOneWidget);

    // 取消全部 -> 保留第一个，pill 翻成互斥的「选择全部」，图标换成圈中对号
    await tester.tap(clearAll);
    await tester.pumpAndSettle();
    expect(tick, findsOneWidget);
    expect(clearAll, findsNothing);
    expect(selectAll, findsOneWidget);
    expect(find.byIcon(CupertinoIcons.check_mark_circled), findsOneWidget);

    // 唯一勾选的源不许再取消（搜索至少要保留一个源）
    await tester.tap(rows.first);
    await tester.pumpAndSettle();
    expect(tick, findsOneWidget);

    // 勾上第二个 -> 2 个勾选，pill 仍是「选择全部」
    await tester.tap(rows.at(1));
    await tester.pumpAndSettle();
    expect(tick, findsNWidgets(2));
    expect(selectAll, findsOneWidget);

    // 选择全部 -> 恢复全选，pill 翻回「取消全部」
    await tester.tap(selectAll);
    await tester.pumpAndSettle();
    expect(tick, findsNWidgets(count));
    expect(clearAll, findsOneWidget);

    // 部分取消一个 -> pill 又翻成「选择全部」
    await tester.tap(rows.first);
    await tester.pumpAndSettle();
    expect(tick, findsNWidgets(count - 1));
    expect(selectAll, findsOneWidget);
  });
}
