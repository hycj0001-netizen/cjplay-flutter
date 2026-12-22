import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/ai/title_clean_display.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/detail_page.dart';

/// 电影的多个版本名（BD国英双语双字 / 原声版）常被源塞进 episodes 当多「集」。
/// 详情页必须像播放页选集面板一样显示真实名字，不能洗成「第1集 / 第2集」；
/// 剧集的集号、直播的线路名都不受影响。
void main() {
  setUp(() => LcbColors.applyTheme());
  tearDown(() => LcbColors.applyTheme());

  group('版本列表判定：只认短、无集号、无文件噪声的多条 label', () {
    test('电影多版本判为版本列表', () {
      expect(
        TitleCleanDisplay.looksLikeVersionList(['BD国英双语双字', '原声版']),
        isTrue,
      );
      expect(
        TitleCleanDisplay.looksLikeVersionList(['国语', '粤语', '原盘']),
        isTrue,
      );
    });

    test('剧集集号不判为版本列表', () {
      expect(TitleCleanDisplay.looksLikeVersionList(['第1集', '第2集']), isFalse);
      expect(TitleCleanDisplay.looksLikeVersionList(['S01E01', 'S01E02']), isFalse);
      expect(TitleCleanDisplay.looksLikeVersionList(['第3集 4K', '第4集 4K']), isFalse);
    });

    test('整部网盘文件名（有扩展名/体积/过长）不判为版本列表', () {
      expect(
        TitleCleanDisplay.looksLikeVersionList([
          '[2.65GB]云初令.完整版.mp4',
          '[2.71GB]云初令.另一版.mkv',
        ]),
        isFalse,
      );
      expect(
        TitleCleanDisplay.looksLikeVersionList(['钟馗伏魔2026完整版1080p国语中字']),
        isFalse,
        reason: '单条或过长都不算版本列表',
      );
    });
  });

  group('中间省略：长名保留首尾、砍中间', () {
    test('按字符数版：短名原样，长名保留首尾', () {
      expect(TitleCleanDisplay.ellipsizeMiddleChars('原声版', 14), '原声版');
      expect(
        TitleCleanDisplay.ellipsizeMiddleChars('[2.65GB]云初令.完整版.mp4', 14),
        '[2.65GB…整版.mp4',
        reason: '头 7 尾 6 + 省略号 = 14 字符',
      );
    });

    test('按像素宽度版：放得下原样，放不下保留首尾含省略号', () {
      const style = TextStyle(fontSize: 12.5);
      const dir = TextDirection.ltr;
      double w(String s) {
        final p = TextPainter(
          text: TextSpan(text: s, style: style),
          maxLines: 1,
          textDirection: dir,
        )..layout();
        final width = p.width;
        p.dispose();
        return width;
      }

      const long = '[2.65GB]云初令.完整版.mp4';
      final full = w(long);
      // 给能放约 10 字符的宽度，长名必须被省略且首尾（体积标记/扩展名）都在。
      final limited = w(long.substring(0, 10));
      final out = TitleCleanDisplay.ellipsizeMiddle(
        long,
        maxWidth: limited,
        style: style,
        direction: dir,
      );
      expect(w(out), lessThanOrEqualTo(limited));
      expect(out, contains('…'));
      expect(out.startsWith('[2.65'), isTrue, reason: '头部要保留');
      expect(out.endsWith('.mp4'), isTrue, reason: '尾部要保留');
      expect(full, greaterThan(limited));

      // 放得下时原样返回。
      expect(
        TitleCleanDisplay.ellipsizeMiddle(
          '原声版',
          maxWidth: w('原声版') + 5,
          style: style,
          direction: dir,
        ),
        '原声版',
      );
    });
  });

  group('选集排版类型判定：电影/剧集/直播三类分开', () {
    test('直播优先判为 live', () {
      expect(
        TitleCleanDisplay.kindOf(['第1集', '第2集'], live: true),
        EpisodeKind.live,
      );
    });

    test('电影：单集正片与多版本都判为 film', () {
      expect(
        TitleCleanDisplay.kindOf(['[2.65GB]完整版.mp4'], live: false),
        EpisodeKind.film,
      );
      expect(
        TitleCleanDisplay.kindOf(['BD国英双语双字', '原声版'], live: false),
        EpisodeKind.film,
      );
    });

    test('剧集判为 series', () {
      expect(
        TitleCleanDisplay.kindOf(['第1集', '第2集', '第3集'], live: false),
        EpisodeKind.series,
      );
    });
  });

  Future<void> pumpDetail(WidgetTester tester, MediaItem item) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          child: DetailPage(item: item),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('电影多版本选集显示真实版本名，不显示第N集', (tester) async {
    await pumpDetail(
      tester,
      const MediaItem(
        id: 'film-versions',
        title: '无敌浩克',
        episodes: ['BD国英双语双字', '原声版'],
      ),
    );

    expect(find.text('BD国英双语双字'), findsWidgets);
    expect(find.text('原声版'), findsWidgets);
    expect(find.text('第1集'), findsNothing);
    expect(find.text('第2集'), findsNothing);
  });

  testWidgets('手机宽度下电影版本名按内容自适应，长名比短名宽不被截断',
      (tester) async {
    // 手机窄屏是旧等宽逻辑触发的场景（旧代码会把每个 chip 钉成 4 等分，
    // 长名被截成「BD国英…」）。这里用窄屏反证电影不受等宽限制。
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          child: const DetailPage(
            item: MediaItem(
              id: 'film-versions-narrow',
              title: '无敌浩克',
              episodes: ['BD国英双语双字', '原声版'],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final longChip = tester.getSize(find.byKey(const ValueKey('episode-chip-0')));
    final shortChip = tester.getSize(find.byKey(const ValueKey('episode-chip-1')));
    expect(
      longChip.width,
      greaterThan(shortChip.width),
      reason: '电影版本名应各按文字宽度自适应，长名不能被等宽截短',
    );
    // 长名 chip 已放开 180px 上限、按整行宽度给足空间，不再是旧等宽槽。
    expect(longChip.height, 44);
  });

  testWidgets('剧集仍按集号显示，不被误判成版本名', (tester) async {
    await pumpDetail(
      tester,
      const MediaItem(
        id: 'series',
        title: '剧集',
        episodes: ['第1集', '第2集', '第3集'],
      ),
    );

    expect(find.text('第1集'), findsOneWidget);
    expect(find.text('第2集'), findsOneWidget);
    expect(find.text('BD国英双语双字'), findsNothing);
  });
}
