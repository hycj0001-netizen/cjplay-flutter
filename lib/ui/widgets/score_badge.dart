import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// 原版 1.1.9 详情页 / 首页横幅上的豆瓣评分标识。
///
/// 16x17 的绿底白「豆」方块，右侧间隔 4px 后是白色数字（数字不在方块内）。
/// 首页横幅与详情页共用同一实现，避免两处像素走偏。
class ScoreBadge extends StatelessWidget {
  const ScoreBadge({super.key, required this.score});

  final double score;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 17,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: LcbColors.scoreGreen,
            borderRadius: BorderRadius.circular(LcbRadius.xs),
          ),
          child: const Text(
            '豆',
            style: TextStyle(
              fontSize: LcbType.labelSmall,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              height: 1,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          score.toStringAsFixed(1),
          style: const TextStyle(
            fontSize: LcbType.bodyLarge,
            fontWeight: FontWeight.w600,
            color: Colors.white,
            height: 1,
          ),
        ),
      ],
    );
  }
}
