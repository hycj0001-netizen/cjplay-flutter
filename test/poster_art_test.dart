import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/ui/widgets/poster_art.dart';

/// 没有封面时画什么。
///
/// 卡片上必须是原版那块中性灰 + 小胶片图标 —— 之前这里画的是按 seed 生成的
/// 彩色渐变，看起来像一张「有设计感的假封面」，与「界面只显示真实数据」相悖。
/// hero 的模糊背景是例外：它是标题背后的色层，不是封面替身。
void main() {
  Widget wrap(Widget child) => MaterialApp(
    home: Scaffold(body: Center(child: SizedBox(width: 196, height: 294, child: child))),
  );

  testWidgets('a missing cover is the neutral card with a film glyph', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const PosterArt()));

    expect(find.byIcon(CupertinoIcons.film), findsOneWidget);
    final box = tester.widget<ColoredBox>(
      find.descendant(
        of: find.byType(PosterArt),
        matching: find.byType(ColoredBox),
      ),
    );
    expect(box.color, LcbColors.searchFill);
  });

  testWidgets('the hero backdrop keeps the colour wash, not the grey card', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const PosterArt(plain: false)));

    expect(find.byIcon(CupertinoIcons.film), findsNothing);
    expect(find.byType(DecoratedBox), findsWidgets);
  });

  // 小虎斑的豆瓣封面是 `图片地址@Referer=...@User-Agent=...`：后半段是原版
  // 请求图片时附带的头，不是 URL 的一部分。整串交给 Image.network 只会 404，
  // 于是每张卡片都退化成灰色胶片占位。
  test('TVBox cover header suffix becomes request headers', () {
    final parsed = splitCoverRequest(
      'https://img2.doubanio.com/view/photo/x.jpg@Referer=https://api.douban.com/'
      '@User-Agent=Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
    );
    expect(parsed.url, 'https://img2.doubanio.com/view/photo/x.jpg');
    expect(parsed.headers['Referer'], 'https://api.douban.com/');
    expect(parsed.headers['User-Agent'], contains('Mozilla/5.0'));
  });

  test('an ordinary cover URL is left alone', () {
    final parsed = splitCoverRequest('https://example.com/poster.jpg');
    expect(parsed.url, 'https://example.com/poster.jpg');
    expect(parsed.headers, isEmpty);
  });

  test('the exact 小虎斑 Douban cover from the emulator cache', () {
    final parsed = splitCoverRequest(
      'https://img9.doubanio.com/view/photo/s_ratio_poster/public/'
      'p2935830446.jpg@Referer=https://api.douban.com/@User-Agent=Mozilla/5.0 '
      '(Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/122.0.0.0 Safari/537.36',
    );
    expect(
      parsed.url,
      'https://img9.doubanio.com/view/photo/s_ratio_poster/public/p2935830446.jpg',
    );
    expect(parsed.headers['Referer'], 'https://api.douban.com/');
    expect(parsed.headers['User-Agent'], contains('Chrome/122.0.0.0'));
  });
}
