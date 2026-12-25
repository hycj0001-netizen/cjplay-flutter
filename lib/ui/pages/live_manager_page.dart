import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/nav.dart';
import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/config_fetcher.dart' show fetchPlainText;
import '../../services/live_catalogue.dart';
import '../../services/store.dart';

/// 「设置 → 直播管理」的频道浏览区：列出每个直播源的真实频道，可搜索，
/// 点频道直接用壳层的播放作用域起播。数据来自真实 M3U / TXT 列表，
/// 解析不出来就如实说，不编造频道。
class LiveChannelBrowser extends StatefulWidget {
  const LiveChannelBrowser({super.key});

  /// 测试缝：注入一段 M3U / TXT 文本，避免测试真的去拉远端列表。
  /// 为 null 时走 [LiveCatalogue] 自己的真实拉取。
  @visibleForTesting
  static LiveTextFetcher? fetchOverride;

  @override
  State<LiveChannelBrowser> createState() => LiveChannelBrowserState();
}

class LiveChannelBrowserState extends State<LiveChannelBrowser> {
  final TextEditingController _search = TextEditingController();
  final Map<String, _LiveState> _states = <String, _LiveState>{};
  String _query = '';

  /// 收藏的频道 id（就是频道的主播放地址，和 MediaItem.id 同源）。
  final Set<String> _favorites = <String>{};
  bool _onlyFavorites = false;

  /// 选中的直播分组（null = 全部分组）。分组名来自列表自身的 group-title。
  String? _group;
  static const _favoritesKey = 'flutter.arcaneLiveFavorites';

  @override
  void initState() {
    super.initState();
    unawaited(_loadFavorites());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_favoritesKey);
      if (raw == null || !mounted) return;
      setState(() => _favorites
        ..clear()
        ..addAll(raw));
    } on Object {
      // 偏好不可用时按“没有收藏”处理，不影响浏览频道。
    }
  }

  Future<void> _toggleFavorite(String id) async {
    setState(() {
      if (!_favorites.remove(id)) _favorites.add(id);
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_favoritesKey, _favorites.toList());
    } on Object {
      // 写不进去也不回滚：当前会话的收藏状态照常生效。
    }
  }

  /// 直播列表的本地快照：网络断了、或列表地址临时失效时，仍能显示上次
  /// 抓到的真实频道，并明确标注这是快照（不冒充实时）。
  static String _snapshotTextKey(String id) => 'flutter.arcaneLiveSnap.$id';
  static String _snapshotAtKey(String id) => 'flutter.arcaneLiveSnapAt.$id';

  Future<({String text, int savedAt})?> _readSnapshot(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(_snapshotTextKey(id));
      if (text == null || text.trim().isEmpty) return null;
      return (text: text, savedAt: prefs.getInt(_snapshotAtKey(id)) ?? 0);
    } on Object {
      return null;
    }
  }

  Future<void> _writeSnapshot(String id, String text) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_snapshotTextKey(id), text);
      await prefs.setInt(
        _snapshotAtKey(id),
        DateTime.now().millisecondsSinceEpoch,
      );
    } on Object {
      // 存不下不影响本次显示。
    }
  }

  Future<void> _load(AppStore store, SourceInfo source) async {
    final existing = _states[source.id];
    if (existing != null && existing.loading) return;
    setState(() {
      _states[source.id] = _LiveState(loading: true, channels: const []);
    });
    // 不传 fetch 时用 LiveCatalogue 自己的真实拉取（plain text）；
    // liveTextStub 只是 store 里的测试缝，页面不该碰。
    final baseFetch = LiveChannelBrowser.fetchOverride;
    var result = await LiveCatalogue(
      fetch: (url) async {
        final fetched = baseFetch != null
            ? await baseFetch(url)
            : await fetchPlainText(url);
        // 只在真拿到内容时更新快照，失败不覆盖上次的好数据。
        final text = fetched.text;
        if (text != null && text.trim().isNotEmpty) {
          await _writeSnapshot(source.id, text);
        }
        return fetched;
      },
    ).load(source);

    var stale = false;
    var snapshotAt = 0;
    if (result.error != null) {
      // 网络失败：退回本地快照，并把「这是什么时候的列表」写清楚。
      final snapshot = await _readSnapshot(source.id);
      if (snapshot != null) {
        final fallback = await LiveCatalogue(
          fetch: (url) async =>
              (text: snapshot.text, latencyMs: 0, error: null),
        ).load(source);
        if (fallback.sections.isNotEmpty) {
          result = fallback;
          stale = true;
          snapshotAt = snapshot.savedAt;
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _states[source.id] = _LiveState(
        loading: false,
        channels: [
          for (final section in result.sections)
            for (final item in section.items) item,
        ],
        // section.title 就是 group-title / #genre# 的名字。
        groups: {
          for (final section in result.sections)
            for (final item in section.items) item.id: section.title,
        },
        error: stale ? null : result.error,
        stale: stale,
        snapshotAt: snapshotAt,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final lives = store.sources.where((s) => s.type == 'live').toList();
    if (lives.isEmpty) {
      return const SizedBox.shrink();
    }
    final quiet = LcbColors.isDark
        ? const Color(0xFF9AA7BA)
        : const Color(0xFF7C8798);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _BrowserLabel('频道'),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Container(
            height: 38,
            decoration: BoxDecoration(
              color: LcbColors.searchFill,
              borderRadius: BorderRadius.circular(LcbRadius.control),
            ),
            child: Row(
              children: [
                const SizedBox(width: 10),
                Icon(Icons.search, size: 18, color: quiet),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    key: const ValueKey('live-manager-search'),
                    controller: _search,
                    onChanged: (value) => setState(() => _query = value),
                    style: TextStyle(fontSize: 14, color: LcbColors.text),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: '搜索频道名称',
                      hintStyle: TextStyle(fontSize: 14, color: quiet),
                    ),
                  ),
                ),
                if (_query.isNotEmpty)
                  IconButton(
                    key: const ValueKey('live-manager-search-clear'),
                    icon: Icon(Icons.close, size: 16, color: quiet),
                    onPressed: () => setState(() {
                      _query = '';
                      _search.clear();
                    }),
                  ),
              ],
            ),
          ),
        ),
        // 只看收藏：收藏是本地偏好（flutter.arcaneLiveFavorites），
        // 没收藏时按钮仍可点，但会如实说没有收藏。
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              InkWell(
                key: const ValueKey('live-manager-favorites-toggle'),
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => _onlyFavorites = !_onlyFavorites),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: _onlyFavorites
                        ? (LcbColors.isDark
                              ? const Color(0x33FFFFFF)
                              : const Color(0xFFE4EAF3))
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _onlyFavorites
                          ? (LcbColors.isDark
                                ? const Color(0x66FFFFFF)
                                : const Color(0xFF3E5F8C))
                          : (LcbColors.isDark
                                ? const Color(0x22FFFFFF)
                                : const Color(0xFFDCE4EF)),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _onlyFavorites
                            ? CupertinoIcons.star_fill
                            : CupertinoIcons.star,
                        size: 14,
                        color: LcbColors.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '只看收藏 ${_favorites.length}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: _onlyFavorites
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: LcbColors.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        // 真实分组筛选：分组名就是 M3U 的 group-title / TXT 的 #genre#。
        // 分组只来自已加载的列表，不预设、不编造。
        if (_allGroups(store).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _groupChip('全部分组', null),
                for (final name in _allGroups(store)) _groupChip(name, name),
              ],
            ),
          ),
        for (final source in lives) _buildSource(store, source),
      ],
    );
  }

  /// 所有直播源里出现过的分组名（去重、保持出现顺序）。
  List<String> _allGroups(AppStore store) {
    final seen = <String>{};
    for (final source in store.sources) {
      if (source.type != 'live') continue;
      final groups = _states[source.id]?.groups;
      if (groups == null) continue;
      for (final name in groups.values) {
        if (name.isNotEmpty) seen.add(name);
      }
    }
    return seen.toList();
  }

  Widget _groupChip(String label, String? value) {
    final selected = _group == value;
    final dark = LcbColors.isDark;
    return InkWell(
      key: ValueKey('live-manager-group-${value ?? 'all'}'),
      borderRadius: BorderRadius.circular(14),
      onTap: () => setState(() => _group = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? (dark ? const Color(0x33FFFFFF) : const Color(0xFFE4EAF3))
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? (dark ? const Color(0x66FFFFFF) : const Color(0xFF3E5F8C))
                : (dark ? const Color(0x22FFFFFF) : const Color(0xFFDCE4EF)),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
            color: LcbColors.text,
          ),
        ),
      ),
    );
  }

  Widget _buildSource(AppStore store, SourceInfo source) {
    final state = _states[source.id];
    if (state == null) {
      // 第一次构建就把列表拉起来；解析是异步的，页面先给一行占位。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load(store, source));
      });
      return _LiveHeaderRow(
        name: source.name,
        trailing: '读取中…',
        onReload: () => unawaited(_load(store, source)),
      );
    }
    if (state.loading) {
      return _LiveHeaderRow(
        name: source.name,
        trailing: '读取中…',
        onReload: () => unawaited(_load(store, source)),
      );
    }
    final error = state.error;
    if (error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _LiveHeaderRow(
            name: source.name,
            trailing: '读取失败',
            onReload: () => unawaited(_load(store, source)),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              error,
              key: ValueKey('live-manager-error-${source.id}'),
              style: TextStyle(fontSize: 12.5, color: LcbColors.textSecondary),
            ),
          ),
        ],
      );
    }
    final needle = _query.trim();
    final channels = [
      for (final channel in state.channels)
        if ((needle.isEmpty || channel.title.contains(needle)) &&
            (!_onlyFavorites || _favorites.contains(channel.id)) &&
            (_group == null || state.groups[channel.id] == _group))
          channel,
    ];
    if (channels.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _LiveHeaderRow(
            name: source.name,
            trailing: needle.isNotEmpty
                ? '没有匹配的频道'
                : (_group != null
                      ? '这个分组下没有频道'
                      : (_onlyFavorites ? '没有收藏的频道' : '没有频道')),
            onReload: () => unawaited(_load(store, source)),
          ),
          const SizedBox(height: 8),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LiveHeaderRow(
          name: source.name,
          // 计数写「显示 X / 共 Y」：分组或搜索把列表收窄时，只报一个数字会
          // 让人以为整个源就这么多频道。
          trailing: _countLabel(state.channels.length, channels.length),
          onReload: () => unawaited(_load(store, source)),
        ),
        // 快照兜底要说清楚：这是上次抓到的列表，不是当前网络结果。
        if (state.stale)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              state.snapshotAt > 0
                  ? '网络没读到，正在用 ${_formatSnapTime(state.snapshotAt)} 的本地快照'
                  : '网络没读到，正在用本地快照',
              key: ValueKey('live-manager-stale-${source.id}'),
              style: TextStyle(
                fontSize: 12,
                color: LcbColors.sysOrange,
              ),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final channel in channels.take(_maxRenderedChannels))
              _LiveChannelChip(
                item: channel,
                favorite: _favorites.contains(channel.id),
                onTap: () => LcbPlayScope.playOf(context, channel),
                onToggleFavorite: () =>
                    unawaited(_toggleFavorite(channel.id)),
              ),
          ],
        ),
        if (channels.length > _maxRenderedChannels)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              // 不静默丢频道：超出上限时明确说还有多少没画出来。
              '还有 ${channels.length - _maxRenderedChannels} 个频道未显示，'
              '用搜索或分组缩小范围',
              key: ValueKey('live-manager-truncated-${source.id}'),
              style: TextStyle(
                fontSize: 12,
                color: LcbColors.textSecondary,
              ),
            ),
          ),
        const SizedBox(height: 18),
      ],
    );
  }

  /// 一次最多画这么多个频道胶囊。真实直播源常有几千个频道，全画会把页面
  /// 卡住；超出的部分用搜索/分组收窄，并在下方如实写出剩余数量。
  static const _maxRenderedChannels = 120;

  /// 快照时间写成「今天 HH:mm」/「MM-DD HH:mm」，跨年才带年份。
  static String _formatSnapTime(int millis) {
    final at = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final hm = '${two(at.hour)}:${two(at.minute)}';
    if (at.year == now.year && at.month == now.month && at.day == now.day) {
      return '今天 $hm';
    }
    if (at.year == now.year) return '${two(at.month)}-${two(at.day)} $hm';
    return '${at.year}-${two(at.month)}-${two(at.day)} $hm';
  }

  /// 标题右侧计数。
  ///
  /// 三种情况分开写，避免「说的数字」和「画出来的」不一致：
  /// - 全部画出来了：`N 个频道`；
  /// - 被搜索/分组收窄：`显示 X / 共 Y`；
  /// - 通过筛选但超出渲染上限：`显示 120 / 共 Y`（下面还会写剩余数量）。
  static String _countLabel(int total, int shown) {
    final rendered =
        shown > _maxRenderedChannels ? _maxRenderedChannels : shown;
    if (rendered == total) return '$total 个频道';
    return '显示 $rendered / 共 $total';
  }
}

class _LiveState {
  _LiveState({
    required this.loading,
    required this.channels,
    this.error,
    this.groups = const {},
    this.stale = false,
    this.snapshotAt = 0,
  });

  final bool loading;
  final List<MediaItem> channels;

  /// 频道 id → 分组名。M3U 的 group-title / TXT 的 #genre# 是真实分组，
  /// 之前摊平成一条列表就把它丢了；这里留一份给分组筛选用。
  final Map<String, String> groups;

  final String? error;

  /// 这份列表来自本地快照（网络失败时的兜底），不是刚抓到的。
  final bool stale;

  /// 快照的保存时间（毫秒）；非快照时为 0。
  final int snapshotAt;
}

class _LiveHeaderRow extends StatelessWidget {
  const _LiveHeaderRow({
    required this.name,
    required this.trailing,
    required this.onReload,
  });

  final String name;
  final String trailing;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(CupertinoIcons.tv_fill, size: 16, color: LcbColors.sysGreen),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: LcbColors.text,
              ),
            ),
          ),
          Text(
            trailing,
            style: TextStyle(
              fontSize: 12,
              color: LcbColors.textSecondary,
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            key: ValueKey('live-manager-reload-$name'),
            tooltip: '重新读取',
            onPressed: onReload,
            icon: Icon(
              CupertinoIcons.refresh,
              size: 16,
              color: LcbColors.textSecondary,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          ),
        ],
      ),
    );
  }
}

class _LiveChannelChip extends StatelessWidget {
  const _LiveChannelChip({
    required this.item,
    required this.onTap,
    required this.favorite,
    required this.onToggleFavorite,
  });

  final MediaItem item;
  final VoidCallback onTap;
  final bool favorite;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final lines =
        item.playLines.isNotEmpty ? item.playLines.first.episodes.length : 1;
    return Material(
      color: LcbColors.card,
      borderRadius: BorderRadius.circular(LcbRadius.control),
      child: InkWell(
        key: ValueKey('live-manager-channel-${item.title}'),
        borderRadius: BorderRadius.circular(LcbRadius.control),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.play_circle,
                size: 15,
                color: LcbColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                item.title,
                style: TextStyle(fontSize: 13, color: LcbColors.text),
              ),
              if (lines > 1) ...[
                const SizedBox(width: 6),
                Text(
                  '$lines 线路',
                  style: TextStyle(
                    fontSize: 11,
                    color: LcbColors.textTertiary,
                  ),
                ),
              ],
              const SizedBox(width: 4),
              // 星标是独立热区：点它只收藏，不触发播放。
              GestureDetector(
                key: ValueKey('live-manager-fav-${item.title}'),
                behavior: HitTestBehavior.opaque,
                onTap: onToggleFavorite,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    favorite ? CupertinoIcons.star_fill : CupertinoIcons.star,
                    size: 14,
                    color: favorite
                        ? (LcbColors.isDark
                              ? const Color(0xFFF2C879)
                              : const Color(0xFFB8860B))
                        : LcbColors.textTertiary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrowserLabel extends StatelessWidget {
  const _BrowserLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 12, top: 8, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: LcbType.labelSmall,
          fontWeight: FontWeight.w600,
          color: LcbColors.sidebarLabel,
        ),
      ),
    );
  }
}
