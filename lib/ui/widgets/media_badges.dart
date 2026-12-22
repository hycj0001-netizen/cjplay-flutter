import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../services/badge_images.dart';
import '../../services/badge_rule.dart';
import '../../core/theme.dart';

/// 同一枚徽章出现在哪里，决定受哪个位置开关管。详情页不是「资源卡片」，
/// 所以它只跟总开关走。
enum MediaBadgeLocation { card, detail, player }

/// 把一个 [MediaItem] 识别出的规格徽章，按用户的 [AppSettings] 取舍后渲染。
///
/// 「识别」在 `services/badge_rule.dart`（纯逻辑），「要不要显示、带不带文字、
/// 摆哪个角」在这里根据设置过滤。识别不到（中文片名没规格后缀）就什么都不
/// 画，符合「界面只显示真实数据」。
class MediaBadgeRow extends StatelessWidget {
  const MediaBadgeRow({
    super.key,
    required this.item,
    required this.settings,
    this.location = MediaBadgeLocation.card,
    this.controlsVisible = true,
    this.playbackOk = true,
    this.onTap,
    this.useImages = true,
  });

  final MediaItem item;
  final AppSettings settings;
  final MediaBadgeLocation location;

  /// 播放控制条是否可见。只在「随播放控件显示或隐藏」打开时起作用。
  final bool controlsVisible;

  /// 播放器专用：这一集是否真的打开了。失败态只有标题里的规格文本，
  /// 没有实际画面，画一枚「HDR」会让人误以为已经在播 HDR。
  final bool playbackOk;
  final VoidCallback? onTap;

  /// 1.1.9 用内置徽章包的 PNG；关掉时回到旧的文字胶囊（测试与降级路径用）。
  final bool useImages;

  /// 识别 + 按设置过滤，供海报角落、详情页与播放器共用同一份取舍。
  static List<MediaBadge> badgesFor(
    MediaItem item,
    AppSettings settings, {
    MediaBadgeLocation location = MediaBadgeLocation.card,
    bool controlsVisible = true,
    bool playbackOk = true,
  }) {
    if (!settings.mediaBadgesEnabled) return const [];
    switch (location) {
      case MediaBadgeLocation.card:
        if (!settings.badgeInCards) return const [];
      case MediaBadgeLocation.player:
        if (!settings.badgeInPlayer) return const [];
        if (!playbackOk) return const [];
        if (settings.badgeFollowControls && !controlsVisible) {
          return const [];
        }
      case MediaBadgeLocation.detail:
        break;
    }
    final found = BadgeRule.badgesOf(
      item.title,
      remarks: item.latest,
      tag: item.tag,
    );
    if (found.isEmpty) return const [];
    // badgeSpecs 缺省视为开；显式 false 才关掉这一类。
    return found
        .where((b) => settings.badgeSpecs[b.slug] != false)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final badges = badgesFor(
      item,
      settings,
      location: location,
      controlsVisible: controlsVisible,
      playbackOk: playbackOk,
    );
    if (badges.isEmpty) return const SizedBox.shrink();

    final presentSlugs = badges.map((b) => b.slug).toSet();
    final imageUrls = <MediaBadge, String?>{
      for (final b in badges)
        b: useImages ? badgeImageUrl(b, presentSlugs: presentSlugs) : null,
    };
    final drawn = badges
        .where((b) => !useImages || imageUrls[b] != null)
        .toList(growable: false);
    // 来源/编码类规格在内置包里没有图片，原版预览也不画它们。
    if (drawn.isEmpty) return const SizedBox.shrink();

    return Align(
      alignment: _alignmentFor(settings.badgeSpot),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final b in drawn)
              if (useImages)
                BadgePng(badge: b, url: imageUrls[b]!)
              else
                _BadgeChip(badge: b, withText: settings.badgeText),
          ],
        ),
      ),
    );
  }

  static Alignment _alignmentFor(String spot) {
    switch (spot) {
      case 'rightTop':
        return Alignment.topRight;
      case 'leftBottom':
        return Alignment.bottomLeft;
      case 'rightBottom':
        return Alignment.bottomRight;
      case 'leftTop':
      default:
        return Alignment.topLeft;
    }
  }
}

/// 1.1.9 的规格徽章是一张 PNG：白色图形 + 透明底，宽高比各不相同。
///
/// 原版先垫一层深灰圆角底再把白图叠上去——取原版截图底色实测为 #3D3D3F。
/// 直接把白图放在浅灰卡片上会完全看不见（曾经的 bug）。加载失败时回退到
/// 文字胶囊，不把「图片没刷出来」误显示成规格不存在。
class BadgePng extends StatelessWidget {
  const BadgePng({super.key, required this.badge, required this.url});

  final MediaBadge badge;
  final String url;

  @override
  Widget build(BuildContext context) => Semantics(
        label: badge.label,
        child: Container(
          // 原版白图四周有一圈深灰留白；BetterFormatter 的 PNG 左右透明边
          // 几乎为零，直接贴底会显得图形顶边。补 6px 水平 / 2px 垂直内边距，
          // 图高 14，整枚徽章 18px 高——实测这组比例最接近原版。
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFF3D3D3F),
            borderRadius: BorderRadius.circular(LcbRadius.xs),
          ),
          child: Image.network(
            url,
            key: ValueKey('badge-image-${badge.slug}'),
            height: 14,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) =>
                _BadgeChip(badge: badge, withText: false),
          ),
        ),
      );
}

/// 降级用的文字胶囊：远程徽章图加载失败时仍按真实识别结果显示规格。
class _BadgeChip extends StatelessWidget {
  const _BadgeChip({required this.badge, required this.withText});

  final MediaBadge badge;
  final bool withText;

  Color get _color {
    switch (badge.group) {
      case BadgeGroup.quality:
        // ignore: prefer_const_constructors
        return Color(0xFFE8A33D);
      case BadgeGroup.hdr:
        // ignore: prefer_const_constructors
        return Color(0xFF8E5CF7);
      case BadgeGroup.audio:
        // ignore: prefer_const_constructors
        return Color(0xFF3478F6);
      case BadgeGroup.source:
        return LcbColors.quietLabel;
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = withText ? badge.label : badge.short;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: _color.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(LcbRadius.chip),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: LcbType.micro,
          fontWeight: FontWeight.w600,
          color: Colors.white,
          height: 1.1,
        ),
      ),
    );
  }
}
