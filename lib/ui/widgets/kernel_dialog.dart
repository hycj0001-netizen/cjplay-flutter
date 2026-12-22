import 'package:flutter/material.dart';

import 'choice_dialog.dart' show showLcbChoiceDialog;

/// 1.1.9「默认播放内核」弹框：MPV / MDK 二选一，当前 MPV。
/// Windows/Android 构建只带 mpv；MDK 照原版摆出，选中给诚实说明，不假装已接入。
Future<void> showKernelDialog(BuildContext context) async {
  final picked = await showLcbChoiceDialog<String>(
    context: context,
    title: '默认播放内核',
    options: const [
      (value: 'mpv', label: 'MPV', hint: null),
      (value: 'mdk', label: 'MDK', hint: null),
    ],
    isCurrent: (v) => v == 'mpv',
  );
  if (picked != 'mdk' || !context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    const SnackBar(content: Text('MDK 内核尚未接入，当前仍用 MPV')),
  );
}
