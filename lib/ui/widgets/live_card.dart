import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/models.dart';
import 'poster_art.dart';
import 'remote_focusable.dart';

/// Horizontal card for a live channel, matching the original's 直播 grid:
/// a rounded, colour-washed tile with the station badge just above its centre,
/// a title line and a `直播` / `N 条线路` caption underneath.
///
/// This is deliberately separate from [PosterCard]: a VOD poster is 2:3 tall,
/// while a channel tile is wider than it is high. Reusing the poster card made
/// every channel a tall grey slab.
class LiveCard extends StatefulWidget {
  const LiveCard({
    super.key,
    required this.item,
    required this.width,
    this.onTap,
  });

  final MediaItem item;
  final double width;
  final VoidCallback? onTap;

  /// Art height of the rounded tile. Measured off the original's 直播 grid:
  /// the tile is about 5:4 (wider than tall), not the 2:3 VOD poster.
  static double artHeightFor(double width) => width * 4 / 5;

  @override
  State<LiveCard> createState() => _LiveCardState();
}

class _LiveCardState extends State<LiveCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final art = LiveCard.artHeightFor(widget.width);
    final badge = widget.item.subtitle ?? '直播';
    return RemoteFocusable(
      onTap: widget.onTap,
      borderRadius: 12,
      debugLabel: 'LcbLiveCard',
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
                SizedBox(
                  height: art,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    transform: Matrix4.translationValues(0, _hover ? -3 : 0, 0),
                    decoration: BoxDecoration(
                      color: PosterPalette.of(widget.item.posterSeed).top,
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
                    // 原版直播封面两种形态：
                    //  · 有台标图（央视/卫视）——contain 居中，横条不会被裁；
                    //  · 没台标（咪视界/春晚）——彩色渐变方块 + 居中频道名，
                    //    而不是一张纯白空卡把文字挤到卡片下面。
                    child: _LiveArt(item: widget.item, art: art),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 20,
                  child: Text(
                    widget.item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: LcbType.title,
                      height: 1.43,
                      fontWeight: FontWeight.w600,
                      color: LcbColors.text,
                    ),
                  ),
                ),
                SizedBox(
                  height: 18,
                  child: Text(
                    badge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: LcbType.caption,
                      color: LcbColors.textSecondary,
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

/// 直播封面：有台标就 contain 居中显示；没有台标就用彩色渐变方块 +
/// 居中频道名，对齐原版「咪视界/春晚」那组无 logo 频道的样式。
class _LiveArt extends StatelessWidget {
  const _LiveArt({required this.item, required this.art});

  final MediaItem item;
  final double art;

  @override
  Widget build(BuildContext context) {
    final image = item.image;
    final hasArt = image != null && image.isNotEmpty;
    final palette = PosterPalette.of(item.posterSeed);
    final gradient = BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [palette.top, palette.bottom],
        stops: const [0.0, 0.85],
      ),
    );

    // tvg-logo 是一张「台标条」：台标和频道中文名都印在图里，四周透明。
    // 原版把它按自身比例居中、约占卡片 6 成宽，露出底下的纯色圆角方块。
    // 所以必须 contain + 居中 + 限宽，既不能 cover 铺满把它裁掉放大，
    // 也绝不能再叠一层频道名文字——否则「综合/精彩竞技」会出现两次。
    Widget fallback = Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Text(
          item.title,
          maxLines: 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: LcbType.heading,
            height: 1.2,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ),
    );
    if (!hasArt) {
      return DecoratedBox(decoration: gradient, child: fallback);
    }
    return DecoratedBox(
      decoration: gradient,
      child: Center(
        child: Image.network(
          image,
          width: art * 0.64,
          height: art * 0.64,
          fit: BoxFit.contain,
          alignment: Alignment.center,
          filterQuality: FilterQuality.medium,
          // 加载中/失败都先显示居中频道名：坏链 logo 不会卡成一张空色块；
          // 真正加载成功后 frameBuilder 会换成台标，最终样式不受影响。
          loadingBuilder: (context, child, progress) =>
              progress == null ? child : fallback,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
              wasSynchronouslyLoaded || frame != null ? child : fallback,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }
}

/// Rail height for a row of live cards: art + the two caption lines.
double liveRailHeight(double width) =>
    LiveCard.artHeightFor(width) + 8 + 20 + 18;

/// Whether [item] should use the horizontal live tile instead of a VOD poster.
bool isLiveCard(MediaItem item) => item.live == true;

