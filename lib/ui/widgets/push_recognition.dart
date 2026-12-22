/// 1.1.9「推送识别」页。
///
/// 原版截图（1344×850）逐像素量取：顶部多行输入框高 107、底色 `#EFEFF2`、
/// 左边回形针图标；下面两颗等宽按钮各占一半、间距 15、高约 44；再往下是
/// 「解析」「来源」两组各一行入口卡 + 一段说明。弹框「推送解析用哪个资源」
/// 走项目统一单选弹框，选项「自动（当前资源优先）」与「手动指定」；
/// 壳应用不预置任何具体资源。
///
/// 真实能力边界：读剪贴板、从粘贴文本里提取 http(s) 链接并用系统浏览器打开、
/// 选择解析资源、自动识别开关都写成真偏好；原版的 push_agent（从网盘分享里
/// 挖出视频地址）本版没有接入，点「识别并打开」只按能识别出的普通链接打开，
/// 挖不到视频地址时给诚实说明，不伪造解析结果。
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard;

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../services/system_browser.dart' show openInSystemBrowser;
import '../widgets/choice_dialog.dart' show showLcbChoiceDialog;
import '../widgets/l10n_text.dart' show LText;
import 'remote_focusable.dart';

const _hint = '粘贴视频地址、网盘分享、磁力链接...';
const _inputNote = '把别处复制的链接贴进来，应用会认出里面的地址并打开。';
const _readClipboardLabel = '读取剪贴板';
const _recognizeOpen = '识别并打开';
const _resourceTitle = '推送解析用的资源';
const _resourceSubtitle = '自动';
const _resourceNote =
    '网盘分享、磁力这类链接要靠 TVBox 配置里的"推送"站点 (push_agent) 解析，'
    '大多数带网盘的配置都有。视频地址会直接播放，普通网页会尝试从页面里找出视频。';
const _autoClipboardTitle = '自动识别剪贴板';
const _autoClipboardSubtitle = '回到应用时发现新复制的链接就询问是否打开';
const _autoClipboardNote =
    '在别的应用里选"分享"→"推送到 BieCuiLe"可以直接送过来，不用设置。'
    '局域网入口没有密码，同一网络里的设备都能让这台设备打开链接，不用时请关掉。';

/// 资源选择弹框 current 值在 AppSettings.extra 里的键。
const pushResourceKey = 'pushResource';
const pushAutoClipboardKey = 'pushAutoClipboard';

class PushRecognitionPage extends StatefulWidget {
  const PushRecognitionPage({super.key, required this.onNotice});

  /// 没有可打开的视频地址时给诚实说明。
  final ValueChanged<String> onNotice;

  @override
  State<PushRecognitionPage> createState() => _PushRecognitionPageState();
}

class _PushRecognitionPageState extends State<PushRecognitionPage> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _readClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) {
      widget.onNotice('剪贴板里没有文本');
      return;
    }
    setState(() => _controller.text = text);
  }

  Future<void> _recognizeAndOpen() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      widget.onNotice('请先粘贴要识别的链接');
      return;
    }
    // 原版靠 push_agent 从网盘分享里挖视频地址；本版没有这套解析，只能
    // 打开文本里能直接提取的 http(s) 链接，绝不把"已解析出视频"伪装成真。
    final uri = _firstHttpUri(text);
    if (uri == null) {
      widget.onNotice('没有找到可以直接打开的 http(s) 链接；网盘分享解析尚未接入');
      return;
    }
    final ok = await openInSystemBrowser(uri);
    if (!ok && mounted) widget.onNotice('打不开这个链接：$uri');
  }

  static Uri? _firstHttpUri(String text) {
    // 用双引号字符串避开 URL 里单引号的转义歧义。
    final match = RegExp("https?://[^\\s<>\\\"']+").firstMatch(text);
    if (match == null) return null;
    try {
      final uri = Uri.parse(match.group(0)!);
      return uri.hasScheme && uri.host.isNotEmpty ? uri : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _pickResource() async {
    final store = StoreScope.of(context);
    final s = store.settings;
    final current = s.extra[pushResourceKey] as String? ?? 'auto';
    final picked = await showLcbChoiceDialog<String>(
      context: context,
      title: '推送解析用哪个资源',
      options: const [
        (value: 'auto', label: '自动（当前资源优先）', hint: null),
        (value: 'manual', label: '手动指定', hint: null),
      ],
      isCurrent: (value) => value == current,
    );
    if (picked == null) return;
    await store.updateSettings(
      s.copyWith(extra: {...s.extra, pushResourceKey: picked}),
    );
  }

  Future<void> _flipAutoClipboard(bool value) async {
    final store = StoreScope.of(context);
    await store.updateSettings(
      store.settings.copyWith(
        extra: {...store.settings.extra, pushAutoClipboardKey: value},
      ),
    );
    if (mounted) widget.onNotice('已记录选择；剪贴板自动识别尚未接入');
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final s = store.settings;
    final resourceChoice = s.extra[pushResourceKey] as String? ?? 'auto';
    final autoClipboard = s.extra[pushAutoClipboardKey] as bool? ?? false;

    // 外层设置页已经包了 ListView，这里用 Column 避免嵌套滚动报错。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 顶部多行输入框：原版高 107、#EFEFF2、左上回形针。
        Container(
          height: 107,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          decoration: BoxDecoration(
            color: LcbColors.dialogField,
            borderRadius: BorderRadius.circular(LcbRadius.panel),
          ),
          child: TextField(
            controller: _controller,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            decoration: InputDecoration(
              hintText: _hint,
              hintStyle: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.inputPlaceholder),
              icon: Icon(
                CupertinoIcons.link,
                size: 18,
                color: LcbColors.quietLabel,
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
            style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.text),
          ),
        ),
        const _Note(_inputNote, topGap: 8),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: _ActionButton(
                    label: _readClipboardLabel,
                    filled: false,
                    onTap: _readClipboard,
                  ),
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: _ActionButton(
                    label: _recognizeOpen,
                    filled: true,
                    onTap: _recognizeAndOpen,
                  ),
                ),
              ),
            ],
          ),
        ),
        const _GroupLabel('解析'),
        _Card(
          child: _Row(
            icon: Icons.layers,
            color: LcbColors.sysViolet,
            title: _resourceTitle,
            value: resourceChoice == 'auto' ? _resourceSubtitle : '手动指定',
            onTap: _pickResource,
          ),
        ),
        const _Note(_resourceNote),
        const _GroupLabel('来源'),
        _Card(
          child: _Row(
            icon: Icons.notification_important,
            color: LcbColors.sysOrange,
            title: _autoClipboardTitle,
            subtitle: _autoClipboardSubtitle,
            toggle: autoClipboard,
            onToggle: _flipAutoClipboard,
          ),
        ),
        const _Note(_autoClipboardNote),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: filled ? LcbColors.primaryDim : const Color(0xFFF1EFF7),
        borderRadius: BorderRadius.circular(LcbRadius.control),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(LcbRadius.control),
          child: Center(
            child: LText(
              label,
              style: TextStyle(
                fontSize: LcbType.subtitle,
                fontWeight: FontWeight.w600,
                color: filled ? Colors.white : LcbColors.primary,
              ),
            ),
          ),
        ),
      );
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(26, 8, 16, 8),
        child: LText(
          text,
          style: TextStyle(
            fontSize: LcbType.bodyLarge,
            color: LcbColors.settingsQuiet,
          ),
        ),
      );
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: LcbColors.card,
          borderRadius: BorderRadius.circular(LcbRadius.panel),
        ),
        child: child,
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text, {this.topGap = 4});

  final String text;
  final double topGap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(26, topGap, 26, 4),
        child: LText(
          text,
          style: TextStyle(
            fontSize: LcbType.body,
            height: 1.55,
            color: LcbColors.settingsQuiet,
          ),
        ),
      );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.value,
    this.toggle,
    this.onToggle,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final String? value;
  final bool? toggle;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = SizedBox(
        height: subtitle != null
            ? LcbMetrics.settingsRowHeight
            : LcbMetrics.settingsRowCompactHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 19, color: Colors.white),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LText(
                      title,
                      style: TextStyle(
                        fontSize: LcbType.section,
                        fontWeight: FontWeight.w600,
                        color: LcbColors.text,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      LText(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: LcbType.body,
                          color: LcbColors.settingsQuiet,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: 12),
                LText(
                  value!,
                  style: TextStyle(
                    fontSize: LcbType.title,
                    color: LcbColors.settingsQuiet,
                  ),
                ),
              ],
              if (toggle != null)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: _Switch(value: toggle!),
                )
              else if (onTap != null)
                Padding(
padding: const EdgeInsets.only(left: 4),
                  child: Icon(
                    CupertinoIcons.chevron_forward,
                    size: 17,
                    color: LcbColors.settingsQuiet,
                  ),
                ),
            ],
          ),
        ),
      );
    if (onTap == null && onToggle == null) return content;
    return ClickGestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onToggle == null
          ? onTap
          : () => onToggle!(toggle != true),
      child: content,
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch({required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 50,
        height: 30,
        decoration: BoxDecoration(
          color: value ? LcbColors.primaryDim : LcbColors.switchOff,
          borderRadius: LcbRadius.pill(30),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 160),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Container(
              width: 26,
              height: 26,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Color(0x1F000000),
                    blurRadius: 2,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
