import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/store_scope.dart';

/// 液态玻璃表面：开启时半透明底色 + 背景模糊，关闭时用调用方给的实色。
/// 只改这一层表面，不动 LcbColors 常量，避免把全局配色一起带偏。
class LcbGlassSurface extends StatelessWidget {
  const LcbGlassSurface({
    super.key,
    required this.color,
    required this.borderRadius,
    required this.child,
    this.enabled,
    this.sigma = defaultSigma,
  });

  /// 背景模糊半径；新增接入玻璃的表面统一沿用这个值。
  static const double defaultSigma = 18;

  /// null 表示跟随设置页的「液态玻璃」；显式传值便于脱离 StoreScope 测试。
  final bool? enabled;
  final Color color;
  final BorderRadius borderRadius;
  final Widget child;
  final double sigma;

  @override
  Widget build(BuildContext context) {
    final on =
        enabled ?? StoreScope.maybeOf(context)?.settings.liquidGlass ?? false;
    final surfaceColor = on
        ? Color.fromRGBO(
            (color.r * 255).round(),
            (color.g * 255).round(),
            (color.b * 255).round(),
            color.a * 0.75,
          )
        : color;
    Widget surface = DecoratedBox(
      decoration: BoxDecoration(color: surfaceColor, borderRadius: borderRadius),
      child: child,
    );
    if (on) {
      surface = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: surface,
      );
    }
    return ClipRRect(borderRadius: borderRadius, child: surface);
  }
}
