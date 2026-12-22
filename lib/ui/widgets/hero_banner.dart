import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/detail_nav.dart';
import '../../core/nav.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import 'poster_art.dart';
import 'remote_focusable.dart';
import 'score_badge.dart';
import 'shell_bottom_nav.dart';

/// Full-bleed hero carousel.
///
/// Height is adaptive, not fixed: the original resolves to
/// `min(contentWidth * 0.37, windowHeight * 0.54)`, which is 561px at
/// 1920x1040 and 430px at 1400x900. A fixed height makes the whole page read
/// wrong once the window is maximised.
class HeroBanner extends StatefulWidget {
  const HeroBanner({
    super.key,
    required this.items,
    this.adaptiveColor = false,
  });

  final List<MediaItem> items;

  /// 1.1.9「自适应颜色」开关：开启时轮播指示点跟随当前封面主色，关闭时用
  /// 固定强调色。默认关闭，与原版截图里的开关状态一致。
  final bool adaptiveColor;

  @override
  State<HeroBanner> createState() => _HeroBannerState();
}

class _HeroBannerState extends State<HeroBanner> {
  int _index = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startAutoPlay();
  }

  /// The item list is rebuilt on every hot reload / feed refresh and can
  /// shrink between frames. `_index` lives in the State and survives that
  /// rebuild, so it may point past the new list — clamp at the point of use
  /// rather than assume the two stay in sync.
  int get _safeIndex {
    final length = widget.items.length;
    if (length == 0) return 0;
    return _index < 0 ? 0 : (_index >= length ? length - 1 : _index);
  }

  void _startAutoPlay() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 7), (_) {
      if (!mounted || widget.items.isEmpty) return;
      setState(() => _index = (_safeIndex + 1) % widget.items.length);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _goTo(int i) {
    setState(() => _index = i);
    _startAutoPlay();
  }

  /// Swipe advances the carousel the same way the dots do. Only the phone
  /// banner installs this; the desktop hero is click/dot driven like the
  /// original. Threshold is deliberately low so a short thumb flick works.
  void _onHorizontalDragEnd(DragEndDetails details) {
    if (widget.items.length < 2) return;
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 120) return;
    // Drag left (negative velocity) shows the next item, like a gallery.
    final step = velocity < 0 ? 1 : -1;
    _goTo((_safeIndex + step + widget.items.length) % widget.items.length);
  }

  @override
  Widget build(BuildContext context) {
    final index = _safeIndex;
    final item = widget.items[index];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (shellUsesBottomNav(constraints.maxWidth)) {
          return _phoneHero(context, item, index, constraints.maxWidth);
        }
        final height = _heroHeight(constraints.maxWidth, context);

        return SizedBox(
          height: height,
          width: double.infinity,
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: ColoredBox(
                    color: const Color(0xFF14131A),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 700),
                      layoutBuilder: (current, previous) => Stack(
                        fit: StackFit.expand,
                        children: [...previous, if (current != null) current],
                      ),
                      child: KeyedSubtree(
                        key: ValueKey(item.id),
                        child: ImageFiltered(
                          // Fitted against the running app over a 600x220 patch
                          // of backdrop: a plain cover fit anchored centre,
                          // blurred at sigma 40 (residual 6.6/255 against 20 for
                          // the stretched wash this used to draw).
                          imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                          child: PosterArt(
                            seed: item.posterSeed,
                            image: item.image,
                            alignment: Alignment.center,
                            // The backdrop is a colour wash behind the
                            // headline, not a stand-in cover.
                            plain: false,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // Directional scrim, recovered by dividing the backdrop's
                // luminance out of the original: alpha runs 255 at the left
                // edge to 0 at the right one, essentially linear (193 measured
                // at t=0.28, 111 at 0.56, 66 at 0.74).
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [Color(0xFF000000), Color(0x00000000)],
                    ),
                  ),
                ),
                // Melt into the white page at the bottom edge.
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x00FFFFFF),
                        Color(0x00FFFFFF),
                        Color(0x80FFFFFF),
                        Color(0xFFFFFFFF),
                      ],
                      // The original only reaches pure white 9px lower than a
                      // 0.96 end stop did: 613 against our 604.
                      stops: [0.0, 0.56, 0.79, 0.974],
                    ),
                  ),
                ),
                Positioned(
                  // Measured at 1920x1040: poster top sits 29 below the hero
                  // top and spans 0.822 of its height (336x469 at 571).
                  top: 29,
                  right: 65,
                  height: height * 0.822,
                  child: _HeroPoster(item: item, height: height * 0.822),
                ),
                Positioned(
                  left: 40,
                  top: 0,
                  bottom: 0,
                  right: 420,
                  // Measured: the copy block sits ~12px above the hero centre.
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 46),
                      child: _HeroCopy(item: item),
                    ),
                  ),
                ),
                Positioned(
                  left: 42,
                  right: 42,
                  bottom: 25,
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < widget.items.length; i++)
                          _Dot(
                            active: i == index,
                            onTap: () => _goTo(i),
                            activeColor: widget.adaptiveColor
                                ? PosterPalette.of(item.posterSeed).accent
                                : null,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// On a phone the desktop hero leaves the copy off-screen (`right: 420`)
  /// and shows a lone poster in a wide dark band. Keep the same carousel, but
  /// lay it out as a real banner: cover on the left, title/actions on the
  /// right, dots at the bottom.
  Widget _phoneHero(
    BuildContext context,
    MediaItem item,
    int index,
    double width,
  ) {
    final height = (width * 0.42).clamp(154.0, 190.0);
    final posterHeight = height - 30;
    return SizedBox(
      height: height,
      width: double.infinity,
      // A horizontal flick switches slides just like tapping a dot. translucent
      // keeps the play/detail buttons tappable — GestureDetector only claims
      // the drag, not the tap.
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: _onHorizontalDragEnd,
        child: ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 32, sigmaY: 32),
                  child: PosterArt(
                    seed: item.posterSeed,
                    image: item.image,
                    alignment: Alignment.center,
                    plain: false,
                  ),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0xE6000000), Color(0x66000000)],
                  ),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00FFFFFF), Color(0xFFFFFFFF)],
                    stops: [0.72, 1.0],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: posterHeight * 0.71,
                      height: posterHeight,
                      child: _HeroPoster(item: item, height: posterHeight),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: serifStyle(19, height: 1.2).copyWith(
                              color: Colors.white,
                              shadows: const [
                                Shadow(
                                  color: Color(0x99000000),
                                  blurRadius: 6,
                                ),
                              ],
                            ),
                          ),
                          if (item.score != null || item.tag != null) ...[
                            const SizedBox(height: 7),
                            // Row + mainAxisSize.min: a Wrap hands its children
                            // the full available width, and _MetaTag's centred
                            // Container stretched 「正片」 across the entire
                            // copy column on a phone (44px on desktop).
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (item.score != null)
                                  ScoreBadge(score: item.score!),
                                if (item.tag != null)
                                  _MetaTag(label: item.tag!),
                              ],
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _PillButton(
                                icon: Icons.play_arrow_rounded,
                                label: '播放',
                                filled: true,
                                onTap: () =>
                                    LcbPlayScope.playOf(context, item),
                              ),
                              const SizedBox(width: 8),
                              _PillButton(
                                icon: Icons.info_outline_rounded,
                                label: '详情',
                                filled: false,
                                onTap: () =>
                                    LcbDetailScope.openOf(context, item),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 4,
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < widget.items.length; i++)
                        _Dot(
                          active: i == index,
                          onTap: () => _goTo(i),
                          activeColor: widget.adaptiveColor
                              ? PosterPalette.of(item.posterSeed).accent
                              : null,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double _heroHeight(double contentWidth, BuildContext context) {
    final byWidth = contentWidth * LcbMetrics.heroWidthFactor;
    final byHeight =
        MediaQuery.sizeOf(context).height * LcbMetrics.heroHeightFactor;
    return byWidth < byHeight ? byWidth : byHeight;
  }
}

class _HeroPoster extends StatelessWidget {
  const _HeroPoster({required this.item, required this.height});

  final MediaItem item;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      // Measured at 1920x1040: 327x460, i.e. 0.583 x 0.82 of the hero height.
      width: height * 0.71,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(LcbRadius.panel),
        boxShadow: const [
          BoxShadow(
            color: Color(0x59000000),
            blurRadius: 34,
            offset: Offset(0, 14),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: PosterArt(
        seed: item.posterSeed,
        image: item.image,
        title: item.title,
        // 直播台标和影视海报形态不同：横条台标用 cover 会被裁切放大，
        // contain 完整居中才和原版一致。
        fit: item.live == true ? BoxFit.contain : BoxFit.cover,
        alignment: item.live == true ? Alignment.center : Alignment.topCenter,
        // The cached artwork already carries its own title lock-up, so the
        // overlay is only needed for the generated stand-in.
        showTitle: item.image == null,
        titleSize: 22,
      ),
    );
  }
}

class _HeroCopy extends StatelessWidget {
  const _HeroCopy({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: serifStyle(42, height: 1.1).copyWith(
            color: Colors.white,
            shadows: const [
              Shadow(
                color: Color(0x4D000000),
                blurRadius: 18,
                offset: Offset(0, 3),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (item.score != null) ScoreBadge(score: item.score!),
            if (item.tag != null) _MetaTag(label: item.tag!),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            _PillButton(
              icon: Icons.play_arrow_rounded,
              label: '播放',
              filled: true,
              // 首页的封面本来只带海报上的那点信息，播放在 shell 里解析完整
              // 记录后再开播；这里不再是个按不动的按钮。
              onTap: () => LcbPlayScope.playOf(context, item),
            ),
            const SizedBox(width: 12),
            _PillButton(
              icon: Icons.info_outline_rounded,
              label: '详情',
              filled: false,
              onTap: () => LcbDetailScope.openOf(context, item),
            ),
          ],
        ),
      ],
    );
  }
}

class _MetaTag extends StatelessWidget {
  const _MetaTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    // Measured 44x26, #202123 fill with white copy — not the light pill the
    // settings pages use.
    return Container(
      height: 26,
      margin: const EdgeInsets.only(left: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF212526),
        borderRadius: BorderRadius.circular(LcbRadius.chip),
        border: Border.all(color: const Color(0xFF5F6262)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: LcbType.caption,
          fontWeight: FontWeight.w400,
          color: Colors.white,
          height: 1.2,
        ),
      ),
    );
  }
}

class _PillButton extends StatefulWidget {
  const _PillButton({
    required this.icon,
    required this.label,
    required this.filled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool filled;
  final VoidCallback onTap;

  @override
  State<_PillButton> createState() => _PillButtonState();
}

class _PillButtonState extends State<_PillButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    // Sampled from the original: the solid pill is #9186C2 (the same dimmed
    // accent the sidebar uses), the secondary one is a hairline outline over
    // the artwork, not a white plate.
    final filled = widget.filled;
    final bg = filled
        ? (_hover ? LcbColors.primary : LcbColors.primaryDim)
        : (_hover ? const Color(0x26FFFFFF) : Colors.transparent);
    const fg = Colors.white;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: RemoteGestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 26),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(LcbRadius.control),
            border: filled
                ? null
                : Border.all(color: const Color(0x59FFFFFF), width: 1),
            boxShadow: filled
                ? [
                    BoxShadow(
                      color: LcbColors.primaryDim.withValues(alpha: 0.25),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 20, color: fg),
              const SizedBox(width: 9),
              Text(
                widget.label,
                style: const TextStyle(
                  fontSize: LcbType.bodyLarge,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({
    required this.active,
    required this.onTap,
    this.activeColor,
  });

  final bool active;
  final VoidCallback onTap;

  /// 自适应颜色开启时由封面主色覆盖，关闭时用固定强调色。
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    return RemoteGestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: active ? 18 : 6,
          height: 6,
          decoration: BoxDecoration(
            color: active
                ? (activeColor ?? LcbColors.primary)
                : const Color(0xFFA2A2AC),
            borderRadius: LcbRadius.pill(6),
          ),
        ),
      ),
    );
  }
}
