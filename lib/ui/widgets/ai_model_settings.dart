/// 1.1.9「设置 → AI 大模型」完整子页。
///
/// 原版两张截图（1344×850）与四张弹框截图逐字转录、逐像素量取：
/// 四个分组（大模型 / 集名与标题净化 / 资源安全检测 / 字幕翻译），
/// 服务商 / 选模型 / 集名显示方式 / 原文语言 / 翻译成都是白色单选弹框，
/// 不是子页面。带图标的行文字距卡片 66，无图标行距 16，分割线统一 66/16。
///
/// 真功能：接口地址、模型、API Key、保存到 AppSettings；「保存并测试」真发
/// 一次 chat/completions；三个净化开关与显示方式写真字段；原文语言、服务商、
/// 翻译成选择写偏好；「清除 AI 整理缓存」真清 TitleCleanDisplay 内存缓存。
/// 未接入项（保留资源大小 / 双语显示 / Py 源安全检测）保留原版设置项、真存
/// 偏好，但点开关给诚实说明，不伪造已生效。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/ai/title_clean_display.dart';
import '../../services/store.dart' show AppStore;
import 'choice_dialog.dart' show showLcbChoiceDialog;
import 'l10n_text.dart' show LText;
import 'remote_focusable.dart';

// ---------------------------------------------------------------------------
// 逐字文案（app.so UTF-16LE 明文 + 原版截图）
// ---------------------------------------------------------------------------
const aiProviderTitle = '服务商';
const aiBaseHint = 'https://api.openai.com/v1';
const aiKeyHint = 'API Key';
const aiModelHint = 'gpt-4o-mini';
const aiPickModelLabel = '选模型';
const aiSaveLabel = '保存';
const aiSaveAndTestLabel = '保存并测试';

const aiDetailCleanTitle = '详情页集名净化';
const aiAutoCleanTitle = '集名乱序自动整理';
/// 原版这一行中间的符号就是详情页「原集名」按钮前的那个双向箭头，不是三角。
const aiAutoCleanSubtitleBefore = '关掉后只点 ';
const aiAutoCleanSubtitleAfter = ' 按钮时整理';
const aiAutoCleanSubtitle = aiAutoCleanSubtitleBefore + aiAutoCleanSubtitleAfter;
const aiDisplayTitle = '显示方式';
const aiDisplayFull = '完整显示剧名';
const aiDisplayOnlyNumber = '只要集数（第12集）';
const aiDisplayFullValue = '完整显示剧名';
const aiKeepSizeTitle = '保留资源大小';
const aiKeepSizeSubtitle = '集名或标题里写了文件大小时附在后面，如 [1.83GB]';
const aiSearchCleanTitle = '搜索结果标题净化';
const aiSearchCleanSubtitle =
    '盘搜那时用的「[更新至第111集] xxx」的标题整理成片名 + 更新状态';
const aiCleanNote =
    '网盘资源常常把剧名乱来乱序审核（“生活%大”爆“1集12”），整理后是“生活大爆炸 S01E12”。'
    '配置了大模型用 AI 整理；没配置时按本地规则整理（去掉插进去的符号、清晰度编码标签，认出季集号），'
    'AI 出错时也退回本地规则。详情页选集标题旁的 ⊕ 按钮可在整理后 / 原集名之间切换；只改显示，不影响播放和续播。';

const aiSafetyTitle = '检测 Py 源安全性';
const aiSafetyNote =
    '在资源页右上角“检测资源”时，把每个 Py 源的源码发给大模型，分析有没有执行命令、'
    '远程执行代码、偷取网盘 Cookie 或设备信息、读写其它文件等隐患。代码没变不会重复检测。';

const aiSourceLangTitle = '原文语言';
const aiTargetLangTitle = '翻译成';
const aiBilingualTitle = '双语显示';
const aiBilingualSubtitle = '译文在上，原文小一号在下';
const aiBilingualNote =
    '播放页 → 字幕 → AI 翻译 里开启，也可以在那里临时改语言。MPV、Exo 内核可用（MDK 自己画字幕，拿不到文字）。';

const aiClearCacheTitle = '清除 AI 整理缓存';
const aiClearCacheSubtitle = '整理过的集名、搜索结果标题会重新整理';
const aiFooterNote =
    '用到 AI 的地方会把集名、搜索标题、Py 源代码或字幕文字发给你配置的服务商，'
    '费用按服务商的计价。API Key 只保存在本机，不进备份和同步。';

/// 服务商弹框 11 项，顺序照原版截图。
const aiProviders = [
  'OpenAI',
  'Claude（Anthropic）',
  'DeepSeek',
  'Gemini',
  'Llama（Ollama 本地）',
  '通义千问',
  'Kimi（月之暗面）',
  '智谱 GLM',
  '硅基流动',
  'OpenRouter',
  '自定义（OpenAI 兼容）',
];

/// 原文语言比翻译成多一项「自动识别」，翻译成比原文语言多「Tiếng Việt」。
const aiSourceLanguages = [
  '自动识别',
  '简体中文',
  '繁體中文',
  'English',
  '日本語',
  '한국어',
  'Français',
  'Deutsch',
  'Español',
  'Italiano',
  'Русский',
  'Português',
  'ไทย',
];
const aiTargetLanguages = [
  '简体中文',
  '繁體中文',
  'English',
  '日本語',
  '한국어',
  'Français',
  'Deutsch',
  'Español',
  'Italiano',
  'Русский',
  'Português',
  'ไทย',
  'Tiếng Việt',
];

/// extra 里的偏好键。
const aiProviderKey = 'aiProvider';
const aiSourceLangKey = 'aiSourceLang';
const aiKeepSizeKey = 'titleCleanKeepSize';
const aiBilingualKey = 'aiBilingual';
const aiPySafetyKey = 'pySourceSafetyCheck';

/// 真发一次最小 chat/completions，只回一句人话结果，测试环境不调用。
Future<String> aiTestConnection(AppSettings s) async {
  final base = s.aiBaseUrl.trim();
  final key = s.aiApiKey.trim();
  if (base.isEmpty || key.isEmpty) return '请先填好接口地址和 API Key';
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final uri = Uri.parse(
      '${base.replaceAll(RegExp(r'/+$'), '')}/chat/completions',
    );
    final request = await client.postUrl(uri);
    request.headers
      ..set('content-type', 'application/json')
      ..set('authorization', 'Bearer $key');
    final body = utf8.encode(jsonEncode({
      'model': s.aiModel.trim().isEmpty ? 'gpt-4o-mini' : s.aiModel.trim(),
      'messages': [
        {'role': 'user', 'content': 'ping'},
      ],
      'max_tokens': 1,
    }));
    request.headers.set('content-length', body.length.toString());
    request.add(body);
    final response = await request.close().timeout(const Duration(seconds: 30));
    final raw = await response.transform(utf8.decoder).join();
    if (response.statusCode == 401 || response.statusCode == 403) {
      return 'API Key 无效或没有权限';
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = raw.length > 120 ? raw.substring(0, 120) : raw;
      return '接口返回 HTTP ${response.statusCode}：$detail';
    }
    return '连接成功，模型可用';
  } on Object catch (error) {
    return '连不上接口，检查地址和网络：$error';
  } finally {
    client.close();
  }
}

/// 外层设置页已有 ListView，这里只给一个固定高度的 Column。
class AiModelSettingsContent extends StatefulWidget {
  const AiModelSettingsContent({
    super.key,
    required this.store,
    required this.onNotice,
  });

  final AppStore store;
  final void Function(String message) onNotice;

  @override
  State<AiModelSettingsContent> createState() => _AiModelSettingsContentState();
}

class _AiModelSettingsContentState extends State<AiModelSettingsContent> {
  late final TextEditingController _base =
      TextEditingController(text: widget.store.settings.aiBaseUrl);
  late final TextEditingController _key =
      TextEditingController(text: widget.store.settings.aiApiKey);
  late final TextEditingController _model =
      TextEditingController(text: widget.store.settings.aiModel);

  bool _testing = false;

  @override
  void dispose() {
    _base.dispose();
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  AppSettings get _s => widget.store.settings;

  void _saveExtra(String key, Object value) {
    widget.store.updateSettings(
      _s.copyWith(extra: {..._s.extra, key: value}),
    );
  }

  Future<void> _save() async {
    await widget.store.updateSettings(
      _s.copyWith(
        aiBaseUrl: _base.text.trim(),
        aiApiKey: _key.text.trim(),
        aiModel: _model.text.trim(),
      ),
    );
    widget.onNotice('已保存');
  }

  Future<void> _saveAndTest() async {
    if (_testing) return;
    setState(() => _testing = true);
    try {
      await widget.store.updateSettings(
        _s.copyWith(
          aiBaseUrl: _base.text.trim(),
          aiApiKey: _key.text.trim(),
          aiModel: _model.text.trim(),
        ),
      );
      final result = await aiTestConnection(widget.store.settings);
      widget.onNotice(result);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _pickProvider() async {
    final picked = await showLcbChoiceDialog<String>(
      context: context,
      title: '选择服务商',
      options: [for (final p in aiProviders) (value: p, label: p, hint: null)],
      isCurrent: (v) => v == (_s.extra[aiProviderKey] as String? ?? 'OpenAI'),
    );
    if (picked != null) _saveExtra(aiProviderKey, picked);
  }

  Future<void> _pickModel() async {
    final current = _model.text.trim();
    final presets = <String>{
      if (current.isNotEmpty) current,
      'gpt-4o-mini',
      'gpt-4o',
      'claude-3-5-sonnet-latest',
      'deepseek-chat',
      'gemini-1.5-flash',
    }.toList();
    final picked = await showLcbChoiceDialog<String>(
      context: context,
      title: '选择模型',
      options: [for (final m in presets) (value: m, label: m, hint: null)],
      isCurrent: (v) => v == current,
      footer: '服务商没有返回模型列表，请手动填写',
    );
    if (picked != null) {
      setState(() => _model.text = picked);
    }
  }

  Future<void> _pickDisplay() async {
    final current = _s.titleCleanOnlyNumber;
    final picked = await showLcbChoiceDialog<bool>(
      context: context,
      title: '集名显示方式',
      options: [
        (value: false, label: aiDisplayFullValue, hint: null),
        (value: true, label: aiDisplayOnlyNumber, hint: null),
      ],
      isCurrent: (v) => v == current,
    );
    if (picked != null) {
      await widget.store.updateSettings(
        _s.copyWith(titleCleanOnlyNumber: picked),
      );
    }
  }

  Future<void> _pickSourceLang() async {
    final current = _s.extra[aiSourceLangKey] as String? ?? '自动识别';
    final picked = await showLcbChoiceDialog<String>(
      context: context,
      title: aiSourceLangTitle,
      options: [for (final l in aiSourceLanguages) (value: l, label: l, hint: null)],
      isCurrent: (v) => v == current,
    );
    if (picked != null) _saveExtra(aiSourceLangKey, picked);
  }

  Future<void> _pickTargetLang() async {
    final picked = await showLcbChoiceDialog<String>(
      context: context,
      title: aiTargetLangTitle,
      options: [for (final l in aiTargetLanguages) (value: l, label: l, hint: null)],
      isCurrent: (v) => v == _s.aiTargetLang,
    );
    if (picked != null) {
      await widget.store.updateSettings(_s.copyWith(aiTargetLang: picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = _s.extra[aiProviderKey] as String? ?? 'OpenAI';
    final sourceLang = _s.extra[aiSourceLangKey] as String? ?? '自动识别';
    final keepSize = _s.extra[aiKeepSizeKey] as bool? ?? true;
    final bilingual = _s.extra[aiBilingualKey] as bool? ?? true;
    final pySafety = _s.extra[aiPySafetyKey] as bool? ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _GroupLabel('大模型', first: true),
        _Card(
          child: Column(
            children: [
              _IconRow(
                icon: CupertinoIcons.sparkles,
                color: LcbColors.sysViolet,
                title: aiProviderTitle,
                value: provider,
                onTap: _pickProvider,
              ),
              const _Divider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: _Field(
                  controller: _base,
                  hint: aiBaseHint,
                  icon: CupertinoIcons.link,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: _Field(
                  controller: _key,
                  hint: aiKeyHint,
                  icon: CupertinoIcons.lock,
                  obscure: true,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: _Field(
                        controller: _model,
                        hint: aiModelHint,
                        icon: CupertinoIcons.cube,
                      ),
                    ),
                    const SizedBox(width: 10),
                    _PillButton(
                      label: aiPickModelLabel,
                      onTap: _pickModel,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: _ActionButton(
                        label: aiSaveLabel,
                        filled: false,
                        onTap: _save,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _ActionButton(
                        label: aiSaveAndTestLabel,
                        filled: true,
                        onTap: _testing ? null : _saveAndTest,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const _GroupLabel('集名与标题净化'),
        _Card(
          child: Column(
            children: [
              _IconRow(
                icon: CupertinoIcons.at,
                color: LcbColors.sysOrange,
                title: aiDetailCleanTitle,
                toggle: true,
                toggleValue: _s.titleCleanDetail,
                onToggle: (v) => widget.store.updateSettings(
                  _s.copyWith(titleCleanDetail: v),
                ),
              ),
              const _Divider(),
              _BareRow(
                title: aiAutoCleanTitle,
                subtitleWidget: RichText(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  text: TextSpan(
                    style: TextStyle(
                      fontSize: LcbType.body,
                      color: LcbColors.settingsQuiet,
                    ),
                    children: [
                      const TextSpan(text: aiAutoCleanSubtitleBefore),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Icon(
                          CupertinoIcons.arrow_right_arrow_left,
                          size: 13,
                          color: LcbColors.settingsQuiet,
                        ),
                      ),
                      const TextSpan(text: aiAutoCleanSubtitleAfter),
                    ],
                  ),
                ),
                toggle: true,
                toggleValue: _s.titleCleanEnabled,
                onToggle: (v) => widget.store.updateSettings(
                  _s.copyWith(titleCleanEnabled: v),
                ),
              ),
              const _Divider(),
              _BareRow(
                title: aiDisplayTitle,
                value: _s.titleCleanOnlyNumber
                    ? aiDisplayOnlyNumber
                    : aiDisplayFullValue,
                onTap: _pickDisplay,
              ),
              const _Divider(),
              _BareRow(
                title: aiKeepSizeTitle,
                subtitle: aiKeepSizeSubtitle,
                toggle: true,
                toggleValue: keepSize,
                onToggle: (v) {
                  _saveExtra(aiKeepSizeKey, v);
                  widget.onNotice('保留资源大小已${v ? '开启' : '关闭'}，这一项尚未接入');
                },
              ),
              const _Divider(),
              _IconRow(
                icon: CupertinoIcons.search,
                color: LcbColors.sysBlue,
                title: aiSearchCleanTitle,
                subtitle: aiSearchCleanSubtitle,
                toggle: true,
                toggleValue: _s.titleCleanSearch,
                onToggle: (v) => widget.store.updateSettings(
                  _s.copyWith(titleCleanSearch: v),
                ),
              ),
            ],
          ),
        ),
        const _Note(aiCleanNote),
        const _GroupLabel('资源安全检测'),
        _Card(
          child: _IconRow(
            icon: CupertinoIcons.shield_lefthalf_fill,
            color: LcbColors.sysGreen,
            title: aiSafetyTitle,
            toggle: true,
            toggleValue: pySafety,
            onToggle: (v) {
              _saveExtra(aiPySafetyKey, v);
              widget.onNotice('已记录选择；Py 源安全检测尚未接入，不会真的分析源码');
            },
          ),
        ),
        const _Note(aiSafetyNote),
        const _GroupLabel('字幕翻译'),
        _Card(
          child: Column(
            children: [
              _BareRow(
                title: aiSourceLangTitle,
                value: sourceLang,
                onTap: _pickSourceLang,
              ),
              const _Divider(),
              _BareRow(
                title: aiTargetLangTitle,
                value: _s.aiTargetLang,
                onTap: _pickTargetLang,
              ),
              const _Divider(),
              _BareRow(
                title: aiBilingualTitle,
                subtitle: aiBilingualSubtitle,
                toggle: true,
                toggleValue: bilingual,
                onToggle: (v) {
                  _saveExtra(aiBilingualKey, v);
                  widget.onNotice('双语显示已${v ? '开启' : '关闭'}，这一项尚未接入');
                },
              ),
            ],
          ),
        ),
        const _Note(aiBilingualNote, bottomGap: 14),
        _Card(
          child: _BareRow(
            title: aiClearCacheTitle,
            subtitle: aiClearCacheSubtitle,
            danger: true,
            onTap: () {
              TitleCleanDisplay.clearCache();
              widget.onNotice('已清除 AI 整理缓存，下次打开会重新整理');
            },
          ),
        ),
        const _Note(aiFooterNote),
        const SizedBox(height: 12),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 外观组件（独立一份，避免依赖 settings_page.dart 的私有类）
// ---------------------------------------------------------------------------

class _GroupLabel extends StatelessWidget {
  /// [first] 用于页面第一个分组：上面没有卡片，不留顶部间距。
  /// 其余分组按 1.1.9 像素：卡片底到标题文字 27px、标题到下一卡片 15px，
  /// 标题字号 13 约占 13px，所以上间距取 26、下间距取 13。
  const _GroupLabel(this.text, {this.first = false});

  final String text;
  final bool first;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(10, first ? 0 : 26, 0, 13),
        child: LText(
          text,
          style: TextStyle(
            fontSize: LcbType.bodyLarge,
            fontWeight: FontWeight.w400,
            color: LcbColors.settingsQuiet,
          ),
        ),
      );
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: LcbColors.card,
          borderRadius: BorderRadius.circular(LcbRadius.panel),
        ),
        child: child,
      );
}

/// 1.1.9 实测 #EDEDF0、左端距卡片 66、右端距 16。
class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Divider(
        height: 1,
        thickness: 1,
        indent: 66,
        endIndent: 16,
        color: LcbColors.dialogDivider,
      );
}

class _Note extends StatelessWidget {
  /// [bottomGap] 默认 4；说明文字后面直接跟卡片时（如字幕翻译 → 清除缓存），
  /// 原版留约 15px，传 14 避免文字和下张卡片粘连。
  const _Note(this.text, {this.bottomGap = 4});

  final String text;
  final double bottomGap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(10, 8, 10, bottomGap),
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

class _IconDisc extends StatelessWidget {
  const _IconDisc({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: Icon(icon, size: 19, color: Colors.white),
      );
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

class _IconRow extends StatelessWidget {
  const _IconRow({
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.value,
    this.toggle,
    this.toggleValue,
    this.onToggle,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final String? value;
  final bool? toggle;
  final bool? toggleValue;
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
            _IconDisc(icon: icon, color: color),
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
                child: _Switch(value: toggleValue ?? false),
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
          : () => onToggle!(toggleValue != true),
      child: content,
    );
  }
}

class _BareRow extends StatelessWidget {
  const _BareRow({
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.value,
    this.toggle,
    this.toggleValue,
    this.onToggle,
    this.onTap,
    this.danger = false,
  });

  final String title;
  final String? subtitle;

  /// 副标题里内嵌图标（如「关掉后只点 ⇄ 按钮时整理」）时用这个替代纯文本。
  final Widget? subtitleWidget;
  final String? value;
  final bool? toggle;
  final bool? toggleValue;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final hasSubtitle = subtitle != null || subtitleWidget != null;
    final content = SizedBox(
      height: hasSubtitle
          ? LcbMetrics.settingsRowHeight
          : LcbMetrics.settingsRowCompactHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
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
                      color: danger ? LcbColors.sysRed : LcbColors.text,
                    ),
                  ),
                  if (subtitleWidget != null) ...[
                    const SizedBox(height: 3),
                    subtitleWidget!,
                  ] else if (subtitle != null) ...[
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
                child: _Switch(value: toggleValue ?? false),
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
      onTap: onToggle == null ? onTap : () => onToggle!(toggleValue != true),
      child: content,
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.hint,
    required this.icon,
    this.obscure = false,
  });

  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final bool obscure;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        obscureText: obscure,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: Icon(icon, size: 17, color: LcbColors.settingsQuiet),
          filled: true,
          fillColor: LcbColors.dialogField,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(LcbRadius.control),
            borderSide: BorderSide.none,
          ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
      );
}

class _PillButton extends StatelessWidget {
  const _PillButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ClickGestureDetector(
        onTap: onTap,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: LcbColors.primaryContainer,
            borderRadius: BorderRadius.circular(LcbRadius.control),
          ),
          child: Center(
            child: LText(
              label,
              style: TextStyle(
                fontSize: LcbType.title,
                fontWeight: FontWeight.w600,
                color: LcbColors.primaryDim,
              ),
            ),
          ),
        ),
      );
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ClickGestureDetector(
        onTap: onTap,
        child: Container(
          height: 44,
          decoration: BoxDecoration(
            color: filled
                ? LcbColors.primaryDim
                : LcbColors.primaryContainer,
            borderRadius: BorderRadius.circular(LcbRadius.control),
          ),
          child: Center(
            child: LText(
              label,
              style: TextStyle(
                fontSize: LcbType.title,
                fontWeight: FontWeight.w600,
                color: filled ? Colors.white : LcbColors.primaryDim,
              ),
            ),
          ),
        ),
      );
}
