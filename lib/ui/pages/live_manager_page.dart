import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/nav.dart';
import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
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

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load(AppStore store, SourceInfo source) async {
    final existing = _states[source.id];
    if (existing != null && existing.loading) return;
    setState(() {
      _states[source.id] = _LiveState(loading: true, channels: const []);
    });
    // 不传 fetch 时用 LiveCatalogue 自己的真实拉取（plain text）；
    // liveTextStub 只是 store 里的测试缝，页面不该碰。
    final result = await LiveCatalogue(
      fetch: LiveChannelBrowser.fetchOverride,
    ).load(source);
    if (!mounted) return;
    setState(() {
      _states[source.id] = _LiveState(
        loading: false,
        channels: [
          for (final section in result.sections)
            for (final item in section.items) item,
        ],
        error: result.error,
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
        for (final source in lives) _buildSource(store, source),
      ],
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
    final channels = needle.isEmpty
        ? state.channels
        : [
            for (final channel in state.channels)
              if (channel.title.contains(needle)) channel,
          ];
    if (channels.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _LiveHeaderRow(
            name: source.name,
            trailing: needle.isEmpty ? '没有频道' : '没有匹配的频道',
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
          trailing: '${
            needle.isEmpty ? state.channels.length : channels.length
          } 个频道',
          onReload: () => unawaited(_load(store, source)),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final channel in channels.take(120))
              _LiveChannelChip(
                item: channel,
                onTap: () => LcbPlayScope.playOf(context, channel),
              ),
          ],
        ),
        const SizedBox(height: 18),
      ],
    );
  }
}

class _LiveState {
  _LiveState({
    required this.loading,
    required this.channels,
    this.error,
  });

  final bool loading;
  final List<MediaItem> channels;
  final String? error;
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
  const _LiveChannelChip({required this.item, required this.onTap});

  final MediaItem item;
  final VoidCallback onTap;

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
