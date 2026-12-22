import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/ai/ai_repair.dart';
import '../../services/ai/repair_toolbox.dart';
import '../../services/source_import.dart';

/// AI 修复完善：1.1.9 的现场调试页。
///
/// 明文形态：写下目标（不写就全面检查）→ AI 现场运行这个源、看报错、
/// 改副本、再验证 → finish 总结 → 用户确认后写回，原代码可恢复。
/// 没有配置大模型或源码不在本机时给诚实空态，不做假界面。
class AiRepairPage extends StatefulWidget {
  const AiRepairPage({super.key, required this.source});

  final SourceInfo source;

  @override
  State<AiRepairPage> createState() => _AiRepairPageState();
}

class _AiRepairPageState extends State<AiRepairPage> {
  final _goal = TextEditingController();
  List<AiRepairStep> _steps = const [];
  AiRepairResult? _result;
  bool _running = false;
  RepairToolbox? _toolbox;
  bool _applied = false;
  String? _notice;

  @override
  void dispose() {
    _goal.dispose();
    super.dispose();
  }

  bool get _isLocalPy {
    final path = widget.source.url;
    return path.toLowerCase().endsWith('.py') && File(path).existsSync();
  }

  Future<void> _start() async {
    final store = StoreScope.of(context);
    final settings = store.settings;
    final config = AiRepairConfig(
      baseUrl: settings.aiBaseUrl,
      model: settings.aiModel,
      apiKey: settings.aiApiKey,
    );
    if (!config.ready) {
      setState(() => _notice = '还没有配置大模型：到 设置 → AI 大模型 填好服务商、API Key 和模型后再来。');
      return;
    }
    if (!_isLocalPy) {
      setState(() => _notice = '这个源的源码不在本机，AI 修复需要本地 Py 源文件。');
      return;
    }

    final path = widget.source.url;
    late final RepairToolbox toolbox;
    toolbox = RepairToolbox(
      filePath: path,
      code: await File(path).readAsString(),
      spiderCall: (method, args) => _callSpider(store, method, args),
    );
    setState(() {
      _toolbox = toolbox;
      _steps = const [];
      _result = null;
      _applied = false;
      _notice = null;
      _running = true;
    });

    final session = AiRepairSession(config: config, toolbox: toolbox);
    final result = await session.run(
      goal: _goal.text,
      sourceName: widget.source.name,
      onStep: (step) {
        if (!mounted) return;
        setState(() => _steps = [..._steps, step]);
      },
    );
    if (!mounted) return;
    setState(() {
      _result = result;
      _running = false;
    });
  }

  /// 现场运行：用已经装配好的 ScriptSources，走真实运行时拿结果。
  Future<String> _callSpider(
    dynamic store,
    String method,
    Map<String, dynamic> args,
  ) async {
    final source = widget.source;
    final site = source.sites.isNotEmpty
        ? source.sites.first
        : SiteInfo(key: 'main', name: 'main', api: source.url);
    final live = await store.scripts?.sourceFor(source: source, site: site);
    if (live == null) {
      return '无法启动源：${store.scripts?.lastError ?? '运行时没有装配'}';
    }
    List<Object?> callArgs = const [];
    switch (method) {
      case 'home':
        callArgs = [true];
      case 'category':
        callArgs = [
          '${args['tid'] ?? ''}',
          '${args['page'] ?? '1'}',
          true,
          <String, dynamic>{},
        ];
      case 'search':
        callArgs = [
          '${args['keyword'] ?? ''}',
          false,
          '${args['page'] ?? '1'}',
        ];
      case 'detail':
        callArgs = ['${args['id'] ?? ''}'];
      case 'player':
        callArgs = ['', '${args['id'] ?? ''}', <String>[]];
    }
    return live.host.call(
      key: live.key,
      path: live.path,
      ext: live.ext,
      method: method,
      args: callArgs,
    );
  }

  Future<void> _apply() async {
    final toolbox = _toolbox;
    if (toolbox == null || !toolbox.changed) return;
    final backup = '${appDataDirectory().path}${Platform.pathSeparator}backups'
        '${Platform.pathSeparator}${widget.source.id}.py.before-ai';
    try {
      final file = await toolbox.applyToSource(backupPath: backup);
      if (!mounted) return;
      setState(() {
        _applied = true;
        _notice = '已应用修复，原代码备份在 ${file.path}。改动对之后打开的内容生效，正在播放的需要重新打开。';
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _notice = '写回失败：$error');
    }
  }

  Future<void> _restore() async {
    final toolbox = _toolbox;
    if (toolbox == null) return;
    final backup = File(
      '${appDataDirectory().path}${Platform.pathSeparator}backups'
      '${Platform.pathSeparator}${widget.source.id}.py.before-ai',
    );
    if (!backup.existsSync()) {
      setState(() => _notice = '没有找到修复前的备份');
      return;
    }
    try {
      await File(widget.source.url).writeAsString(
        await backup.readAsString(),
        flush: true,
      );
      toolbox.restore();
      if (!mounted) return;
      setState(() {
        _applied = false;
        _notice = '已恢复修复前的代码';
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _notice = '恢复失败：$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final settings = store.settings;
    final configured =
        settings.aiApiKey.trim().isNotEmpty && settings.aiBaseUrl.trim().isNotEmpty;
    final result = _result;

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI 修复完善'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 32),
            children: [
              Text(
                '写下想达到的目标或遇到的问题（不写就全面检查一遍）。AI 会在这台设备上现场运行「${widget.source.name}」：调用首页、分类、搜索、详情，按真实流程试播每条线路，必要时直接请求网站，找到原因后修改代码并重新验证。',
                style: TextStyle(
                  fontSize: LcbType.bodyLarge,
                  height: 1.5,
                  color: LcbColors.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '修改只在副本里进行，你确认后才会写回这个源，原来的代码会保留一份可以恢复。调试会多次调用你配置的大模型，费用按服务商计价。',
                style: TextStyle(
                  fontSize: LcbType.caption,
                  height: 1.5,
                  color: LcbColors.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              if (!configured || !_isLocalPy)
                _emptyNotice(configured)
              else ...[
                TextField(
                  controller: _goal,
                  maxLines: 4,
                  enabled: !_running,
                  decoration: const InputDecoration(
                    labelText: '目标或遇到的问题',
                    hintText: '例如：搜索没有结果，首页分类能打开',
                    border: OutlineInputBorder(),
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    FilledButton(
                      onPressed: _running ? null : _start,
                      child: Text(_running ? '正在修复…' : '开始修复'),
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
              if (_notice != null) ...[
                const SizedBox(height: 14),
                Text(
                  _notice!,
                  style: TextStyle(
                    fontSize: LcbType.body,
                    color: LcbColors.sysBlue,
                  ),
                ),
              ],
              if (_steps.isNotEmpty) ...[
                const SizedBox(height: 18),
                const Text('调试过程', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: LcbColors.card,
                    borderRadius: BorderRadius.circular(LcbRadius.control),
                  ),
                  child: Column(
                    children: [
                      for (final step in _steps)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _iconOf(step.kind),
                                size: 15,
                                color: _colorOf(step.kind),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      step.title,
                                      style: const TextStyle(
                                        fontSize: LcbType.body,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (step.detail.isNotEmpty)
                                      Text(
                                        step.detail,
                                        style: TextStyle(
                                          fontSize: LcbType.label,
                                          height: 1.4,
                                          color: LcbColors.textSecondary,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (result != null) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonal(
                        onPressed: result.changed && !_applied ? _apply : null,
                        child: Text(_applied ? '已应用修复' : '应用修复'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _applied ? _restore : null,
                        child: const Text('恢复修复前的代码'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyNotice(bool configured) {
    final text = !configured
        ? '还没有配置大模型。在 设置 → AI 大模型 里填好后再来。'
        : '这个源的源码不在本机，AI 修复需要本地 Py 源文件。';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: LcbColors.card,
        borderRadius: BorderRadius.circular(LcbRadius.control),
      ),
      child: Text(text, style: const TextStyle(fontSize: LcbType.bodyLarge, height: 1.5)),
    );
  }

  IconData _iconOf(String kind) => switch (kind) {
        'call' => Icons.arrow_forward,
        'result' => Icons.arrow_back,
        'finish' => Icons.check_circle,
        'error' => Icons.error_outline,
        _ => Icons.chat_bubble_outline,
      };

  Color _colorOf(String kind) => switch (kind) {
        'finish' => Colors.green,
        'error' => Colors.red,
        'call' => LcbColors.sysBlue,
        _ => LcbColors.textSecondary,
      };
}
