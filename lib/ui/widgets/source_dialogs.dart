import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/config_fetcher.dart';
import '../../services/live_split.dart';
import '../../services/script_runtime.dart';
import '../../services/site_parser.dart';
import '../../services/site_probe.dart';
import '../../services/source_package.dart';
import '../../services/source_probe.dart';
import '../../services/store.dart';
import '../../services/uz_video_split.dart';
import '../pages/ai_repair_page.dart';
import 'choice_dialog.dart';
import 'lcb_dialog_shell.dart';
import 'progress_snackbar.dart';
import 'source_icon_picker.dart';
import 'package:lai_cui_ba/ui/widgets/remote_dialog_scope.dart';
import 'package:lai_cui_ba/ui/widgets/remote_focusable.dart';

/// Source management dialogs.
///
/// The original's 添加资源 sheet offers nine entry points. Eight of them need
/// either the network (fetch a config URL) or the spider runtime (import a jar),
/// so the only one that can be made real today is 粘贴站点 / 配置文本: it parses
/// a document the user already has. Deliberately wired to the real parser rather
/// than to a placeholder, because this is what proves the rest of the pipeline:
/// what is added here is what the search page fans out over.
Future<void> showAddSourceDialog(BuildContext context) {
  return showRemoteDialog<void>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => const _AddSourceDialog(),
  );
}

/// The card's `⋯` menu: 设为当前资源 / 重新检测 / [AI 修复完善] / 编辑 / 删除.
/// 更换图标 and 放进分组 live inside the edit sheet now, so they are not
/// offered here as separate entries.
Future<void> showSourceMenu(BuildContext context, SourceInfo source) async {
  final store = StoreScope.of(context);
  final action = await showRemoteDialog<_SourceAction>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => _SourceMenuDialog(
      source: source,
      isCurrent: store.currentSourceId == source.id,
    ),
  );
  if (action == null || !context.mounted) return;

  switch (action) {
    case _SourceAction.select:
      await store.selectSource(source.id);
    case _SourceAction.recheck:
      if (!context.mounted) return;
      await _recheckSource(context, store, source);
    case _SourceAction.aiRepair:
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AiRepairPage(source: source),
        ),
      );
    case _SourceAction.edit:
      if (!context.mounted) return;
      await showEditSourceDialog(context, source);
    case _SourceAction.delete:
      if (!context.mounted) return;
      await showDeleteSourceDialog(context, source);
  }
}

/// An uzVideo extension catalogue masquerading as a TVBox source carries
/// dozens of private-script sites, so a plain 检测 would fail on the first
/// script instead of ever reading the document. Recognise that document up
/// front and split it into real sources. Returns null for every other source
/// so the caller carries on with its normal branch.
Future<({String line, bool ok})?> _splitUzVideoIfNeeded(
  AppStore store,
  SourceInfo source, {
  FetchResult? fetched,
}) async {
  // Only a top-level config source can be such a catalogue. A cat subscription,
  // script file, live list or mount has its own runtime and must not be pulled
  // through this path just to test for a foreign format.
  if (source.type != 'tvbox' || source.url.trim().isEmpty) return null;
  if (isCatBundleAddress(source.url)) return null;
  // When no bytes are supplied, only pre-check a source that already carries
  // script sites: that is the case where the script branch would fail before
  // the document is ever read. Plain config sources reach the fetch branch
  // below and are checked there without a second request.
  if (fetched == null && store.scriptSitesOf(source).isEmpty) return null;
  final split = await UzVideoSplit.fromUrl(
    source.url,
    idSeed: uzVideoIdSeed(source.url),
    fetched: fetched,
  );
  if (split == null) return null;
  final line = await UzVideoSplit.apply(store, source, split);
  return (line: line, ok: true);
}

/// Writes the document's current site list back over the one stored from the
/// last check. The stored list is a result, not the subscription: it can still
/// name scripts that the line stopped carrying long ago.
///
/// A site the user disabled keeps that choice (matched by key); a homeSite
/// that is gone from the new list falls back to its first site.
Future<SourceInfo> _adoptFetchedSites(
  AppStore store,
  SourceInfo source,
  FetchResult fetched,
) async {
  final previous = {for (final s in source.sites) s.key: s};
  final sites = fetched.sites
      .map(
        (s) => previous.containsKey(s.key)
            ? s.copyWith(enabled: previous[s.key]!.enabled)
            : s,
      )
      .toList(growable: false);
  final home = sites.any((s) => s.key == source.homeSite)
      ? source.homeSite
      : (sites.isEmpty ? '' : sites.first.key);
  final updated = source.copyWith(
    type: fetched.isPureCms ? 'cms' : source.type,
    sites: sites,
    homeSite: home,
    latencyMs: fetched.latencyMs,
    checkedAt: DateTime.now().millisecondsSinceEpoch,
    spider: fetched.spider.isNotEmpty ? fetched.spider : source.spider,
  );
  await store.updateSource(updated);
  // FongMi splits a config's `lives` into separate 直播 cards beside the VOD
  // source. Keep those in sync on every check; ids are stable so a re-check
  // refreshes instead of duplicating them.
  if (fetched.lives.isNotEmpty) {
    await store.syncLiveSources(
      source.id,
      liveGroupBase(source.name, source.groupName),
      fetched.lives,
    );
  }
  return updated;
}

/// Checks [source] and writes the outcome back, with no UI of its own.
///
/// The four branches are the same ones a single-source 检测 walks: a mount asks
/// its server, a 猫源 or script source is *run*, and a plain config document is
/// fetched. Nothing here throws -- a dead source is a result, not an exception --
/// so both 检测 (one card) and 检测全部 (the whole list) can share it.
Future<({String line, bool ok})> probeSourceQuietly(
  AppStore store,
  SourceInfo source,
) async {
  // 直播源问的是「有多少频道」，不是「有多少站点」：它的列表里没有 site 也没有
  // 片名，交给下面任何一条分支都会得到「没有解析到站点」这种冤枉的失败。
  if (source.type == 'live') {
    if (source.url.trim().isEmpty) {
      return (line: '${source.name}：没有直播列表地址', ok: false);
    }
    if (!source.url.trimLeft().toLowerCase().startsWith('http')) {
      return (line: '${source.name}：本地列表已在导入时数过频道', ok: true);
    }
    final report = await store.probeLiveSource(source);
    final detail = report.ok
        ? '${report.showCount} 个频道，${report.latencyMs} ms'
        : report.error!;
    return (line: '${source.name}：$detail', ok: report.ok);
  }

  if (AppStore.isMountSource(source)) {
    if (store.mountClientOf(source) == null) {
      return (line: '${source.name}：还没登录，编辑它重填一次账号', ok: false);
    }
    final report = await store.probeSource(source, '');
    return (line: '${source.name}：${probeSummary(report, mount: true)}', ok: report.ok);
  }

  // 「重新检测」问的是这条线路现在给什么。此前本地可能留着上一次解析出的
  // 站点清单：uzVideo 订阅就曾把一批指向已失效代理的脚本站点存下来，之后
  // 每次检测都卡在下载那些脚本上，哪怕线路本身早已换成普通 CMS 接口。
  // 只对「看起来是配置文档、且本地已有脚本站点」的情况先重读一次；脚本
  // 文件、猫源 bundle、直播列表和本地文件各有自己的运行时，不能被当作配置
  // 重拉。
  FetchResult? fetched;
  final url = source.url.trim();
  if (url.toLowerCase().startsWith('http') &&
      !isScriptApi(url) &&
      !isCatBundleAddress(url) &&
      store.spiderAddressOf(source) == null &&
      store.scriptSitesOf(source).isNotEmpty) {
    fetched = await fetchConfig(url);
    if (!fetched.ok) {
      await store.updateSource(source.copyWith(latencyMs: fetched.latencyMs));
      return (
        line: '${source.name}：${fetched.error ?? fetched.note ?? '没有拉到站点'}',
        ok: false,
      );
    }
    source = await _adoptFetchedSites(store, source, fetched);
  }

  // A previously added uzVideo catalogue may already hold 70+ private-script
  // sites. Check it before the script branch, which would otherwise fail on
  // the first ES-module import and never get to read the document.
  final splitEarly = await _splitUzVideoIfNeeded(store, source, fetched: fetched);
  if (splitEarly != null) return splitEarly;

  final address = store.spiderAddressOf(source);
  if (address != null) {
    if (store.spider == null) {
      return (line: '${source.name}：没有可用的源运行时', ok: false);
    }
    final report = await store.probeSource(source, address);
    return (line: '${source.name}：${probeSummary(report)}', ok: report.ok);
  }

  if (store.scriptSitesOf(source).isNotEmpty) {
    if (store.scripts == null) {
      return (line: '${source.name}：没有脚本运行时', ok: false);
    }
    final report = await store.probeSource(source, '');
    return (line: '${source.name}：${probeSummary(report)}', ok: report.ok);
  }

  // 刚按线路校正过站点，而且新清单里没有脚本站点：结果已经写回 store，
  // 不必再拉一遍同一个地址。
  if (fetched != null && fetched.ok) {
    return (
      line: '${source.name}：${fetched.sites.length} 个站点，${fetched.latencyMs} ms',
      ok: true,
    );
  }

  if (source.url.trim().isEmpty) {
    return (line: '${source.name}：没有配置地址', ok: false);
  }
  if (_isLocalSpider(source)) {
    return (line: '${source.name}：本地 spider 文件不能直接跑', ok: false);
  }

  final result = fetched ?? await fetchConfig(source.url);
  // Newly added catalogues have no sites yet and reach this branch directly;
  // reuse the bytes just fetched rather than pulling them a second time.
  final split = await _splitUzVideoIfNeeded(store, source, fetched: result);
  if (split != null) return split;

  if (!result.ok && !result.isLiveOnly) {
    await store.updateSource(source.copyWith(latencyMs: result.latencyMs));
    return (
      line: '${source.name}：${result.error ?? result.note ?? '没有拉到站点'}',
      ok: false,
    );
  }
  final home = source.homeSite.isNotEmpty
      ? source.homeSite
      : (result.sites.isEmpty ? '' : result.sites.first.key);
  await store.updateSource(
    source.copyWith(
      // A config that turned out to be pure CMS interfaces is not a TVBox
      // source; let the card and the group say what it really is.
      type: result.isPureCms ? 'cms' : source.type,
      sites: result.sites,
      homeSite: home,
      latencyMs: result.latencyMs,
      checkedAt: DateTime.now().millisecondsSinceEpoch,
      // A brand-new URL source reaches this branch with no sites and no jar
      // address: the config's top-level `spider` is the only place the csp_*
      // spiders' jar lives. Without carrying it, 检测 fills in the site list
      // but every csp_ site then fails with "缺少 jar 地址" in home/detail.
      // Mirror _adoptFetchedSites: take the fresh address when present, keep
      // an existing one when the new document does not declare a spider.
      spider: result.spider.isNotEmpty ? result.spider : source.spider,
    ),
  );
  if (result.lives.isNotEmpty) {
    await store.syncLiveSources(
      source.id,
      liveGroupBase(source.name, source.groupName),
      result.lives,
    );
  }
  return (
    line: '${source.name}：${result.sites.length} 个站点，${result.latencyMs} ms',
    ok: true,
  );
}

/// What to say while [source] is being checked. Live lists and media mounts
/// wait on something visibly different, so they keep their own wording. Site
/// sources (猫源 / py / js) all do the same thing from the user's point of view
/// -- check the site list -- so they share one user-facing line instead of
/// exposing the runtime being booted or the home page being read.
String _stageLine(AppStore store, SourceInfo source) {
  if (source.type == 'live') return '正在读取直播列表…';
  if (AppStore.isMountSource(source)) return '正在连接服务器并读取影片库…';
  if (store.spiderAddressOf(source) != null ||
      store.scriptSitesOf(source).isNotEmpty) {
    return '正在检测站点，请稍候…';
  }
  return '正在拉取配置…';
}

Future<void> _recheckSource(
  BuildContext context,
  AppStore store,
  SourceInfo source,
) async {
  await runProgressSnackBar(
    ScaffoldMessenger.of(context),
    progress: _stageLine(store, source),
    work: () async => (await probeSourceQuietly(store, source)).line,
    onError: (error) => '${source.name}：检测失败，$error',
  );
}

/// 检测全部资源：check every source, write each outcome back, then sort the
/// list by the latency just measured -- the original's「测速完成，已按速度排序」.
///
/// Runs one source at a time on purpose. These checks boot runtimes and hold
/// them in memory; firing ten at once would multiply that peak for no gain the
/// user can see, and the order of results would no longer follow the list.
Future<void> checkAllSources(BuildContext context) async {
  final store = StoreScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final sources = List<SourceInfo>.from(store.sources);
  if (sources.isEmpty) {
    messenger.showSnackBar(const SnackBar(content: Text('还没有资源可检测')));
    return;
  }

  await runProgressSnackBar(
    messenger,
    progress: '共检测 ${sources.length} 个资源…',
    work: () async {
      var ok = 0;
      for (final source in sources) {
        final result = await probeSourceQuietly(store, source);
        if (result.ok) ok++;
      }

      // Latency 0 means the check never got a number (dead, or nothing to
      // time). Those sink below the ones that answered, keeping their own
      // relative order.
      final ordered = List<SourceInfo>.from(store.sources);
      ordered.sort((a, b) {
        final la = a.latencyMs > 0 ? a.latencyMs : 1 << 30;
        final lb = b.latencyMs > 0 ? b.latencyMs : 1 << 30;
        return la.compareTo(lb);
      });
      await store.reorderSources([for (final source in ordered) source.id]);

      final failed = sources.length - ok;
      return '测速完成，已按速度排序（$ok 个正常${failed > 0 ? '，$failed 个异常' : ''}）';
    },
    onError: (error) => '测速中断：$error',
  );
}

/// One line for the toast: what the check measured, or why it failed.
///
/// [mount] changes the wording of [ProbeReport.showCount]: for a 猫源 it is how
/// many categories the home screen declared, for a mount it is how many series
/// the library holds. Same field, different sentence.
///
/// A 猫源's [ProbeReport.movieCount] is a first-screen sample -- the first page
/// of the first four categories, deduped -- that moves whenever the upstream
/// feed changes. That is why the resource card reports 站点数 instead of 部数,
/// and the check toast follows the same wording. Only a mount, which has a real
/// library, still reports its movies and series.
///
/// Public so the wording regression can be tested without booting a runtime.
String probeSummary(ProbeReport report, {bool mount = false}) {
  if (!report.ok) {
    final reason = report.error!;
    return report.latencyMs > 0
        ? '$reason（用时 ${report.latencyMs} ms）'
        : reason;
  }
  final parts = <String>[
    if (mount && report.showCount > 0) '${report.showCount} 部剧集',
    if (!mount && report.showCount > 0) '${report.showCount} 个分类',
    if (mount)
      '${report.movieCount} 部电影'
    else if (report.siteCount > 0)
      '${report.siteCount} 个站点',
    '用时 ${report.latencyMs} ms',
  ];
  final note = report.note == null ? '' : '（${report.note}）';
  return '${parts.join('，')}$note';
}

/// A 猫源 shipped as a local file: it has a path, but the cat host is pointed at
/// a subscription (a directory with `index.js`), not at one loose file.
///
/// Script sources are not in this group: a TVBox source *is* one file, so a
/// script host runs it in place (`services/script_runtime.dart`). What is left
/// here is a catvod bundle on disk, which needs a directory, not a file.
bool _isLocalSpider(SourceInfo source) {
  const kinds = {'js', 'php'};
  if (!kinds.contains(source.type)) return false;
  if (source.url.startsWith('http')) return false;
  return !isScriptApi(source.url);
}

Future<void> showEditSourceDialog(BuildContext context, SourceInfo source) {
  return showRemoteDialog<void>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => _EditSourceDialog(source: source),
  );
}

Future<void> showDeleteSourceDialog(BuildContext context, SourceInfo source) {
  return showRemoteDialog<void>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => _DeleteSourceDialog(source: source),
  );
}

/// The 1.1.9 edit sheet has one row that shares the source: 导出 / 分享这个源.
/// Its own sheet offers 保存资源包 and 复制地址, nothing else. Our package is
/// named `.lcb`; the original's `.bcl` names the same envelope and is accepted
/// on import and in the save dialog.
Future<void> showSourceExportDialog(BuildContext context, SourceInfo source) {
  return showRemoteDialog<void>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => _SourceExportDialog(source: source),
  );
}

/// Confirms deleting the ticked sources. True means go ahead; the caller does
/// the actual removal so it can clear the selection and leave 多选 in one step.
Future<bool?> showDeleteSourcesConfirm(
  BuildContext context,
  List<String> ids,
) {
  return showRemoteDialog<bool>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => _DeleteSourcesDialog(ids: ids),
  );
}

enum _SourceAction { select, recheck, aiRepair, edit, delete }

// ---------------------------------------------------------------------------
// Shared chrome
// ---------------------------------------------------------------------------

const _dialogWidth = 558.0;

Widget _sheet({
  required String title,
  required Widget child,
  EdgeInsetsGeometry? padding,
  Key? cardKey,
}) {
  return LcbDialogShell(
    title: title,
    width: _dialogWidth,
    shellKey: cardKey,
    bottomPadding: 0,
    child: Padding(
      padding: padding ?? const EdgeInsets.fromLTRB(4, LcbDialogShell.titleGap, 4, 18),
      child: child,
    ),
  );
}

TextStyle _hintStyle() => TextStyle(
  fontSize: LcbType.label,
  height: 1.5,
  color: LcbColors.textTertiary,
);

// ---------------------------------------------------------------------------
// 添加资源
// ---------------------------------------------------------------------------

class _AddSourceDialog extends StatefulWidget {
  const _AddSourceDialog();

  @override
  State<_AddSourceDialog> createState() => _AddSourceDialogState();
}

class _AddSourceDialogState extends State<_AddSourceDialog> {
  final _name = TextEditingController();
  final _text = TextEditingController();
  SiteParseResult? _result;
  UzVideoSplit? _split;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _text.dispose();
    super.dispose();
  }

  void _preview(String value) {
    setState(() {
      final trimmed = value.trim();
      _split = trimmed.isEmpty
          ? null
          : UzVideoSplit.fromText(trimmed, idSeed: uzVideoIdSeed(trimmed));
      _result = trimmed.isEmpty ? null : parseConfig(trimmed);
    });
  }

  Future<void> _add() async {
    final result = _result;
    final split = _split;
    if (_saving) return;
    if (split == null &&
        (result == null || !result.ok || result.sites.isEmpty)) {
      return;
    }
    setState(() => _saving = true);
    final store = StoreScope.of(context);
    final name = _name.text.trim();
    // An uzVideo plugin list is not a site config: split the CMS interfaces and
    // live playlists into real sources, and leave the private scripts out.
    if (split != null) {
      for (final source in split.sources) {
        await store.addSource(source);
      }
    } else {
      final parsed = result!;
      final parentId = DateTime.now().millisecondsSinceEpoch.toString();
      final parentName = name.isEmpty ? '粘贴的源' : name;
      await store.addSource(
        SourceInfo(
          id: parentId,
          type: parsed.isPureCms ? 'cms' : 'tvbox',
          name: parentName,
          url: '',
          sites: parsed.sites,
          spider: parsed.spider,
        ),
      );
      if (parsed.lives.isNotEmpty) {
        await store.syncLiveSources(parentId, parentName, parsed.lives);
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return _sheet(
      title: '添加影视源',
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
            controller: _text,
            hint: '粘贴配置内容：{"sites":[…] }、站点数组，或每行一个「名称\$地址」',
            maxLines: 8,
            height: 190,
            onChanged: _preview,
            autofocus: true,
          ),
          const SizedBox(height: 10),
          _ParsePreview(result: result, split: _split),
          const SizedBox(height: 12),
          LcbDialogButton(label: '添加', onPressed: _add),
          const SizedBox(height: 10),
          const LcbDialogNote(
            text: '配置在本地解析，不联网。解析出的站点会进入搜索与首页，'
                '可在资源页的「编辑」里逐个关掉。',
          ),
        ],
      ),
    );
  }
}

class _ParsePreview extends StatelessWidget {
  const _ParsePreview({required this.result, this.split});

  final SiteParseResult? result;
  final UzVideoSplit? split;

  @override
  Widget build(BuildContext context) {
    final result = this.result;
    final split = this.split;
    if (split != null) {
      return Row(
        children: [
          Icon(
            CupertinoIcons.check_mark_circled,
            size: 14,
            color: LcbColors.scoreGreen,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '识别出 uzVideo 清单：将添加 ${split.cmsCountText}、${split.liveCountText}，'
              '跳过 ${split.skipped} 个不兼容插件',
              style: TextStyle(
                fontSize: LcbType.caption,
                color: LcbColors.settingsQuiet,
              ),
            ),
          ),
        ],
      );
    }
    if (result == null) {
      return Text('还没有内容', style: _hintStyle());
    }
    if (!result.ok) {
      return Row(
        children: [
          Icon(
            CupertinoIcons.exclamationmark_circle,
            size: 14,
            color: LcbColors.sysRed,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              result.error!,
              style: TextStyle(fontSize: LcbType.caption, color: LcbColors.sysRed),
            ),
          ),
        ],
      );
    }

    final names = result.sites.take(4).map((site) => site.name).join(' / ');
    final more = result.sites.length > 4 ? ' 等' : '';
    final silenced = result.silenced > 0
        ? '，其中 ${result.silenced} 个默认不参与搜索'
        : '';
    return Row(
      children: [
        Icon(
          CupertinoIcons.check_mark_circled,
          size: 14,
          color: LcbColors.scoreGreen,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '解析到 ${result.count} 个站点：$names$more$silenced',
            style: TextStyle(
              fontSize: LcbType.caption,
              color: LcbColors.settingsQuiet,
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 编辑资源
// ---------------------------------------------------------------------------

/// 1.1.9's 49px rounded input: #EFEFF2 fill, 16px leading glyph, grey clear
/// disc on the right when the field already holds a value.
class _EditField extends StatelessWidget {
  const _EditField({
    super.key,
    required this.controller,
    required this.hint,
    this.icon,
    this.onClear,
  });

  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    // 1.1.9 量取：输入框高 49、圆角 13、底色 #EFEFF2。底色必须由外层
    // Container 兜住——把 filled 交给 TextField 时 isDense + minHeight:0
    // 会让底色只画到内容高度（实测 20px），SizedBox 的 49 只是假象。
    return Container(
      height: 49,
      decoration: BoxDecoration(
        color: LcbColors.searchFill,
        borderRadius: BorderRadius.circular(LcbRadius.field),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (icon != null)
            SizedBox(
              width: 38,
              child: Icon(icon, size: 17, color: LcbColors.dialogQuiet),
            ),
          Expanded(
            child: TextField(
              controller: controller,
              cursorColor: LcbColors.primary,
              style: TextStyle(fontSize: LcbType.title, color: LcbColors.text),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint,
                // 1.1.9 量取分组占位 #98989D。
                hintStyle:
                    TextStyle(fontSize: LcbType.title, color: LcbColors.fieldHint),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          if (onClear != null)
            ClickGestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onClear,
              child: const Padding(
                padding: EdgeInsets.only(right: 12),
                child: Icon(
                  CupertinoIcons.xmark_circle_fill,
                  size: 16,
                  // 1.1.9 量取 #BFBFC2。
                  color: Color(0xFFBFBFC2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EditSourceDialog extends StatefulWidget {
  const _EditSourceDialog({required this.source});

  final SourceInfo source;

  @override
  State<_EditSourceDialog> createState() => _EditSourceDialogState();
}

class _EditSourceDialogState extends State<_EditSourceDialog> {
  late final _name = TextEditingController(text: widget.source.name);
  late final _group = TextEditingController(text: widget.source.groupName);
  late final _url = TextEditingController(text: widget.source.url);
  final _siteFilter = TextEditingController();
  final _siteResults = <String, SiteProbeReport>{};
  final _probing = <String>{};
  // 用户口径：编辑资源弹框默认展开平台列表，不必再点一次摘要。
  bool _showSites = true;
  bool _probingAll = false;
  int _probedCount = 0;
  int _probeTotal = 0;
  String _siteQuery = '';

  @override
  void dispose() {
    _name.dispose();
    _group.dispose();
    _url.dispose();
    _siteFilter.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final store = StoreScope.of(context);
    // Read the live source from the store: toggling a site below writes straight
    // through to the store, so saving from the widget's opening snapshot would
    // replace that source with its stale site list and undo every switch.
    final current = store.sources.firstWhere(
      (item) => item.id == widget.source.id,
      orElse: () => widget.source,
    );
    final url = _url.text.trim();
    final name = _name.text.trim().isEmpty ? current.name : _name.text.trim();
    // 地址换了，上次按旧地址解析出的站点清单就不属于这条线路。留着它，
    // 编辑弹窗的「一键检测」和重新检测都可能拿旧脚本去下载（uzVideo 换线后
    // 一直报失效代理的下载失败就是这么来的）。清掉后任何检测都重新读线路。
    final addressChanged = url != current.url.trim();
    await store.updateSource(
      current.copyWith(
        name: name,
        url: url,
        groupName: _group.text.trim(),
        sites: addressChanged ? const <SiteInfo>[] : null,
        homeSite: addressChanged ? '' : null,
        checkedAt: addressChanged ? 0 : null,
        latencyMs: addressChanged ? 0 : null,
        movieCount: addressChanged ? 0 : null,
        showCount: addressChanged ? 0 : null,
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  /// Checks one site and turns its switch off when the interface is dead.
  /// The store owns the write so the change persists and survives 保存.
  Future<void> _probeOne(
    BuildContext context,
    AppStore store,
    SourceInfo source,
    SiteInfo site,
  ) async {
    if (_probing.contains(site.key)) return;
    setState(() => _probing.add(site.key));
    final report = await store.probeSite(source, site);
    if (!mounted) return;
    setState(() {
      _probing.remove(site.key);
      _siteResults[site.key] = report;
    });
    if (!report.ok) {
      final live = store.siteOf(source.id, site.key);
      if (live != null && live.enabled) {
        await store.toggleSite(source.id, site.key);
      }
    }
    if (!context.mounted || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${site.name}：${report.detail}')),
    );
  }

  /// Checks every site in list order. One bad interface is a result, not a
  /// stop: the row just updates and the next site is tried. The counter on the
  /// button is the only progress bar a 100-site source needs.
  Future<void> _probeAll(
    BuildContext context,
    AppStore store,
    SourceInfo source,
  ) async {
    if (_probingAll) return;
    final sites = List<SiteInfo>.from(source.sites);
    if (sites.isEmpty) return;
    setState(() {
      _probingAll = true;
      _probedCount = 0;
      _probeTotal = sites.length;
    });

    final failedNames = <String>[];
    for (final site in sites) {
      if (!mounted) return;
      // 一键检测只走全局进度遮罩，不把 _probing 也点亮：那一层 spinner 是给
      // 单站检测用的，遮罩底下再转一圈既重复又拖拽动画。
      setState(() => _probedCount++);
      final report = await store.probeSite(source, site);
      if (!mounted) return;
      setState(() => _siteResults[site.key] = report);
      if (!report.ok) {
        failedNames.add(site.name);
        final live = store.siteOf(source.id, site.key);
        if (live != null && live.enabled) {
          await store.toggleSite(source.id, site.key);
        }
      }
    }
    if (!mounted) return;
    setState(() => _probingAll = false);
    if (!context.mounted) return;
    final names = failedNames.take(3).join('、');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '检测完成：${sites.length - failedNames.length} 个正常，'
          '${failedNames.length} 个已关闭'
          '${names.isEmpty ? '' : '（$names${failedNames.length > 3 ? ' 等' : ''}）'}',
        ),
      ),
    );
  }

  Widget _buildSiteProbeButton(
    AppStore store,
    SourceInfo source,
    SiteInfo site,
  ) {
    final result = _siteResults[site.key];
    final busy = _probing.contains(site.key);
    final label = busy
        ? '检测中'
        : result == null
            ? '检测'
            : result.ok
                ? '${result.latencyMs}ms'
                : '失效';
    final color = busy
        ? LcbColors.textTertiary
        : result == null
            ? LcbColors.primary
            : result.ok
                ? LcbColors.scoreGreen
                : LcbColors.sysRed;
    return SizedBox(
      width: 52,
      height: 40,
      child: RemoteGestureDetector(
        behavior: HitTestBehavior.opaque,
        debugLabel: '检测 ${site.name}',
        onTap: busy || _probingAll
            ? null
            : () => _probeOne(context, store, source, site),
        child: Center(
          child: busy
              ? const CupertinoActivityIndicator(radius: 7)
              : Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: LcbType.bodyLarge, color: color),
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    // Read through the store so toggling a site rebuilds this sheet with the
    // new state instead of a stale copy.
    final source = store.sources.firstWhere(
      (item) => item.id == widget.source.id,
      orElse: () => widget.source,
    );
    final sites = source.sites;
    final searching = source.searchableSites.length;
    final needle = _siteQuery.trim();
    // A source can declare dozens of sites (the seeded one declares 59), so the
    // expanded list gets a filter instead of a long scroll.
    final listed = needle.isEmpty
        ? sites
        : sites.where((site) => site.name.contains(needle)).toList();
    final summary = sites.isEmpty
        ? '还没有平台'
        : searching == sites.length
        ? '平台 ${sites.length} 个'
        : '平台 ${sites.length} 个 · $searching 个参与搜索';

    final size = MediaQuery.sizeOf(context);
    // 真机上 Dialog 自身会按 viewInsets 把卡片抬到键盘之上，但卡片高度仍按
    // 整屏计算：键盘弹起时底部导出 / 保存就被挤出卡片（BOTTOM OVERFLOWED）。
    // 这里从高度预算里扣掉键盘占位，Dialog 的 MediaQuery 一律不碰，避免二次抬升。
    // 用实时 View 的键盘高度（逻辑像素）：Dialog 内 MediaQuery 经
    // removeViewInsets 后可能为 0，读不到键盘，底部按钮就会被挤出去。
    final view = View.of(context);
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    // 键盘占住视口时固定底栏也要收缩：底部说明是两行 ~42px 的次要内容，
    // 正好是弹框被挤出的那部分。隐藏它保住导出 / 保存，键盘收起后恢复。
    final keyboardVisible = keyboard > 0;
    final compact = size.width < 600;
    final available = size.height -
        keyboard -
        48 -
        16 -
        LcbDialogShell.titleHeight -
        12; // shell bottom padding
    final contentHeight = math.min(661.0, math.max(180.0, available));

    return Stack(
      children: [
        LcbDialogShell(
          width: compact ? double.maxFinite : 558,
          shellKey: const ValueKey('edit-source-shell'),
          closeKey: const ValueKey('edit-source-close'),
          title: '编辑资源',
          bottomPadding: 12,
          // shell 的标题 Column 是 mainAxisSize.min：内容若不是 Flexible，
          // 它会把「标题 + 内容高度上限」直接相加。键盘弹起 / 热重载瞬间
          // 键盘读数可能为 0，内容上限回到 661，24 + 661 > Dialog 给的
          // 可用高度就溢出。让内容吃分配到的剩余空间，由内部滚动区消化。
          flexibleChild: true,
          child: ConstrainedBox(
            key: const ValueKey('edit-source-content'),
            // 卡片随内容伸缩：折叠态收缩到内容自然高度（去掉原 661 固定
            // 高度留下的大片空白），展开态最多长到视口上限，超出的部分
            // 由上面的滚动区消化，导出 / 保存 / 说明始终钉在底部。
            constraints: BoxConstraints(maxHeight: contentHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: LcbDialogShell.titleGap),
                Flexible(
                  child: Padding(
                    // 1.1.9: inputs sit 20px inside the 558px card, 4px
                    // further in than the 16px shell padding.
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _EditField(
                            key: const ValueKey('edit-source-name'),
                            controller: _name,
                            hint: '名称',
                            icon: CupertinoIcons.tag,
                            onClear: _name.clear,
                          ),
                          const SizedBox(height: 12),
                          RemoteGestureDetector(
                            behavior: HitTestBehavior.opaque,
                            debugLabel: '源图标',
                            onTap: () => showSourceIconPicker(context, source),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: LcbColors.searchFill,
                                      borderRadius: BorderRadius.circular(LcbRadius.control),
                                    ),
                                    child: Icon(
                                      CupertinoIcons.photo,
                                      size: 18,
                                      // 1.1.9 量取：方块内图标近黑 #1D1D1F。
                                      color: LcbColors.dialogTitle,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '源图标',
                                          style: TextStyle(
                                            fontSize: LcbType.title,
                                            fontWeight: FontWeight.w600,
                                            color: LcbColors.text,
                                          ),
                                        ),
                                        // ignore: prefer_const_constructors
                                        SizedBox(height: 3),
                                        Text(
                                          '使用源自带图标；没有时显示默认图标',
                                          style: TextStyle(
                                            fontSize: LcbType.label,
                                            // 1.1.9 量取 #6E6E73。
                                            color: LcbColors.dialogQuiet,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    CupertinoIcons.chevron_forward,
                                    size: 15,
                                    color: LcbColors.chevron,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _EditField(
                            key: const ValueKey('edit-source-group'),
                            controller: _group,
                            hint: '分组（不填按类型自动分组）',
                            icon: CupertinoIcons.folder,
                          ),
                          const SizedBox(height: 12),
                          _EditField(
                            key: const ValueKey('edit-source-url'),
                            controller: _url,
                            hint: '配置地址（可留空，粘贴添加的源没有地址）',
                            icon: CupertinoIcons.link,
                            onClear: _url.clear,
                          ),
                          // 超越项：1.1.9 编辑资源没有站点检测，保留项目能力。
                          const SizedBox(height: 12),
          RemoteGestureDetector(
            onTap: sites.isEmpty
                ? null
                : () => setState(() => _showSites = !_showSites),
            behavior: HitTestBehavior.opaque,
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.square_list,
                  size: 16,
                  color: LcbColors.textSecondary,
                ),
                const SizedBox(width: 8),
                Text(
                  summary,
                  key: const ValueKey('edit-source-site-summary'),
                  style: TextStyle(
                    fontSize: LcbType.bodyLarge,
                    fontWeight: FontWeight.w600,
                    color: LcbColors.text,
                  ),
                ),
                const Spacer(),
                if (sites.isNotEmpty)
                  RemoteGestureDetector(
                    behavior: HitTestBehavior.opaque,
                    debugLabel: '一键检测',
                    onTap: _probingAll
                        ? null
                        : () => _probeAll(context, store, source),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      child: Text(
                        _probingAll
                            ? '检测中 $_probedCount/$_probeTotal'
                            : '一键检测',
                        style: TextStyle(
                          fontSize: LcbType.bodyLarge,
                          color: LcbColors.primary,
                        ),
                      ),
                    ),
                  ),
                if (sites.isNotEmpty)
                  Icon(
                    _showSites
                        ? CupertinoIcons.chevron_up
                        : CupertinoIcons.chevron_down,
                    size: 14,
                    color: LcbColors.textTertiary,
                  ),
              ],
            ),
          ),
          if (_showSites && sites.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey('edit-source-site-search'),
              // 与上方输入框同高 44、同圆角 13。
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: LcbColors.searchFill,
                borderRadius: BorderRadius.circular(LcbRadius.field),
              ),
              child: Row(
                children: [
                  Icon(
                    CupertinoIcons.search,
                    size: 14,
                    color: LcbColors.textTertiary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _siteFilter,
                      onChanged: (value) => setState(() => _siteQuery = value),
                      style: const TextStyle(fontSize: LcbType.bodyLarge),
                      cursorHeight: 16,
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: '搜索平台',
                        hintStyle: TextStyle(
                          fontSize: LcbType.bodyLarge,
                          color: LcbColors.textTertiary,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    '${listed.length}/${sites.length}',
                    style: TextStyle(
                      fontSize: LcbType.label,
                      color: LcbColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Container(
              height: 232,
              decoration: BoxDecoration(
                color: LcbColors.card,
                borderRadius: BorderRadius.circular(LcbRadius.control),
              ),
              child: listed.isEmpty
                  ? Center(
                      child: Text(
                        '没有匹配的平台',
                        style: TextStyle(
                          fontSize: LcbType.body,
                          color: LcbColors.textTertiary,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: listed.length,
                      itemBuilder: (_, index) {
                        final site = listed[index];
                        return SizedBox(
                          // 与输入框同高 44。
                          height: 44,
                          child: Column(
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          site.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: LcbType.bodyLarge,
                                            color: site.enabled
                                                ? LcbColors.text
                                                : LcbColors.textTertiary,
                                          ),
                                        ),
                                      ),
                                      _buildSiteProbeButton(store, source, site),
                                      const SizedBox(width: 4),
                                      Transform.scale(
                                        scale: 0.8,
                                        child: CupertinoSwitch(
                                          value: site.enabled,
                                          onChanged: (_) => store.toggleSite(
                                            source.id,
                                            site.key,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              // 分隔线必须与卡片底色 #F6F6F8 有肉眼可辨的
                              // 对比度：cardDivider(#F0F0F3) 只差 6 个色阶，
                              // 实测截图里完全看不见；用项目已有的 divider。
                              if (index < listed.length - 1)
                                Divider(
                                  height: 1,
                                  indent: 26,
                                  endIndent: 16,
                                  color: LcbColors.divider,
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
            Text('关掉的平台不会参与搜索，也不会出现在结果的平台标签里。', style: _hintStyle()),
          ],
                        ],
                      ),
                    ),
                  ),
                ),
                // 固定底栏：展开平台列表时导出 / 保存 / 说明始终可见。
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                          const SizedBox(height: 12),
                          RemoteGestureDetector(
                            behavior: HitTestBehavior.opaque,
                            debugLabel: '导出 / 分享这个源',
                            onTap: () => showSourceExportDialog(context, source),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: LcbColors.sysBlue,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      CupertinoIcons.share,
                                      size: 18,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '导出 / 分享这个源',
                                          style: TextStyle(
                                            fontSize: LcbType.title,
                                            fontWeight: FontWeight.w600,
                                            color: LcbColors.text,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '打包成资源包发给别人或留作备份；从文件导入的源也能导出源文件',
                                          style: TextStyle(
                                            fontSize: LcbType.label,
                                            color: LcbColors.textTertiary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    CupertinoIcons.chevron_forward,
                                    size: 15,
                                    color: LcbColors.chevron,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            height: 38,
                            child: RemoteGestureDetector(
                              onTap: _save,
                              child: Container(
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: LcbColors.primary,
                                  borderRadius: BorderRadius.circular(LcbRadius.control),
                                ),
                                child: const Text(
                                  '保存',
                                  style: TextStyle(
                                    fontSize: LcbType.title,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (!keyboardVisible) ...[
                            const SizedBox(height: 8),
                            Text(
                              '保存前会拉取一次配置。支持明文 JSON 与图片伪装的配置，目前可用的是 jar 爬虫类平台。',
                              style: _hintStyle(),
                            ),
                          ],
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
        if (_probingAll)
          Positioned.fill(
            child: ColoredBox(
              color: const Color(0x99FFFFFF),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 18,
                  ),
                  decoration: BoxDecoration(
                    color: LcbColors.surface,
                    borderRadius: BorderRadius.circular(LcbRadius.card),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x22000000),
                        blurRadius: 16,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 180,
                        child: LinearProgressIndicator(
                          value: _probeTotal == 0
                              ? null
                              : _probedCount / _probeTotal,
                          color: LcbColors.primary,
                          backgroundColor: LcbColors.divider,
                          minHeight: 4,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '正在检测 $_probedCount / $_probeTotal 个平台',
                        style: TextStyle(
                          fontSize: LcbType.bodyLarge,
                          fontWeight: FontWeight.w600,
                          color: LcbColors.text,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '检测完成后会自动关闭失效平台',
                        style: TextStyle(
                          fontSize: LcbType.label,
                          color: LcbColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 导出 / 分享这个源: the two actions the 1.1.9 sheet actually offers.
/// `.lcb` is our name for the envelope the original calls `.bcl`; a save
/// dialog can pick either and import accepts both.
///
/// 1.1.9 用通用白色选择框的外壳（558×191 / 圆角16 / 浅灰选项区 / 分隔线
/// 66-16），但两行只是动作，没有当前值勾选。复用 LcbChoiceDialog 并关掉勾选。
class _SourceExportDialog extends StatelessWidget {
  const _SourceExportDialog({required this.source});

  final SourceInfo source;

  Future<void> _savePackage(BuildContext context) async {
    final location = await getSaveLocation(
      suggestedName: '${_safeFileName(source.name)}.${SourcePackage.defaultExtension}',
      acceptedTypeGroups: const [
        XTypeGroup(
          label: '资源包',
          extensions: SourcePackage.extensions,
        ),
      ],
    );
    if (location == null) return;
    try {
      final file = await SourcePackage.write(source, location.path);
      if (!context.mounted) return;
      _toast(context, '已保存资源包 ${_baseName(file.path)}');
    } on Object catch (error) {
      if (!context.mounted) return;
      _toast(context, '导出失败：$error');
    }
  }

  Future<void> _copyAddress(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: source.url));
    if (!context.mounted) return;
    _toast(context, '已复制地址');
  }

  void _toast(BuildContext context, String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    // LcbChoiceDialog 的 pop 值只用来分派动作；壳本身不保留选中态。
    return LcbChoiceDialog<String>(
      title: '导出「${source.name}」',
      options: const [
        (
          value: 'package',
          label: '保存资源包',
          hint: null,
        ),
        (value: 'copy', label: '复制地址', hint: null),
      ],
      isCurrent: (_) => false,
      showCheck: false,
      onPicked: (value) {
        if (value == 'package') {
          _savePackage(context);
        } else if (value == 'copy') {
          _copyAddress(context);
        }
      },
    );
  }
}

String _safeFileName(String name) {
  final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
  return cleaned.isEmpty ? 'resource' : cleaned;
}

String _baseName(String path) {
  final parts = path.split(RegExp(r'[\\/]'));
  return parts.isEmpty ? path : parts.last;
}

// ---------------------------------------------------------------------------
// 卡片菜单 / 删除确认
// ---------------------------------------------------------------------------

class _SourceMenuDialog extends StatelessWidget {
  const _SourceMenuDialog({required this.source, required this.isCurrent});

  final SourceInfo source;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    return _sheet(
      title: source.name,
      padding: const EdgeInsets.fromLTRB(6, LcbDialogShell.titleGap, 0, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The original groups the actions in a #F6F6F8 rounded card with
          // inset dividers between rows, not as bare rows on the white sheet.
          Container(
            decoration: BoxDecoration(
              color: LcbColors.card,
              borderRadius:
                  BorderRadius.circular(LcbRadius.panel),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _MenuRow(
                  label: '设为当前资源',
                  enabled: !isCurrent,
                  onTap: () => Navigator.of(context).pop(_SourceAction.select),
                ),
                _MenuRow(
                  label: '重新检测',
                  onTap: () => Navigator.of(context).pop(_SourceAction.recheck),
                ),
                // 1.1.9 的 AI 修复完善只服务本地 Py 源：源码要能读到才能改副本。
                if (source.url.toLowerCase().endsWith('.py'))
                  _MenuRow(
                    label: 'AI 修复完善',
                    onTap: () =>
                        Navigator.of(context).pop(_SourceAction.aiRepair),
                  ),
                _MenuRow(
                  label: '编辑',
                  onTap: () => Navigator.of(context).pop(_SourceAction.edit),
                ),
                _MenuRow(
                  label: '删除',
                  danger: true,
                  showDivider: false,
                  onTap: () => Navigator.of(context).pop(_SourceAction.delete),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuRow extends StatefulWidget {
  const _MenuRow({
    required this.label,
    required this.onTap,
    this.enabled = true,
    this.danger = false,
    this.showDivider = true,
  });

  final String label;
  final VoidCallback onTap;
  final bool enabled;
  final bool danger;
  final bool showDivider;

  @override
  State<_MenuRow> createState() => _MenuRowState();
}

class _MenuRowState extends State<_MenuRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final interactive = widget.enabled;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MouseRegion(
          cursor: interactive ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: interactive ? (_) => setState(() => _hovered = true) : null,
          onExit: interactive ? (_) => setState(() => _hovered = false) : null,
          child: RemoteGestureDetector(
            onTap: interactive ? widget.onTap : null,
            behavior: HitTestBehavior.opaque,
            child: Container(
              // Instant, not animated: a fading row background reads as a
              // flicker when the pointer crosses the menu (see sidebar hover).
              color: interactive && _hovered
                  ? LcbColors.searchFill
                  : Colors.transparent,
              padding: const EdgeInsets.only(left: 16),
              child: SizedBox(
                height: 50,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      fontSize: LcbType.subtitle,
                      // 1.1.9 卡片 ⋯ 操作菜单的操作项用半粗体，与收藏卡片 ⋯
                      // 弹框、导出源弹框保持一致。禁用态也保持同一字重。
                      fontWeight: FontWeight.w600,
                      color: !interactive
                          ? LcbColors.textTertiary
                          : widget.danger
                          ? LcbColors.sysRed
                          : LcbColors.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (widget.showDivider)
          Padding(
padding: const EdgeInsets.only(left: 26, right: 16),
            child: SizedBox(
              height: 1,
              child: ColoredBox(color: LcbColors.cardDivider),
            ),
          ),
      ],
    );
  }
}

/// 1.1.9 的单个/批量删除确认是同一张 558x168 小卡：问句标题 + 一行说明 +
/// 取消/删除双按钮。单删和批删只换标题里的对象（资源名 / 选中数量）。
Color get _deleteCancelFill => LcbColors.cancelFill;

class _DeleteConfirmDialog extends StatelessWidget {
  const _DeleteConfirmDialog({
    required this.title,
    required this.message,
    required this.onConfirm,
  });

  final String title;
  final String message;
  final Future<void> Function() onConfirm;

  @override
  Widget build(BuildContext context) {
    return _sheet(
      title: title,
      cardKey: const ValueKey('delete-confirm-card'),
      padding: const EdgeInsets.fromLTRB(2, LcbDialogShell.titleGap, 0, 18),
      child: SizedBox(
        height: 95,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              message,
              style: TextStyle(
                fontSize: LcbType.bodyLarge,
                height: 1.5,
                color: LcbColors.settingsQuiet,
              ),
            ),
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: _DeleteButton(
                    label: '取消',
                    fill: _deleteCancelFill,
                    textColor: LcbColors.text,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _DeleteButton(
                    label: '删除',
                    fill: LcbColors.sysRed,
                    textColor: Colors.white,
                    onTap: () async => onConfirm(),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DeleteButton extends StatelessWidget {
  const _DeleteButton({
    required this.label,
    required this.fill,
    required this.textColor,
    required this.onTap,
  });

  final String label;
  final Color fill;
  final Color textColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return RemoteGestureDetector(
      debugLabel: label,
      onTap: onTap,
      child: Container(
        height: 50,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(LcbRadius.control),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: LcbType.title,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
      ),
    );
  }
}

class _DeleteSourceDialog extends StatelessWidget {
  const _DeleteSourceDialog({required this.source});

  final SourceInfo source;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return _DeleteConfirmDialog(
      title: '删除“${source.name}”？',
      message: '会一并移除这条配置拆分出的直播，不影响服务器上的内容。',
      onConfirm: () async {
        await store.removeSource(source.id);
        if (!context.mounted) return;
        Navigator.of(context).pop();
      },
    );
  }
}

/// 批量删除确认：原版说「删除选中的 N 个资源？」并给同样的双按钮。
class _DeleteSourcesDialog extends StatelessWidget {
  const _DeleteSourcesDialog({required this.ids});

  final List<String> ids;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final picked = <SourceInfo>[
      for (final source in store.sources)
        if (ids.contains(source.id)) source,
    ];
    return _DeleteConfirmDialog(
      title: '删除选中的 ${picked.length} 个资源？',
      message: '会一并移除这些配置拆分出的直播，不影响服务器上的内容。',
      onConfirm: () async => Navigator.of(context).pop(true),
    );
  }
}

