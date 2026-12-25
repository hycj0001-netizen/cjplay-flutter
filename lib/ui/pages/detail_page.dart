import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/store_scope.dart';
import '../widgets/comments_dialog.dart';
import '../widgets/choice_dialog.dart' show showLcbChoiceDialog;
import '../widgets/detail_action_dialogs.dart';
import '../widgets/input_number_dialog.dart' show showLcbNumberInputDialog;
import '../widgets/manual_scrape_dialog.dart' show showManualScrapeDialog;
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/ai/title_clean_display.dart';
import '../widgets/media_badges.dart';
import '../widgets/poster_art.dart';
import '../widgets/shell_bottom_nav.dart';
import '../widgets/simple_markdown.dart';
import '../widgets/remote_focusable.dart';
import '../widgets/score_badge.dart';

/// 详情页 — 影片详情（hero + 选集 + 演员阵容 + 分类）。
///
/// Structure and metrics come from the original 1.0.6 TVBox detail page at
/// 1920x1040: a full-bleed blurred backdrop 386 high carrying the 204x306
/// poster and the title block, then the episode grid, the cast rail and the
/// category chips on white. The page is pushed into the content column, so the
/// sidebar stays visible and the shell header swaps in a back arrow.
///
/// 换平台 / 下载 / 追更 / 评论 and the 选集 filters all have real dialogs or
/// honest empty states; 收藏 writes to `flutter.favorites`.
class DetailPage extends StatefulWidget {
  const DetailPage({
    super.key,
    required this.item,
    this.episodeIndex,
    this.onPlay,
    this.initialLine = 0,
    this.detailLoading = false,
    this.detailError,
    this.onRetryDetail,
  });

  final MediaItem item;

  /// Episode the user last watched, used for the 「继续」 button and the
  /// highlighted chip. Null for films and for titles with no history.
  final int? episodeIndex;

  /// Invoked with the episode index the user chose to play (null for films) and
  /// the selected play line. The shell resolves the URL and opens the player;
  /// keeping the resolution there lets it fall back to the source's `play`
  /// action when the detail carries no play URLs.
  final void Function(int? episodeIndex, int lineIndex)? onPlay;

  /// 上次实际能播的线路，由 Shell 从设置/历史解析后传入。
  final int initialLine;

  /// 轻量卡（收藏/历史）进详情时还要补拉一次剧集。这一跳可能很慢或失败，
  /// 用三态替代「海报下方一片空白」：加载中 / 失败可重试 / 确实无剧集。
  final bool detailLoading;
  final String? detailError;
  final VoidCallback? onRetryDetail;

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  /// Page of the episode grid currently shown (0-based). Opens on the page that
  /// holds the resume episode, matching the original.
  late int _range = _rangeOf(widget.episodeIndex);

  /// Selected play line (线路) index. When the detail carries [MediaItem.playLines],
  /// the episode grid renders that line's episodes; 0 otherwise.
  late int _line = widget.initialLine;
  bool _lineChosen = false;
  bool _originalNames = false;
  bool _descending = false;

  static const _rangeSize = 20;

  /// AI 整理后的集名（仅显示用），没开 AI 或没配置时为 null。
  List<String>? _aiEpisodes;
  bool _aiPrimed = false;

  /// 安卓原版详情页顶部的小窗：进页自动开始解析播放，可暂停/继续/全屏/关掉。
  /// 真解码在壳层的播放页里，所以小窗只表达状态，不伪造播放进度。
  bool _miniClosed = false;
  bool _inlineStarted = false;
  bool _inlinePlaying = false;
  double _inlineProgress = 0;
  int get _inlineEpisodeIndex {
    final i = widget.episodeIndex ?? 0;
    if (episodes.isEmpty) return 0;
    return i.clamp(0, episodes.length - 1);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_aiPrimed) return;
    _aiPrimed = true;
    _primeAiTitles();
  }

  Future<void> _primeAiTitles() async {
    if (!mounted) return;
    final s = StoreScope.of(context).settings;
    final seed = '${item.siteKey}|${item.title}';
    final cached = TitleCleanDisplay.cachedEpisodes(seed);
    if (cached != null) {
      if (mounted) setState(() => _aiEpisodes = cached);
      return;
    }
    final changed = await TitleCleanDisplay.primeEpisodes(
      seed: seed,
      raw: episodes,
      s: s,
    );
    if (!mounted || !changed) return;
    setState(() => _aiEpisodes = TitleCleanDisplay.cachedEpisodes(seed));
  }

  int _rangeOf(int? index) =>
      index == null ? 0 : (index ~/ _rangeSize).clamp(0, 1 << 20);

  MediaItem get item => widget.item;

  /// Lines to choose from; empty when the record carries no play URLs, which is
  /// the state before the source's detail call lands.
  List<PlayLine> get lines => item.playLines;

  /// Episode labels for the selected line, falling back to [MediaItem.episodes]
  /// when the record carries no play URLs.
  List<String> get episodes {
    if (lines.isNotEmpty && _line < lines.length) {
      return [for (final e in lines[_line].episodes) e.label];
    }
    return item.episodes;
  }

  bool get _isFavorite =>
      StoreScope.of(context).favorites.any((e) => e.title == item.title);

  /// Label for the primary button: 「继续 第N集」 for series, 「播放」 for films.
  String get _resumeLabel {
    if (episodes.isEmpty) return '播放';
    // 单集电影的「集名」是整串网盘文件名，塞进按钮会溢出/截断成难看的串。
    // 按电影处理：有观看进度写「继续播放」，否则「播放」。
    if (episodes.length == 1) {
      return widget.episodeIndex != null ? '继续播放' : '播放';
    }
    final i = widget.episodeIndex;
    if (i != null && i < episodes.length) return '继续 ${episodes[i]}';
    return '继续 ${episodes.first}';
  }

  Future<void> _toggleFavorite() async {
    final store = StoreScope.of(context);
    final existing = store.favorites.where((e) => e.title == item.title);
    if (existing.isNotEmpty) {
      await store.toggleFavorite(existing.first);
      return;
    }
    final folderCounts = <String, int>{
      for (final folder in store.favoriteFolders)
        folder.id: store.favorites.where((e) => e.folderId == folder.id).length,
    };
    final pick = await showFavoriteFolderDialog(
      context,
      store.favoriteFolders,
      counts: folderCounts,
    );
    if (pick == null) return;
    var folderId = pick.folderId;
    if (pick.newFolderName != null) {
      await store.createFavoriteFolder(pick.newFolderName!);
      folderId = store.favoriteFolders.last.id;
    }
    await store.toggleFavorite(
      FavoriteEntry(
        key: '${store.currentSourceId ?? ''}|detail|${item.id}',
        sourceId: store.currentSourceId ?? '',
        title: item.title,
        poster: item.image ?? '',
        latest: item.latest ?? '',
        folderId: folderId,
        addedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  /// Primary button: plays the resume episode for series, the film itself
  /// otherwise.
  void _onPlayPrimary() {
    final cb = widget.onPlay;
    if (cb == null) return;
    if (episodes.isEmpty) {
      cb(null, _line); // film
      return;
    }
    final i = widget.episodeIndex;
    cb(i != null && i < episodes.length ? i : 0, _line);
  }

  /// Episode chip: plays the selected episode (its index within the full list).
  void _onPlayEpisode(int index) => widget.onPlay?.call(index, _line);

  /// 安卓原版详情页的「匹配 TMDB」：打开手动刮削弹框，真实搜索并落库。
  Future<void> _openTmdbMatch() async {
    final store = StoreScope.of(context);
    final changed = await showManualScrapeDialog(
      context,
      item.title,
      store: store,
    );
    if (changed) widget.onRetryDetail?.call();
  }

  /// 安卓原版选集工具条「跳转到指定集数」：输入集号后直接翻到那一页。
  Future<void> _jumpToEpisode() async {
    final total = episodes.length;
    if (total <= 0) return;
    final picked = await showLcbNumberInputDialog(
      context: context,
      title: '跳到指定集数',
      hint: '输入要跳到的集数',
      initialValue: (widget.episodeIndex ?? 0) + 1,
      min: 1,
      max: total,
      suffix: '集',
      note: '当前共 $total 集，输入后翻到对应那一页。',
      confirmLabel: '跳转',
    );
    if (picked == null || !mounted) return;
    final index = (picked - 1).clamp(0, total - 1);
    setState(() => _range = _rangeOf(index));
  }

  /// 详情页顶部内联小窗的“全屏播放”：交给壳层起播当前这一集。
  void _openMiniFullscreen() {
    setState(() => _miniClosed = true);
    _onPlayPrimary();
  }

  void _toggleInlinePlayback() {
    setState(() {
      _inlinePlaying = !_inlinePlaying;
      _inlineProgress = _inlinePlaying ? 0.0 : _inlineProgress;
    });
    if (_inlinePlaying && !_inlineStarted) {
      // 原版进详情就自动开始解析并播放；解析链路在壳层，这里点播放相当于
      // 直接进全屏播放，未出画面不会假装有进度。
      _openMiniFullscreen();
    }
  }

  /// Line chip: switches the selected play line and re-opens the grid on its
  /// first page.
  void _onSelectLine(int line) {
    setState(() {
      _line = line;
      _lineChosen = true;
      _range = 0;
    });
  }

  @override
  void didUpdateWidget(covariant DetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_lineChosen && widget.initialLine != oldWidget.initialLine) {
      setState(() => _line = widget.initialLine);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = LcbMetrics.pagePaddingFor(MediaQuery.sizeOf(context).width);
    final ranges = <int>[
      for (var i = 0; i < (episodes.length / _rangeSize).ceil(); i++)
        i * _rangeSize,
    ];
    final start = _range * _rangeSize;
    final ordered = [
      for (var i = 0; i < episodes.length; i++) i,
    ];
    if (_descending) ordered.sort((a, b) => b.compareTo(a));
    final pageIndices = ordered.skip(start).take(_rangeSize).toList();
    final cleanSettings = StoreScope.of(context).settings;
    // 选集区分电影/剧集/直播三类：电影版本名要显示原文且按内容宽度排版，
    // 剧集集号短标签适合等宽一排，直播线路名同剧集等宽。播放页选集面板
    // 本来就显示真实版本名，详情页必须和它一致。
    final kind = TitleCleanDisplay.kindOf(episodes, live: item.live);
    // badge 文案只认「多版本列表」（单集电影仍显示「正片/原片」），
    // 宽度策略才看 kind，两套判定不可混用。
    final versionList = TitleCleanDisplay.looksLikeVersionList(episodes);
    // 内联小窗是否给出“自动开始播放”的观感：只有真的能起播（有线路/集数）时。
    final canPlayInline = widget.onPlay != null && episodes.isNotEmpty;
    if (canPlayInline && !_inlineStarted) {
      _inlineStarted = true;
      _inlinePlaying = true;
    }
    // Narrow phone chips show only a readable episode number; the full source
    // name lives in the long-press tooltip. Both are derived from the same raw
    // label so a tap still picks the exact same index.
    final pageItems = [
      for (final i in pageIndices)
        (
          badge: versionList
              ? episodes[i].trim()
              : TitleCleanDisplay.episodeBadge(
                  cleanSettings,
                  episodes[i],
                  index: i,
                  episodeCount: episodes.length,
                  originalNames: _originalNames,
                  aiItems: _aiEpisodes,
                ),
          tooltip: versionList
              ? episodes[i].trim()
              : TitleCleanDisplay.episodeForGrid(
                  cleanSettings,
                  episodes[i],
                  index: i,
                  episodeCount: episodes.length,
                  originalNames: _originalNames,
                  title: item.title,
                  aiItems: _aiEpisodes,
                ),
        ),
    ];

    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: true),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Hero(
              item: item,
              resumeLabel: _resumeLabel,
              favorite: _isFavorite,
              onFavorite: _toggleFavorite,
              onPlay: _onPlayPrimary,
              onPlatform: () => showPlatformDialog(context, item.title),
              onDownload: () {
                final store = StoreScope.of(context);
                final selected = lines.isEmpty ? null : lines[_line];
                showDownloadDialog(
                  context,
                  episodes,
                  line: selected,
                  title: item.title,
                  headers: store.playbackHeaders,
                  // 脚本源的 detail url 只是 playerContent 的 id；交给下载工具
                  // 之前必须问源站换回真实地址，不能把 id 当链接复制。
                  resolveUrl: store.resolvesPlayUrl
                      ? (i) async {
                          final target = await store.playTargetReal(
                            item,
                            flag: selected?.name,
                            nid: i,
                          );
                          return target?.url ?? '';
                        }
                      : null,
                );
              },
              onFollow: () {
                final store = StoreScope.of(context);
                showFollowDialog(
                  context,
                  widget.item.title,
                  store: store,
                  tmdbApiKey: store.settings.tmdbApiKey,
                  item: widget.item,
                );
              },
              onComments: () => showCommentsDialog(context),
              onTmdb: _openTmdbMatch,
            ),
            if (canPlayInline && !_miniClosed)
              _InlineMiniPlayer(
                title: item.title,
                subtitle: episodes.isEmpty
                    ? (item.tag ?? '')
                    : episodes[_inlineEpisodeIndex],
                playing: _inlinePlaying,
                progress: _inlineProgress,
                onTogglePlay: _toggleInlinePlayback,
                onFullscreen: _openMiniFullscreen,
                onProgress: (value) =>
                    setState(() => _inlineProgress = value),
                onClose: () => setState(() => _miniClosed = true),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 25, pad, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (episodes.isNotEmpty) ...[
                    _EpisodeHeader(
                      ranges: ranges,
                      selectedRange: _range,
                      onRange: (r) => setState(() => _range = r),
                      total: episodes.length,
                      lineNames: [for (final l in lines) l.name],
                      selectedLine: _line,
                      onSelectLine: _onSelectLine,
                      onPlatform: () => showPlatformDialog(context, item.title),
                      originalNames: _originalNames,
                      onOriginalNames: () =>
                          setState(() => _originalNames = !_originalNames),
                      descending: _descending,
                      onDescending: () =>
                          setState(() => _descending = !_descending),
                      onLocate: () => setState(
                        () => _range = _rangeOf(widget.episodeIndex),
                      ),
                      onJumpTo: _jumpToEpisode,
                      onRefresh: widget.onRetryDetail,
                      // The real site the record came from; the original shows
                      // the same chip, only there it is `「直」荐片` because its
                      // home feed was drawn from that site.
                      siteLabel: StoreScope.of(context).siteNameOfKey(
                        item.siteKey,
                        fallback: item.sourceName ?? '全部站点',
                      ),
                    ),
                    const SizedBox(height: 10),
                    _EpisodeGrid(
                      labels: pageItems,
                      indices: pageIndices,
                      current: widget.episodeIndex,
                      offset: start,
                      kind: kind,
                      onEpisode: _onPlayEpisode,
                    ),
                  ] else
                    _DetailLoadState(
                      loading: widget.detailLoading,
                      error: widget.detailError,
                      onRetry: widget.onRetryDetail,
                    ),
                  if (item.actors.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    const _SectionTitle('演员阵容'),
                    const SizedBox(height: 16),
                    _CastRail(names: item.actors),
                  ],
                  if (item.categories.isNotEmpty) ...[
                    const SizedBox(height: 41),
                    const _SectionTitle('分类'),
                    const SizedBox(height: 16),
                    _CategoryRow(categories: item.categories),
                  ],
                  const SizedBox(height: 40),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Hero
// ---------------------------------------------------------------------------

/// Full-bleed backdrop: the cover blown up and blurred, a bottom white fade,
/// then the poster and the title block on top. Height is fixed at 386, which is
/// poster 306 + 40 top and bottom air in the original.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.item,
    required this.resumeLabel,
    required this.favorite,
    required this.onFavorite,
    required this.onPlay,
    required this.onPlatform,
    required this.onDownload,
    required this.onFollow,
    required this.onComments,
    required this.onTmdb,
  });

  final MediaItem item;
  final String resumeLabel;
  final bool favorite;
  final VoidCallback onFavorite;
  final VoidCallback onPlay;
  final VoidCallback onPlatform;
  final VoidCallback onDownload;
  final VoidCallback onFollow;
  final VoidCallback onComments;
  final VoidCallback onTmdb;

  @override
  Widget build(BuildContext context) {
    if (shellUsesBottomNav(MediaQuery.sizeOf(context).width)) {
      return _phoneHero(context);
    }
    // The hero was a fixed 386-high Stack with an OverflowBox-clipped copy
    // block. On a narrow window the six action pills overflowed their Row
    // (RenderFlex overflow — the yellow/black stripe in the screenshot), and
    // the clip hid the overflow rather than laying it out. Let the content
    // size the hero instead: the 204x306 poster with 35px top and 45px bottom
    // air still gives the original 386 at wide widths, while wrapped pills
    // grow the band and the Positioned.fill backdrop follows along.
    return Stack(
      children: [
        Positioned.fill(
          child: _Backdrop(image: item.image, seed: item.posterSeed),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            LcbMetrics.pagePadding,
            35,
            LcbMetrics.pagePadding,
            45,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(LcbRadius.panel),
                child: SizedBox(
                  width: 204,
                  height: 306,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      PosterArt(
                        key: const ValueKey('detail-poster'),
                        seed: item.posterSeed,
                        image: item.image,
                        // 直播台标是横条图，cover 会被裁切放大成巨块；和首页
                        // 轮播一致用 contain 完整居中。影视海报仍 cover。
                        fit: item.live == true ? BoxFit.contain : BoxFit.cover,
                        alignment: item.live == true
                            ? Alignment.center
                            : Alignment.topCenter,
                      ),
                      MediaBadgeRow(
                        item: item,
                        settings: StoreScope.of(context).settings,
                        location: MediaBadgeLocation.detail,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 32),
              // Copy block starts at y=92 (35 + 57) and x=276 (40 + 204 + 32),
              // matching the original's measured baseline at wide widths.
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 57),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: LcbType.hero,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 13),
                      _MetaChips(item: item),
                      if (item.overview != null && item.overview!.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        // The synopsis column is far narrower than the band: the
                        // original wraps it at ~845 rather than at the window edge.
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 845),
                          child: SimpleMarkdownText(
                            item.overview!,
                            maxLines: 2,
                            style: const TextStyle(
                              fontSize: LcbType.bodyLarge,
                              height: 1.62,
                              color: Color(0xFFE2E2E2),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      _ActionRow(
                        resumeLabel: resumeLabel,
                        favorite: favorite,
                        onFavorite: onFavorite,
                        onPlay: onPlay,
                        onPlatform: onPlatform,
                        onDownload: onDownload,
                        onFollow: onFollow,
                        onComments: onComments,
                        onTmdb: onTmdb,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Phones cannot fit a 204px poster, a 32px gap and six pills side by side.
  /// Keep the cover and title together, then give the chips and actions the
  /// full card width instead of a crushed 90px column.
  Widget _phoneHero(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: _Backdrop(image: item.image, seed: item.posterSeed),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            LcbMetrics.pagePaddingPhone,
            24,
            LcbMetrics.pagePaddingPhone,
            32,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(LcbRadius.card),
                    child: SizedBox(
                      width: 124,
                      height: 186,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          PosterArt(
                            key: const ValueKey('detail-poster'),
                            seed: item.posterSeed,
                            image: item.image,
                            // 直播封面与首页轮播一致：横条台标 contain 居中，
                            // 不被 cover 裁成放大半张脸的巨块。
                            fit: item.live == true ? BoxFit.contain : BoxFit.cover,
                            alignment: item.live == true
                                ? Alignment.center
                                : Alignment.topCenter,
                          ),
                          MediaBadgeRow(
                            item: item,
                            settings: StoreScope.of(context).settings,
                            location: MediaBadgeLocation.detail,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: LcbType.display,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1.18,
                          ),
                        ),
                        const SizedBox(height: 9),
                        _MetaChips(item: item),
                      ],
                    ),
                  ),
                ],
              ),
              if (item.overview != null && item.overview!.isNotEmpty) ...[
                const SizedBox(height: 12),
                SimpleMarkdownText(
                  item.overview!,
                  maxLines: 3,
                  style: const TextStyle(
                    fontSize: LcbType.body,
                    height: 1.5,
                    color: Color(0xFFE2E2E2),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              _ActionRow(
                resumeLabel: resumeLabel,
                favorite: favorite,
                onFavorite: onFavorite,
                onPlay: onPlay,
                onPlatform: onPlatform,
                onDownload: onDownload,
                onFollow: onFollow,
                onComments: onComments,
                onTmdb: onTmdb,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The blurred cover with the bottom fade to white.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.image, required this.seed});

  final String? image;
  final int seed;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (image != null && image!.isNotEmpty)
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
              child: PosterArt(
                seed: seed,
                image: image,
                fit: BoxFit.cover,
                plain: false,
              ),
            )
          else
            const ColoredBox(color: Color(0xFF2B2B2E)),
          // Slight darkening so white type keeps its contrast on bright covers.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [Color(0x9E000000), Color(0x6B000000)],
              ),
            ),
          ),
          // Bottom fade: the band dissolves into the page background.
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 120,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00FFFFFF), Color(0xFFFFFFFF)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The meta row under the title: latest episode, year, region and genres.
class _MetaChips extends StatelessWidget {
  const _MetaChips({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final chips = <String>[
      if (item.latest != null && item.latest!.isNotEmpty) item.latest!,
      if (item.year != null) '${item.year}',
      if (item.area != null && item.area!.isNotEmpty) item.area!,
      ...item.categories,
    ];
    return Wrap(
      spacing: 8,
      // The phone hero stacks these pills into two rows. Without a run gap the
      // rounded borders touch (and read as one glued block), so keep the same
      // breathing room vertically as horizontally.
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // 原版把豆瓣评分放在标签行最前：绿底「豆」+ 分数，无评分时不占位。
        if (item.score != null) ScoreBadge(score: item.score!),
        for (final label in chips)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0x1AFFFFFF),
              borderRadius: BorderRadius.circular(LcbRadius.chip),
              border: Border.all(color: const Color(0x33FFFFFF)),
            ),
            child: Text(
              label,
              style: const TextStyle(
                fontSize: LcbType.body,
                height: 1.3,
                color: Colors.white,
              ),
            ),
          ),
      ],
    );
  }
}

/// 继续 + the five secondary actions. Heights and gaps are measured: 42 tall,
/// 13 between pills. Wraps onto extra lines when the window is narrow instead
/// of overflowing the hero band.
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.resumeLabel,
    required this.favorite,
    required this.onFavorite,
    required this.onPlay,
    required this.onPlatform,
    required this.onDownload,
    required this.onFollow,
    required this.onComments,
    required this.onTmdb,
  });

  final String resumeLabel;
  final bool favorite;
  final VoidCallback onFavorite;
  final VoidCallback onPlay;
  final VoidCallback onPlatform;
  final VoidCallback onDownload;
  final VoidCallback onFollow;
  final VoidCallback onComments;
  final VoidCallback onTmdb;

  /// 安卓原版把「换平台 / 收藏 / 评论」收进「更多操作」；常用动作仍留在行上。
  Future<void> _showMore(BuildContext context) async {
    final picked = await showLcbChoiceDialog<String>(
      context: context,
      title: '更多操作',
      options: const [
        (value: 'platform', label: '换平台', hint: '在其他来源里找同名作品'),
        (value: 'favorite', label: '收藏', hint: '加入收藏夹，可随时取回'),
        (value: 'comments', label: '评论', hint: '查看豆瓣与 Bangumi 评论'),
      ],
      isCurrent: (_) => false,
      showCheck: false,
    );
    if (picked == 'platform') onPlatform();
    if (picked == 'favorite') onFavorite();
    if (picked == 'comments') onComments();
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 13,
      runSpacing: 13,
      children: [
        _PillButton(
          label: resumeLabel,
          icon: CupertinoIcons.play_fill,
          primary: true,
          onTap: onPlay,
        ),
        _PillButton(
          label: '匹配 TMDB',
          icon: CupertinoIcons.film,
          onTap: onTmdb,
        ),
        _PillButton(
          label: '下载',
          icon: CupertinoIcons.arrow_down_to_line,
          onTap: onDownload,
        ),
        _PillButton(
          label: '追剧',
          icon: CupertinoIcons.calendar,
          onTap: onFollow,
        ),
        _PillButton(
          label: '更多操作',
          icon: CupertinoIcons.ellipsis,
          onTap: () => _showMore(context),
        ),
      ],
    );
  }
}

class _PillButton extends StatefulWidget {
  const _PillButton({
    required this.label,
    required this.icon,
    this.primary = false,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final bool primary;
  final VoidCallback? onTap;

  @override
  State<_PillButton> createState() => _PillButtonState();
}

class _PillButtonState extends State<_PillButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final primary = widget.primary;
    final bg = primary
        ? (_hover ? LcbColors.primary : LcbColors.primaryDim)
        : (_hover ? const Color(0x33FFFFFF) : const Color(0x14FFFFFF));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: ClickGestureDetector(
        onTap: widget.onTap ?? () {},
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: LcbRadius.pill(42),
            border: Border.all(
              color: primary ? Colors.transparent : const Color(0x2EFFFFFF),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 15, color: Colors.white),
              const SizedBox(width: 9),
              // TVBox 卡片的集名可能是整串文件名（「继续 [1.52GB]（2026）…」）。
              // Flexible + 省略号让长文字在按钮内收住，短标签仍按内容宽贴合。
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: LcbType.title,
                    fontWeight: FontWeight.w500,
                    color: Colors.white,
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

// ---------------------------------------------------------------------------
// Sections
// ---------------------------------------------------------------------------

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: LcbType.display,
        fontWeight: FontWeight.w700,
        color: LcbColors.text,
        height: 1.2,
      ),
    );
  }
}

/// 选集 header: the title on the left, the (inert) source/episode filters and
/// the total on the right, then the 1-20 / 21-40 range pills.
class _EpisodeHeader extends StatelessWidget {
  const _EpisodeHeader({
    required this.ranges,
    required this.selectedRange,
    required this.onRange,
    required this.total,
    required this.siteLabel,
    required this.lineNames,
    required this.selectedLine,
    required this.onSelectLine,
    required this.onPlatform,
    required this.originalNames,
    required this.onOriginalNames,
    required this.descending,
    required this.onDescending,
    required this.onLocate,
    this.onJumpTo,
    this.onRefresh,
  });

  final List<int> ranges;
  final int selectedRange;
  final ValueChanged<int> onRange;
  final int total;

  /// Name of the site this record came from, shown on the first filter chip.
  final String siteLabel;

  /// Names of the play lines (线路) the detail payload carried. Empty when the
  /// record has no play URLs, in which case the line chip stays inert.
  final List<String> lineNames;

  /// Index of the currently selected line in [lineNames].
  final int selectedLine;

  /// Invoked with the newly selected line index.
  final ValueChanged<int> onSelectLine;

  final VoidCallback onPlatform;
  final bool originalNames;
  final VoidCallback onOriginalNames;
  final bool descending;
  final VoidCallback onDescending;
  final VoidCallback onLocate;

  /// 跳转到指定集数（安卓原版选集工具条的一项）；null 时不画这一项。
  final VoidCallback? onJumpTo;

  /// 强制刷新剧集（绕过详情缓存）。null 时不画刷新钮。
  final VoidCallback? onRefresh;

  static const _pageSize = 20;

  /// 范围胶囊超过这个数量就改成下拉：1000 集会铺出 50 个胶囊，把整块版面
  /// 挤满，而用户真正要的只是「跳到第几段」。
  static const _maxRangePills = 6;

  /// 第 [i] 段的显示标签，正序/倒序用同一套算法，测试依赖 `1-20` 这种写法。
  String _rangeLabel(int i, int start) {
    if (descending) {
      final from = (total - i * _pageSize).clamp(0, total);
      final to = ((total - (i + 1) * _pageSize).clamp(0, total)) + 1;
      return '$from-$to';
    }
    return '${start + 1}-${(start + _pageSize).clamp(0, total)}';
  }

  /// 分段太多时用下拉选：选项仍是同样的 `1-20` 标签，选中即切段。
  Future<void> _pickRange(BuildContext context) async {
    final picked = await showLcbChoiceDialog<int>(
      context: context,
      title: '选集范围',
      options: [
        for (final (i, start) in ranges.indexed)
          (value: i, label: _rangeLabel(i, start), hint: null),
      ],
      isCurrent: (value) => value == selectedRange,
      footer: '共 $total 集，每段 $_pageSize 集',
    );
    if (picked == null || picked == selectedRange) return;
    onRange(picked);
  }

  @override
  Widget build(BuildContext context) {
    if (shellUsesBottomNav(MediaQuery.sizeOf(context).width)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const _SectionTitle('选集'),
              const SizedBox(width: 10),
              Text(
                '共 $total 集',
                style: TextStyle(
                  fontSize: LcbType.body,
                  fontWeight: FontWeight.w600,
                  color: LcbColors.textSecondary,
                ),
              ),
              if (onRefresh != null) ...[
                const SizedBox(width: 8),
                _RefreshButton(onTap: onRefresh!),
              ],
            ],
          ),
          const SizedBox(height: 14),
          // Each filter used to grow to the full card width inside Wrap: the
          // internal Row took Wrap's max width instead of its content width,
          // so five filters read as five stacked bars. Keep them as compact
          // pills and let them wrap naturally on a phone.
          Wrap(
            spacing: 8,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _FilterChip(
                label: siteLabel,
                icon: CupertinoIcons.layers,
                caret: true,
                onTap: onPlatform,
              ),
              _LineChip(
                lineNames: lineNames,
                selectedLine: selectedLine,
                onSelectLine: onSelectLine,
              ),
              // 1.1.9 的切换按钮不改底色，只换文字：当前显示整理后时
              // 按钮写「原集名」，切到原集名后写「整理后」以便切回去。
              _FilterChip(
                label: originalNames ? '整理后' : '原集名',
                icon: CupertinoIcons.arrow_right_arrow_left,
                onTap: onOriginalNames,
              ),
              _FilterChip(
                label: descending ? '倒序' : '正序',
                icon: CupertinoIcons.arrow_up_arrow_down,
                onTap: onDescending,
              ),
              _FilterChip(
                label: '定位',
                icon: CupertinoIcons.scope,
                onTap: onLocate,
              ),
              if (onJumpTo != null)
                _FilterChip(
                  key: const ValueKey('detail-jump-episode'),
                  label: '跳转集数',
                  icon: CupertinoIcons.arrow_right_to_line,
                  onTap: onJumpTo!,
                ),
            ],
          ),
          if (ranges.length > 1) ...[
            const SizedBox(height: 12),
            if (ranges.length > _maxRangePills)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _FilterChip(
                    key: const ValueKey('detail-range-dropdown'),
                    label: _rangeLabel(
                      selectedRange,
                      ranges[selectedRange.clamp(0, ranges.length - 1)],
                    ),
                    icon: CupertinoIcons.rectangle_split_3x1,
                    caret: true,
                    onTap: () => _pickRange(context),
                  ),
                  _FilterChip(
                    label: '共 ${ranges.length} 段',
                    icon: CupertinoIcons.list_number,
                    onTap: () => _pickRange(context),
                  ),
                ],
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  // Two page pills share the card width on phones. A fixed 92px
                  // left too much empty space after the compact filter row.
                  const gap = 10.0;
                  final pillWidth = (constraints.maxWidth - gap) / 2;
                  return Wrap(
                    spacing: gap,
                    runSpacing: 8,
                    children: [
                      for (final (i, start) in ranges.indexed)
                        _RangePill(
                          label: _rangeLabel(i, start),
                          selected: i == selectedRange,
                          width: pillWidth,
                          onTap: () => onRange(i),
                        ),
                    ],
                  );
                },
              ),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 标题与第一行筛选键同高居中；筛选项换行时标题仍贴在首行。
            const SizedBox(
              height: 32,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _SectionTitle('选集'),
              ),
            ),
            const SizedBox(width: 12),
            // 筛选项不再死挤一行：桌面窄窗口、长站点名/线路名或大字号下自动
            // 换行，「共 N 集」与刷新钮跟着最后一行靠右，避免 Row 横向溢出。
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 8,
                children: [
                  _FilterChip(
                    label: siteLabel,
                    icon: CupertinoIcons.layers,
                    caret: true,
                    onTap: onPlatform,
                  ),
                  _LineChip(
                    lineNames: lineNames,
                    selectedLine: selectedLine,
                    onSelectLine: onSelectLine,
                  ),
                  // 同上：按钮文字是「切到哪一边」，不靠选中底色表达状态。
                  _FilterChip(
                    label: originalNames ? '整理后' : '原集名',
                    icon: CupertinoIcons.arrow_right_arrow_left,
                    onTap: onOriginalNames,
                  ),
                  _FilterChip(
                    label: descending ? '倒序' : '正序',
                    icon: CupertinoIcons.arrow_up_arrow_down,
                    onTap: onDescending,
                  ),
                  _FilterChip(
                    label: '定位',
                    icon: CupertinoIcons.scope,
                    onTap: onLocate,
                  ),
                  if (onJumpTo != null)
                    _FilterChip(
                      key: const ValueKey('detail-jump-episode'),
                      label: '跳转集数',
                      icon: CupertinoIcons.arrow_right_to_line,
                      onTap: onJumpTo!,
                    ),
                  Padding(
                    padding: const EdgeInsets.only(left: 11),
                    child: Text(
                      '共 $total 集',
                      style: TextStyle(
                        fontSize: LcbType.body,
                        fontWeight: FontWeight.w600,
                        color: LcbColors.textSecondary,
                      ),
                    ),
                  ),
                  if (onRefresh != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 2),
                      child: _RefreshButton(onTap: onRefresh!),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (ranges.length > 1) ...[
          const SizedBox(height: 13),
          if (ranges.length > _maxRangePills)
            Row(
              children: [
                _FilterChip(
                  key: const ValueKey('detail-range-dropdown'),
                  label: _rangeLabel(
                    selectedRange,
                    ranges[selectedRange.clamp(0, ranges.length - 1)],
                  ),
                  icon: CupertinoIcons.rectangle_split_3x1,
                  caret: true,
                  onTap: () => _pickRange(context),
                ),
                const SizedBox(width: 10),
                _FilterChip(
                  label: '共 ${ranges.length} 段',
                  icon: CupertinoIcons.list_number,
                  onTap: () => _pickRange(context),
                ),
              ],
            )
          else
            Row(
              children: [
                for (final (i, start) in ranges.indexed) ...[
                  if (i > 0) const SizedBox(width: 14),
                  _RangePill(
                    label: _rangeLabel(i, start),
                    selected: i == selectedRange,
                    onTap: () => onRange(i),
                  ),
                ],
              ],
            ),
        ],
      ],
    );
  }
}

class _RangePill extends StatelessWidget {
  const _RangePill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.width,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Phones pass half the card width so two page pills fill one row. Desktop
  /// keeps the content-sized pill from the original layout.
  final double? width;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: ClickGestureDetector(
        onTap: onTap,
        child: Container(
          height: 36,
          width: width,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? LcbColors.episodeAccent : LcbColors.searchFill,
            borderRadius: BorderRadius.circular(LcbRadius.card),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: LcbType.body,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? Colors.white : LcbColors.text,
            ),
          ),
        ),
      ),
    );
  }
}

/// 剧集未就绪时的说明区。电视盒子/jar 源补拉这一跳可能很慢或失败，
/// 没有它就只剩海报下方一片空白，用户分不清加载中、失败还是真没剧集。
class _DetailLoadState extends StatelessWidget {
  const _DetailLoadState({
    required this.loading,
    required this.error,
    required this.onRetry,
  });

  final bool loading;
  final String? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final dim = LcbColors.textSecondary;
    return SizedBox(
      height: 240,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading) ...[
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: dim.withValues(alpha: 0.5),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '正在获取剧集…',
                style: TextStyle(fontSize: LcbType.title, color: dim),
              ),
            ] else ...[
              Icon(
                CupertinoIcons.exclamationmark_triangle,
                size: 28,
                color: dim.withValues(alpha: 0.45),
              ),
              const SizedBox(height: 16),
              Text(
                error ?? '这个平台没有提供剧集列表',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: LcbType.title, color: dim),
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 14),
                TextButton(
                  onPressed: onRetry,
                  child: const Text('重试'),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// 选集网格，按内容类型分三种宽度策略：
/// - 剧集/直播：chip 是短标签（`第N集` / `线路1`），手机上固定等宽一排 4 个，
///   桌面按文字自适应；
/// - 电影：版本名长短不一（`BD国英双语双字` / `原声版`），一律按文字实测宽度，
///   绝不套用等宽槽，否则长名会被截成 `BD国英…`。
class _EpisodeGrid extends StatelessWidget {
  const _EpisodeGrid({
    required this.labels,
    required this.current,
    required this.offset,
    required this.kind,
    required this.onEpisode,
    this.indices,
  });

  /// The short number shown on the chip plus the full name for long-press.
  final List<({String badge, String tooltip})> labels;
  final List<int>? indices;
  final int? current;
  final EpisodeKind kind;

  /// Index of [labels]' first entry within the full episode list.
  final int offset;

  /// Invoked with the absolute episode index (offset + i) on tap.
  final ValueChanged<int> onEpisode;

  static const _gap = 9.0;

  @override
  Widget build(BuildContext context) {
    if (labels.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        // 电影版本名按内容宽度，传给 chip 的 width 留空走实测自适应；
        // 剧集/直播在手机上用等宽槽，让短集号整齐排成一排。
        final uniform = kind != EpisodeKind.film &&
            shellUsesBottomNav(constraints.maxWidth);
        final chipWidth = uniform ? (constraints.maxWidth - _gap * 3) / 4 : null;
        // 电影版本名按整行可用宽度放宽上限，长名不必挤在 180px 里。
        final maxWidth = kind == EpisodeKind.film ? constraints.maxWidth : null;
        return Wrap(
          spacing: _gap,
          runSpacing: 10,
          children: [
            for (final (i, label) in labels.indexed)
              _EpisodeChip(
                key: ValueKey('episode-chip-${indices?[i] ?? i + offset}'),
                label: label.badge,
                tooltip: label.tooltip,
                width: chipWidth,
                maxWidth: maxWidth,
                selected:
                    current != null && current == (indices?[i] ?? i + offset),
                onTap: () => onEpisode(indices?[i] ?? i + offset),
              ),
          ],
        );
      },
    );
  }
}

class _EpisodeChip extends StatefulWidget {
  const _EpisodeChip({
    super.key,
    required this.label,
    required this.tooltip,
    required this.selected,
    required this.onTap,
    this.width,
    this.maxWidth,
  });

  /// Short episode number rendered on the chip.
  final String label;
  /// Full source name revealed on long press.
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  /// Phones pin four chips per row; desktop keeps the measured content width.
  final double? width;

  /// Upper bound for content-measured chips. Film version names may use the
  /// full row width instead of the default 180px cap.
  final double? maxWidth;

  @override
  State<_EpisodeChip> createState() => _EpisodeChipState();
}

class _EpisodeChipState extends State<_EpisodeChip> {
  bool _hover = false;

  /// Short names keep the old 92px chip; long source names grow up to 180px
  /// so they stay on one line instead of wrapping into a squashed two-liner.
  static const _minWidth = 92.0;
  static const _maxWidth = 180.0;
  static const _horizontalPadding = 10.0;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final bg = selected
        ? LcbColors.episodePillSelected
        : (_hover ? LcbColors.hoverPill : LcbColors.episodePill);
    final style = TextStyle(
      fontSize: LcbType.body,
      fontWeight: FontWeight.w600,
      color: selected ? LcbColors.episodeAccent : LcbColors.text,
    );

    final painter = TextPainter(
      text: TextSpan(text: widget.label, style: style),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    // 中文字体在真机上比测量字体略宽，裸 painter.width 刚好卡边时仍会截字；
    // 多给 8px 容错保证单行装得下完整版本名。电影上限用整行可用宽度，
    // 剧集/桌面仍收在默认 180px。
    const fitSlack = 8.0;
    final cap = widget.maxWidth ?? _maxWidth;
    final width = widget.width ??
        (painter.width + 2 * _horizontalPadding + fitSlack)
            .clamp(_minWidth, cap)
            .toDouble();
    painter.dispose();

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: ClickGestureDetector(
        onTap: widget.onTap,
        child: Container(
          width: width,
          height: 44,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: _horizontalPadding),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(LcbRadius.card),
          ),
          child: Tooltip(
            message: widget.tooltip,
            child: Text(
              TitleCleanDisplay.ellipsizeMiddle(
                widget.label,
                maxWidth: width - 2 * _horizontalPadding,
                style: style,
                direction: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ),
      ),
    );
  }
}

/// 演员阵容: 72px discs with the name centred underneath. Wraps onto as many
/// rows as fit — the same adaptive grid as 选集 — so a long cast is never cut
/// off at the edge of a narrow window.
class _CastRail extends StatelessWidget {
  const _CastRail({required this.names});

  final List<String> names;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 18,
      runSpacing: 22,
      children: [
        for (final name in names)
          SizedBox(
            width: 72,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: LcbColors.card,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    CupertinoIcons.person,
                    size: 30,
                    color: LcbColors.castAvatarIcon,
                  ),
                ),
                const SizedBox(height: 10),
                // Fixed 16px line box keeps a single row at 98, matching the
                // original's measured baseline; extra rows add runSpacing.
                SizedBox(
                  height: 16,
                  child: Center(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: LcbType.body,
                        height: 1.0,
                        fontWeight: FontWeight.w600,
                        color: LcbColors.text,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.categories});

  final List<String> categories;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      children: [
        for (final c in categories)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: LcbColors.categoryChip,
              borderRadius: BorderRadius.circular(LcbRadius.control),
            ),
            child: Text(
              c,
              style: TextStyle(
                fontSize: LcbType.title,
                height: 1.3,
                color: LcbColors.text,
              ),
            ),
          ),
      ],
    );
  }
}

/// The line (线路) chip in the 选集 filter row. When the detail carries play
/// lines it shows the current line's name and opens a menu to switch; without
/// lines (no detail yet) it renders the original's literal `LZ线路` and stays
/// inert, since there is nothing to switch between.
class _LineChip extends StatefulWidget {
  const _LineChip({
    required this.lineNames,
    required this.selectedLine,
    required this.onSelectLine,
  });

  final List<String> lineNames;
  final int selectedLine;
  final ValueChanged<int> onSelectLine;

  @override
  State<_LineChip> createState() => _LineChipState();
}

class _LineChipState extends State<_LineChip> {
  bool _hover = false;

  String get _label {
    final names = widget.lineNames;
    if (names.isEmpty) return 'LZ线路';
    final i = widget.selectedLine;
    return (i >= 0 && i < names.length) ? names[i] : names.first;
  }

  @override
  Widget build(BuildContext context) {
    final names = widget.lineNames;
    if (names.length < 2) {
      // One line (or none): no menu, just the label. Keep the caret for the
      // no-line case so the empty state still reads like the original.
      return _chip(onTap: null);
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: ClickGestureDetector(
        onTap: () => _showMenu(context),
        child: _chip(onTap: () => _showMenu(context)),
      ),
    );
  }

  Widget _chip({VoidCallback? onTap}) {
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: _hover ? LcbColors.hoverFill : LcbColors.searchFill,
        borderRadius: BorderRadius.circular(LcbRadius.control),
      ),
      child: Row(
        // Sized by its contents, even when Wrap offers the full card width.
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            CupertinoIcons.play_circle,
            size: 13,
            color: LcbColors.primaryDim,
          ),
          const SizedBox(width: 5),
          Text(
            _label,
            style: TextStyle(
              fontSize: LcbType.body,
              fontWeight: FontWeight.w600,
              color: LcbColors.text,
            ),
          ),
          const SizedBox(width: 3),
          Icon(
            CupertinoIcons.chevron_compact_down,
            size: 12,
            color: LcbColors.textSecondary,
          ),
        ],
      ),
    );
  }

  Future<void> _showMenu(BuildContext context) async {
    final names = widget.lineNames;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(topLeft.dx, topLeft.dy, box.size.width, box.size.height),
      Offset.zero & overlay.size,
    );

    final selected = await showMenu<int>(
      context: context,
      position: position,
      color: LcbColors.dialogSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(LcbRadius.card)),
      items: [
        for (final (i, name) in names.indexed)
          PopupMenuItem<int>(
            value: i,
            child: Text(
              name,
              style: TextStyle(
                fontSize: LcbType.bodyLarge,
                fontWeight:
                    i == widget.selectedLine ? FontWeight.w600 : FontWeight.w400,
                color: i == widget.selectedLine
                    ? LcbColors.primaryDim
                    : LcbColors.text,
              ),
            ),
          ),
      ],
    );
    if (selected != null && selected != widget.selectedLine) {
      widget.onSelectLine(selected);
    }
  }
}

/// A grey pill used by the 选集 filter row. Inert in Phase 1 — the values come
/// from the source's play-URL flags.
/// 24px 灰色刷新圆钮，强制绕过详情缓存重拉剧集。尺寸/配色沿用弹框工具钮。
class _RefreshButton extends StatelessWidget {
  const _RefreshButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: ClickGestureDetector(
        onTap: onTap,
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: LcbColors.searchFill,
            borderRadius: BorderRadius.circular(LcbRadius.sm),
          ),
          child: Icon(
            CupertinoIcons.refresh,
            size: 14,
            color: LcbColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    super.key,
    required this.label,
    required this.icon,
    this.caret = false,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final bool caret;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: ClickGestureDetector(
        onTap: onTap ?? () {},
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: LcbColors.searchFill,
            borderRadius: BorderRadius.circular(LcbRadius.control),
          ),
          child: Row(
            // Without this, Wrap's bounded maxWidth makes every filter a full
            //-width bar on phones instead of a compact pill.
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: LcbColors.primaryDim),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: LcbType.body,
                  fontWeight: FontWeight.w600,
                  color: LcbColors.text,
                ),
              ),
              if (caret) ...[
                const SizedBox(width: 3),
                Icon(
                  CupertinoIcons.chevron_compact_down,
                  size: 12,
                  color: LcbColors.textSecondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 安卓原版详情页顶部的小窗播放器：封面缩略图 + 正在解析/播放状态 + 进度条 +
/// 暂停/继续 + 全屏 + 关闭。真正的解码在壳层播放页，所以这里只呈现状态，
/// 不伪造已经出画面。
class _InlineMiniPlayer extends StatelessWidget {
  const _InlineMiniPlayer({
    required this.title,
    required this.subtitle,
    required this.playing,
    required this.progress,
    required this.onTogglePlay,
    required this.onFullscreen,
    required this.onProgress,
    required this.onClose,
  });

  final String title;
  final String subtitle;
  final bool playing;
  final double progress;
  final VoidCallback onTogglePlay;
  final VoidCallback onFullscreen;
  final ValueChanged<double> onProgress;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Padding(
      key: const ValueKey('detail-inline-player'),
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: Material(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(LcbRadius.panel),
        child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(LcbRadius.panel),
          border: Border.all(color: const Color(0x22FFFFFF)),
        ),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 74,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFF2C2C2E),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(
                    playing
                        ? CupertinoIcons.pause_fill
                        : CupertinoIcons.play_fill,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        playing ? '正在解析 · 网页嗅探' : '小窗已暂停',
                        key: const ValueKey('detail-inline-status'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$title · $subtitle',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFB9B9BE),
                        ),
                      ),
                    ],
                  ),
                ),
                _MiniIconButton(
                  buttonKey: const ValueKey('detail-inline-play'),
                  icon: playing
                      ? CupertinoIcons.pause_fill
                      : CupertinoIcons.play_fill,
                  tooltip: playing ? '暂停' : '播放',
                  onTap: onTogglePlay,
                ),
                _MiniIconButton(
                  buttonKey: const ValueKey('detail-inline-fullscreen'),
                  icon: Icons.fullscreen,
                  tooltip: '全屏播放',
                  onTap: onFullscreen,
                ),
                _MiniIconButton(
                  buttonKey: const ValueKey('detail-inline-close'),
                  icon: CupertinoIcons.xmark,
                  tooltip: '关闭小窗',
                  onTap: onClose,
                ),
              ],
            ),
            const SizedBox(height: 8),
            SliderTheme(
              data: SliderThemeData(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 5,
                ),
                overlayShape: SliderComponentShape.noOverlay,
                activeTrackColor: LcbColors.primaryDim,
                inactiveTrackColor: const Color(0x33FFFFFF),
                thumbColor: LcbColors.primaryDim,
              ),
              child: Slider(
                key: const ValueKey('detail-inline-progress'),
                value: progress.clamp(0.0, 1.0),
                onChanged: onProgress,
              ),
            ),
            if (width < 360) const SizedBox(height: 0),
          ],
        ),
        ),
      ),
    );
  }
}

class _MiniIconButton extends StatelessWidget {
  const _MiniIconButton({
    required this.buttonKey,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final Key buttonKey;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: buttonKey,
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: SizedBox(
          width: 36,
          height: 36,
          child: Icon(icon, size: 18, color: Colors.white),
        ),
      ),
    );
  }
}
