import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../services/player/playback_failure.dart';
import 'remote_focusable.dart';

/// 画面中间那块播放失败提示。影视和直播是两套话术，不混用：
///  · 影视——「这一集打不开」+ 按 mpv 错误分类的一句人话；
///  · 直播——原版的「这个台的线路都打不开 / 多半是线路失效了，换个台试试」。
///
/// 播放页原来只把失败 `debugPrint` 掉：视频区一片黑，和正在加载没有区别。
/// 只摆**一句人话 + 能做的动作**（重试 / 切换线路 / 猫源配置网页），不再把
/// mpv 原文摆出来——那句话里带着完整播放地址（含本机代理端口和签名参数），
/// 观众看不懂又暴露源。线路失效时下一集也播不了，别摆那个按钮。猫源线路
/// 打不开时原版引导去源自己的配置网页确认网盘登录，所以有可用猫源时才摆
/// 最后一个按钮。
class PlaybackErrorOverlay extends StatelessWidget {
  const PlaybackErrorOverlay({
    super.key,
    required this.raw,
    required this.onRetry,
    this.isLive = false,
    this.onSwitchLine,
    this.onOpenCatPanel,
    this.onCopyDetails,
    this.retrying = false,
  });

  /// mpv / 系统给的原始信息，只用来分类出一句人话，不直接显示。
  final String raw;

  /// 直播频道用原版的「线路都打不开」话术，和影视的「这一集」分开。
  final bool isLive;

  final VoidCallback onRetry;

  /// 有别的线路才显示，没有就不摆一个按不动的按钮。
  final VoidCallback? onSwitchLine;

  /// 当前源是可启动的猫源时才显示：网盘未登录在这里引导去源的配置网页。
  final VoidCallback? onOpenCatPanel;

  /// 排障用：把 mpv 原始错误与播放地址复制到剪贴板（界面上不直接展示地址）。
  final VoidCallback? onCopyDetails;

  /// 重试请求已经发出、还没结果：按钮改成「正在重试…」并禁掉重复点击。
  final bool retrying;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xB3000000),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 30,
                color: Color(0xCCFFFFFF),
              ),
              const SizedBox(height: 14),
              Text(
                isLive ? '这个台的线路都打不开' : '这一集打不开',
                style: const TextStyle(
                  fontSize: LcbType.section,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isLive ? '多半是线路失效了，换个台试试' : playbackFailureHint(raw),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: LcbType.bodyLarge,
                  height: 1.5,
                  color: Color(0xE6FFFFFF),
                ),
              ),
              // mpv 原文不再显示：里面带完整播放地址，既不友好也暴露源。
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _Action(
                    label: retrying ? '正在重试…' : '重试',
                    filled: true,
                    onTap: retrying ? null : onRetry,
                  ),
                  if (onSwitchLine != null) ...[
                    const SizedBox(width: 10),
                    _Action(
                      label: '切换线路',
                      filled: false,
                      onTap: onSwitchLine,
                    ),
                  ],
                  if (onOpenCatPanel != null) ...[
                    const SizedBox(width: 10),
                    _Action(
                      label: '猫源配置网页',
                      filled: false,
                      onTap: onOpenCatPanel,
                      key: const ValueKey('playback-cat-panel'),
                    ),
                  ],
                  if (onCopyDetails != null) ...[
                    const SizedBox(width: 10),
                    _Action(
                      label: '复制详情',
                      filled: false,
                      onTap: onCopyDetails,
                      key: const ValueKey('playback-copy-details'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    super.key,
    required this.label,
    required this.filled,
    this.onTap,
  });

  final String label;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return ClickGestureDetector(
      onTap: onTap,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 22),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: filled
              ? (enabled ? LcbColors.primaryDim : const Color(0x66FFFFFF))
              : Colors.transparent,
          borderRadius: BorderRadius.circular(LcbRadius.control),
          border: filled
              ? null
              : Border.all(color: const Color(0x59FFFFFF), width: 1),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: LcbType.bodyLarge,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
