import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../services/background_images.dart';

/// 1.1.9 自定义背景的一层：图片铺满 + 半透明底色遮挡（文字才清楚）。
/// 垫在内容区/侧边栏 Stack 的最底层，页面内容仍盖在上面。
///
/// [slot] 为 'main'（主区域）或 'sidebar'（左侧栏）；侧边栏另外应用模糊。
class LcbBackgroundImage extends StatelessWidget {
  const LcbBackgroundImage({
    super.key,
    required this.config,
    required this.slot,
    this.backgroundStore,
  });

  final BackgroundConfig config;
  final String slot;

  /// 注入存储便于测试；生产走默认私有目录。
  final BackgroundStore? backgroundStore;

  @override
  Widget build(BuildContext context) {
    final fileName = slot == 'main' ? config.mainFile : config.sidebarFile;
    final overlay = slot == 'main' ? config.mainOverlay : config.sidebarOverlay;
    if (fileName.isEmpty) return const SizedBox.shrink();

    final store = backgroundStore ?? BackgroundStore();
    final file = File(store.pathOf(fileName));
    if (!file.existsSync()) return const SizedBox.shrink();

    Widget image = Image.file(
      file,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );
    // 侧边栏背景图的模糊程度（原版明文）。
    if (slot == 'sidebar' && config.blur > 0) {
      image = ImageFiltered(
        imageFilter: ImageFilter.blur(
          sigmaX: config.blur,
          sigmaY: config.blur,
        ),
        child: image,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        image,
        // 底色盖住背景图的程度：越大文字越清楚、背景越淡。
        ColoredBox(color: LcbColors.surface.withValues(alpha: overlay)),
      ],
    );
  }
}
