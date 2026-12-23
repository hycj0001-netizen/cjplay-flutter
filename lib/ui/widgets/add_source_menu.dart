import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/emby_client.dart';
import '../../services/ios_folder_picker.dart';
import '../../services/webdav_client.dart';
import '../../services/script_runtime.dart' show isCatBundleAddress;
import '../../services/source_import.dart';
import '../../services/zip_package.dart'
    show scanZipConfigs, zipPackageName;
import 'lcb_dialog_shell.dart';
import 'source_dialogs.dart';
import 'zip_import_dialog.dart'
    show showZipImportDialog;
import 'package:lai_cui_ba/ui/widgets/remote_dialog_scope.dart';
import 'package:lai_cui_ba/ui/widgets/remote_focusable.dart';

/// The entries of the original's 添加资源 sheet, in its three groups. WebDAV is
/// ours: the original shipped no share-based source, and the entry sits with
/// the servers because that is what a share is.
enum AddSourceAction {
  emby,
  jellyfin,
  webdav,
  tvboxUrl,
  liveUrl,
  pasteText,
  importFiles,
  importLive,
  importFolder,
  importZip,
}

/// Opens 添加资源 and runs whatever the user picked.
///
/// Group and wording mirror the original 1.0.6 sheet. Four of the nine entries
/// finish entirely on this machine (imports); the rest either record what the
/// user typed for a later networked step or say plainly that the step needs one.
Future<void> showAddSourceMenu(BuildContext context) async {
  final action = await showRemoteDialog<AddSourceAction>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => const _AddSourceMenu(),
  );
  if (action == null || !context.mounted) return;
  _run(context, action);
}

/// Dispatches without awaiting: every branch is fire-and-forget from here, so
/// the context is used exactly once and there is no async gap to guard.
void _run(BuildContext context, AddSourceAction action) {
  switch (action) {
    case AddSourceAction.pasteText:
      unawaited(showAddSourceDialog(context));
    case AddSourceAction.emby:
    case AddSourceAction.jellyfin:
      unawaited(
        _showServerForm(
          context,
          type: action == AddSourceAction.emby ? 'emby' : 'jellyfin',
          title: action == AddSourceAction.emby
              ? 'Emby 服务器'
              : '飞牛影视 / Jellyfin',
          hint: action == AddSourceAction.emby
              ? 'http://192.168.1.10:8096'
              : 'http://192.168.1.10:5666',
        ),
      );
    case AddSourceAction.webdav:
      unawaited(
        _showServerForm(
          context,
          type: 'webdav',
          title: 'WebDAV / AList 网盘',
          hint: 'http://192.168.1.10:5244/dav',
        ),
      );
    case AddSourceAction.tvboxUrl:
      unawaited(
        _showUrlForm(
          context,
          type: 'tvbox',
          title: 'TVBox 影视源',
          nameHint: '名称（如：某某接口）',
          urlHint: '配置地址，例如 https://example.com/config.json',
          note: '地址会先存下来；点「检测」联网拉取站点，站点是 Python 源的会自动跑起来。',
        ),
      );
    case AddSourceAction.liveUrl:
      unawaited(
        _showUrlForm(
          context,
          type: 'live',
          title: '直播频道',
          nameHint: '名称（如：自家 IPTV）',
          urlHint: 'M3U / TXT 直播列表地址',
          note: '地址会先存下来。解析频道需要联网。',
        ),
      );
    case AddSourceAction.importFiles:
      unawaited(_importFiles(context));
    case AddSourceAction.importLive:
      unawaited(_importLiveFiles(context));
    case AddSourceAction.importFolder:
      unawaited(_importFolder(context));
    case AddSourceAction.importZip:
      unawaited(_importZip(context));
  }
}

// ---------------------------------------------------------------------------
// Imports
// ---------------------------------------------------------------------------

/// [cjplay fork] 导入失败时的可见提示。旧代码没有 try/catch：读取/落盘失败会变成
/// 未捕获异步异常，用户看到的只是“选了文件后没任何反应”，也没有提示。
void _showImportError(BuildContext context, Object error) {
  debugPrint('cjplay import failed: $error');
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text('导入失败：$error'),
      duration: const Duration(seconds: 8),
    ),
  );
}

Future<void> _importFiles(BuildContext context) async {
  const group = XTypeGroup(label: '源文件', extensions: importableExtensions);
  try {
    final files = await openFiles(acceptedTypeGroups: [group]);
    if (files.isEmpty || !context.mounted) return;
    final outcome = await importPaths(files.map((file) => file.path));
    if (!context.mounted) return;
    await _finishImport(context, outcome);
  } on Object catch (error) {
    if (context.mounted) _showImportError(context, error);
  }
}

Future<void> _importLiveFiles(BuildContext context) async {
  const group = XTypeGroup(label: '直播列表', extensions: ['m3u', 'm3u8', 'txt']);
  try {
    final files = await openFiles(acceptedTypeGroups: [group]);
    if (files.isEmpty || !context.mounted) return;
    final outcome = await importPaths(files.map((file) => file.path));
    if (!context.mounted) return;
    await _finishImport(context, outcome);
  } on Object catch (error) {
    if (context.mounted) _showImportError(context, error);
  }
}

Future<void> _importFolder(BuildContext context) async {
  try {
    // file_selector_ios 未实现 getDirectoryPath（会抛 UnimplementedError）；
    // iOS 走 Runner 原生 UIDocumentPicker（选择后复制到临时目录再递归导入）。
    final dir = Platform.isIOS
        ? await pickIosFolder()
        : await getDirectoryPath(confirmButtonText: '导入这个文件夹');
    if (dir == null || !context.mounted) return;
    final outcome = await importDirectory(dir);
    if (!context.mounted) return;
    await _finishImport(context, outcome);
  } on Object catch (error) {
    if (context.mounted) _showImportError(context, error);
  }
}

Future<void> _importZip(BuildContext context) async {
  const group = XTypeGroup(label: 'ZIP 本地包', extensions: ['zip']);
  try {
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file == null || !context.mounted) return;
    await importZipPath(context, file.path);
  } on Object catch (error) {
    if (context.mounted) _showImportError(context, error);
  }
}

/// 导入一个已在本地的 ZIP 包：列出配置让用户勾选、导入、切到第一份并提示。
/// 本地文件选择与应用市场「本地源更新」下载完成后都走这一条，行为保持一致。
Future<void> importZipPath(BuildContext context, String path) async {
  // 原版流程：先列出包里的配置让用户勾选，再决定导入哪几份。
  final scan = await scanZipConfigs(path);
  if (!context.mounted) return;
  if (!scan.ok || scan.configs.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(scan.error ?? '包里没有可导入的配置')),
    );
    return;
  }
  final packageName = zipPackageName(path);
  final selected = await showZipImportDialog(
    context,
    packageName: packageName,
    configs: scan.configs,
    dependencyCount: scan.dependencyCount,
  );
  if (!context.mounted || selected == null || selected.isEmpty) return;

  final outcome = await importZipConfigs(
    path,
    selected,
    packageName: packageName,
  );
  if (!context.mounted) return;
  if (outcome.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(outcome.summary)),
    );
    return;
  }

  final store = StoreScope.of(context);
  String? firstId;
  for (final source in outcome.sources) {
    final id = await store.addSource(source);
    firstId ??= id;
  }
  // 原版导入后自动切到第一份配置并 Toast「已切换到 …」。
  if (firstId != null) {
    await store.selectSource(firstId);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已切换到 ${outcome.sources.first.name}')),
    );
  }
}

/// Stores every source an import produced and reports what happened.
///
/// A batch lands in one flat list, which is exactly when a group helps, so a
/// multi-source import asks for one first: 原版「可以把这批资源直接放进同一个分组，
/// 留空则继续按资源类型自动分组」. A single source never asks -- grouping one
/// card would only add a header around it.
Future<void> _finishImport(BuildContext context, ImportOutcome outcome) async {
  final store = StoreScope.of(context);
  var group = '';
  if (outcome.sources.length > 1 && context.mounted) {
    group =
        await showImportGroupForm(
          context,
          count: outcome.sources.length,
          existing: store.customGroups,
        ) ??
        '';
  }
  final addedIds = <String>[];
  for (final source in outcome.sources) {
    final id = await store.addSource(source);
    addedIds.add(id);
    if (group.isNotEmpty) await store.setSourceGroup(id, group);
  }
  // [cjplay fork] 只导入了一个源时自动设为当前资源，让首页直接加载/显示它，
  // 不再停在添加面板里看起来“没反应”。
  if (addedIds.length == 1) {
    try {
      await store.selectSource(addedIds.first);
    } on Object catch (error) {
      debugPrint('cjplay selectSource failed: $error');
    }
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        group.isEmpty ? outcome.summary : '${outcome.summary}，已放进「$group」',
      ),
      duration: Duration(seconds: outcome.skipped.isEmpty ? 3 : 5),
    ),
  );
}

/// Asks which group a batch import belongs in. Returns null when dismissed --
/// the files were already picked, so a dismiss still means "import them, just
/// not grouped".
Future<String?> showImportGroupForm(
  BuildContext context, {
  required int count,
  required List<String> existing,
}) {
  return showRemoteDialog<String>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => _ImportGroupForm(count: count, existing: existing),
  );
}

class _ImportGroupForm extends StatefulWidget {
  const _ImportGroupForm({required this.count, required this.existing});

  final int count;
  final List<String> existing;

  @override
  State<_ImportGroupForm> createState() => _ImportGroupFormState();
}

class _ImportGroupFormState extends State<_ImportGroupForm> {
  final _group = TextEditingController();

  @override
  void dispose() {
    _group.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _sheet(
      title: '放进同一个分组',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '这批 ${widget.count} 个资源可以放进同一个分组，留空则继续按资源类型'
            '自动分组。',
            style: _noteStyle().copyWith(fontSize: LcbType.bodyLarge, height: 1.6),
          ),
          const SizedBox(height: 14),
          LcbDialogField(
            controller: _group,
            hint: '分组名称（留空按类型自动分组）',
            icon: CupertinoIcons.folder,
            onChanged: (_) => setState(() {}),
          ),
          if (widget.existing.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in widget.existing)
                  RemoteGestureDetector(
                    onTap: () => setState(() => _group.text = name),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: LcbColors.card,
                        borderRadius: BorderRadius.circular(LcbRadius.sm),
                      ),
                      child: Text(
                        name,
                        style: TextStyle(
                          fontSize: LcbType.body,
                          color: LcbColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          LcbDialogButton(
            label: '导入 ${widget.count} 个资源',
            onPressed: () => Navigator.of(context).pop(_group.text.trim()),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Forms
// ---------------------------------------------------------------------------

const _sheetWidth = 558.0;

Widget _sheet({required String title, required Widget child}) => LcbDialogShell(
  title: title,
  width: _sheetWidth,
  bottomPadding: 18,
  // 和一级菜单一样限高 + 可滚动：二级表单字段多时（尤其 TV 矮视口）
  // 也不能把末尾的按钮裁掉。
  child: LayoutBuilder(
    builder: (context, constraints) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: constraints.maxHeight),
      child: SingleChildScrollView(
        child: Padding(
          // 原版灰底输入行距白卡左右各 20：外壳已占 16，这里再补 4。
          padding: const EdgeInsets.fromLTRB(
            4,
            LcbDialogShell.titleGap,
            4,
            0,
          ),
          child: child,
        ),
      ),
    ),
  ),
);

TextStyle _noteStyle() => TextStyle(
  fontSize: LcbType.label,
  height: 1.5,
  color: LcbColors.settingsQuiet,
);

/// A name + address form. Used by TVBox 地址 and 直播频道, where all this build
/// can honestly do is keep what the user typed.
Future<void> _showUrlForm(
  BuildContext context, {
  required String type,
  required String title,
  required String nameHint,
  required String urlHint,
  required String note,
}) {
  return showRemoteDialog<void>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => _UrlForm(
      type: type,
      title: title,
      nameHint: nameHint,
      urlHint: urlHint,
      note: note,
    ),
  );
}

class _UrlForm extends StatefulWidget {
  const _UrlForm({
    required this.type,
    required this.title,
    required this.nameHint,
    required this.urlHint,
    required this.note,
  });

  final String type;
  final String title;
  final String nameHint;
  final String urlHint;
  final String note;

  @override
  State<_UrlForm> createState() => _UrlFormState();
}

class _UrlFormState extends State<_UrlForm> {
  final _name = TextEditingController();
  final _url = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final store = StoreScope.of(context);
    final url = _url.text.trim();
    final name = _name.text.trim();
    if (url.isEmpty) return;
    // 影视源表单也收猫源订阅：地址是 .md5 / index.js 时落 cat，身份当场说真话，
    // 不必等检测或迁移再来纠正。其余表单（直播/挂载）的 type 原样保留。
    final type = widget.type == 'tvbox' && isCatBundleAddress(url)
        ? 'cat'
        : widget.type;
    await store.addSource(
      SourceInfo(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        type: type,
        name: name.isEmpty ? widget.title : name,
        url: url,
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已添加「${name.isEmpty ? widget.title : name}」，地址已保存'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _sheet(
      title: widget.title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LcbDialogField(
            controller: _name,
            hint: widget.nameHint,
            icon: CupertinoIcons.at,
          ),
          const SizedBox(height: 12),
          LcbDialogField(
            controller: _url,
            hint: widget.urlHint,
            icon: CupertinoIcons.link,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          LcbDialogButton(label: '添加', onPressed: _save),
          const SizedBox(height: 10),
          LcbDialogNote(text: widget.note),
        ],
      ),
    );
  }
}

/// Emby / Jellyfin: address + account. The password is deliberately not stored
/// -- there is no token to store it against until the mount layer exists.
Future<void> _showServerForm(
  BuildContext context, {
  required String type,
  required String title,
  required String hint,
}) {
  return showRemoteDialog<void>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => _ServerForm(type: type, title: title, hint: hint),
  );
}

class _ServerForm extends StatefulWidget {
  const _ServerForm({
    required this.type,
    required this.title,
    required this.hint,
  });

  final String type;
  final String title;
  final String hint;

  @override
  State<_ServerForm> createState() => _ServerFormState();
}

class _ServerFormState extends State<_ServerForm> {
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  bool _busy = false;
  String? _error;

  /// Logs in for real, then keeps the token and drops the password.
  ///
  /// Saving a mount without a successful login would produce a source that
  /// looks configured and answers nothing -- the exact "added but broken" state
  /// the card's 未连接 label exists to avoid. So the dialog stays open on
  /// failure and says why, and only a server that returned a token is saved.
  Future<void> _save() async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final url = _url.text.trim();
    final name = _name.text.trim();
    final user = _user.text.trim();
    final password = _password.text;

    if (_busy) return;
    if (url.isEmpty) {
      setState(() => _error = '要填服务器地址');
      return;
    }
    if (widget.type != 'webdav' && (user.isEmpty || password.isEmpty)) {
      setState(() => _error = '要填账号和密码才能登录，密码不会被保存');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    // A WebDAV share has no login to exchange for a token: the credential is
    // the only way in, so it is stored and replayed as Basic auth. The probe is
    // what makes the save honest -- a path that cannot be listed is refused
    // here instead of becoming a source that answers nothing.
    if (widget.type == 'webdav') {
      final client = WebDavClient(
        baseUrl: url,
        username: user,
        password: password,
        sourceName: name.isEmpty ? widget.title : name,
      );
      try {
        final report = await client.probe();
        if (report.ok != true) {
          if (!mounted) return;
          setState(() {
            _busy = false;
            _error = report.error ?? report.note ?? '连不上这个目录';
          });
          return;
        }
      } finally {
        client.close();
      }

      await store.addSource(
        SourceInfo(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          type: 'webdav',
          name: name.isEmpty ? widget.title : name,
          url: url,
          username: user,
          password: password,
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text('已连接「${name.isEmpty ? widget.title : name}」并添加'),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    EmbyAuth auth;
    try {
      auth = await EmbyClient.authenticate(
        baseUrl: url,
        username: user,
        password: password,
      );
    } on EmbyException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '登录失败：$e';
      });
      return;
    }

    await store.addSource(
      SourceInfo(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        type: widget.type,
        name: name.isEmpty ? widget.title : name,
        url: url,
        username: user,
        token: auth.token,
        tokenUserId: auth.userId,
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text('已登录「${name.isEmpty ? widget.title : name}」并添加'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _sheet(
      title: widget.title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LcbDialogField(
            controller: _name,
            hint: '名称（可不填）',
            icon: CupertinoIcons.at,
          ),
          const SizedBox(height: 12),
          LcbDialogField(
            controller: _url,
            hint: '服务器地址，例如 ${widget.hint}',
            icon: CupertinoIcons.link,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          LcbDialogField(
            controller: _user,
            hint: '用户名（可不填）',
            icon: CupertinoIcons.person,
          ),
          const SizedBox(height: 12),
          LcbDialogField(
            controller: _password,
            hint: widget.type == 'webdav' ? '密码（保存在本机配置里，用于每次访问）' : '密码（不保存）',
            icon: CupertinoIcons.lock,
            obscureText: true,
          ),
          const SizedBox(height: 12),
          LcbDialogButton(
            label: _busy ? (widget.type == 'webdav' ? '正在连接…' : '正在登录…') : '添加',
            onPressed: _save,
          ),
          const SizedBox(height: 10),
          const LcbDialogNote(
            text: '点「添加」时会真正登录一次；成功后只保存登录令牌，密码不写入本机。',
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            LcbDialogNote(
              key: const ValueKey('server-form-error'),
              text: _error!,
              color: LcbColors.sysRed,
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The sheet
// ---------------------------------------------------------------------------

class _AddSourceMenu extends StatelessWidget {
  const _AddSourceMenu();

  @override
  Widget build(BuildContext context) {
    // 1.1.9 原版（1360x859 窗口）量取：白卡 558 宽，标题行 24，标题下 15
    // 间距，可见内容约 661；九项原版条目后面是本项目保留的 WebDAV 超越项，
    // 内容超高时在这块区域里滚动，卡片本身不再撑破矮视口。
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < 600;
    final available = size.height -
        48 - // Dialog 上下各 24
        16 - // 外壳上内边距
        LcbDialogShell.titleHeight -
        12; // 外壳下内边距
    final contentHeight = math.min(661.0, math.max(180.0, available));
    return LcbDialogShell(
      width: compact ? double.maxFinite : 558,
      shellKey: const ValueKey('add-source-shell'),
      closeKey: const ValueKey('add-source-close'),
      title: '添加资源',
      bottomPadding: 12,
      child: SizedBox(
        key: const ValueKey('add-source-content'),
        height: contentHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: LcbDialogShell.titleGap),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _GroupLabel('媒体服务器', group: 'media'),
                    _Group(
                      group: 'media',
                      rows: [
                        _MenuRow(
                          icon: CupertinoIcons.tv,
                          color: LcbColors.sysGreen,
                          title: 'Emby 服务器',
                          subtitle: '用账号登录自己的或朋友分享的 Emby',
                          action: AddSourceAction.emby,
                        ),
                        _MenuRow(
                          icon: CupertinoIcons.play_circle_fill,
                          color: LcbColors.sysBlue,
                          title: '飞牛影视 / Jellyfin',
                          subtitle: '飞牛 NAS（fnOS）影视与 Jellyfin 服务器',
                          action: AddSourceAction.jellyfin,
                        ),
                        // 超越项：原版没有网盘源，保留用户已有的 WebDAV 能力。
                        _MenuRow(
                          icon: CupertinoIcons.folder_fill,
                          color: LcbColors.sysIndigo,
                          title: 'WebDAV / AList 网盘',
                          subtitle: 'AList、群晖、坚果云等共享目录，按目录当片单',
                          action: AddSourceAction.webdav,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const _GroupLabel('影视源', group: 'source'),
                    _Group(
                      group: 'source',
                      rows: [
                        _MenuRow(
                          icon: CupertinoIcons.square_stack_3d_up,
                          color: LcbColors.sysBlueDark,
                          title: 'TVBox 影视源',
                          subtitle: 'jar、js、Python、采集站与远程接口，兼容环境自动启动',
                          action: AddSourceAction.tvboxUrl,
                        ),
                        _MenuRow(
                          icon: CupertinoIcons.waveform_path_ecg,
                          color: LcbColors.sysOrange,
                          title: '直播频道',
                          subtitle: 'M3U / TXT 直播列表地址',
                          action: AddSourceAction.liveUrl,
                        ),
                        _MenuRow(
                          icon: CupertinoIcons.doc_text,
                          color: LcbColors.sysSky,
                          title: '粘贴站点 / 配置文本',
                          subtitle: '配置里的一个或几个站点（{"key":"...","api":"..."}，含 .js 源），或整份配置 JSON',
                          action: AddSourceAction.pasteText,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const _GroupLabel('从本地导入', group: 'local'),
                    _Group(
                      group: 'local',
                      rows: [
                        _MenuRow(
                          icon: CupertinoIcons.arrow_down_doc_fill,
                          color: LcbColors.sysIndigo,
                          title: '导入文件',
                          subtitle: 'py / js / TVBox 配置 / 直播列表，可多选',
                          action: AddSourceAction.importFiles,
                        ),
                        _MenuRow(
                          icon: CupertinoIcons.waveform_path_ecg,
                          color: LcbColors.sysOrange,
                          title: '导入直播列表文件',
                          subtitle: '本地 M3U / TXT 直播源，可多选',
                          action: AddSourceAction.importLive,
                        ),
                        _MenuRow(
                          icon: CupertinoIcons.folder_fill,
                          color: LcbColors.sysPurple,
                          title: '导入文件夹里的源',
                          subtitle: '递归导入文件夹中的 py / js / json / txt / m3u / 猫源 bundle',
                          action: AddSourceAction.importFolder,
                        ),
                        _MenuRow(
                          icon: CupertinoIcons.archivebox_fill,
                          color: LcbColors.sysGray,
                          title: '从 ZIP 本地包导入',
                          subtitle: 'TVBox 本地包、猫源本地包、drpy-node（DS）本地包（需 Node.js 插件）',
                          action: AddSourceAction.importZip,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text, {required this.group});

  final String text;
  final String group;

  @override
  Widget build(BuildContext context) {
    // 1.1.9 量取：分组题注墨迹距白卡左边 25px，外壳内边距 16，再缩进 9。
    return Padding(
      key: ValueKey('add-source-group-$group'),
      padding: const EdgeInsets.only(left: 9, bottom: 8),
      child: Text(
        text,
        style: TextStyle(fontSize: LcbType.caption, color: LcbColors.settingsQuiet),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.group, required this.rows});

  final String group;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    // 原版分组卡是 #F6F6F8、圆角 12，行间 #EDEDF0 细线左右缩进 65/16。
    return DecoratedBox(
      decoration: BoxDecoration(
        color: LcbColors.card,
        borderRadius: BorderRadius.circular(LcbRadius.card),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(
                key: ValueKey('add-source-divider-$group-$i'),
                height: 1,
                thickness: 1,
                indent: 65,
                endIndent: 16,
                color: LcbColors.dialogDivider,
              ),
            rows[i],
          ],
        ],
      ),
    );
  }
}

class _MenuRow extends StatefulWidget {
  const _MenuRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.action,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final AddSourceAction action;

  @override
  State<_MenuRow> createState() => _MenuRowState();
}

class _MenuRowState extends State<_MenuRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: RemoteGestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).pop(widget.action),
        child: Container(
          key: ValueKey('add-source-row-${widget.action.name}'),
          // 1.1.9 量取：图标 36px，左距分组卡 15px，图标到文字 15px，
          // 单行行高约 68px；副标题折行的「粘贴站点」自然会更高。
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 16),
          decoration: BoxDecoration(
            color: _hover ? LcbColors.dialogHover : null,
            borderRadius: BorderRadius.circular(LcbRadius.control),
          ),
          child: Row(
            children: [
              Container(
                key: ValueKey('add-source-icon-${widget.action.name}'),
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                ),
                child: Icon(widget.icon, size: 18, color: Colors.white),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: LcbType.title,
                        fontWeight: FontWeight.w600,
                        color: LcbColors.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: LcbType.caption,
                        color: LcbColors.settingsQuiet,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                CupertinoIcons.chevron_forward,
                size: 15,
                color: LcbColors.sidebarLabel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
