import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/ai/title_clean_display.dart';
import 'package:lai_cui_ba/ui/widgets/episode_panel.dart';

/// 单集电影的集名是整串网盘文件名（截图：`[1.54GB]（2026）美国
/// Holy.Father.2026.1080p`），按钮/选集格都塞不下。单集统一显示「正片」，
/// 多集必须原样保留，否则会把正常剧集的集号吞掉。
void main() {
  const fileName = '[1.54GB]（2026）美国 Holy.Father.2026.1080p';

  group('单集电影显示「正片」', () {
    test('只有一集返回正片，零集/多集返回空串让调用方走原逻辑', () {
      expect(TitleCleanDisplay.filmOrEmpty(1), '正片');
      expect(TitleCleanDisplay.filmOrEmpty(0), isEmpty);
      expect(TitleCleanDisplay.filmOrEmpty(2), isEmpty);
      expect(TitleCleanDisplay.filmOrEmpty(12), isEmpty);
    });

    testWidgets('播放页选集抽屉：单集显示正片，不再截断文件名', (tester) async {
      tester.view.physicalSize = const Size(1920, 1040);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EpisodePanel(
              episodes: const [fileName],
              currentIndex: 0,
              onPick: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('正片'), findsOneWidget, reason: '单集文件名不该露出来');
      expect(find.textContaining('1.54G'), findsNothing);
    });

    testWidgets('单集的 chip 仍带原始下标 key，显示层不影响播放 index', (tester) async {
      tester.view.physicalSize = const Size(1920, 1040);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EpisodePanel(
              episodes: const [fileName],
              currentIndex: 0,
              onPick: (_) {},
            ),
          ),
        ),
      );

      // 抽屉对「当前正在播」的集不回调，所以这里验证 key 而非点击回调：
      // 显示文案变成「正片」后，下标依然是 0，点选仍走原始 index。
      expect(find.byKey(const ValueKey('episode-chip-0')), findsOneWidget);
    });

    testWidgets('多集剧集不受影响，仍逐集显示原名', (tester) async {
      tester.view.physicalSize = const Size(1920, 1040);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EpisodePanel(
              episodes: const ['第1集', '第2集', '第3集'],
              currentIndex: 0,
              onPick: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('正片'), findsNothing, reason: '多集不能被当成电影');
      expect(find.text('第1集'), findsOneWidget);
      expect(find.text('第3集'), findsOneWidget);
    });
  });

  group('详情页选集格：原集名/整理后切换必须真正生效', () {
    const settings = AppSettings();

    String grid(String raw, {required int count, required bool original}) =>
        TitleCleanDisplay.episodeForGrid(
          settings,
          raw,
          index: 0,
          episodeCount: count,
          originalNames: original,
          title: 'Holy Father',
        );

    test('单集电影：整理后显示正片，原集名显示真实文件名（两边不同）', () {
      final cleaned = grid(fileName, count: 1, original: false);
      final original = grid(fileName, count: 1, original: true);

      expect(cleaned, '正片');
      expect(original, fileName,
          reason: '原集名必须露出真实文件名，否则切换按钮失去意义');
      expect(cleaned == original, isFalse, reason: '切换要产生两种不同文案');
    });

    test('多集原集名返回真实源站文案，不再合成同前缀的假集名', () {
      const raw = '[2.65GB]云初令.S01E01.4K.国语中字.mp4';
      final original = grid(raw, count: 5, original: true);
      expect(original, raw,
          reason: '原集名必须是源站真实文案；合成「片名 S01E序号」会让各集前缀全同、'
              '在窄 chip 里截断成一模一样的串');

      final cleaned = grid('第1集 1080p', count: 12, original: false);
      expect(cleaned, isNot('正片'), reason: '多集不能被当成电影');
      expect(cleaned, isNot(fileName));
    });

    test('chip 显示可辨认短集号：原集名取源站写法，整理后走规范写法', () {
      const settings = AppSettings();
      String badge(String raw, {required bool original}) =>
          TitleCleanDisplay.episodeBadge(
            settings,
            raw,
            index: 0,
            episodeCount: 5,
            originalNames: original,
          );

      const raw = '[2.65GB]云初令.S01E01.4K.国语中字.mp4';
      expect(badge(raw, original: true), 'S01E01');
      expect(badge(raw, original: false), 'S01E01');

      // 源站用中文集号时，原集名保留原写法，整理后归一成规范集号。
      const cn = '云初令 第3集 4K';
      expect(badge(cn, original: true), '第3集');
      expect(badge(cn, original: false), '第3集');

      // 无集号的网盘文件按序号兜底，不能露出整串文件名。
      expect(badge('[2.65GB]云初令.完整版.mp4', original: false), '第1集');
      expect(badge('[2.65GB]云初令.完整版.mp4', original: true), '第1集');

      // 单集电影两种状态也不同：原片 vs 正片。
      expect(
        TitleCleanDisplay.episodeBadge(
          settings, fileName,
          index: 0, episodeCount: 1, originalNames: true,
        ),
        '原片',
      );
      expect(
        TitleCleanDisplay.episodeBadge(
          settings, fileName,
          index: 0, episodeCount: 1, originalNames: false,
        ),
        '正片',
      );
    });

    test('零集返回原样（不显示正片，交给空态处理）', () {
      expect(grid(fileName, count: 0, original: false), fileName);
    });
  });
}
