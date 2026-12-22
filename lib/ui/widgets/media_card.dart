import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import 'l10n_text.dart';
import 'media_badges.dart';
import 'poster_art.dart';
import 'remote_focusable.dart';
import 'shell_bottom_nav.dart';

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.onMore,
    this.moreLabel = '查看全部',
  });

  final String title;
  final VoidCallback? onMore;
  final String moreLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // Measured ink height 18-19px for both 继续观看 and 电影, and the 电影
        // run is 35x18 — a 18px bold 微软雅黑 exactly, not the serif the hero
        // headline uses.
        // A long section name must not push the "查看全部" affordance off a
        // narrow (bottom-nav) layout; keep the row inside its constraints.
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: LcbText.body,
              fontSize: LcbType.heading,
              fontWeight: FontWeight.w700,
              color: LcbColors.text,
              height: 1.15,
            ),
          ),
        ),
        const Spacer(),
        if (onMore != null) _MoreButton(label: moreLabel, onTap: onMore!),
      ],
    );
  }
}

class _MoreButton extends StatefulWidget {
  const _MoreButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  State<_MoreButton> createState() => _MoreButtonState();
}

class _MoreButtonState extends State<_MoreButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: RemoteGestureDetector(
        onTap: widget.onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LText(
              widget.label,
              style: TextStyle(
                fontSize: LcbType.body,
                color: _hover ? LcbColors.primary : LcbColors.textSecondary,
              ),
            ),
            const SizedBox(width: 3),
            Icon(
              CupertinoIcons.chevron_forward,
              size: 15,
              color: _hover ? LcbColors.primary : LcbColors.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

/// 16:9 still used by "continue watching" rows.
///
/// Width is adaptive: the original resolves to
/// `min(contentWidth / 3.5, 360)`, giving 360 at 1680 and 331 at 1160.
class LandscapeCard extends StatefulWidget {
  const LandscapeCard({
    super.key,
    required this.item,
    required this.episodeLabel,
    required this.positionLabel,
    required this.width,
    this.progress = 0,
    this.onTap,
  });

  final MediaItem item;
  final String episodeLabel;
  final String positionLabel;
  final double width;
  final double progress;
  final VoidCallback? onTap;

  static double widthFor(double contentWidth) {
    if (shellUsesBottomNav(contentWidth)) {
      return math.min(contentWidth / 1.8, 260);
    }
    return math.min(contentWidth / 3.5, 360);
  }

  @override
  State<LandscapeCard> createState() => _LandscapeCardState();
}

class _LandscapeCardState extends State<LandscapeCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final h = widget.width * 9 / 16;
    return RemoteFocusable(
      onTap: widget.onTap,
      borderRadius: 12,
      debugLabel: 'LcbLandscapeCard',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: ClickGestureDetector(
          onTap: widget.onTap,
          child: SizedBox(
            width: widget.width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Height must track the window immediately: LcbRail's tight
                // SizedBox jumps to the new size, and animating this height made
                // the art taller than its slot mid-resize (yellow/black stripes
                // while dragging). Only the hover shadow is animated.
                SizedBox(
                  height: h,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        LcbRadius.card,
                      ),
                      boxShadow: _hover
                          ? const [
                              BoxShadow(
                                color: Color(0x26000000),
                                blurRadius: 18,
                                offset: Offset(0, 8),
                              ),
                            ]
                          : null,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedScale(
                          duration: const Duration(milliseconds: 220),
                          scale: _hover ? 1.04 : 1.0,
                          child: PosterArt(
                            seed: widget.item.posterSeed,
                            image: widget.item.image,
                            // The 2:3 art covers a 16:9 slot, so 337px of height is
                            // cropped. The original anchors the crop 93px down from
                            // the top (a template match lands at that offset), not at
                            // the centre: Alignment.y = 2 * 93 / 337 - 1.
                            alignment: const Alignment(0, -0.45),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                // The rail reserves exactly 20px for the caption (14 * 1.43 =
                // 20.02). At fractional card widths that 0.02px plus rounding
                // overflows the rail's tight-height SizedBox by ~0.2px. Pin the
                // caption's line box to 20 so it never exceeds its allowance.
                ClipRect(
                  child: SizedBox(
                    height: 20,
                    child: Text(
                      widget.item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: LcbType.title,
                        height: 1.43,
                        fontWeight: FontWeight.w500,
                        color: LcbColors.text,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${widget.episodeLabel} · 看到 ${widget.positionLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: LcbType.caption,
                    height: 1.33,
                    color: LcbColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 2:3 vertical poster used by library rows. Fixed 196x294 with an 18 gutter,
/// which is why eight cards overflow a 1680 content column.
class PosterCard extends StatefulWidget {
  const PosterCard({
    super.key,
    required this.item,
    this.width = LcbMetrics.posterWidth,
    this.onTap,
    this.onMore,
    this.showYear = false,
    this.overlay,
  });

  final MediaItem item;
  final double width;
  final VoidCallback? onTap;
  final ValueChanged<Offset>? onMore;

  /// 叠在海报底部的一层内容（搜索结果用它挂站点标签）。不传就完全不画。
  final Widget? overlay;

  /// 自定义组件区域「视图调整 → 显示年份」：在标题尾部拼出年份，
  /// 不加第二行，避免破坏 rail 预留的 20px 标题槽。
  final bool showYear;

  @override
  State<PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends State<PosterCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final h = widget.width * 3 / 2;
    return RemoteFocusable(
      onTap: widget.onTap,
      borderRadius: 12,
      debugLabel: 'LcbPosterCard',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: ClickGestureDetector(
          onTap: widget.onTap,
          child: SizedBox(
            width: widget.width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Keep height immediate so resizing never runs the art taller
                // than LcbRail's tight slot mid-drag (yellow/black stripes).
                // The hover lift and shadow still animate.
                SizedBox(
                  height: h,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    transform: Matrix4.translationValues(0, _hover ? -3 : 0, 0),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(LcbRadius.card),
                      boxShadow: _hover
                          ? const [
                              BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 20,
                                offset: Offset(0, 10),
                              ),
                            ]
                          : null,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        PosterArt(
                          seed: widget.item.posterSeed,
                          image: widget.item.image,
                        ),
                        // 规格徽章叠在海报角落，识别不到就自动不画。
                        MediaBadgeRow(
                          item: widget.item,
                          settings: StoreScope.of(context).settings,
                        ),
                        if (widget.overlay != null)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: widget.overlay!,
                          ),
                        // Touch screens have no hover, so on a phone the
                        // more button (e.g. 取消收藏 on the favourites grid)
                        // must stay visible; desktop keeps the hover-only
                        // behaviour to match the original.
                        if ((_hover ||
                                shellUsesBottomNav(
                                    MediaQuery.sizeOf(context).width)) &&
                            widget.onMore != null)
                          Positioned(
                            key: const ValueKey('poster-more-button'),
                            right: 6,
                            top: 6,
                            child: ClickGestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (details) =>
                                  widget.onMore?.call(details.globalPosition),
                              child: Container(
                                width: 24,
                                height: 24,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: const Color(0x99000000),
                                  borderRadius: BorderRadius.circular(LcbRadius.card),
                                ),
                                child: const Icon(
                                  CupertinoIcons.ellipsis,
                                  size: 14,
                                  color: Color(0xFFFFFFFF),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                // The rail reserves exactly 20px for the caption (14 * 1.43 =
                // 20.02). At fractional card widths that 0.02px plus rounding
                // overflows the rail's tight-height SizedBox by ~0.2px. Pin the
                // caption's line box to 20 so it never exceeds its allowance.
                ClipRect(
                  child: SizedBox(
                    height: 20,
                    child: Text.rich(
                      TextSpan(
                        style: TextStyle(
                          fontSize: LcbType.title,
                          height: 1.43,
                          fontWeight: FontWeight.w500,
                          color: LcbColors.text,
                        ),
                        children: [
                          TextSpan(text: widget.item.title),
                          if (widget.showYear && widget.item.year != null)
                            TextSpan(
                              text: ' · ${widget.item.year}',
                              style: TextStyle(
                                fontSize: LcbType.caption,
                                fontWeight: FontWeight.w400,
                                color: LcbColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
