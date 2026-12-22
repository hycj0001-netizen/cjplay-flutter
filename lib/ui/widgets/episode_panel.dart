import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/ai/title_clean_display.dart';
import 'glass_surface.dart';
import 'remote_focusable.dart';

/// 播放页右下角的选集抽屉。原版是逐行列表，顶栏带排序与搜索；
/// 开启了「集名净化」时显示整理后的文案，点选仍用原始 index（不影响播放）。
///
/// 线路 / 画质 / 声音（[tracks]）和剧集放在同一个抽屉里：它们都属于
/// 「这一集从哪儿播」。顶栏的「切换线路」按钮（和排序按钮同款）点一下才
/// 展开在剧集列表上方，平时不占位置；搜索剧集时暂时收起。
class EpisodePanel extends StatefulWidget {
  const EpisodePanel({
    super.key,
    required this.episodes,
    required this.currentIndex,
    required this.onPick,
    this.title = '选集',
    this.settings,
    this.tracks,
    this.initialTracksExpanded = false,
  });

  final List<String> episodes;
  final int currentIndex;
  final ValueChanged<int> onPick;
  final String title;
  final AppSettings? settings;

  /// 可切换的线路 / 画质 / 声音选项；没有可切的内容时传 null。
  final Widget? tracks;

  /// 进来时线路区是否已经展开。切线路后重开的这一页保持展开，用户不用
  /// 再点一次「切换线路」；普通打开仍是收起的。
  final bool initialTracksExpanded;

  @override
  State<EpisodePanel> createState() => _EpisodePanelState();
}

class _EpisodePanelState extends State<EpisodePanel> {
  String _query = '';
  bool _descending = false;
  bool _searching = false;
  late bool _tracksExpanded;

  @override
  void initState() {
    super.initState();
    _tracksExpanded = widget.initialTracksExpanded;
  }

  String _labelOf(int index) {
    // 单集电影和详情页保持一致：网盘文件名塞进选集抽屉也是一长串，
    // 统一显示「正片」，点选仍用原始 index。
    final filmLabel = TitleCleanDisplay.filmOrEmpty(widget.episodes.length);
    if (filmLabel.isNotEmpty) return filmLabel;
    final raw = widget.episodes[index].trim();
    final settings = widget.settings;
    final shown = settings == null
        ? raw
        : TitleCleanDisplay.episode(settings, raw, index: index);
    if (shown.isEmpty) return '${index + 1}';
    // 过长时省略中间、保留首尾，比只砍尾部更能辨认是哪一集/哪个版本。
    return TitleCleanDisplay.ellipsizeMiddleChars(shown, 14);
  }

  List<int> _visible() {
    final indices = [
      for (var i = 0; i < widget.episodes.length; i++) i,
    ];
    if (_descending) indices.sort((a, b) => b.compareTo(a));
    if (_query.isEmpty) return indices;
    return indices
        .where((i) => _labelOf(i).contains(_query))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.maybeOf(context)?.size.height ?? 720;
    final maxHeight = (screen - 220).clamp(200.0, 560.0);
    final visible = _visible();
    final hasTracks = widget.tracks != null;
    final hasEpisodes = widget.episodes.isNotEmpty;
    // 有剧集时收在顶栏按钮后面，点开才展开；没有剧集（例如播放失败时的
    // 「切换线路」）整个抽屉就是来选线路的，直接展开，不再多一次点击。
    final showTracks =
        hasTracks && !_searching && (!hasEpisodes || _tracksExpanded);
    final emptyText = Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Text(
          '没有匹配的剧集',
          style: TextStyle(
            fontSize: LcbType.body,
            color: LcbColors.textSecondary,
          ),
        ),
      ),
    );
    return LcbGlassSurface(
      color: const Color(0xF21C1C1E),
      borderRadius: BorderRadius.circular(LcbRadius.card),
      child: Container(
        width: 372,
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0x1FFFFFFF)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(14, 10, hasEpisodes ? 8 : 14, 6),
              child: Row(
                children: [
                  Text(
                    hasEpisodes || !hasTracks ? widget.title : '切换线路',
                    style: const TextStyle(
                      fontSize: LcbType.bodyLarge,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  if (hasEpisodes) ...[
                    const SizedBox(width: 8),
                    Text(
                      '共 ${widget.episodes.length} 集',
                      style: const TextStyle(
                        fontSize: LcbType.label,
                        color: Color(0x8CFFFFFF),
                      ),
                    ),
                    const Spacer(),
                    if (hasTracks && !_searching)
                      TextButton(
                        key: const ValueKey('episode-tracks-toggle'),
                        onPressed: () =>
                            setState(() => _tracksExpanded = !_tracksExpanded),
                        child: Text(_tracksExpanded ? '收起线路' : '切换线路'),
                      ),
                    TextButton(
                      onPressed: () =>
                          setState(() => _descending = !_descending),
                      child: Text(_descending ? '倒序' : '正序'),
                    ),
                    IconButton(
                      onPressed: () => setState(() {
                        _searching = !_searching;
                        if (!_searching) _query = '';
                      }),
                      icon: Icon(
                        _searching ? Icons.search_off : Icons.search,
                        size: 16,
                      ),
                      color: LcbColors.textSecondary,
                      splashRadius: 18,
                      tooltip: '搜索剧集',
                    ),
                  ],
                ],
              ),
            ),
            if (_searching)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: TextField(
                  autofocus: true,
                  onChanged: (value) =>
                      setState(() => _query = value.trim()),
                  decoration: const InputDecoration(
                    hintText: '搜索剧集',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            if (showTracks) ...[
              ConstrainedBox(
                // 正常情况下只有线路一组（一两行）；多画质/多音轨这种少见情况
                // 下别让轨道区把剧集列表挤没，超出部分在块内滚动。
                constraints: BoxConstraints(
                  maxHeight: (maxHeight * 0.5).clamp(120.0, 260.0),
                ),
                child: SingleChildScrollView(child: widget.tracks),
              ),
              if (hasEpisodes)
                Container(
                  height: 1,
                  margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  color: const Color(0x1FFFFFFF),
                ),
            ],
            if (hasEpisodes || !hasTracks)
              Flexible(
                child: visible.isEmpty
                    ? emptyText
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        itemCount: visible.length,
                        itemBuilder: (_, position) {
                          final index = visible[position];
                          return _EpisodeRow(
                            key: ValueKey('episode-chip-$index'),
                            label: _labelOf(index),
                            current: index == widget.currentIndex,
                            onTap: index == widget.currentIndex
                                ? null
                                : () => widget.onPick(index),
                          );
                        },
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EpisodeRow extends StatefulWidget {
  const _EpisodeRow({
    super.key,
    required this.label,
    required this.current,
    this.onTap,
  });

  final String label;
  final bool current;
  final VoidCallback? onTap;

  @override
  State<_EpisodeRow> createState() => _EpisodeRowState();
}

class _EpisodeRowState extends State<_EpisodeRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.current
        ? const Color(0x33C8B6FF)
        : _hover
        ? const Color(0x2EFFFFFF)
        : const Color(0x14FFFFFF);
    return MouseRegion(
      cursor: widget.current ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: ClickGestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: 38,
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(LcbRadius.sm),
            border: widget.current
                ? Border.all(color: const Color(0xFFC8B6FF))
                : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: LcbType.body,
                    fontWeight: widget.current ? FontWeight.w600 : FontWeight.w400,
                    color: Colors.white,
                  ),
                ),
              ),
              if (widget.current)
                const Icon(Icons.check, size: 15, color: Color(0xFFC8B6FF)),
            ],
          ),
        ),
      ),
    );
  }
}
