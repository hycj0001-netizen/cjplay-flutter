import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/models/player_button_layout.dart';
import 'package:lai_cui_ba/ui/widgets/player_bar.dart';

/// 底栏是原版对齐里最容易悄悄长东西的地方：每加一个功能都想在条上放个按钮。
/// 这几条钉住原版截图里的那一排图标，以及右键进度条的片头片尾入口。
Widget _wrap(Widget child, {TextScaler? textScaler}) => MaterialApp(
  builder: textScaler == null
      ? null
      : (context, inner) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: inner!,
        ),
  home: Scaffold(
    backgroundColor: Colors.black,
    body: Align(alignment: Alignment.bottomCenter, child: child),
  ),
);

Future<void> _wide(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 1040);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

PlayerBar _bar({
  VoidCallback? onSubtitle,
  VoidCallback? onScreenshot,
  VoidCallback? onAspect,
  VoidCallback? onPicture,
  VoidCallback? onSkipPanel,
  VoidCallback? onBack10,
  VoidCallback? onForward10,
  VoidCallback? onNext,
  VoidCallback? onPrev,
  VoidCallback? onEpisodes,
  VoidCallback? onFullScreen,
  VoidCallback? onMiniWindow,
  ValueChanged<double>? onVolumeChanged,
  ValueChanged<double>? onRateChanged,
  double volume = 80,
  double rate = 1.0,
  int episodeCount = 3,
  bool hasTracks = false,
  bool iconMode = false,
  bool live = false,
  double bottomInset = 0,
  Duration? position,
  Duration? duration,
  PlayerButtonLayout? layout,
}) => PlayerBar(
  bottomInset: bottomInset,
  playing: true,
  position: position ?? const Duration(minutes: 2, seconds: 25),
  duration: duration ?? const Duration(minutes: 49),
  live: live,
  rate: rate,
  onRateChanged: onRateChanged,
  visible: true,
  onTogglePlay: () {},
  onSeekStart: () {},
  onSeekEnd: () {},
  onSeekChanged: (_) {},
  onSubtitle: onSubtitle ?? () {},
  subtitleOpen: false,
  onDanmaku: () {},
  danmakuOn: false,
  danmakuAsking: false,
  onAspect: onAspect ?? () {},
  aspectOpen: false,
  onPicture: onPicture ?? () {},
  pictureOpen: false,
  onInfo: () {},
  infoOpen: false,
  onEpisodes: onEpisodes ?? () {},
  episodesOpen: false,
  episodeCount: episodeCount,
  hasTracks: hasTracks,
  onSkipPanel: onSkipPanel ?? () {},
  onPrev: onPrev,
  onBack10: onBack10,
  onForward10: onForward10,
  onNext: onNext,
  iconMode: iconMode,
  volume: volume,
  onVolumeChanged: onVolumeChanged,
  onFullScreen: onFullScreen ?? () {},
  onMiniWindow: onMiniWindow ?? () {},
  onScreenshot: onScreenshot ?? () {},
  layout: layout ?? PlayerButtonLayout.defaults,
);

void main() {
  testWidgets('底栏文字模式保留原版那一排功能名', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(_wrap(_bar()));

    for (final label in [
      '倍速',
      '字幕',
      '比例',
      '画面',
      '信息',
      '投屏',
      '选集',
      '画中画',
      '全屏',
    ]) {
      expect(find.text(label), findsOneWidget, reason: '缺了「$label」');
    }
    // 截图默认收在「不显示」里，不在默认底栏出现。
    expect(find.text('截图'), findsNothing);
    expect(find.text('轨道'), findsNothing);
    // 弹幕开关已从底栏拿掉，横屏长时长下不再挤掉别的按钮。
    expect(find.text('弹幕'), findsNothing);
    expect(find.byKey(const ValueKey('player-danmaku')), findsNothing);
    // 缓冲转圈已移除：它在部分源上播放全程都转，还挤掉右侧滚动栏的图标。
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('02:25 / 49:00'), findsOneWidget);
  });

  testWidgets('底栏按钮默认顺序不随样式切换改变', (tester) async {
    await _wide(tester);
    const order = [
      'player-rate',
      'player-subtitle',
      'player-aspect',
      'player-picture',
      'player-info',
      'player-cast',
      'player-episodes',
      'player-mini-window',
      'player-volume',
      'player-fullscreen',
    ];
    for (final iconMode in [false, true]) {
      await tester.pumpWidget(_wrap(_bar(iconMode: iconMode)));
      var lastLeft = double.negativeInfinity;
      for (final key in order) {
        final left = tester.getRect(find.byKey(ValueKey(key))).left;
        expect(left, greaterThan(lastLeft), reason: '$key 顺序被改动了');
        lastLeft = left;
      }
    }
  });

  testWidgets('手机上字幕键完整可见，不会被转圈挤出可视区', (tester) async {
    // 测试字体（Ahem）每字占一个全角，三段时间槽比真机宽不少，用 500 宽
    // 的手机视口才能稳定模拟真机 393 宽下字幕键直显的空间。
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _wrap(
        _bar(
          iconMode: true,
          position: const Duration(minutes: 35, seconds: 40),
          duration: const Duration(hours: 1, minutes: 52, seconds: 10),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    final subtitle = tester.getRect(find.byKey(const ValueKey('player-subtitle')));
    expect(subtitle.right, lessThanOrEqualTo(500),
        reason: '字幕键不能跑到屏幕外');
    expect(subtitle.left, greaterThanOrEqualTo(0),
        reason: '字幕键不能被裁到屏幕左边');
  });

  testWidgets('手机竖屏两段时长不按三段预留，字幕键不被裁切', (tester) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _wrap(
        _bar(
          iconMode: true,
          position: const Duration(minutes: 2, seconds: 25),
          duration: const Duration(minutes: 49),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 不再有横向滚动裁切：直显按钮完整落在屏幕内，放不下的收进「更多」。
    expect(find.byType(SingleChildScrollView), findsNothing);
    final subtitle = tester.getRect(
      find.byKey(const ValueKey('player-subtitle')),
    );
    expect(
      subtitle.left,
      greaterThanOrEqualTo(0),
      reason: '两段时长不该再按三段预留时间槽，字幕键不能被遮住',
    );
    expect(subtitle.right, lessThanOrEqualTo(500));
    expect(find.text('02:25 / 49:00'), findsOneWidget);

    final shortSlot = tester.getSize(
      find
          .ancestor(
            of: find.text('02:25 / 49:00'),
            matching: find.byType(SizedBox),
          )
          .first,
    );

    // 电影的三段时长仍切回完整槽位，避免文本被裁；槽位比两段时长宽。
    await tester.pumpWidget(
      _wrap(
        _bar(
          iconMode: true,
          position: const Duration(minutes: 31),
          duration: const Duration(hours: 1, minutes: 31),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('31:00 / 1:31:00'), findsOneWidget);
    final longSlot = tester.getSize(
      find
          .ancestor(
            of: find.text('31:00 / 1:31:00'),
            matching: find.byType(SizedBox),
          )
          .first,
    );
    expect(longSlot.width, greaterThan(shortSlot.width));
  });

  testWidgets('时间槽按真实字体样式与系统缩放测量，放大字号后也不折行', (tester) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _wrap(
        _bar(
          iconMode: true,
          position: const Duration(minutes: 10, seconds: 33),
          duration: const Duration(minutes: 45, seconds: 28),
        ),
        textScaler: const TextScaler.linear(1.4),
      ),
    );
    await tester.pumpAndSettle();

    final clock = find.text('10:33 / 45:28');
    expect(clock, findsOneWidget);
    // 兜底禁止折行：外层 SizedBox 的槽宽必须来自带缩放的测量，而不是写死模板。
    final text = tester.widget<Text>(clock);
    expect(text.maxLines, 1);
    expect(text.softWrap, isFalse);
    final paragraph = tester.renderObject<RenderParagraph>(clock);
    expect(paragraph.didExceedMaxLines, isFalse, reason: '时间槽过窄，文本被裁切');
    // 实际高度必须等于单行高度；折成两行时会翻倍。
    const sample = '10:33 / 45:28';
    final painter = TextPainter(
      text: TextSpan(text: sample, style: text.style),
      textDirection: TextDirection.ltr,
      textScaler: const TextScaler.linear(1.4),
    )..layout();
    final oneLine = painter.height;
    painter.dispose();
    expect(
      tester.getSize(clock).height,
      closeTo(oneLine, 0.5),
      reason: '时间被折成多行：槽位没有按真实渲染样式与缩放测量',
    );
  });

  testWidgets('时长从 00 加载成 01:31:00 后，按钮栏位置纹丝不动', (tester) async {
    await _wide(tester);
    // 时长未加载（全零）与加载完（带时分秒）两帧，右边第一个按钮的横坐标必须一致。
    await tester.pumpWidget(
      _wrap(_bar(iconMode: true, duration: Duration.zero)),
    );
    final before = tester.getRect(find.byKey(const ValueKey('player-subtitle')));

    await tester.pumpWidget(
      _wrap(
        _bar(
          iconMode: true,
          position: const Duration(minutes: 31),
          duration: const Duration(hours: 1, minutes: 31),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final after = tester.getRect(find.byKey(const ValueKey('player-subtitle')));

    expect(after.left, closeTo(before.left, 0.5));
    // 格式按内容自适应：电影三段、剧集两段，但都坐在同一个固定宽度槽里。
    expect(find.text('31:00 / 1:31:00'), findsOneWidget);
    expect(find.text('02:25 / 00:00'), findsNothing);
  });

  testWidgets('剧集只摆两段 mm:ss，不硬凑三段小时位', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(_wrap(_bar()));
    expect(find.text('02:25 / 49:00'), findsOneWidget);
    expect(find.text('00:02:25 / 00:49:00'), findsNothing);
  });

  testWidgets('原版没有的「片头」不在底栏上', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(_wrap(_bar()));
    expect(find.textContaining('片头'), findsNothing);
  });

  testWidgets('图标模式带音量键、画中画和全屏', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(_wrap(_bar(iconMode: true)));

    for (final label in [
      '倍速',
      '字幕',
      '比例',
      '画面',
      '信息',
      '投屏',
      '选集',
      '画中画',
      '截图',
      '全屏',
    ]) {
      expect(find.text(label), findsNothing, reason: '图标模式不该再写「$label」');
    }
    // 截图默认收在「不显示」里，不在默认底栏出现。
    expect(find.byIcon(Icons.photo_camera), findsNothing);
    for (final icon in [
      Icons.speed,
      Icons.closed_caption,
      Icons.aspect_ratio,
      Icons.tune,
      Icons.info_outline,
      Icons.cast,
      Icons.format_list_bulleted,
      Icons.picture_in_picture_alt,
      Icons.fullscreen,
      Icons.volume_up,
    ]) {
      expect(find.byIcon(icon), findsOneWidget, reason: '缺了图标 $icon');
    }
    // 弹幕气泡图标已从底栏移除（横屏时长变长会挤掉其它按钮）。
    expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
    // 只剩进度条；音量滑杆改为点音量键后弹出。
    expect(find.byType(Slider), findsOneWidget);
  });

  testWidgets('字幕 / 比例 / 画面 是三个独立出口', (tester) async {
    await _wide(tester);
    var subtitle = 0;
    var aspect = 0;
    var picture = 0;
    await tester.pumpWidget(
      _wrap(
        _bar(
          onSubtitle: () => subtitle++,
          onAspect: () => aspect++,
          onPicture: () => picture++,
        ),
      ),
    );

    await tester.tap(find.text('字幕'));
    expect(subtitle, 1);
    expect(aspect, 0);
    expect(picture, 0);

    await tester.tap(find.text('比例'));
    expect(aspect, 1);
    expect(picture, 0);

    await tester.tap(find.text('画面'));
    expect(picture, 1);
  });

  testWidgets('截图按钮默认隐藏，拖回底栏后可点', (tester) async {
    await _wide(tester);
    var shot = 0;
    await tester.pumpWidget(_wrap(_bar(onScreenshot: () => shot++)));
    // 默认布局里截图在不显示，底栏不出现。
    expect(find.byKey(const ValueKey('player-screenshot')), findsNothing);
    expect(find.text('截图'), findsNothing);

    final layout = PlayerButtonLayout.defaults.move(
      'shot',
      group: 'bottom',
      targetId: 'mini',
      after: true,
    );
    await tester.pumpWidget(_wrap(_bar(layout: layout, onScreenshot: () => shot++)));
    await tester.tap(find.byKey(const ValueKey('player-screenshot')));
    expect(shot, 1);
  });

  testWidgets('音量控件随布局移动和隐藏', (tester) async {
    await _wide(tester);
    final moved = PlayerButtonLayout.defaults.move(
      'volume',
      group: 'bottom',
      targetId: 'rate',
    );
    await tester.pumpWidget(_wrap(_bar(iconMode: true, layout: moved)));
    final volume = find.byKey(const ValueKey('player-volume'));
    expect(volume, findsOneWidget);
    expect(
      tester.getRect(volume).left,
      lessThan(tester.getRect(find.byKey(const ValueKey('player-rate'))).left),
    );

    final hidden = PlayerButtonLayout.defaults.move('volume', group: 'hidden');
    await tester.pumpWidget(_wrap(_bar(iconMode: true, layout: hidden)));
    expect(find.byKey(const ValueKey('player-volume')), findsNothing);
    expect(find.byIcon(Icons.volume_up), findsNothing);
    // 只剩进度条那一根滑杆。
    expect(find.byType(Slider), findsOneWidget);
  });

  testWidgets('竖屏收起音量控件，选集收进「更多」菜单后仍完整可点', (tester) async {
    await _phone(tester);
    var episodes = 0;
    await tester.pumpWidget(
      _wrap(
        _bar(
          iconMode: true,
          onEpisodes: () => episodes++,
          onBack10: () {},
          onForward10: () {},
          onNext: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 音量图标和滑杆都不在竖屏底栏：手机用纵滑手势/物理键调音量。
    expect(find.byIcon(Icons.volume_up), findsNothing);
    expect(find.byIcon(Icons.volume_off), findsNothing);
    // 只剩进度条那一根滑杆。
    expect(find.byType(Slider), findsOneWidget);

    // 放得下就直显，放不下就整项进「更多」；无论哪种都完整可点，不会露残片。
    final direct = find.byKey(const ValueKey('player-episodes'));
    if (direct.evaluate().isNotEmpty) {
      final rect = tester.getRect(direct);
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(screen.width));
      await tester.tap(direct);
    } else {
      await tester.tap(find.byKey(const ValueKey('player-more')));
      await tester.pumpAndSettle();
      final inMenu = find.byKey(const ValueKey('player-more-episodes'));
      expect(inMenu, findsOneWidget);
      await tester.tap(inMenu);
      await tester.pumpAndSettle();
    }
    expect(episodes, 1);
  });

  testWidgets('右键进度条打开本剧片头片尾', (tester) async {
    await _wide(tester);
    var opened = 0;
    await tester.pumpWidget(_wrap(_bar(onSkipPanel: () => opened++)));

    await tester.tap(find.byType(Slider).first, buttons: kSecondaryButton);
    expect(opened, 1);
  });

  testWidgets('只有一集时不摆「选集」', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(_wrap(_bar(episodeCount: 1)));
    expect(find.text('选集'), findsNothing);
  });

  testWidgets('只有一集但可切线路时，仍从「选集」进切换线路', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(
      _wrap(_bar(episodeCount: 1, hasTracks: true)),
    );
    expect(find.byKey(const ValueKey('player-episodes')), findsOneWidget);
  });

  testWidgets('直播不摆可拖进度条和 ±10 秒，时间位写「直播中」', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(
      _wrap(
        _bar(
          live: true,
          onBack10: () {},
          onForward10: () {},
        ),
      ),
    );

    // 只剩音量滑杆；进度条（max=1）不能再出现。
    expect(find.byWidgetPredicate((w) => w is Slider && w.max == 1.0), findsNothing);
    expect(find.text('02:25 / 49:00'), findsNothing);
    expect(find.text('直播中'), findsOneWidget);
    expect(find.byIcon(Icons.replay_10), findsNothing);
    expect(find.byIcon(Icons.forward_10), findsNothing);
  });

  testWidgets('竖屏底部安全区：底栏整条让开系统导航栏', (tester) async {
    // 用户反馈：竖屏时进度条和按钮行缩进了系统导航栏底下。底栏只让 12 的
    // 边距，而播放页是没有 SafeArea 的全屏路由，导航栏会浮在画面上。
    await _phone(tester);

    Future<Rect> clockAt(double inset) async {
      await tester.pumpWidget(_wrap(_bar(bottomInset: inset)));
      return tester.getRect(find.text('02:25 / 49:00'));
    }

    final withoutInset = await clockAt(0);
    final withInset = await clockAt(48);
    // 整条（含时间）上移的量必须正好等于导航栏高度，多一点会莫名悬空。
    expect(withoutInset.bottom - withInset.bottom, 48);
    expect(withInset.bottom, lessThan(852 - 48));
  });

  testWidgets('底栏跟随按钮布局：重排顺序并隐藏按钮，音量键仍在', (tester) async {
    await _wide(tester);
    final layout = PlayerButtonLayout.normalized(
      top: const [
        'kernel',
        'decoder',
        'intro',
        'skip',
        'outro',
        'comments',
        'diagnose',
      ],
      bottom: const ['subtitle', 'rate', 'episodes', 'cast'],
      hidden: const ['aspect', 'picture', 'info', 'mini', 'shot', 'fullscreen'],
    );
    await tester.pumpWidget(
      _wrap(_bar(iconMode: false, layout: layout)),
    );

    double leftOf(String key) =>
        tester.getRect(find.byKey(ValueKey(key))).left;
    expect(leftOf('player-subtitle'), lessThan(leftOf('player-rate')));
    expect(leftOf('player-rate'), lessThan(leftOf('player-episodes')));
    expect(leftOf('player-episodes'), lessThan(leftOf('player-cast')));
    for (final key in [
      'player-aspect',
      'player-picture',
      'player-info',
      'player-mini-window',
      'player-screenshot',
      'player-fullscreen',
    ]) {
      expect(find.byKey(ValueKey(key)), findsNothing, reason: '$key 已隐藏');
    }
    expect(find.text('比例'), findsNothing);
    expect(find.text('全屏'), findsNothing);
    // 只剩进度条：全屏隐藏了，音量键（点击弹滑杆）也不会跟着消失。
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byKey(const ValueKey('player-volume')), findsOneWidget);
  });

  testWidgets('桌面端间距统一为 8：播放控制、功能键与音量两侧同值', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(
      _wrap(
        _bar(
          iconMode: true,
          onPrev: () {},
          onBack10: () {},
          onForward10: () {},
          onNext: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    Rect r(String key) => tester.getRect(find.byKey(ValueKey(key)));
    double gapBetween(Rect a, Rect b) => b.left - a.right;

    // 左控制组：时间与播放键、圆键之间统一 8。
    final clock = tester.getRect(find.text('02:25 / 49:00'));
    expect(gapBetween(clock, r('player-prev')), closeTo(8, 0.01));
    expect(gapBetween(r('player-prev'), r('player-back-10')), closeTo(8, 0.01));
    expect(
      gapBetween(r('player-back-10'), r('player-play-pause')),
      closeTo(8, 0.01),
    );
    expect(
      gapBetween(r('player-play-pause'), r('player-forward-10')),
      closeTo(8, 0.01),
    );
    expect(
      gapBetween(r('player-forward-10'), r('player-next')),
      closeTo(8, 0.01),
    );

    // 右侧功能键之间同样 8。
    const rail = [
      'player-rate',
      'player-subtitle',
      'player-aspect',
      'player-picture',
      'player-info',
      'player-cast',
      'player-episodes',
      'player-mini-window',
      'player-volume',
      'player-fullscreen',
    ];
    for (var i = 1; i < rail.length; i++) {
      expect(
        gapBetween(r(rail[i - 1]), r(rail[i])),
        closeTo(8, 0.01),
        reason: '${rail[i - 1]} → ${rail[i]} 间距不是 8',
      );
    }
    // 音量键收成与普通功能键一样的 30×30 图标键（点击才弹出滑杆）。
    final volume = r('player-volume');
    expect(volume.width, closeTo(30, 0.01));
    expect(volume.height, closeTo(30, 0.01));
    // 底栏不再常驻音量滑杆，只剩进度条那一根。
    expect(find.byType(Slider), findsOneWidget);
    // 桌面够宽，不需要「更多」。
    expect(find.byKey(const ValueKey('player-more')), findsNothing);
  });

  testWidgets('点击音量键在键正上方弹出竖向滑杆，拖动调音量且不关闭', (tester) async {
    await _wide(tester);
    final values = <double>[];
    await tester.pumpWidget(
      _wrap(_bar(iconMode: true, volume: 80, onVolumeChanged: values.add)),
    );
    await tester.pumpAndSettle();

    Rect r(String key) => tester.getRect(find.byKey(ValueKey(key)));
    // 音量键与相邻全屏键同尺寸、同间距，占位完全一致。
    expect(r('player-volume').size, r('player-fullscreen').size);
    expect(
      r('player-fullscreen').left - r('player-volume').right,
      closeTo(8, 0.01),
    );
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byKey(const ValueKey('player-volume-popup')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('player-volume')));
    await tester.pumpAndSettle();
    // 竖向浮层：32×100 深色窄条，贴键上方居中，顶部显示当前数值。
    final popup = r('player-volume-popup');
    final volume = r('player-volume');
    expect(popup.width, closeTo(32, 0.01));
    expect(popup.height, closeTo(100, 0.01));
    expect(popup.bottom, lessThanOrEqualTo(volume.top));
    expect(popup.center.dx, closeTo(volume.center.dx, 0.01));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('player-volume-value'))).data,
      '80',
    );

    final popupSlider = find.byKey(const ValueKey('player-volume-slider'));
    expect(popupSlider, findsOneWidget);
    // 竖向滑杆向上拖，音量变大，顶部数值同步。
    await tester.drag(popupSlider, const Offset(0, -24));
    await tester.pumpAndSettle();
    expect(values, isNotEmpty);
    expect(values.last, greaterThan(80));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('player-volume-value'))).data,
      values.last.round().toString(),
    );
    // 拖完浮层仍开着，方便继续微调。
    expect(find.byKey(const ValueKey('player-volume-popup')), findsOneWidget);

    // 点浮层外部收起。
    await tester.tapAt(const Offset(40, 40));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player-volume-popup')), findsNothing);
  });

  testWidgets('点击倍速键在键正上方弹出竖向档位列表，点选即生效并收起', (tester) async {
    await _wide(tester);
    final picked = <double>[];
    await tester.pumpWidget(
      _wrap(_bar(iconMode: true, rate: 1.0, onRateChanged: picked.add)),
    );
    await tester.pumpAndSettle();

    Rect r(String key) => tester.getRect(find.byKey(ValueKey(key)));
    expect(find.byKey(const ValueKey('player-rate-popup')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('player-rate')));
    await tester.pumpAndSettle();

    // 竖向浮层：56×216 深色窄条，贴倍速键上方居中。
    final popup = r('player-rate-popup');
    final button = r('player-rate');
    expect(popup.width, closeTo(56, 0.01));
    expect(popup.height, closeTo(216, 0.01));
    expect(popup.bottom, lessThanOrEqualTo(button.top));
    expect(popup.center.dx, closeTo(button.center.dx, 0.01));

    // 从上到下 2.0x → 0.5x；当前档位 1.0x 蓝色，其余白色。
    const labels = ['2.0x', '1.5x', '1.25x', '1.0x', '0.75x', '0.5x'];
    final tops = <double>[];
    for (final label in labels) {
      final text = tester.widget<Text>(find.text(label));
      tops.add(tester.getTopLeft(find.text(label)).dy);
      expect(
        text.style?.color,
        label == '1.0x' ? const Color(0xFF00AEEC) : Colors.white,
        reason: '$label 的颜色不对',
      );
    }
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i], greaterThan(tops[i - 1]), reason: '档位应从高到低排列');
    }

    await tester.tap(find.text('1.5x'));
    await tester.pumpAndSettle();
    expect(picked, [1.5]);
    expect(find.byKey(const ValueKey('player-rate-popup')), findsNothing);

    // 再点键打开，点外部收起。
    await tester.tap(find.byKey(const ValueKey('player-rate')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player-rate-popup')), findsOneWidget);
    await tester.tapAt(const Offset(40, 40));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player-rate-popup')), findsNothing);
  });

  testWidgets('倍速浮层高亮离当前倍速最近的档位', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(
      _wrap(_bar(iconMode: true, rate: 1.5, onRateChanged: (_) {})),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('player-rate')));
    await tester.pumpAndSettle();

    Color? colorOf(String label) =>
        tester.widget<Text>(find.text(label)).style?.color;
    expect(colorOf('1.5x'), const Color(0xFF00AEEC));
    expect(colorOf('1.0x'), Colors.white);
  });

  testWidgets('倍速收进「更多」时仍可直接点选档位', (tester) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final picked = <double>[];
    final layout = PlayerButtonLayout.defaults.move(
      'rate',
      group: 'bottom',
      targetId: 'fullscreen',
      after: true,
    );
    await tester.pumpWidget(
      _wrap(
        _bar(
          iconMode: true,
          layout: layout,
          rate: 1.0,
          onRateChanged: picked.add,
          onEpisodes: () {},
          position: const Duration(minutes: 35, seconds: 40),
          duration: const Duration(hours: 1, minutes: 52, seconds: 10),
          onPrev: () {},
          onBack10: () {},
          onForward10: () {},
          onNext: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player-rate')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('player-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('player-more-rate-2.0x')));
    await tester.pumpAndSettle();
    expect(picked, [2.0]);
  });

  testWidgets('手机端间距统一为 4，放不下的按钮整项收进「更多」菜单', (tester) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var fullscreen = 0;
    await tester.pumpWidget(
      _wrap(
        _bar(
          iconMode: true,
          position: const Duration(minutes: 35, seconds: 40),
          duration: const Duration(hours: 1, minutes: 52, seconds: 10),
          onEpisodes: () {},
          onFullScreen: () => fullscreen++,
          onBack10: () {},
          onForward10: () {},
          onNext: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    Rect r(String key) => tester.getRect(find.byKey(ValueKey(key)));
    double gapBetween(Rect a, Rect b) => b.left - a.right;

    // 播放控制键之间统一 4。
    expect(
      gapBetween(r('player-back-10'), r('player-play-pause')),
      closeTo(4, 0.01),
    );
    expect(gapBetween(r('player-play-pause'), r('player-forward-10')), closeTo(4, 0.01));
    expect(gapBetween(r('player-forward-10'), r('player-next')), closeTo(4, 0.01));
    // 右侧直显按钮之间同样 4，且都完整落在屏幕内。
    expect(r('player-rate').right, lessThanOrEqualTo(500));
    expect(gapBetween(r('player-rate'), r('player-subtitle')), closeTo(4, 0.01));
    final more = r('player-more');
    expect(more.right, lessThanOrEqualTo(500));
    // 全屏放不下，整项收进「更多」；点菜单项仍能正常触发。
    expect(find.byKey(const ValueKey('player-fullscreen')), findsNothing);
    expect(find.byKey(const ValueKey('player-more-fullscreen')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('player-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player-more-fullscreen')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('player-more-fullscreen')));
    await tester.pumpAndSettle();
    expect(fullscreen, 1);
  });

  testWidgets('窄桌面时音量滑杆收进「更多」，菜单里可直接拖动调节', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final values = <double>[];
    await tester.pumpWidget(
      _wrap(
        _bar(
          iconMode: true,
          onPrev: () {},
          onBack10: () {},
          onForward10: () {},
          onNext: () {},
          volume: 80,
          onVolumeChanged: (v) => values.add(v),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('player-volume')), findsNothing);
    expect(find.byKey(const ValueKey('player-fullscreen')), findsNothing);
    expect(find.byKey(const ValueKey('player-more')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('player-more')));
    await tester.pumpAndSettle();
    expect(find.text('音量'), findsOneWidget);
    expect(find.byKey(const ValueKey('player-more-fullscreen')), findsOneWidget);

    final menuSlider = find.byType(Slider).last;
    await tester.drag(menuSlider, const Offset(-30, 0));
    await tester.pumpAndSettle();
    expect(values, isNotEmpty);
    expect(values.last, lessThan(80));
    // 拖完菜单仍开着，方便继续调。
    expect(find.text('音量'), findsOneWidget);
  });
}
