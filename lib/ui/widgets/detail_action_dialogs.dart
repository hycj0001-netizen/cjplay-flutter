import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/follow_client.dart';
import '../../services/download_manager.dart';
import '../../services/store.dart';
import '../../services/tmdb.dart';
import 'follow_calendar_dialog.dart' show showShortDramaFollowDialog;
import 'lcb_dialog_shell.dart' show LcbDialogShell;
import 'notice_dialog.dart' show showLcbNoticeDialog;
import 'package:lai_cui_ba/ui/widgets/remote_dialog_scope.dart';
import 'remote_focusable.dart';

class FavoritePick {
  const FavoritePick({this.folderId, this.newFolderName});

  final String? folderId;
  final String? newFolderName;
}

/// 换平台：原版会跨源搜同名作品。当前没有跨源搜索服务，给真空态，
/// 不列看起来像结果其实没数据的卡片。
Future<void> showPlatformDialog(BuildContext context, String title) =>
    showLcbNoticeDialog(
      context: context,
      title: '换平台 · $title',
      message: '正在搜索其他平台…\n\n当前没有可用的跨源搜索结果。可以在「资源」页切换有这个作品的站点。',
    );

/// 下载弹框的样式断言锚点。
const downloadDialogShellKey = Key('detail_download_dialog_shell');
const downloadDialogCloseKey = Key('detail_download_dialog_close');

/// 一集可交给下载工具的地址。
///
/// 对需要 `play()` 二次解析的源，detail 里的 url 只是交给 playerContent 的 id，
/// 直接复制会给用户一个假地址；那一类必须由调用方传入解析器拿真实地址。
/// 其余源直接取 detail 里已经写好的 URL。解析不出来就返回空串，绝不编造。
Future<String> resolveDownloadUrl({
  required PlayLine? line,
  required int index,
  Future<String> Function(int index)? resolveUrl,
}) async {
  if (resolveUrl != null) return resolveUrl(index);
  if (line == null || index < 0 || index >= line.episodes.length) return '';
  return line.episodes[index].url;
}

/// 一键复制时逐集解析：顺序执行，避免对同一源同时发一堆 play 请求。
///
/// 失败的集跳过并计数，不让一集失败把整批地址都吞掉。每条保留原始下标，
/// 这样跳过中间集后仍能按集号找回剧集名——只返回 URL 列表会把对应关系丢掉。
Future<({List<({int index, String url})> entries, int failed})>
    resolveAllDownloadUrls({
  required int count,
  required PlayLine? line,
  Future<String> Function(int index)? resolveUrl,
}) async {
  final entries = <({int index, String url})>[];
  var failed = 0;
  for (var i = 0; i < count; i++) {
    final url = await resolveDownloadUrl(
      line: line,
      index: i,
      resolveUrl: resolveUrl,
    );
    if (url.isEmpty) {
      failed++;
    } else {
      entries.add((index: i, url: url));
    }
  }
  return (entries: entries, failed: failed);
}

/// 把解析结果写成「剧集名<TAB>URL」每行一条，纯文本，交给用户自己的下载工具。
///
/// 下载器不会解析 URL 里嵌的名字，所以名字单独放一列：人眼能看出是哪一集，
/// 常见脚本 `while read -r name url` 也能直接拆开批量命名。剧集名里的 TAB /
/// 换行压成空格，避免破坏每行的两列结构；数量对不上时回退为「第N集」。
String formatDownloadList(
  List<String> episodes,
  List<({int index, String url})> entries,
) {
  final lines = <String>[];
  for (final entry in entries) {
    final name = entry.index >= 0 && entry.index < episodes.length
        ? episodes[entry.index].replaceAll(RegExp(r'[\t\n\r]'), ' ').trim()
        : '第${entry.index + 1}集';
    lines.add('$name\t${entry.url}');
  }
  return lines.join('\n');
}

/// 下载：不内置下载器，把真实播放地址交给用户自己的下载工具。
///
/// 原版有「交给下载工具 / 复制播放地址 / 已交给下载工具」这套明文，模块清单里
/// 也有 `services/download/external_downloader.dart`。Windows 构建没有应用间
/// 下载 intent，因此这一步落到剪贴板，由用户粘贴到常用工具；不假装已经启动
/// 了外部下载器。
Future<void> showDownloadDialog(
  BuildContext context,
  List<String> episodes, {
  PlayLine? line,
  Future<String> Function(int index)? resolveUrl,
  String title = '',
  Map<String, String> headers = const {},
  Future<void> Function(
    String title,
    String episode,
    String url,
    Map<String, String> headers,
  )?
  onEnqueue,
}) =>
    showRemoteDialog<void>(
      context: context,
      builder: (_) => _DownloadDialog(
        episodes: episodes,
        line: line,
        resolveUrl: resolveUrl,
        title: title,
        headers: headers,
        onEnqueue: onEnqueue,
      ),
    );

class _DownloadDialog extends StatefulWidget {
  const _DownloadDialog({
    required this.episodes,
    required this.line,
    required this.resolveUrl,
    required this.title,
    required this.headers,
    required this.onEnqueue,
  });

  final List<String> episodes;
  final PlayLine? line;
  final Future<String> Function(int index)? resolveUrl;
  final String title;
  final Map<String, String> headers;
  final Future<void> Function(
    String title,
    String episode,
    String url,
    Map<String, String> headers,
  )?
  onEnqueue;

  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  bool _copying = false;
  bool _queueing = false;
  final Set<int> _queueingOne = <int>{};

  void _notify(ScaffoldMessengerState? messenger, String message) {
    // 连续点单集/全部时立刻显示最新一条，不让旧提示把新结果排队挡住。
    messenger?.clearSnackBars();
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _enqueueOne(int index, String url) async {
    final episode = index >= 0 && index < widget.episodes.length
        ? widget.episodes[index]
        : '第${index + 1}集';
    if (widget.onEnqueue != null) {
      await widget.onEnqueue!(widget.title, episode, url, widget.headers);
      return;
    }
    await DownloadManager.instance.enqueue(
      title: widget.title.isEmpty ? '未命名影视' : widget.title,
      episode: episode,
      url: url,
      headers: widget.headers,
    );
  }

  Future<void> _queueOne(int index) async {
    if (_queueing || _queueingOne.contains(index)) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _queueingOne.add(index));
    try {
      final url = await resolveDownloadUrl(
        line: widget.line,
        index: index,
        resolveUrl: widget.resolveUrl,
      );
      if (url.isEmpty) {
        _notify(messenger, '没有返回播放地址，请换一条线路');
        return;
      }
      await _enqueueOne(index, url);
      final name = index >= 0 && index < widget.episodes.length
          ? widget.episodes[index]
          : '第${index + 1}集';
      _notify(messenger, '已加入缓存：$name');
    } on Object catch (error) {
      _notify(messenger, '加入缓存失败：$error');
    } finally {
      if (mounted) setState(() => _queueingOne.remove(index));
    }
  }

  Future<void> _queueAll() async {
    if (_queueing || _copying) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _queueing = true);
    try {
      final result = await resolveAllDownloadUrls(
        count: widget.episodes.length,
        line: widget.line,
        resolveUrl: widget.resolveUrl,
      );
      if (result.entries.isEmpty) {
        _notify(messenger, '没有返回播放地址，请换一条线路');
        return;
      }
      var added = 0;
      for (final entry in result.entries) {
        try {
          await _enqueueOne(entry.index, entry.url);
          added++;
        } on Object {
          // 单集入队失败不挡住其余集，最后按真实成功数提示。
        }
      }
      final failed = result.failed + (result.entries.length - added);
      if (added == 0) {
        _notify(messenger, '加入缓存失败，请检查选中的线路');
        return;
      }
      _notify(
        messenger,
        failed == 0
            ? '已加入缓存队列 $added 集'
            : '已加入缓存队列 $added 集，$failed 集解析失败',
      );
    } on Object catch (error) {
      _notify(messenger, '加入缓存失败：$error');
    } finally {
      if (mounted) setState(() => _queueing = false);
    }
  }

  Future<void> _copyOne(int index) async {
    // 在 await 之前取 messenger：异步解析期间弹框可能被关掉。
    final messenger = ScaffoldMessenger.maybeOf(context);
    final url = await resolveDownloadUrl(
      line: widget.line,
      index: index,
      resolveUrl: widget.resolveUrl,
    );
    if (url.isEmpty) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('没有返回播放地址，请换一条线路')),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: url));
    messenger?.showSnackBar(const SnackBar(content: Text('已复制地址')));
  }

  Future<void> _copyAll() async {
    if (_copying) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _copying = true);
    try {
      final result = await resolveAllDownloadUrls(
        count: widget.episodes.length,
        line: widget.line,
        resolveUrl: widget.resolveUrl,
      );
      if (result.entries.isEmpty) {
        messenger?.showSnackBar(
          const SnackBar(content: Text('没有返回播放地址，请换一条线路')),
        );
        return;
      }
      await Clipboard.setData(
        ClipboardData(
          text: formatDownloadList(widget.episodes, result.entries),
        ),
      );
      final message = result.failed == 0
          ? '已复制 ${result.entries.length} 个播放地址'
          : '已复制 ${result.entries.length} 个播放地址，${result.failed} 个解析失败';
      messenger?.showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LcbDialogShell(
      shellKey: downloadDialogShellKey,
      closeKey: downloadDialogCloseKey,
      title: '下载',
      bottomPadding: 20,
      titleActions: [
        Text(
          '共 ${widget.episodes.length} 集',
          style: TextStyle(fontSize: LcbType.caption, color: LcbColors.textSecondary),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: LcbDialogShell.titleGap),
          Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: LcbColors.card,
              borderRadius: BorderRadius.circular(
                LcbRadius.panel,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    '复制播放地址，交给下载工具',
                    style: TextStyle(
                      fontSize: LcbType.body,
                      color: LcbColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: _copying ? null : _copyAll,
                  icon: Icon(
                    _copying ? Icons.hourglass_top : Icons.copy_all,
                    size: 15,
                  ),
                  label: Text(_copying ? '正在解析…' : '复制全部'),
                  style: FilledButton.styleFrom(
                    backgroundColor: LcbColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    minimumSize: const Size(0, 40),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(LcbRadius.sm),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // 外壳是透明 Dialog + 白 Container，ListTile 需要自己的 Material，
          // 否则点击水波被白底盖住（Flutter 会直接断言）。
          Material(
            color: Colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: LcbColors.card,
                  borderRadius: BorderRadius.circular(
                    LcbRadius.panel,
                  ),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: widget.episodes.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    thickness: 1,
                    indent: 52,
                    endIndent: 12,
                    color: LcbColors.cardDivider,
                  ),
                  itemBuilder: (_, i) => ListTile(
                    dense: true,
                    leading: Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: LcbColors.surface,
                        borderRadius: BorderRadius.circular(LcbRadius.sm),
                      ),
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: LcbType.caption,
                          color: LcbColors.textSecondary,
                        ),
                      ),
                    ),
                    title: Text(
                      '${i + 1}. ${widget.episodes[i]}',
                      style: TextStyle(
                        fontSize: LcbType.bodyLarge,
                        color: LcbColors.text,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '复制本集',
                          icon: Icon(
                            Icons.copy_all,
                            size: 18,
                            color: LcbColors.primaryDim,
                          ),
                          onPressed: () => _copyOne(i),
                        ),
                        IconButton(
                          key: ValueKey('download_episode_$i'),
                          tooltip: '缓存本集',
                          icon: Icon(
                            _queueingOne.contains(i)
                                ? Icons.hourglass_top
                                : Icons.download_rounded,
                            size: 18,
                            color: LcbColors.primaryDim,
                          ),
                          onPressed: _queueing || _queueingOne.contains(i)
                              ? null
                              : () => _queueOne(i),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('download_add_cache_all'),
            onPressed: _queueing || _copying ? null : _queueAll,
            icon: Icon(
              _queueing ? Icons.hourglass_top : Icons.download_for_offline_outlined,
              size: 18,
            ),
            label: Text(_queueing ? '正在加入缓存…' : '全部加入缓存'),
            style: FilledButton.styleFrom(
              backgroundColor: LcbColors.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LcbRadius.sm),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 追更弹框的样式断言锚点。
const followDialogShellKey = Key('detail_follow_dialog_shell');
const followDialogCloseKey = Key('detail_follow_dialog_close');

/// 追更主入口：1.1.9 详情页点「追更」先弹短剧追更日历 sheet；
/// 日历右上角 ⇄ 再进「追更平台」弹框，手动搜索才走 TMDB 匹配。
///
/// [store] 为空时（例如没有 StoreScope 的 widget 测试）保持如实空态。
Future<void> showFollowDialog(
  BuildContext context,
  String title, {
  AppStore? store,
  String tmdbApiKey = '',
  MediaItem? item,
  VoidCallback? onPlay,
}) {
  if (store != null && item != null) {
    return showShortDramaFollowDialog(
      context,
      item: item,
      store: store,
      onPlay: onPlay,
    );
  }
  if (store == null || store.followPlatform == FollowPlatform.none) {
    return showLcbNoticeDialog(
      context: context,
      title: '追更',
      message: '还没有登录 Trakt 或 Bangumi 账号。\n\n'
          '请先到 设置 → 账号管理 登录后，再把「$title」加入追更。',
    );
  }
  return showTmdbMatchDialog(
    context,
    title,
    store: store,
    tmdbApiKey: tmdbApiKey,
  );
}

/// 「在 X 里手动搜索」子弹框：按片名在 TMDB 搜索，让用户确认匹配后
/// 通过 [FollowClient] 加入/取消追更。没有 TMDB Key 时如实说明。
Future<void> showTmdbMatchDialog(
  BuildContext context,
  String title, {
  required AppStore store,
  String tmdbApiKey = '',
}) =>
    showRemoteDialog<void>(
      context: context,
      builder: (_) => _FollowDialog(
        title: title,
        store: store,
        tmdbApiKey: tmdbApiKey,
      ),
    );

class _FollowDialog extends StatefulWidget {
  const _FollowDialog({
    required this.title,
    required this.store,
    required this.tmdbApiKey,
  });

  final String title;
  final AppStore store;
  final String tmdbApiKey;

  @override
  State<_FollowDialog> createState() => _FollowDialogState();
}

class _FollowDialogState extends State<_FollowDialog> {
  List<MediaItem> _matches = const [];
  bool _searching = false;
  bool _acting = false;
  String? _message;
  FollowClient? _client;

  @override
  void initState() {
    super.initState();
    final platform = widget.store.followPlatform;
    final account = widget.store.followAccount(platform);
    if (account != null) {
      _client = FollowClient(
        platform: platform,
        token: account.accessToken,
      );
    }
    _search();
  }

  Future<void> _search() async {
    if (widget.tmdbApiKey.trim().isEmpty) {
      setState(() => _message = '请先到 设置 → 账号管理 配置 TMDB API Key，才能匹配作品');
      return;
    }
    setState(() {
      _searching = true;
      _message = null;
    });
    try {
      final matches = await TmdbService.search(
        widget.tmdbApiKey,
        widget.title,
        kind: 'tv',
      );
      if (!mounted) return;
      setState(() {
        _matches = matches.take(5).toList();
        _searching = false;
      });
      if (_matches.isEmpty) {
        setState(() => _message = 'TMDB 没有找到匹配的作品，换个片名或稍后再试');
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _message = 'TMDB 匹配失败：$error';
      });
    }
  }

  Future<void> _toggle(MediaItem match, bool followed) async {
    final client = _client;
    if (client == null || _acting) return;
    final tmdbId = match.id.replaceFirst('tmdb-', '');
    final key = 'follow-${client.platform.storageKey}-$tmdbId';
    setState(() => _acting = true);
    try {
      FollowEntry? existing;
      for (final entry in widget.store.follows) {
        if (entry.key == key) {
          existing = entry;
          break;
        }
      }
      if (followed && existing != null) {
        await client.removeFollow(
          externalId: existing.externalId,
          tmdbId: tmdbId,
        );
        await widget.store.removeFollow(key);
      } else {
        await client.addFollow(
          externalId: tmdbId,
          tmdbId: tmdbId,
          title: match.title,
        );
        await widget.store.addFollow(FollowEntry(
          key: key,
          title: match.title,
          platform: client.platform,
          externalId: tmdbId,
          tmdbId: tmdbId,
          poster: match.image ?? '',
          addedAt: DateTime.now().millisecondsSinceEpoch,
        ));
      }
      if (!mounted) return;
      setState(() {
        _acting = false;
        _message = followed ? '已取消追更' : '已加入追更';
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _acting = false;
        _message = '追更操作失败：$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return LcbDialogShell(
      shellKey: followDialogShellKey,
      closeKey: followDialogCloseKey,
      title: '追更',
      bottomPadding: 20,
      titleActions: [
        Text(
          widget.store.followPlatform.label,
          style: TextStyle(fontSize: LcbType.caption, color: LcbColors.textSecondary),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: LcbDialogShell.titleGap),
          Text(
            '正在 ${widget.store.followPlatform.label} 里匹配「${widget.title}」',
            style: TextStyle(fontSize: LcbType.body, color: LcbColors.textSecondary),
          ),
          const SizedBox(height: 12),
          if (_searching)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              // LcbDialogShell 是透明 Dialog 包白 Container，ListTile 的
              // ink 需要 Material 祖先，否则 Flutter 会断言。
              child: Material(
                type: MaterialType.transparency,
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _matches.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final match = _matches[i];
                    final key =
                        'follow-${widget.store.followPlatform.storageKey}-'
                        '${match.id.replaceFirst('tmdb-', '')}';
                    final followed = widget.store.isFollowed(key);
                    return ListTile(
                      dense: true,
                      title: Text(match.title),
                      subtitle: match.year == null
                          ? null
                          : Text(
                              '${match.year}',
                              style: const TextStyle(fontSize: LcbType.caption),
                            ),
                      trailing: FilledButton.tonal(
                        onPressed: _acting ? null : () => _toggle(match, followed),
                        child: Text(followed ? '取消追更' : '加入追更'),
                      ),
                    );
                  },
                ),
              ),
            ),
          if (_message != null) ...[
            const SizedBox(height: 10),
            Text(
              _message!,
              style: TextStyle(fontSize: LcbType.body, color: LcbColors.primary),
            ),
          ],
        ],
      ),
    );
  }
}

/// 收藏到弹框的样式断言锚点。
const favoriteFolderShellKey = Key('detail_favorite_folder_shell');
const favoriteFolderCloseKey = Key('detail_favorite_folder_close');
const favoriteFolderNewKey = Key('detail_favorite_folder_new');
const favoriteFolderNameKey = Key('detail_favorite_folder_name');

/// 收藏到：1.1.9 是一个白色选择框——灰色选项组里每个收藏夹一行（蓝色文件夹
/// 方块 + 名称 + 真实作品数），末行绿色「新建收藏夹」带右箭头；组下说明「再点
/// 一次已选的收藏夹就是不收藏。」，底部整条紫「确定」。
///
/// [counts] 传各收藏夹的真实作品数（`favorites.where(folderId == id).length`）；
/// 不传时右侧不显示数字，绝不编造。
Future<FavoritePick?> showFavoriteFolderDialog(
  BuildContext context,
  List<FavoriteFolder> folders, {
  Map<String, int>? counts,
}) => showRemoteDialog<FavoritePick>(
  context: context,
  builder: (_) => _FavoriteFolderDialog(folders: folders, counts: counts),
);

class _FavoriteFolderDialog extends StatefulWidget {
  const _FavoriteFolderDialog({
    required this.folders,
    required this.counts,
  });

  final List<FavoriteFolder> folders;
  final Map<String, int>? counts;

  @override
  State<_FavoriteFolderDialog> createState() => _FavoriteFolderDialogState();
}

class _FavoriteFolderDialogState extends State<_FavoriteFolderDialog> {
  String? _selected;
  bool _creating = false;
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_creating) {
      final name = _controller.text.trim();
      if (name.isEmpty) return;
      Navigator.of(context).pop(FavoritePick(newFolderName: name));
    } else if (_selected == null) {
      // 原版「再点一次已选的收藏夹就是不收藏」：取消选择后确定 = 不收藏。
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pop(FavoritePick(folderId: _selected));
    }
  }

  @override
  Widget build(BuildContext context) {
    final counts = widget.counts;
    return LcbDialogShell(
      shellKey: favoriteFolderShellKey,
      closeKey: favoriteFolderCloseKey,
      title: '收藏到',
      bottomPadding: 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: LcbDialogShell.titleGap),
          // 灰色选项组：收藏夹行 + 新建收藏夹行，1px 分隔线缩进 65/16。
          // 用自定义行而非 ListTile：桌面端 ListTile 的 hover/splash 会给行
          // 画一层深灰底，原版没有，必须用透明 GestureDetector 自己控制。
          Container(
            decoration: BoxDecoration(
              color: LcbColors.dialogGroup,
              borderRadius: BorderRadius.circular(LcbRadius.panel),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final folder in widget.folders) ...[
                  _folderRow(folder, counts),
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: 65,
                    endIndent: 16,
                    color: LcbColors.cardDivider,
                  ),
                ],
                _row(
                  key: favoriteFolderNewKey,
                  boxColor: LcbColors.sysGreen,
                  icon: Icons.add,
                  label: '新建收藏夹',
                  trailing: Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: LcbColors.textSecondary,
                  ),
                  onTap: () => setState(() => _creating = true),
                ),
              ],
            ),
          ),
          if (_creating) ...[
            const SizedBox(height: 12),
            Container(
              key: favoriteFolderNameKey,
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: LcbColors.dialogField,
                borderRadius: BorderRadius.circular(LcbRadius.card),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.folder_outlined,
                    size: 17,
                    color: LcbColors.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: '收藏夹名称',
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            '再点一次已选的收藏夹就是不收藏。',
            style: TextStyle(
              fontSize: LcbType.label,
              color: LcbColors.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 50,
            child: FilledButton(
              onPressed: _confirm,
              style: FilledButton.styleFrom(
                backgroundColor: LcbColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(LcbRadius.control),
                ),
              ),
              child: const Text('确定'),
            ),
          ),
        ],
      ),
    );
  }

  /// 选项组里的一行：36px 彩色圆角方块图标 + 名称 + 右侧附件。
  /// 用 GestureDetector 而非 ListTile，避免桌面端 hover/splash 深灰底。
  Widget _row({
    Key? key,
    required Color boxColor,
    required IconData icon,
    required String label,
    Widget? trailing,
    required VoidCallback onTap,
  }) => ClickGestureDetector(
    key: key,
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: boxColor,
                borderRadius: BorderRadius.circular(LcbRadius.control),
              ),
              child: Icon(icon, size: 20, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                // 1.1.9「收藏到分组」选项行文字半粗体，与其它操作菜单一致。
                style: TextStyle(
                  fontSize: LcbType.title,
                  fontWeight: FontWeight.w600,
                  color: LcbColors.text,
                ),
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
      ),
    ),
  );

  Widget _folderRow(FavoriteFolder folder, Map<String, int>? counts) {
    final selected = _selected == folder.id;
    final count = counts?[folder.id];
    return _row(
      boxColor: LcbColors.primary,
      icon: Icons.folder,
      label: folder.name,
      trailing: count == null
          ? null
          : Text(
              '$count',
              style: TextStyle(
                fontSize: LcbType.bodyLarge,
                color: selected ? LcbColors.primary : LcbColors.textSecondary,
              ),
            ),
      onTap: () => setState(() {
        _selected = selected ? null : folder.id;
        _creating = false;
      }),
    );
  }
}
