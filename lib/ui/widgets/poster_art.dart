import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../services/image_disk_cache.dart';

/// Deterministic stand-in artwork so layout can be judged without real posters.
/// Real covers will replace this via `coverUrl` once the source layer lands.
class PosterPalette {
  const PosterPalette(this.top, this.bottom, this.accent);

  final Color top;
  final Color bottom;
  final Color accent;

  static const List<PosterPalette> all = [
    PosterPalette(Color(0xFF3E6E68), Color(0xFF16211F), Color(0xFFD94F45)),
    PosterPalette(Color(0xFF8E1B1B), Color(0xFF131A2B), Color(0xFFE2C044)),
    PosterPalette(Color(0xFFC8762A), Color(0xFF2A1810), Color(0xFFF3D9A4)),
    PosterPalette(Color(0xFFE0B325), Color(0xFF161514), Color(0xFFFFF0C2)),
    PosterPalette(Color(0xFF7A2130), Color(0xFF1B0D12), Color(0xFFE8C07A)),
    PosterPalette(Color(0xFF2C4A7C), Color(0xFF0F1621), Color(0xFF7FB2E5)),
    PosterPalette(Color(0xFF55407A), Color(0xFF14101C), Color(0xFFC9A6F0)),
    PosterPalette(Color(0xFF2B6B4F), Color(0xFF0E1A15), Color(0xFF9AD9B4)),
  ];

  static PosterPalette of(int seed) => all[seed.abs() % all.length];
}

/// Cover artwork for one title.
///
/// When [image] is set the bundled poster the original caches locally is drawn
/// with a cover fit; otherwise a deterministic gradient stands in so the layout
/// still reads correctly for entries whose artwork was never fetched.
/// TVBox jars hand back covers like
/// `https://img2.doubanio.com/x.jpg@Referer=https://api.douban.com/@User-Agent=...`.
/// The trailer is not part of the URL: it is the request headers the original
/// sends with the image. Passing the whole string to Image.network 404s, which
/// is why every card fell back to the grey film placeholder.
final _coverHeaderStart = RegExp(r'@(Referer|User-Agent|Cookie|Origin)=');

({String url, Map<String, String> headers}) splitCoverRequest(String raw) {
  final match = _coverHeaderStart.firstMatch(raw);
  if (match == null) return (url: raw, headers: const <String, String>{});
  final url = raw.substring(0, match.start);
  final headers = <String, String>{};
  final tail = raw.substring(match.start);
  for (final part in tail.split(RegExp(r'(?=@(?:Referer|User-Agent|Cookie|Origin)=)'))) {
    final header = RegExp(r'^@([A-Za-z0-9-]+)=(.*)$', dotAll: true).firstMatch(part);
    if (header != null) headers[header.group(1)!] = header.group(2)!.trim();
  }
  return (url: url, headers: headers);
}

class PosterArt extends StatefulWidget {
  const PosterArt({
    super.key,
    this.seed = 0,
    this.image,
    this.title,
    this.showTitle = false,
    this.titleSize,
    this.alignment = Alignment.topCenter,
    this.fit = BoxFit.cover,
    this.plain = true,
  });

  final int seed;
  final String? image;
  final Alignment alignment;
  final BoxFit fit;
  final String? title;
  final bool showTitle;
  final double? titleSize;

  /// What to draw when there is no cover.
  ///
  /// True is the original's neutral grey card with a film glyph, which is what
  /// every poster slot shows. False keeps the generated colour wash and is used
  /// only by the hero's blurred backdrop, where it sits behind white headline
  /// text rather than standing in for missing artwork.
  final bool plain;

  @override
  State<PosterArt> createState() => _PosterArtState();
}

class _PosterArtState extends State<PosterArt> {
  File? _file;

  /// A network cover (real sources hand back an `http(s)` `vod_pic`) rather than
  /// a bundled `assets/` path.
  bool get _isNetwork =>
      widget.image != null &&
      (widget.image!.startsWith('http://') || widget.image!.startsWith('https://'));

  @override
  void initState() {
    super.initState();
    _resolveCover();
  }

  @override
  void didUpdateWidget(covariant PosterArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) {
      _file = null;
      _resolveCover();
    }
  }

  void _resolveCover() {
    if (!_isNetwork) return;
    final request = splitCoverRequest(widget.image!);
    ImageDiskCache.instance.get(request.url, request.headers).then((file) {
      if (mounted && file != null) setState(() => _file = file);
    });
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.image;
    if (path != null) {
      if (_isNetwork) {
        final file = _file;
        if (file != null) {
          return Image.file(
            file,
            fit: widget.fit,
            alignment: widget.alignment,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => _placeholder(),
          );
        }
        return _placeholder();
      }
      return Image.asset(
        path,
        fit: widget.fit,
        alignment: widget.alignment,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => _placeholder(),
      );
    }
    return _placeholder();
  }

  Widget _placeholder() {
    if (widget.plain) return const _PlainCover();
    final p = PosterPalette.of(widget.seed);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.top, p.bottom],
          stops: const [0.0, 0.85],
        ),
      ),
      child: CustomPaint(
        painter: _PosterTexture(accent: p.accent),
        child: widget.showTitle
            ? Padding(
                padding: const EdgeInsets.all(14),
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Text(
                    widget.title ?? '',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'LcbSerif',
                      fontSize: widget.titleSize ?? 22,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.95),
                      shadows: const [
                        Shadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 2)),
                      ],
                    ),
                  ),
                ),
              )
            : null,
      ),
    );
  }
}

/// The original's no-cover state: a flat grey card with a small film glyph.
/// Nothing here suggests a title, because there is no title art to show.
class _PlainCover extends StatelessWidget {
  const _PlainCover();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        final size = (side * 0.16).clamp(16.0, 30.0);
        return ColoredBox(
          color: LcbColors.searchFill,
          child: Center(
            child: Icon(
              CupertinoIcons.film,
              size: size,
              color: LcbColors.chevron,
            ),
          ),
        );
      },
    );
  }
}

class _PosterTexture extends CustomPainter {
  const _PosterTexture({required this.accent});

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    // Soft light leak in one corner.
    final glow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.7, -0.8),
        radius: 1.1,
        colors: [accent.withValues(alpha: 0.34), Colors.transparent],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, glow);

    // Fine diagonal grain, reads as print texture at small sizes.
    final grain = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..strokeWidth = 1;
    final step = math.max(6.0, size.shortestSide / 26);
    for (double x = -size.height; x < size.width; x += step) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), grain);
    }

    // Bottom vignette keeps overlaid text readable.
    final vignette = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.black.withValues(alpha: 0.45)],
        stops: const [0.55, 1.0],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, vignette);
  }

  @override
  bool shouldRepaint(_PosterTexture old) => old.accent != accent;
}
