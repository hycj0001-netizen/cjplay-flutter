import 'package:file_selector/file_selector.dart' show XTypeGroup, openFile;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../services/widgets/widget_center.dart';
import '../../services/widgets/widget_models.dart';
import '../widgets/confirm_dialog.dart' show showLcbConfirmDialog;
import '../widgets/lcb_dialog_shell.dart';
import 'package:lai_cui_ba/ui/widgets/remote_dialog_scope.dart';
import '../widgets/remote_focusable.dart';

/// 「组件日志」弹框断言锚点。
const widgetLogsShellKey = Key('widget_repo_logs_shell');
const widgetLogsCloseKey = Key('widget_repo_logs_close');
const widgetLogsContentKey = Key('widget_repo_logs_content');

/// 设置里的「组件仓库」区，对应原版 `widgets_settings_page.dart` 的仓库管理。
class WidgetRepoSettings extends StatefulWidget {
  const WidgetRepoSettings({super.key});

  @override
  State<WidgetRepoSettings> createState() => _WidgetRepoSettingsState();
}

class _WidgetRepoSettingsState extends State<WidgetRepoSettings> {
  late List<WidgetRepo> _repos = WidgetCenter.repos(StoreScope.of(context));
  late List<WidgetInfo> _widgets = WidgetCenter.widgets(StoreScope.of(context));
  String? _notice;
  String _query = '';

  void _reload() {
    final store = StoreScope.of(context);
    setState(() {
      _repos = WidgetCenter.repos(store);
      _widgets = WidgetCenter.widgets(store);
    });
  }

  Future<void> _importAddress() async {
    final address = await showRemoteDialog<String>(
      context: context,
      builder: (_) => const _AddressDialog(),
    );
    if (address == null || address.trim().isEmpty) return;
    await _import(address);
  }

  Future<void> _importFile() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: '组件脚本',
          extensions: ['js', 'json', 'rex'],
        ),
      ],
    );
    if (file == null) return;
    await _import(file.path);
  }

  Future<void> _import(String address) async {
    final store = StoreScope.of(context);
    String message;
    try {
      final repo = await WidgetCenter.importAddress(store, address);
      message = repo == null ? '没有导入任何组件' : '已导入 ${repo.displayName}';
    } on FormatException catch (error) {
      message = error.message;
    } on Object catch (error) {
      message = '$error';
    }
    if (!mounted) return;
    setState(() => _notice = message);
    _reload();
  }

  Future<void> _restoreBuiltins() async {
    final store = StoreScope.of(context);
    String message;
    try {
      final count = await WidgetCenter.restoreBuiltins(store);
      message = count == 0 ? '内置组件都已存在' : '已恢复 $count 个内置组件';
    } on FormatException catch (error) {
      message = error.message;
    } on Object catch (error) {
      message = '恢复内置组件失败：$error';
    }
    if (!mounted) return;
    setState(() => _notice = message);
    _reload();
  }

  Future<void> _deleteRepo(WidgetRepo repo) async {
    final store = StoreScope.of(context);
    final confirmed = await showLcbConfirmDialog(
      context: context,
      title: '删除组件仓库',
      message: '组件仓库或数据源已被删除；用到这些组件的页面区域会显示加载失败。',
      confirmLabel: '删除',
    );
    if (confirmed != true) return;
    await WidgetCenter.deleteRepo(store, repo.id);
    _reload();
  }

  Future<void> _group(WidgetInfo widget) async {
    final store = StoreScope.of(context);
    final group = await showRemoteDialog<String>(
      context: context,
      builder: (_) => _GroupDialog(current: widget.group),
    );
    if (group == null) return;
    await WidgetCenter.setWidgetGroup(store, widget.id, group);
    _reload();
  }

  Future<void> _proxy() async {
    final store = StoreScope.of(context);
    final value = await showRemoteDialog<WidgetProxy>(
      context: context,
      builder: (_) => _ProxyDialog(current: WidgetCenter.proxy(store)),
    );
    if (value == null) return;
    await WidgetCenter.setProxy(store, value);
    if (!mounted) return;
    setState(() => _notice = value.enabled ? '组件网络已改走代理' : '组件代理已关闭');
  }

  Future<void> _logs() async {
    final lines = WidgetCenter.recentLogs(StoreScope.of(context));
    if (!mounted) return;
    await showRemoteDialog<void>(
      context: context,
      builder: (_) => _LogsDialog(lines: lines),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Heading('组件仓库与自定义首页页面'),
        _card([
          _row(
            icon: CupertinoIcons.link,
            title: '导入组件仓库',
            subtitle: '填写组件脚本地址（.js / .rex），或列出多个地址的 JSON 仓库索引',
            onTap: _importAddress,
          ),
          _row(
            icon: CupertinoIcons.folder,
            title: '选择组件脚本',
            subtitle: '从本地文件导入 .js / .json / .rex',
            onTap: _importFile,
          ),
          _row(
            icon: Icons.network_check,
            title: '组件代理',
            subtitle: '只代理组件脚本发出的请求。配置只保存在本机',
            onTap: _proxy,
          ),
          _row(
            icon: CupertinoIcons.doc_text,
            title: '组件日志',
            subtitle: '本次启动后组件输出的信息',
            onTap: _logs,
          ),
          _row(
            icon: CupertinoIcons.arrow_counterclockwise,
            title: '恢复内置组件库',
            subtitle: '随应用更新；删除后可在组件页恢复',
            onTap: _restoreBuiltins,
          ),
        ]),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
            child: Text(
              _notice!,
              key: const ValueKey('widget-repo-message'),
              style: TextStyle(fontSize: LcbType.body, color: LcbColors.sysBlue),
            ),
          ),
        const SizedBox(height: 16),
        if (_repos.isEmpty)
          Padding(
padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Text(
              '还没有导入组件仓库',
              style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.textSecondary),
            ),
          ),
        for (final repo in _repos) ...[
          _card([
            _row(
              icon: CupertinoIcons.square_stack_3d_down_right,
              title: repo.displayName,
              subtitle: '${repo.widgetIds.length} 个组件 · ${repo.address}',
              value: '删除',
              onTap: () => _deleteRepo(repo),
            ),
          ]),
          const SizedBox(height: 12),
        ],
        if (_widgets.isNotEmpty) ...[
          const _Heading('组件'),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: SizedBox(
              height: 34,
              child: TextField(
                onChanged: (value) => setState(() => _query = value.trim()),
                decoration: const InputDecoration(
                  hintText: '搜索组件名称',
                  prefixIcon: Icon(Icons.search, size: 16),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ),
        ],
        for (final widget in _widgets.where(
          (widget) =>
              _query.isEmpty ||
              widget.displayName.contains(_query) ||
              widget.group.contains(_query),
        )) ...[
          _card([
            _row(
              icon: Icons.extension,
              title: widget.displayName,
              subtitle: widget.group.isEmpty
                  ? '${widget.modules.length} 个数据源 · 未分组'
                  : '${widget.modules.length} 个数据源 · ${widget.group}',
              value: '分组',
              iconUrl: widget.icon,
              onTap: () => _group(widget),
            ),
          ]),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _card(List<Widget> rows) => DecoratedBox(
    decoration: BoxDecoration(
      color: LcbColors.card,
      borderRadius: BorderRadius.circular(LcbRadius.panel),
    ),
    child: Column(children: rows),
  );

  Widget _row({
    required IconData icon,
    required String title,
    required String subtitle,
    String? value,
    String? iconUrl,
    required VoidCallback onTap,
  }) => ClickGestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: SizedBox(
      height: LcbMetrics.settingsRowHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            iconUrl != null && iconUrl.isNotEmpty
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(LcbRadius.chip),
                    child: Image.network(
                      iconUrl,
                      width: 24,
                      height: 24,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.extension,
                        size: 18,
                        color: LcbColors.sysPurple,
                      ),
                    ),
                  )
                : Icon(icon, size: 18, color: LcbColors.sysPurple),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: LcbType.subtitle,
                      fontWeight: FontWeight.w600,
                      color: LcbColors.text,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: LcbType.caption,
                      color: LcbColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (value != null)
              Text(
                value,
                style: TextStyle(fontSize: LcbType.caption, color: LcbColors.sysBlue),
              ),
          ],
        ),
      ),
    ),
  );
}

/// 1.1.9「组件日志」弹框：真实日志只读展示，右上关闭钮是唯一退出入口。
/// 空态文案「本次启动后组件还没有输出日志」取自 1.1.9 明文（13953 行）。
class _LogsDialog extends StatelessWidget {
  const _LogsDialog({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) => LcbDialogShell(
    shellKey: widgetLogsShellKey,
    closeKey: widgetLogsCloseKey,
    title: '组件日志',
    bottomPadding: 20,
    child: Column(
      key: widgetLogsContentKey,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: LcbDialogShell.titleGap),
        Container(
          height: 320,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: LcbColors.dialogGroup,
            borderRadius: BorderRadius.circular(LcbRadius.panel),
          ),
          child: lines.isEmpty
              ? Center(
                  child: Text(
                    '本次启动后组件还没有输出日志',
                    style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.textSecondary),
                  ),
                )
              : SingleChildScrollView(
                  child: Text(
                    lines.join('\n'),
                    style: const TextStyle(fontSize: LcbType.caption, fontFamily: 'monospace'),
                  ),
                ),
        ),
      ],
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
    child: Text(
      text,
      style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.settingsQuiet),
    ),
  );
}

/// 1.1.9「组件 → 从地址导入」弹框的样式断言锚点。
const addressDialogShellKey = Key('widget_repo_address_shell');
const addressDialogCloseKey = Key('widget_repo_address_close');
const addressDialogConfirmKey = Key('widget_repo_address_confirm');
const addressDialogFieldKey = Key('widget_repo_address_field');

/// 1.1.9「组件 → 从地址导入」同款：说明 + 浅灰输入框 + 整条紫按钮。
/// 外壳、关闭钮、标题间距、按钮样式全部走 [LcbDialogShell]，不再单拼裸 Dialog。
class _AddressDialog extends StatefulWidget {
  const _AddressDialog();

  @override
  State<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<_AddressDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LcbDialogShell(
      shellKey: addressDialogShellKey,
      closeKey: addressDialogCloseKey,
      title: '导入组件仓库',
      bottomPadding: 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: LcbDialogShell.titleGap),
          Text(
            '填写组件脚本（.js / .rex）的地址，也可以是列出多个组件地址的 JSON 仓库索引。'
            'REXENC 模块会提交到 Rex 解密服务自动处理。只安装来源可信的组件：组件可以访问网络。',
            style: TextStyle(
              fontSize: LcbType.body,
              height: 1.45,
              color: LcbColors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            key: addressDialogFieldKey,
            height: 48,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: LcbColors.dialogField,
              borderRadius: BorderRadius.circular(LcbRadius.card),
            ),
            child: TextField(
              controller: _controller,
              autofocus: true,
              maxLines: 1,
              decoration: InputDecoration(
                hintText: 'https://example.com/widgets/demo.js',
                hintStyle: TextStyle(fontSize: LcbType.title, color: LcbColors.fieldHint),
                icon: Icon(Icons.link, size: 17, color: LcbColors.quietLabel),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              style: TextStyle(fontSize: LcbType.title, color: LcbColors.dialogTitle),
            ),
          ),
          const SizedBox(height: 22),
          LcbDialogButton(
            key: addressDialogConfirmKey,
            label: '导入',
            onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          ),
        ],
      ),
    );
  }
}

/// 组件分组弹框的样式断言锚点。
const groupDialogShellKey = Key('widget_repo_group_shell');
const groupDialogCloseKey = Key('widget_repo_group_close');
const groupDialogConfirmKey = Key('widget_repo_group_confirm');
const groupDialogFieldKey = Key('widget_repo_group_field');

/// 1.1.9「组件分组」输入弹框：浅灰输入框 + 整条紫按钮，走统一外壳。
class _GroupDialog extends StatefulWidget {
  const _GroupDialog({required this.current});

  final String current;

  @override
  State<_GroupDialog> createState() => _GroupDialogState();
}

class _GroupDialogState extends State<_GroupDialog> {
  late final _controller = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LcbDialogShell(
      shellKey: groupDialogShellKey,
      closeKey: groupDialogCloseKey,
      title: '组件分组',
      bottomPadding: 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: LcbDialogShell.titleGap),
          Container(
            key: groupDialogFieldKey,
            height: 48,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: LcbColors.dialogField,
              borderRadius: BorderRadius.circular(LcbRadius.card),
            ),
            child: TextField(
              controller: _controller,
              autofocus: true,
              maxLines: 1,
              decoration: InputDecoration(
                hintText: '分组名称',
                hintStyle: TextStyle(fontSize: LcbType.title, color: LcbColors.fieldHint),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              style: TextStyle(fontSize: LcbType.title, color: LcbColors.dialogTitle),
            ),
          ),
          const SizedBox(height: 22),
          LcbDialogButton(
            key: groupDialogConfirmKey,
            label: '保存',
            onPressed: () => Navigator.of(context).pop(_controller.text),
          ),
        ],
      ),
    );
  }
}

/// 组件代理弹框的样式断言锚点。
const proxyDialogShellKey = Key('widget_repo_proxy_shell');
const proxyDialogCloseKey = Key('widget_repo_proxy_close');
const proxyDialogConfirmKey = Key('widget_repo_proxy_confirm');
const proxyDialogUrlKey = Key('widget_repo_proxy_url');
const proxyDialogUserKey = Key('widget_repo_proxy_user');
const proxyDialogPassKey = Key('widget_repo_proxy_pass');

/// 1.1.9「组件代理」输入弹框：三个浅灰输入框 + 说明 + 整条紫按钮，走统一外壳。
class _ProxyDialog extends StatefulWidget {
  const _ProxyDialog({required this.current});

  final WidgetProxy current;

  @override
  State<_ProxyDialog> createState() => _ProxyDialogState();
}

class _ProxyDialogState extends State<_ProxyDialog> {
  late final _url = TextEditingController(text: widget.current.url);
  late final _user = TextEditingController(text: widget.current.username);
  late final _pass = TextEditingController(text: widget.current.password);

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Widget _field({
    required Key key,
    required TextEditingController controller,
    required String hint,
    bool obscure = false,
  }) => Container(
    key: key,
    height: 48,
    alignment: Alignment.centerLeft,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    decoration: BoxDecoration(
      color: LcbColors.dialogField,
      borderRadius: BorderRadius.circular(LcbRadius.card),
    ),
    child: TextField(
      controller: controller,
      obscureText: obscure,
      maxLines: 1,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(fontSize: LcbType.title, color: LcbColors.fieldHint),
        border: InputBorder.none,
        isDense: true,
        contentPadding: EdgeInsets.zero,
      ),
      style: TextStyle(fontSize: LcbType.title, color: LcbColors.dialogTitle),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return LcbDialogShell(
      shellKey: proxyDialogShellKey,
      closeKey: proxyDialogCloseKey,
      title: '组件代理',
      bottomPadding: 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: LcbDialogShell.titleGap),
          _field(
            key: proxyDialogUrlKey,
            controller: _url,
            hint: '代理地址 · http://127.0.0.1:7890',
          ),
          const SizedBox(height: 10),
          _field(
            key: proxyDialogUserKey,
            controller: _user,
            hint: '账号（可不填）',
          ),
          const SizedBox(height: 10),
          _field(
            key: proxyDialogPassKey,
            controller: _pass,
            hint: '密码（可不填）',
            obscure: true,
          ),
          const SizedBox(height: 14),
          Text(
            '只代理这个组件脚本发出的请求；支持 HTTP、HTTPS、SOCKS5 和账号密码。配置只保存在本机，不随备份或同步传输。\n电脑版的组件代理暂不支持 SOCKS5，请改用 HTTP 代理。',
            style: TextStyle(
              fontSize: LcbType.label,
              height: 1.4,
              color: LcbColors.textSecondary,
            ),
          ),
          const SizedBox(height: 20),
          LcbDialogButton(
            key: proxyDialogConfirmKey,
            label: '保存',
            onPressed: () => Navigator.of(context).pop(
              WidgetProxy(
                url: _url.text.trim(),
                username: _user.text.trim(),
                password: _pass.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
