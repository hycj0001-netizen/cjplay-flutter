import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import 'glass_surface.dart';
import 'remote_focusable.dart';

/// 主题色镂空圆形悬浮按钮：中心近乎全透，只靠主题色描边和图标定位，
/// 避免实色圆块压住首页内容；浅色主题下也不会退化成一个孤立的 ⊞ 图标。
///
/// 首页分类入口和搜索页选源入口共用这一外观，active 只用于首页分类栏展开态：
/// 加粗描边并稍加深底色，不换成实心圆。
///
/// 设置里开了「液态玻璃」时在圆内加一层背景模糊，并把底色稍微加实；
/// 关闭（默认）时仍是原来的单层镂空外观。
class LcbOutlineGridFab extends StatelessWidget {
  const LcbOutlineGridFab({
    super.key,
    required this.onTap,
    this.active = false,
    this.buttonKey,
  });

  final VoidCallback onTap;
  final bool active;

  /// 落在内部 Container 上，便于现有测试与语义定位继续按 ValueKey 查找。
  final Key? buttonKey;

  static const double size = 48;

  @override
  Widget build(BuildContext context) {
    final tint = LcbColors.primary;
    final dark = LcbColors.isDark;
    final fillAlpha = active ? (dark ? 0.18 : 0.10) : (dark ? 0.10 : 0.04);
    final borderWidth = active ? 2.2 : 1.8;
    final glass =
        StoreScope.maybeOf(context)?.settings.liquidGlass ?? false;
    final shadow = BoxShadow(
      color: tint.withValues(alpha: dark ? 0.18 : 0.10),
      blurRadius: 8,
      offset: const Offset(0, 2),
    );
    final icon = Icon(
      CupertinoIcons.square_grid_2x2_fill,
      size: 16,
      color: tint,
    );
    final Widget surface;
    if (glass) {
      // 玻璃态：圆内模糊背景，主题色底比镂空态更实，描边保持清晰。
      final glassFillAlpha = active
          ? (dark ? 0.30 : 0.20)
          : (dark ? 0.18 : 0.12);
      surface = Container(
        key: buttonKey,
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [shadow],
        ),
        child: ClipOval(
          child: BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: LcbGlassSurface.defaultSigma,
              sigmaY: LcbGlassSurface.defaultSigma,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tint.withValues(alpha: glassFillAlpha),
                border: Border.all(color: tint, width: borderWidth),
              ),
              child: icon,
            ),
          ),
        ),
      );
    } else {
      surface = Container(
        key: buttonKey,
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: tint.withValues(alpha: fillAlpha),
          shape: BoxShape.circle,
          border: Border.all(color: tint, width: borderWidth),
          boxShadow: [shadow],
        ),
        child: icon,
      );
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: ClickGestureDetector(
        onTap: onTap,
        child: surface,
      ),
    );
  }
}
