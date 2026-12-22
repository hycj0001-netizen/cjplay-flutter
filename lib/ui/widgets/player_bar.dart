import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/player/volume_step.dart' show maxVolume;
import 'glass_surface.dart';
import 'rate_panel.dart'
    show formatRateOption, kPlaybackRateStops, playbackRateStopIndex;
import 'shell_bottom_nav.dart';
import 'remote_focusable.dart';

// TODO(layout-debug): 临时调试边框——量清底栏每个控件与间距实际占宽后移除，
// 定完布局方案应连同下面几个 _bar* 调用一起删掉。
// 颜色图例：
//   绿 = 播放时间槽位（含预留空白）
//   白 = 左侧控制组（时间 + 播放控制键）与音量控件
//   青 = 圆形播放控制键热区
//   黄 = 间距 / 间隙
//   橙 = 右侧功能按钮热区（含「更多」）
//   紫 = 右侧按钮栏区域
//   蓝 = 进度条行
bool _debugBarBounds = false;
const Color _debugGapColor = Color(0x99FFEB3B);

Widget _barBounds(Widget child, Color color) {
  if (!_debugBarBounds) return child;
  return DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(border: Border.all(color: color, width: 1)),
    child: child,
  );
}

Widget _barGap(double width) {
  if (!_debugBarBounds || width <= 0) return SizedBox(width: width);
  return Container(
    width: width,
    height: 18,
    decoration: BoxDecoration(
      color: _debugGapColor,
      border: Border.all(color: _debugGapColor, width: 0.5),
    ),
  );
}

/// 底栏统一间距：桌面 8、手机紧凑 4。左播放控制组、右侧功能键与音量控件
/// 两侧都用同一个值，不再按位置各写各的（原先混用 2、4、6、10、14）。
double _barSpacing(bool phone) => phone ? 4 : 8;

/// 右侧按钮栏溢出时末尾固定的「更多」键的文案。
const String _moreLabel = '更多';

/// 播放页底部那条悬浮控制条，完全照用户给的原版全屏截图排：
///
/// * 一根细进度条在上，紫色已播 + 白色滑块；
/// * 下一行左边是 `01:41 / 48:25` 加 上一集 / 快退10 / 播放暂停 / 快进10 / 下一集；
/// * 右边是一排操作按钮：倍速 / 字幕 / 比例 / 画面 / 信息 / 投屏 / 选集 /
///   画中画 / 截图 / 音量 / 全屏，按「播放页按钮样式」显示文字或图标；顺序、
///   显隐与音量位置都由「播放页按钮布局」决定（截图默认收在不显示里）。
///   位置不够时放不下的收进末尾「更多」菜单，不再横向滚动裁出半截按钮。
///
/// 整条底栏使用统一间距（桌面 8 / 手机 4）；音量图标装进 30×30 盒，留白与
/// 其他功能键一致。
///
/// 原版没有「轨道」按钮，也没有片头胶囊；轨道并进了选集抽屉，片头只在右键进度条里。
/// 弹幕开关也已从底栏拿掉：横屏时长显示到 `01:31:00` 这种带时分秒的长串后，
/// 多一个按钮就会把右侧按钮挤出可视区；弹幕仍由设置页配置、播放页渲染。
/// 缓冲转圈同样不画：media_kit 的 buffering 事件在部分源上播放全程都报 true，
/// 一圈转个不停还把右侧按钮栏里的字幕键挤出可视区。播放/暂停键与进度条已经
/// 是足够的播放态反馈，诊断面板仍会记录原始 buffering 值。不要再加回来。
/// 竖屏按「只留常用」收起：上一集、投屏、比例、画面、信息、音量不显示；桌面端保持原版一排。
class PlayerBar extends StatelessWidget {
  const PlayerBar({
    super.key,
    required this.playing,
    required this.position,
    required this.duration,
    this.live = false,
    this.onRateChanged,
    required this.rate,
    required this.visible,
    required this.onTogglePlay,
    required this.onSeekStart,
    required this.onSeekEnd,
    required this.onSeekChanged,
    required this.onSubtitle,
    required this.subtitleOpen,
    required this.onDanmaku,
    required this.danmakuOn,
    required this.danmakuAsking,
    required this.onAspect,
    required this.aspectOpen,
    required this.onPicture,
    required this.pictureOpen,
    required this.onInfo,
    required this.infoOpen,
    required this.onEpisodes,
    required this.episodesOpen,
    required this.episodeCount,
    required this.onSkipPanel,
    this.onNext,
    this.onPrev,
    this.onBack10,
    this.onForward10,
    this.onCast,
    this.casting = false,
    this.onMiniWindow,
    this.onFullScreen,
    this.onScreenshot,
    this.miniWindow = false,
    this.fullScreen = false,
    this.volume = 100,
    this.onVolumeChanged,
    this.iconMode = false,
    this.layout = PlayerButtonLayout.defaults,
    this.hasTracks = false,
    this.bottomInset = 0,
  });

  final bool playing;
  final Duration position;
  final Duration duration;

  /// 直播没有时间轴：进度条不可拖，时间位显示「直播中」，±10 秒按钮收起。
  final bool live;
  final double rate;

  /// 倍速浮层里点选档位时回调；播放页据此改倍速并提示。
  final ValueChanged<double>? onRateChanged;
  final bool visible;
  final VoidCallback onTogglePlay;
  final VoidCallback onSeekStart;
  final VoidCallback onSeekEnd;
  final ValueChanged<double> onSeekChanged;

  final VoidCallback onSubtitle;
  final bool subtitleOpen;
  final VoidCallback onDanmaku;
  final bool danmakuOn;
  final bool danmakuAsking;

  final VoidCallback onAspect;
  final bool aspectOpen;
  final VoidCallback onPicture;
  final bool pictureOpen;
  final VoidCallback onInfo;
  final bool infoOpen;
  final VoidCallback onEpisodes;
  final bool episodesOpen;
  final int episodeCount;

  /// 这条流有没有可切的线路 / 画质 / 音轨。轨道区放在选集抽屉里，所以只有
  /// 一集（甚至没有剧集）时也要靠「选集」按钮把它带出来，不能和选集一起藏掉。
  final bool hasTracks;

  /// 右键（或长按）进度条打开本剧片头片尾；原版底栏没有这个按钮。
  final VoidCallback onSkipPanel;

  final VoidCallback? onNext;
  final VoidCallback? onPrev;
  final VoidCallback? onBack10;
  final VoidCallback? onForward10;
  final VoidCallback? onCast;
  final bool casting;
  final VoidCallback? onMiniWindow;
  final VoidCallback? onFullScreen;

  /// 截图：不再放进画面面板，改为底栏里可自定义的按钮。
  final VoidCallback? onScreenshot;
  final bool miniWindow;
  final bool fullScreen;

  /// 音量滑杆：原版底栏确实有，滚轮调音量的做法只是我们早先的误判。
  final double volume;
  final ValueChanged<double>? onVolumeChanged;

  /// player_buttons 设置：原版截图是图标，所以默认应走图标；文字只是可选项。
  final bool iconMode;

  /// 播放页按钮布局：底栏按钮的顺序与显隐（`layout.bottom`）。
  final PlayerButtonLayout layout;

  /// 系统导航栏压在画面上的高度（`MediaQuery.viewPadding.bottom`）。
  ///
  /// 播放页是独立全屏路由，没有 SafeArea 兜底；Android 默认 edgeToEdge，竖屏
  /// 时系统导航栏就浮在画面最下面，原来只留 12 的边距，进度条和那一排按钮正好
  /// 缩进导航栏底下（用户反馈：竖屏底栏被导航栏遮挡）。沉浸全屏时这个值自然
  /// 是 0，横屏不会多出一截空白。
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final totalMs = duration.inMilliseconds;
    final value = totalMs <= 0
        ? 0.0
        : (position.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final glass = StoreScope.maybeOf(context)?.settings.liquidGlass ?? false;
    final viewWidth = MediaQuery.sizeOf(context).width;
    final phone = shellUsesBottomNav(viewWidth);
    final gap = _barSpacing(phone);
    final timeStyle = TextStyle(
      fontSize: phone ? 10.5 : 11.5,
      color: const Color(0xFFDDDDDD),
    );
    // 测量时间槽必须用 Text 真正渲染时的样式：Text 会合并 DefaultTextStyle
    // （主题字体，桌面端是 Microsoft YaHei UI），并受系统字体缩放影响。
    // 只拿裸 TextStyle 去 TextPainter 量到的是回退字体的宽度，真机字更宽时
    // 两段模板槽位就装不下 `10:33 / 45:28`，时间会折成两行。
    final clockStyle = DefaultTextStyle.of(context).style.merge(timeStyle);
    final textScaler = MediaQuery.textScalerOf(context);
    // 固定时间槽位：时长从 00:00:00 加载成 01:31:00 时宽度不变，右侧按钮栏不抖。
    // 手机竖屏底栏窄，两段时长（剧集）不再按三段模板预留，省下的横向空间留给
    // 右侧按钮；桌面端仍固定按三段预留。
    final needsHours = position.inHours > 0 || duration.inHours > 0;
    final clockSlot = live
        ? Text('直播中', style: timeStyle)
        : SizedBox(
            width: _timeSlotWidth(
              clockStyle,
              textScaler: textScaler,
              withHours: !phone || needsHours,
            ),
            child: Text(
              '${_fmt(position)} / ${_fmt(duration)}',
              style: clockStyle,
              // 槽宽已按真实样式算好；这里再兜底禁止折行，万一另一种字体略宽，
              // 宁可裁掉 1px 也不能把底栏撑成两行。
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.clip,
            ),
          );
    final clockGroup = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (live)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                color: Color(0xFF4CAF50),
                shape: BoxShape.circle,
              ),
            ),
          ),
        _barBounds(clockSlot, const Color(0xFF00E676)),
      ],
    );
    // 直播的"进度"只是实时流滑动窗口，mpv 报的 duration 会随分片滚动、
    // position 会回到零；让它显示成可拖的时间条只会让人以为播到头又重播。
    // 这里留一根静态细线，不接 seek。
    final Widget progress = live
        ? Center(
            child: Container(
              height: 3,
              decoration: BoxDecoration(
                color: const Color(0x66FFFFFF),
                borderRadius: BorderRadius.circular(LcbRadius.hairline),
              ),
            ),
          )
        : Tooltip(
            message: '右键设置本剧片头片尾',
            waitDuration: const Duration(milliseconds: 800),
            child: GestureDetector(
              onSecondaryTap: onSkipPanel,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5,
                  ),
                  overlayShape: SliderComponentShape.noOverlay,
                  activeTrackColor: LcbColors.primary,
                  inactiveTrackColor: const Color(0x66FFFFFF),
                  thumbColor: Colors.white,
                ),
                child: Slider(
                  value: value,
                  onChangeStart: totalMs <= 0 ? null : (_) => onSeekStart(),
                  onChanged: totalMs <= 0 ? null : onSeekChanged,
                  onChangeEnd: totalMs <= 0 ? null : (_) => onSeekEnd(),
                ),
              ),
            ),
          );

    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 180),
      child: IgnorePointer(
        ignoring: !visible,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: LcbGlassSurface(
            enabled: glass,
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(LcbRadius.panel),
            child: Container(
              margin: EdgeInsets.fromLTRB(
                phone ? 12 : 20,
                0,
                phone ? 12 : 20,
                (phone ? 12 : 20) + bottomInset,
              ),
              padding: EdgeInsets.fromLTRB(phone ? 12 : 18, 8, phone ? 12 : 18, 10),
              // Desktop keeps the original 80%-of-window bar. A phone has no
              // room for a 480px minimum, so let it use the full safe width.
              constraints: BoxConstraints(
                minWidth: phone ? 0 : 480,
                maxWidth: phone
                    ? viewWidth - 24
                    : math.min(viewWidth * 0.8, 1600),
              ),
              decoration: BoxDecoration(
                color: glass
                    ? const Color(0x991A1A20)
                    : const Color(0xCC1A1A20),
                borderRadius: BorderRadius.circular(LcbRadius.panel),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 22,
                    child: _barBounds(progress, const Color(0xFF40A9FF)),
                  ),
                  const SizedBox(height: 3),
                  _barBounds(
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _barBounds(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              clockGroup,
                              _barGap(gap),
                              // 竖屏用「选集」面板回到上一集，底栏不再并排塞两个切集键。
                              if (onPrev != null && !phone) ...[
                                _RoundButton(
                                  key: const ValueKey('player-prev'),
                                  icon: Icons.skip_previous,
                                  onTap: onPrev,
                                  compact: phone,
                                ),
                                _barGap(gap),
                              ],
                              if (!live) ...[
                                _RoundButton(
                                  key: const ValueKey('player-back-10'),
                                  icon: Icons.replay_10,
                                  onTap: onBack10,
                                  compact: phone,
                                ),
                                _barGap(gap),
                              ],
                              _RoundButton(
                                key: const ValueKey('player-play-pause'),
                                icon: playing ? Icons.pause : Icons.play_arrow,
                                onTap: onTogglePlay,
                                compact: phone,
                              ),
                              if (!live) ...[
                                _barGap(gap),
                                _RoundButton(
                                  key: const ValueKey('player-forward-10'),
                                  icon: Icons.forward_10,
                                  onTap: onForward10,
                                  compact: phone,
                                ),
                              ],
                              if (onNext != null) ...[
                                _barGap(gap),
                                _RoundButton(
                                  key: const ValueKey('player-next'),
                                  icon: Icons.skip_next,
                                  onTap: onNext,
                                  compact: phone,
                                ),
                              ],
                            ],
                          ),
                          const Color(0xCCFFFFFF),
                        ),
                        _barGap(gap),
                        Expanded(child: _barRail(context, phone)),
                      ],
                    ),
                    const Color(0x66FFFFFF),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 底栏右侧功能区：按可用宽度完整摆放按钮，放不下的收进末尾的「更多」
  /// 菜单。原先的横向滚动在窄屏会把最左边那枚键裁成残片；改成按完整按钮
  /// 分配宽度后，按钮再多也只是菜单多几行，不会再出现半截图标。
  Widget _barRail(BuildContext context, bool phone) {
    final gap = _barSpacing(phone);
    return LayoutBuilder(
      builder: (context, constraints) {
        final entries = _barEntries(phone);
        final widths = [
          for (final entry in entries) _entryWidth(context, entry),
        ];
        final moreWidth = _faceWidth(context, _moreLabel, active: false);
        final available = constraints.maxWidth;
        var total = 0.0;
        for (var i = 0; i < widths.length; i++) {
          total += widths[i] + (i > 0 ? gap : 0);
        }
        if (total <= available + 0.01) {
          return _barBounds(
            Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                for (var i = 0; i < entries.length; i++) ...[
                  if (i > 0) _barGap(gap),
                  _buildBarEntry(context, entries[i]),
                ],
              ],
            ),
            const Color(0xFFB388FF),
          );
        }
        // 先给末尾的「更多」留出位置，再从前往后放进宽度够用的完整按钮。
        var visible = 0;
        var shown = 0.0;
        for (var i = 0; i < entries.length; i++) {
          final candidate = shown + (visible > 0 ? gap : 0) + widths[i];
          if (candidate + gap + moreWidth > available + 0.01) break;
          visible = i + 1;
          shown = candidate;
        }
        return _barBounds(
          Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              for (var i = 0; i < visible; i++) ...[
                if (i > 0) _barGap(gap),
                _buildBarEntry(context, entries[i]),
              ],
              if (visible > 0) _barGap(gap),
              _MoreButton(
                key: const ValueKey('player-more'),
                iconMode: iconMode,
                overflow: entries.sublist(visible),
                volume: volume,
                onVolumeChanged: onVolumeChanged,
                rate: rate,
                onRateChanged: onRateChanged,
              ),
            ],
          ),
          const Color(0xFFB388FF),
        );
      },
    );
  }

  /// 底栏右侧按钮按「播放页按钮布局」渲染：顺序与显隐都来自 `layout.bottom`，
  /// 音量控件也在其中，可随布局移动或隐藏。手机竖屏仍沿用原有收敛规则（比例/
  /// 画面/信息/投屏/音量收起，选集仅在多集时出现）；布局里没有的按钮不再凭空出现。
  List<_BarEntry> _barEntries(bool phone) {
    final entries = <_BarEntry>[];
    for (final id in layout.bottom) {
      final entry = _entryFor(id, phone);
      if (entry != null) entries.add(entry);
    }
    return entries;
  }

  _BarEntry? _entryFor(String id, bool phone) {
    switch (id) {
      case 'rate':
        return _BarEntry(
          id: id,
          label: '倍速',
          icon: Icons.speed,
          active: rate != 1.0,
          onTap: () {},
          isRate: true,
        );
      case 'subtitle':
        return _BarEntry(
          id: id,
          label: '字幕',
          icon: Icons.closed_caption,
          active: subtitleOpen,
          onTap: onSubtitle,
        );
      case 'aspect':
        if (phone) return null;
        return _BarEntry(
          id: id,
          label: '比例',
          icon: Icons.aspect_ratio,
          active: aspectOpen,
          onTap: onAspect,
        );
      case 'picture':
        if (phone) return null;
        return _BarEntry(
          id: id,
          label: '画面',
          icon: Icons.tune,
          active: pictureOpen,
          onTap: onPicture,
        );
      case 'info':
        if (phone) return null;
        return _BarEntry(
          id: id,
          label: '信息',
          icon: Icons.info_outline,
          active: infoOpen,
          onTap: onInfo,
        );
      case 'cast':
        if (phone) return null;
        return _BarEntry(
          id: id,
          label: '投屏',
          icon: Icons.cast,
          active: casting,
          onTap: onCast ?? () {},
        );
      case 'episodes':
        if (episodeCount <= 1 && !hasTracks) return null;
        return _BarEntry(
          id: id,
          label: '选集',
          icon: Icons.format_list_bulleted,
          active: episodesOpen,
          onTap: onEpisodes,
        );
      case 'mini':
        final mini = onMiniWindow;
        if (mini == null) return null;
        return _BarEntry(
          id: id,
          label: '画中画',
          icon: Icons.picture_in_picture_alt,
          active: miniWindow,
          onTap: mini,
        );
      case 'shot':
        return _BarEntry(
          id: id,
          label: '截图',
          icon: Icons.photo_camera,
          onTap: onScreenshot ?? () {},
        );
      case 'volume':
        // 音量控件由布局决定位置；手机竖屏继续收起，改用纵滑手势/物理键。
        if (phone) return null;
        return _BarEntry(
          id: id,
          label: '音量',
          icon: volume <= 0 ? Icons.volume_off : Icons.volume_up,
          onTap: () {},
          isVolume: true,
        );
      case 'fullscreen':
        return _BarEntry(
          id: id,
          label: '全屏',
          icon: fullScreen ? Icons.fullscreen_exit : Icons.fullscreen,
          onTap: onFullScreen ?? () {},
        );
      default:
        return null;
    }
  }

  Widget _buildBarEntry(BuildContext context, _BarEntry entry) {
    if (entry.isVolume) {
      return _VolumeButton(
        key: entry.key,
        icon: entry.icon,
        volume: volume,
        onChanged: onVolumeChanged,
      );
    }
    if (entry.isRate) {
      return _RateButton(
        key: entry.key,
        label: entry.label,
        icon: entry.icon,
        active: entry.active,
        iconMode: iconMode,
        rate: rate,
        onChanged: onRateChanged,
      );
    }
    return _BarButton(
      key: entry.key,
      label: entry.label,
      icon: entry.icon,
      active: entry.active,
      onTap: entry.onTap,
      iconMode: iconMode,
    );
  }

  double _entryWidth(BuildContext context, _BarEntry entry) {
    // 音量键收成一个 30×30 的图标键（点击才弹出滑杆），占位与图标模式普通键
    // 一致，不再有比别的按钮宽出一截的常驻滑杆。
    if (entry.isVolume) return 30;
    return _faceWidth(context, entry.label, active: entry.active);
  }

  /// 与 [_BarButtonFace] 实际排版一致的宽度测量：图标模式固定 30；文字模式
  /// 按真实渲染样式（合并 DefaultTextStyle 并带系统字体缩放）量文本再接左右
  /// 内边距，避免测窄后按钮在窄屏被误判为放得下而溢出。
  double _faceWidth(
    BuildContext context,
    String label, {
    required bool active,
  }) {
    if (iconMode) return 30;
    final style = DefaultTextStyle.of(context).style.merge(
      TextStyle(
        fontSize: LcbType.body,
        fontWeight: active ? FontWeight.w600 : FontWeight.w400,
      ),
    );
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    // 与 _BarButtonFace 对齐：minWidth 28、左右各 6 的内边距。
    return math.max(28.0, width.ceilToDouble() + 12);
  }

}

/// 底栏右侧一个功能入口的描述：先收集再按宽度排布，放不下的整项进「更多」。
class _BarEntry {
  const _BarEntry({
    required this.id,
    required this.label,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.isVolume = false,
    this.isRate = false,
  });

  final String id;
  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;
  final bool isVolume;
  final bool isRate;

  Key get key => ValueKey(
    'player-${switch (id) {
      'mini' => 'mini-window',
      'shot' => 'screenshot',
      _ => id,
    }}',
  );
}

/// 右栏溢出时固定在末尾的「更多」键：点开列出放不下的按钮（图标 + 文字），
/// 菜单里仍保留原来的功能入口。
class _MoreButton extends StatelessWidget {
  const _MoreButton({
    super.key,
    required this.iconMode,
    required this.overflow,
    required this.volume,
    required this.onVolumeChanged,
    required this.rate,
    required this.onRateChanged,
  });

  final bool iconMode;
  final List<_BarEntry> overflow;
  final double volume;
  final ValueChanged<double>? onVolumeChanged;
  final double rate;
  final ValueChanged<double>? onRateChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<void>(
      tooltip: _moreLabel,
      padding: EdgeInsets.zero,
      itemBuilder: (context) => [
        for (final entry in overflow)
          if (entry.isVolume)
            _MoreVolumeItem(volume: volume, onChanged: onVolumeChanged)
          else if (entry.isRate)
            _MoreRateItem(rate: rate, onChanged: onRateChanged)
          else
            PopupMenuItem<void>(
              key: ValueKey('player-more-${entry.id}'),
              onTap: entry.onTap,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    entry.icon,
                    size: 18,
                    color: entry.active ? LcbColors.primary : null,
                  ),
                  const SizedBox(width: 12),
                  Text(entry.label),
                ],
              ),
            ),
      ],
      child: _BarButtonFace(
        label: _moreLabel,
        icon: Icons.more_horiz,
        active: false,
        iconMode: iconMode,
      ),
    );
  }
}

/// 底栏倍速键：点击在键正上方弹出竖向倍速列表（2.0x 到 0.5x，当前档蓝色），
/// 点选一档即生效并收起，点外部或再点一次图标收起。样式与音量浮层一致。
class _RateButton extends StatefulWidget {
  const _RateButton({
    super.key,
    required this.label,
    required this.icon,
    required this.active,
    required this.iconMode,
    required this.rate,
    required this.onChanged,
  });

  final String label;
  final IconData icon;
  final bool active;
  final bool iconMode;
  final double rate;
  final ValueChanged<double>? onChanged;

  @override
  State<_RateButton> createState() => _RateButtonState();
}

class _RateButtonState extends State<_RateButton> {
  final OverlayPortalController _portal = OverlayPortalController();
  bool _hover = false;

  void _toggle() {
    if (_portal.isShowing) {
      _portal.hide();
    } else {
      _portal.show();
    }
    setState(() {});
  }

  void _close() {
    if (!_portal.isShowing) return;
    _portal.hide();
    setState(() {});
  }

  void _pick(double value) {
    _close();
    widget.onChanged?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: OverlayPortal.overlayChildLayoutBuilder(
        controller: _portal,
        overlayChildBuilder: _buildPopup,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          child: _BarButtonFace(
            label: widget.label,
            icon: widget.icon,
            active: widget.active || _portal.isShowing,
            iconMode: widget.iconMode,
            hover: _hover || _portal.isShowing,
          ),
        ),
      ),
    );
  }

  Widget _buildPopup(BuildContext context, OverlayChildLayoutInfo info) {
    return _anchoredPopup(
      info: info,
      width: _ratePopupWidth,
      height: kPlaybackRateStops.length * _rateItemHeight,
      onDismiss: _close,
      child: _RatePopup(rate: widget.rate, onPick: _pick),
    );
  }
}

/// 竖向倍速列表：深色圆角窄条，按参考图从上到下排 2.0x → 0.5x，当前档位
/// 用蓝色标出。
class _RatePopup extends StatelessWidget {
  const _RatePopup({required this.rate, required this.onPick});

  final double rate;
  final ValueChanged<double> onPick;

  @override
  Widget build(BuildContext context) {
    final selected = playbackRateStopIndex(rate);
    return Container(
      key: const ValueKey('player-rate-popup'),
      width: _ratePopupWidth,
      height: kPlaybackRateStops.length * _rateItemHeight,
      decoration: BoxDecoration(
        color: _popupBackground,
        borderRadius: BorderRadius.circular(6),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = kPlaybackRateStops.length - 1; i >= 0; i--)
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                key: ValueKey('player-rate-option-${formatRateOption(kPlaybackRateStops[i])}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onPick(kPlaybackRateStops[i]),
                child: SizedBox(
                  height: _rateItemHeight,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          formatRateOption(kPlaybackRateStops[i]),
                          maxLines: 1,
                          style: TextStyle(
                            color: i == selected ? _popupAccent : _rateTextColor,
                            fontSize: 14,
                            fontWeight:
                                i == selected ? FontWeight.w600 : FontWeight.w500,
                            height: 1.0,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 「更多」菜单里的倍速行：把六档固定倍速并排摆出来，点一下立即生效、
/// 菜单保持打开可继续挑；与底栏竖向倍速浮层同一套档位和选中色。
class _MoreRateItem extends PopupMenuItem<void> {
  const _MoreRateItem({required this.rate, required this.onChanged})
    : super(child: const SizedBox.shrink());

  final double rate;
  final ValueChanged<double>? onChanged;

  @override
  PopupMenuItemState<void, _MoreRateItem> createState() =>
      _MoreRateItemState();
}

class _MoreRateItemState extends PopupMenuItemState<void, _MoreRateItem> {
  late double _rate = widget.rate;

  @override
  void handleTap() {}

  @override
  Widget buildChild() {
    final selected = playbackRateStopIndex(_rate);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.speed, size: 18),
        const SizedBox(width: 12),
        const Text('倍速'),
        const SizedBox(width: 12),
        // 固定宽度再换行：窄菜单或大字号下六档不会把菜单撑出屏幕。
        SizedBox(
          width: 180,
          child: Wrap(
            spacing: 4,
            runSpacing: 2,
            children: [
              for (var i = 0; i < kPlaybackRateStops.length; i++)
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    key: ValueKey(
                      'player-more-rate-${formatRateOption(kPlaybackRateStops[i])}',
                    ),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      setState(() => _rate = kPlaybackRateStops[i]);
                      widget.onChanged?.call(kPlaybackRateStops[i]);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Text(
                        formatRateOption(kPlaybackRateStops[i]),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: i == selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: i == selected
                              ? _popupAccent
                              : const Color(0xDEFFFFFF),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

}

/// 「更多」菜单里的音量行：内嵌滑杆，拖动时菜单保持打开。
class _MoreVolumeItem extends PopupMenuItem<void> {
  const _MoreVolumeItem({
    required this.volume,
    required this.onChanged,
  }) : super(child: const SizedBox.shrink());

  final double volume;
  final ValueChanged<double>? onChanged;

  @override
  PopupMenuItemState<void, _MoreVolumeItem> createState() =>
      _MoreVolumeItemState();
}

class _MoreVolumeItemState extends PopupMenuItemState<void, _MoreVolumeItem> {
  late double _value = widget.volume;

  // 拖动滑杆时不要把菜单关掉。
  @override
  void handleTap() {}

  @override
  Widget buildChild() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(_value <= 0 ? Icons.volume_off : Icons.volume_up, size: 18),
        const SizedBox(width: 12),
        const Text('音量'),
        const SizedBox(width: 12),
        SizedBox(
          width: 140,
          height: 22,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
              overlayShape: SliderComponentShape.noOverlay,
              activeTrackColor: LcbColors.primary,
              inactiveTrackColor: const Color(0x55FFFFFF),
              thumbColor: Colors.white,
            ),
            child: Slider(
              value: _value.clamp(0, maxVolume).toDouble(),
              min: 0,
              max: maxVolume,
              onChanged: (v) {
                setState(() => _value = v);
                widget.onChanged?.call(v);
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// 时间照内容自适应：剧集没有小时段就是两段 `mm:ss`，电影才摆三段 `h:mm:ss`。
/// 格式本身会随时长变化，但外层 [_timeSlotWidth] 预留了固定槽位，所以变化不会
/// 推动右侧按钮栏。
String _fmt(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) return '$h:$mm:$ss';
  return '$mm:$ss';
}

/// 时间槽位预留固定宽度：桌面按最宽的 `00:00:00 / 00:00:00`（电影三段 + 占位
/// 零）预留，无论内容从两段跳到三段还是加载出真实时长，按钮横坐标都不动；
/// 手机竖屏在 [withHours] 为 false 时只按 `00:00 / 00:00` 预留，避免两段时长
/// 的剧集白占一截横向空间把右侧按钮挤出可视区。
///
/// [style] 必须是合并过 DefaultTextStyle 后的完整样式，[textScaler] 要与真实
/// 渲染一致；宽度向上取整再加 1px 亚像素余量，保证真实文本不会比槽位宽一丝。
double _timeSlotWidth(
  TextStyle style, {
  required TextScaler textScaler,
  bool withHours = true,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: withHours ? '00:00:00 / 00:00:00' : '00:00 / 00:00',
      style: style,
    ),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width.ceilToDouble() + 1;
}

class _RoundButton extends StatefulWidget {
  const _RoundButton({
    super.key,
    required this.icon,
    this.onTap,
    this.compact = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final bool compact;

  @override
  State<_RoundButton> createState() => _RoundButtonState();
}

class _RoundButtonState extends State<_RoundButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return _barBounds(
      MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: ClickGestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: widget.compact ? 28 : 32,
            height: widget.compact ? 28 : 32,
            decoration: BoxDecoration(
              color: _hover ? const Color(0x33FFFFFF) : Colors.transparent,
              shape: BoxShape.circle,
            ),
            child: Icon(
              widget.icon,
              size: widget.compact ? 18 : 20,
              color: Colors.white,
            ),
          ),
        ),
      ),
      const Color(0xFF40C4FF),
    );
  }
}

/// 功能键的视觉壳：图标 18 + 左右各 6 内边距（高 30、最小宽 28）；文字模式
/// 同样用这套内边距。普通按钮与「更多」键共用，保证外观一致。
class _BarButtonFace extends StatelessWidget {
  const _BarButtonFace({
    required this.label,
    required this.icon,
    required this.active,
    required this.iconMode,
    this.hover = false,
  });

  final String label;
  final IconData icon;
  final bool active;
  final bool iconMode;
  final bool hover;

  @override
  Widget build(BuildContext context) {
    final color = active ? LcbColors.primary : Colors.white;
    return _barBounds(
      Container(
        height: 30,
        constraints: const BoxConstraints(minWidth: 28),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: hover ? const Color(0x1AFFFFFF) : Colors.transparent,
          borderRadius: BorderRadius.circular(LcbRadius.sm),
        ),
        child: iconMode
            ? Icon(icon, size: 18, color: color)
            : Text(
                label,
                style: TextStyle(
                  fontSize: LcbType.body,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: color,
                ),
              ),
      ),
      const Color(0xFFFFAB40),
    );
  }
}

class _BarButton extends StatefulWidget {
  const _BarButton({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    required this.icon,
    this.iconMode = false,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final IconData icon;
  final bool iconMode;

  @override
  State<_BarButton> createState() => _BarButtonState();
}

class _BarButtonState extends State<_BarButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: ClickGestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: _BarButtonFace(
          label: widget.label,
          icon: widget.icon,
          active: widget.active,
          iconMode: widget.iconMode,
          hover: _hover,
        ),
      ),
    );
  }
}

/// 底栏竖向浮层（音量 / 倍速）与所贴按钮之间的间隔。
const double _popupGap = 6;
const Color _popupAccent = Color(0xFF00AEEC);

/// 竖向音量浮层的尺寸：窄竖条、圆角；紧贴音量键上方居中弹出。
const double _volumePopupWidth = 32;
const double _volumePopupHeight = 100;

/// 竖向倍速浮层的尺寸：六档固定倍速竖排，每档一行；与音量浮层同样圆角、
/// 同样贴在倍速键正上方居中弹出。文字与选中色也沿用音量浮层那套深色底 + 蓝。
const double _ratePopupWidth = 56;
const double _rateItemHeight = 36;
const Color _popupBackground = Color(0xFF121212);
const Color _rateTextColor = Color(0xFFFFFFFF);

/// 把一个竖向浮层贴到触发键正上方居中；顶部放不下时翻到键下方，左右夹在
/// 屏幕内。铺满整屏的透明层负责点外部收起。
Widget _anchoredPopup({
  required OverlayChildLayoutInfo info,
  required double width,
  required double height,
  required VoidCallback onDismiss,
  required Widget child,
}) {
  final anchor = MatrixUtils.transformPoint(
    info.childPaintTransform,
    Offset(info.childSize.width / 2, 0),
  );
  final maxLeft = math.max(0.0, info.overlaySize.width - width);
  final left = (anchor.dx - width / 2).clamp(0.0, maxLeft);
  final above = anchor.dy - height - _popupGap;
  return Positioned.fill(
    child: Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: onDismiss,
          ),
        ),
        Positioned(
          left: left,
          top: above >= 0
              ? above
              : anchor.dy + info.childSize.height + _popupGap,
          child: child,
        ),
      ],
    ),
  );
}

/// 底栏音量键：占位与其他功能键同为 30×30 的图标键；点击在键正上方弹出竖向
/// 音量浮层（顶部实时数值 + 竖向滑杆），点外部或再点一次图标收起。
class _VolumeButton extends StatefulWidget {
  const _VolumeButton({
    super.key,
    required this.icon,
    required this.volume,
    required this.onChanged,
  });

  final IconData icon;
  final double volume;
  final ValueChanged<double>? onChanged;

  @override
  State<_VolumeButton> createState() => _VolumeButtonState();
}

class _VolumeButtonState extends State<_VolumeButton> {
  final OverlayPortalController _portal = OverlayPortalController();
  bool _hover = false;

  void _toggle() {
    if (_portal.isShowing) {
      _portal.hide();
    } else {
      _portal.show();
    }
    setState(() {});
  }

  void _close() {
    if (!_portal.isShowing) return;
    _portal.hide();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: OverlayPortal.overlayChildLayoutBuilder(
        controller: _portal,
        overlayChildBuilder: _buildPopup,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          child: _BarButtonFace(
            label: '音量',
            icon: widget.icon,
            active: false,
            iconMode: true,
            hover: _hover || _portal.isShowing,
          ),
        ),
      ),
    );
  }

  Widget _buildPopup(BuildContext context, OverlayChildLayoutInfo info) {
    return _anchoredPopup(
      info: info,
      width: _volumePopupWidth,
      height: _volumePopupHeight,
      onDismiss: _close,
      child: _VolumePopup(volume: widget.volume, onChanged: widget.onChanged),
    );
  }
}

/// 竖向音量浮层：深色圆角窄条，顶部显示当前数值，下方是竖向滑杆（上大下小，
/// 已选轨道与滑块为蓝色，未选轨道为浅色）。
class _VolumePopup extends StatefulWidget {
  const _VolumePopup({required this.volume, required this.onChanged});

  final double volume;
  final ValueChanged<double>? onChanged;

  @override
  State<_VolumePopup> createState() => _VolumePopupState();
}

class _VolumePopupState extends State<_VolumePopup> {
  late double _value = widget.volume;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('player-volume-popup'),
      width: _volumePopupWidth,
      height: _volumePopupHeight,
      padding: const EdgeInsets.only(top: 6, bottom: 7),
      decoration: BoxDecoration(
        color: _popupBackground,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        children: [
          // 三位数（100/150）与放大字号都不许撑破 32 宽的窄条，超宽时等比缩小。
          SizedBox(
            width: double.infinity,
            height: 12,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _value.round().toString(),
                  key: const ValueKey('player-volume-value'),
                  maxLines: 1,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    height: 1.0,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 9),
          SizedBox(
            width: 20,
            height: 64,
            child: RotatedBox(
              quarterTurns: 3,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                  overlayShape: SliderComponentShape.noOverlay,
                  activeTrackColor: _popupAccent,
                  inactiveTrackColor: const Color(0xFFE7E7E7),
                  thumbColor: _popupAccent,
                ),
                child: Slider(
                  key: const ValueKey('player-volume-slider'),
                  value: _value.clamp(0, maxVolume).toDouble(),
                  min: 0,
                  max: maxVolume,
                  onChanged: (v) {
                    setState(() => _value = v);
                    widget.onChanged?.call(v);
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
