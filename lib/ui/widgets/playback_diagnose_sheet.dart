import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../services/ai/ai_repair.dart';
import '../../services/ai/playback_diagnose.dart';

/// 播放页的 AI 播放诊断面板。1.1.9 的形态：写问题 → 开始诊断 →
/// 结论 / 建议 → 复制结果或复制诊断和日志；诊断完可以「换个问题再诊断」。
///
/// 未配置大模型时给诚实空态，不发请求，也不摆一个点了没反应的按钮。
Future<void> showPlaybackDiagnoseSheet(
  BuildContext context, {
  required AiRepairConfig config,
  required PlaybackDiagnoseContext Function() collect,
  PlaybackDiagnoseChat? chat,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: LcbColors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(LcbRadius.sheet)),
    ),
    builder: (_) => _PlaybackDiagnoseSheet(
      config: config,
      collect: collect,
      chat: chat,
    ),
  );
}

class _PlaybackDiagnoseSheet extends StatefulWidget {
  const _PlaybackDiagnoseSheet({
    required this.config,
    required this.collect,
    this.chat,
  });

  final AiRepairConfig config;
  final PlaybackDiagnoseContext Function() collect;
  final PlaybackDiagnoseChat? chat;

  @override
  State<_PlaybackDiagnoseSheet> createState() => _PlaybackDiagnoseSheetState();
}

class _PlaybackDiagnoseSheetState extends State<_PlaybackDiagnoseSheet> {
  final _problem = TextEditingController();
  final _focus = FocusNode();
  PlaybackDiagnoseResult? _result;
  bool _running = false;

  @override
  void dispose() {
    _problem.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_running) return;
    setState(() {
      _running = true;
      _result = null;
    });
    final session = PlaybackDiagnoseSession(
      config: widget.config,
      chat: widget.chat,
    );
    final result = await session.run(
      problem: _problem.text,
      context: widget.collect(),
    );
    if (!mounted) return;
    setState(() {
      _result = result;
      _running = false;
    });
  }

  void _again() {
    setState(() => _result = null);
    _focus.requestFocus();
  }

  Future<void> _copy(bool withLog) async {
    final result = _result;
    if (result == null || !result.ok) return;
    final text = withLog
        ? '${result.markdown}\n\n---\n已发送的诊断信息：\n${result.payload}'
        : result.markdown;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(withLog ? '已复制诊断和日志' : '已复制诊断结果'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 18,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.82,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.medical_information, size: 20),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'AI 播放诊断',
                      style: TextStyle(fontSize: LcbType.section, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Text(
                '把这一场的播放状态和日志交给大模型分析，结论由大模型给出，仅供参考。地址只发送主机和路径，不会带账号、密钥等参数。',
                style: TextStyle(
                  fontSize: LcbType.caption,
                  height: 1.5,
                  color: LcbColors.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              if (!widget.config.ready)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: LcbColors.surface,
                    borderRadius: BorderRadius.circular(LcbRadius.control),
                  ),
                  child: const Text(
                    '还没有配置大模型。在 设置 → AI 大模型 里填好服务商、API Key 和模型后再来。',
                    style: TextStyle(fontSize: LcbType.bodyLarge, height: 1.5),
                  ),
                )
              else ...[
                TextField(
                  controller: _problem,
                  focusNode: _focus,
                  maxLines: 3,
                  enabled: !_running,
                  decoration: const InputDecoration(
                    labelText: '遇到的问题',
                    hintText: '其它情况（可不填），如：播到 10 分钟开始卡',
                    border: OutlineInputBorder(),
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    FilledButton(
                      onPressed: _running ? null : _start,
                      child: Text(_running ? '正在诊断…' : '开始诊断'),
                    ),
                    const SizedBox(width: 12),
                    if (_running)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
              ],
              if (result != null) ...[
                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 14),
                if (!result.ok)
                  Text(
                    result.error ?? '',
                    style: const TextStyle(fontSize: LcbType.bodyLarge, color: Colors.redAccent),
                  )
                else ...[
                  _MarkdownBody(text: result.markdown),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _again,
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('换个问题再诊断'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _copy(false),
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('复制诊断结果'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _copy(true),
                        icon: const Icon(Icons.content_paste, size: 16),
                        label: const Text('复制诊断和日志'),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 只渲染诊断结果会用到的那点 Markdown：加粗标题、编号列表、项目符号。
/// 大模型正文原样保留，不解释、不二次加工。
class _MarkdownBody extends StatelessWidget {
  const _MarkdownBody({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final lines = text.split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final line in lines)
          Padding(
            padding: EdgeInsets.only(
              left: line.startsWith(RegExp(r'\d+\.')) || line.startsWith('- ')
                  ? 10
                  : 0,
              bottom: 4,
            ),
            child: Text.rich(
              TextSpan(
                style: TextStyle(
                  fontSize: LcbType.bodyLarge,
                  height: 1.55,
                  color: LcbColors.text,
                ),
                children: _spans(line),
              ),
            ),
          ),
      ],
    );
  }

  static List<TextSpan> _spans(String line) {
    final spans = <TextSpan>[];
    final parts = line.split('**');
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].isEmpty) continue;
      spans.add(
        TextSpan(
          text: parts[i],
          style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w700) : null,
        ),
      );
    }
    return spans.isEmpty ? [TextSpan(text: line)] : spans;
  }
}
