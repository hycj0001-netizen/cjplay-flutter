import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/detail_nav.dart';
import '../../core/nav.dart';
import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/home_feed_cache.dart';
import '../../services/node_channel.dart'
    show canInstallNode, isNodeSetupError;
import '../../services/source_catalogue.dart';
import '../../services/store.dart';
import '../widgets/hero_banner.dart';
import '../widgets/l10n_text.dart';
import '../widgets/live_card.dart';
import '../widgets/media_card.dart';
import '../widgets/rail.dart';
import '../widgets/shell_bottom_nav.dart';
import '../widgets/source_switch_dialog.dart'
    show SourceSwitchTab, showSourceSwitchDialog;

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.browseBar, this.inlineContent});

  /// 1.1.9's category filter row, placed *after* the hero banner. The shell
  /// owns the open/choice state; the home page only gives it a slot so the
  /// banner stays visible above it, the way the original lays out.
  final Widget? browseBar;

  /// Replaces the normal rails once a category is picked: the bold category
  /// heading plus that category's grid. Null while the home feed is showing.
  final Widget? inlineContent;

  /// Desktop rails fit ~7.25 covers across and cap at 196. On a phone that
  /// formula produced 45px slivers; show about three readable covers instead.
  static double posterWidthFor(double contentWidth) {
    if (shellUsesBottomNav(contentWidth)) {
      return math.min(contentWidth / 3.1, 150);
    }
    return math.min(contentWidth / 7.25, LcbMetrics.posterWidth);
  }

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  /// The source the rails were requested from. Null while no source answers the
  /// home screen itself -- every source type that cannot run in the host leaves
  /// the page in that state, and it is shown as such rather than papered over.
  String? _askedId;

  /// The site the rails were requested from. Switching the site in the header
  /// is a change of subject for this page, not a reload of the same thing --
  /// keeping only the source id here was why the rails never moved.
  String? _askedSite;

  /// True when the answer comes from a mount rather than a 猫源. Only used to
  /// word the empty and error states ("影片库" vs "首页片单"), since both types
  /// now own the page outright while they load.
  bool _mount = false;

  /// The rails the source answered with, or null before it has answered. An
  /// empty list is a real answer ("the source has nothing right now"), which is
  /// why it cannot be conflated with "not answered yet".
  List<HomeSection>? _sections;

  /// Why the rails are empty, when the source said something specific.
  String? _feedError;

  /// Whose site answered (or failed to). The notices name it instead of
  /// blaming the whole source.
  String _feedSite = '';

  bool _failed = false;

  /// A build noticed the rails belong to a different source than the one the
  /// store now points at. Hot reload rebuilds widgets but keeps their state,
  /// so `didChangeDependencies` is not guaranteed to run for a source that was
  /// added while this page was already mounted.
  bool _syncPending = false;

  /// Script sources paint only the first few categories, then append more as
  /// the page reaches the bottom. These drive that footer: one guards against
  /// double fetches, the other says when every category has arrived.
  bool _loadingMore = false;
  bool _feedComplete = true;

  /// True while the opening batch is still arriving. Kept apart from
  /// [_loadingMore] so a scroll gesture cannot start a second batch while the
  /// first one is still painting its rails progressively.
  bool _feedLoading = false;

  /// Owns the page's scroll position so the page can ask, without waiting for
  /// a gesture, whether the rails it painted actually made it scrollable.
  final ScrollController _railScroll = ScrollController();

  @override
  void dispose() {
    _railScroll.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncFeed(StoreScope.of(context));
  }

  /// Swaps the rails over when the active source starts (or stops) answering
  /// the home screen itself. The store notifies on selection and source edits,
  /// so this runs on every change that could matter.
  ({String? id, String? site}) _feedTarget(AppStore store) {
    final answers = store.hasMount ||
        store.hasLiveHome ||
        store.hasCmsHome ||
        store.hasSpiderHome ||
        store.hasScriptHome;
    return (
      // Home is drawn from one site, so the site is half of the identity of
      // what is on screen. Two keys, not one.
      id: answers ? store.currentSource?.id : null,
      site: answers ? store.homeSite?.key : null,
    );
  }

  /// Catches a source change that arrived without a dependency notification --
  /// most often a hot reload that added live-source support while this page
  /// was already open. The store is the truth; the cached keys are only a
  /// description of what the rails were last asked for.
  void _ensureFeedTarget(AppStore store) {
    final target = _feedTarget(store);
    if (target.id == _askedId && target.site == _askedSite) return;
    if (_syncPending) return;
    _syncPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncPending = false;
      if (mounted) _syncFeed(store);
    });
  }

  void _syncFeed(AppStore store) {
    final target = _feedTarget(store);
    final id = target.id;
    final site = target.site;
    if (id == _askedId && site == _askedSite) return;
    // A source answers slowly enough (a node round trip, a Python boot) that
    // leaving and coming back used to mean a white page every time. Whatever
    // this source+site answered last is painted straight away and refreshed
    // behind the page.
    final key = id == null ? null : HomeFeedCache.keyOf(id, site);
    final cached = key == null ? null : store.homeFeed.sectionsOf(key);
    setState(() {
      _askedId = id;
      _askedSite = site;
      _sections = cached;
      _feedError = null;
      _feedSite = cached == null
          ? ''
          : store.homeFeed.siteNameOf(key!);
      _failed = false;
      _loadingMore = false;
      _feedLoading = id != null;
      _feedComplete = true;
      _mount = id != null && store.hasMount;
    });
    if (id != null) _loadFeed(store, id, site);
  }

  /// True when this answer still belongs to what the page is asking for.
  bool _current(String id, String? site) =>
      mounted && _askedId == id && _askedSite == site;

  Future<void> _loadFeed(AppStore store, String id, String? site) async {
    if (store.hasMount) {
      final items = await store.mountLibrary(limit: 30);
      if (!_current(id, site)) return;
      final sections = items.isEmpty
          ? const <HomeSection>[]
          : [HomeSection(title: '影片库', items: items)];
      store.homeFeed.put(
        HomeFeedCache.keyOf(id, site),
        sections: sections,
        siteName: _sourceNameOf(store),
      );
      setState(() {
        _sections = sections;
        _feedLoading = false;
      });
      return;
    }

    // With nothing cached the page sits on a spinner; script hosts answer
    // categories one at a time, so show each rail as it lands instead of
    // hiding the whole page until the slowest category finishes. Cached rails
    // stay untouched until the refresher returns -- painting a partial batch
    // over them would make the page blink down and back up.
    final progressive = _sections == null;
    void Function(List<HomeSection>)? onProgress;
    if (progressive) {
      onProgress = (sections) {
        if (!_current(id, site) || sections.isEmpty) return;
        setState(() {
          _sections = sections;
          _feedError = null;
          _failed = false;
          _feedComplete = false;
        });
      };
    }

    // A live list has channels instead of sites; the other two real runtimes
    // answer with VOD rails. All three return null when the source is not theirs.
    final feed = store.hasLiveHome
        ? await store.liveCatalogue()
        : store.hasCmsHome
        ? await store.cmsCatalogue()
        : store.hasScriptHome
        ? await store.scriptCatalogue(onProgress: onProgress)
        : await store.spiderCatalogue();
    if (!_current(id, site)) return;
    final hadContent = _sections != null;
    if (feed == null || !feed.ok) {
      setState(() {
        _feedError = feed?.error ?? '源没有返回片单';
        // A config-panel source (声明 dialog, empty first answer, ...) often
        // gives nothing on a revisit even though its cached rails are real.
        // The original stays quiet in that case; a 「下面是上次的片单 / 重试」
        // banner on every revisit was the complaint. With cached rails we keep
        // them silently. Only a source with no answer at all is a failure.
        if (!hadContent) _failed = true;
        _feedLoading = false;
      });
      return;
    }
    // The source answered, just with no categories this time. Keep the rails
    // it gave us last time instead of replacing them with an empty page and
    // crying failure -- the original stays quiet for such sources, and the
    // 「重试」 banner was firing on every revisit for config panels.
    if (feed.sections.isEmpty &&
        feed.note != null &&
        _sections?.isNotEmpty == true) {
      setState(() {
        _feedError = feed.note;
        _feedComplete = true;
        _feedLoading = false;
      });
      return;
    }
    final siteName = feed.siteName;
    store.homeFeed.put(
      HomeFeedCache.keyOf(id, site),
      sections: feed.sections,
      siteName: siteName,
    );
    setState(() {
      _sections = feed.sections;
      _feedSite = siteName.isEmpty ? _feedSite : siteName;
      _feedError = feed.error ?? feed.note;
      // Only script sources hold a category cursor; every other source already
      // answered in full, so there is nothing left to append.
      _feedComplete = !store.hasScriptHome || !store.scriptFeedHasMore;
      _feedLoading = false;
    });
    // The first batch is on screen: if it did not fill the window, the wait for
    // a scroll gesture that can never happen starts here.
    _pullWhileShort(store, id);
  }

  /// Appends the next batch of categories when the page reaches the bottom.
  /// Only script sources paginate; the guard keeps a single in-flight fetch so
  /// a fling cannot stack duplicate requests on the serial JNI worker.
  Future<void> _loadMore(AppStore store) async {
    if (_loadingMore || _feedLoading || _feedComplete || !store.hasScriptHome) {
      return;
    }
    final id = _askedId;
    final site = _askedSite;
    final base = _sections;
    setState(() => _loadingMore = true);
    var keepPulling = false;
    try {
      final more = await store.scriptCatalogueMore(
        onProgress: (sections) {
          if (id == null || !_current(id, site)) return;
          setState(() => _sections = sections);
        },
      );
      // A source switch while this was in flight makes the batch someone
      // else's rails. Appending them would mix two catalogues on the new page
      // and then cache the mixture under the new source's key.
      if (id == null || !_current(id, site)) return;
      if (more == null) {
        setState(() {
          _sections = base ?? const <HomeSection>[];
          _feedComplete = true;
        });
        return;
      }
      if (more.sections.isEmpty) {
        // A batch of empty categories is not the end while categories remain,
        // but a batch that stalled (timeout / budget spent) must not keep
        // auto-pulling into a slow source: a gesture can ask again.
        setState(() {
          _sections = base ?? const <HomeSection>[];
          _feedComplete = !store.scriptFeedHasMore;
        });
        keepPulling = !store.scriptFeedStalled && store.scriptFeedHasMore;
        return;
      }
      keepPulling = true;
      // [onProgress] may already have merged this batch into the page; build
      // the final list from the pre-batch snapshot so its rails land once.
      final merged = [...?base, ...more.sections];
      store.homeFeed.put(
        HomeFeedCache.keyOf(id, site),
        sections: merged,
        siteName: _feedSite,
      );
      setState(() {
        _sections = merged;
        _feedComplete = !store.scriptFeedHasMore;
      });
    } finally {
      if (mounted) setState(() => _loadingMore = false);
      if (keepPulling) _pullWhileShort(store, id);
    }
  }

  /// A page shorter than the window cannot be scrolled, so there is no
  /// `ScrollEndNotification` to ask for the next batch and the categories after
  /// the first batch stay unreachable -- the case for a source whose first
  /// batch mostly came back empty, or one with a single short rail. After every
  /// paint that can change the page height, look at the view: while it has
  /// nothing to scroll, keep pulling. [id] is the source the paint belongs to,
  /// so a stale paint cannot drive the page that replaced it.
  void _pullWhileShort(AppStore store, String? id) {
    if (id == null || widget.inlineContent != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_railScroll.hasClients) return;
      if (_askedId != id) return;
      if (_railScroll.position.maxScrollExtent > 0) return;
      _loadMore(store);
    });
  }

  /// The active source's name, for the notices that name who did not answer.
  String _sourceNameOf(AppStore store) =>
      store.currentSource?.name ?? '当前来源';

  /// The runtime is a setup step, not a source failure. The button already
  /// says 去安装 Node.js, so take the user straight to the settings sub-page
  /// that holds the install row (now 第三方环境插件配置); stopping at 设置 root
  /// made the guide look broken and left the user hunting for the entry.
  void _openNodeInstall(BuildContext context) {
    LcbNavScope.openOf(
      context,
      LcbPage.settings,
      settingsSub: lcbThirdPartyEnvSub,
    );
  }

  /// Re-asks the active source for its rails, after a failure.
  void _retry(AppStore store) {
    final id = _askedId;
    if (id == null) return;
    final site = _askedSite;
    setState(() {
      _failed = false;
      _feedError = null;
      _feedLoading = true;
      // Rails already on screen stay up while the retry runs: blanking them
      // would trade a readable page for a spinner the user just complained about.
      if (_sections == null) _feedSite = '';
    });
    _loadFeed(store, id, site);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    _ensureFeedTarget(store);
    final continueWatching = store.continueWatching;
    final answered = _sections;
    // Every row here is an answer from the active source. While it is being
    // fetched the page holds its shape with a spinner and says nothing else;
    // when it fails or comes back empty the page says that too. There is no
    // fixture fallback, so nothing on this screen can be mistaken for content
    // the source does not actually have.
    final asked = _askedId != null;
    final sections = answered ?? const <HomeSection>[];
    final hero = answered == null
        ? const <MediaItem>[]
        : CatalogueFeed.heroOf(answered);
    final loading = asked && answered == null && !_failed;
    // The original spins one big indicator in the middle of the page while
    // the first page is in flight. Keep that the only thing on screen instead
    // of a small spinner parked inside the hero's old footprint up top.
    if (loading) {
      return Center(
        child: _HeroPlaceholder(wheelchair: store.settings.wheelchairLoading),
      );
    }
    // No source at all: give the empty state the whole page to centre in,
    // like the resources page does, while keeping the category bar on top.
    if (!asked && widget.inlineContent == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.browseBar != null) widget.browseBar!,
          Expanded(
            child: Center(
              child: HomeNotice(
                icon: CupertinoIcons.tray_2,
                title: '还没有资源',
                subtitle: '先到“资源”里添加一个 Emby 服务器或 TVBox 影视源。',
                onPrimaryAction: () =>
                    LcbNavScope.openOf(context, LcbPage.resources),
              ),
            ),
          ),
        ],
      );
    }
    // 只有运行环境缺失这类软件自身的问题才显示错误卡片；源加载失败按原版
    // 保持空白（有「继续观看」时就只展示继续观看），不把站点故障当成整页
    // 错误打断浏览。错误卡片略微靠上而不是死居中。
    final nodeIssue = isNodeSetupError(_feedError);
    final showFailure =
        _failed && widget.inlineContent == null && nodeIssue;
    if (showFailure) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.browseBar != null) widget.browseBar!,
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                // 不完全居中：略微靠上，标题和操作离底边更远，也更方便够到
                // 「重试」；窗口很矮时允许滚动，避免把按钮挤出屏幕。
                final top = (constraints.maxHeight * 0.08).clamp(32.0, 140.0);
                return SingleChildScrollView(
                  padding: EdgeInsets.only(top: top, bottom: 24),
                  child: homeFailureNotice(
                    error: _feedError,
                    mounted: _mount,
                    onInstall: () => _openNodeInstall(context),
                    onRetry: () => _retry(store),
                    onPickSite: () => showSourceSwitchDialog(
                      context,
                      initialTab: SourceSwitchTab.platform,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    }
    // The end-of-feed note replaces the page's old bottom breathing room
    // instead of stacking underneath it. Otherwise the 44px that used to sit
    // before the screen edge lands between the last poster row and the note.
    final showFooter =
        store.hasScriptHome && answered != null && answered.isNotEmpty;
    // One source of truth for the gap between sections. The end-of-feed note
    // is laid out as if it were just another section, so it uses this same
    // gap instead of a hand-picked number that drifts when sections change.
    const sectionGap = 35.0;

    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: true),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is ScrollEndNotification &&
              notification.metrics.extentAfter < 200) {
            _loadMore(store);
          }
          return false;
        },
        child: SingleChildScrollView(
          controller: _railScroll,
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hero.isNotEmpty && store.settings.homeBannerEnabled)
              HeroBanner(
                items: hero,
                adaptiveColor: store.settings.adaptiveColor,
              ),
            // 1.1.9 puts the category row directly under the banner, not above
            // it. When a category is picked the normal rails give way to the
            // grid; the banner stays either way.
            if (widget.browseBar != null) widget.browseBar!,
            if (widget.inlineContent != null)
              widget.inlineContent!
            else if (!asked)
              HomeNotice(
                icon: CupertinoIcons.tray_2,
                title: '还没有资源',
                subtitle: '先到“资源”里添加一个 Emby 服务器或 TVBox 影视源。',
                onPrimaryAction: () =>
                    LcbNavScope.openOf(context, LcbPage.resources),
              )
            // 1.1.9 对「源答了但分类下没片单」不做任何说明，直接接着画下面的
            // 继续观看/历史。只在挂载源（用户自己加的影片库）里保留一句诚实
            // 说明；猫源/脚本源沿用原版的静默行为，换平台仍走顶栏 chip。
            else if (answered != null && answered.isEmpty && _mount)
              _EmptyCatalogue(siteName: _sourceNameOf(store)),
            LayoutBuilder(
              builder: (context, constraints) {
                final contentWidth = constraints.maxWidth;
                final phone = shellUsesBottomNav(contentWidth);
                final pad = LcbMetrics.pagePaddingFor(contentWidth);
                final railGap = phone ? 12.0 : LcbMetrics.posterGap;
                final landscapeWidth = LandscapeCard.widthFor(contentWidth);
                final landscapeHeight = landscapeWidth * 9 / 16;
                final posterWidth = HomePage.posterWidthFor(contentWidth);

                // The rails bleed all the way to the window edge: only the
                // section headers sit inside the 40px page gutter, the lists
                // carry that gutter as their own leading padding so the last
                // cover stays visible under the right edge.
                return Padding(
                  // 手机端轮播图自带底部渐变和指示点，紧接的 17+35 会叠成
                  // 52px 空白；把第一段的顶部间距收窄，桌面端保持原样。
                  padding: EdgeInsets.only(
                    top: phone ? 4 : 17,
                    // With the end-of-feed note showing, keep the bottom
                    // clearance below the note, not between the last rail
                    // and it. Other sources still need the old clearance.
                    bottom: showFooter ? 0 : 44,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 继续观看 only renders when there is watch history;
                      // the original hides the whole rail when it is empty.
                      if (continueWatching.isNotEmpty) ...[
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: pad),
                          child: SectionHeader(
                            title: '继续观看',
                            // 原版这一行通向「我的 → 历史」，不是一个死按钮。
                            onMore: () {
                              store.setMineTab(lcbMineTabHistory);
                              LcbNavScope.openOf(context, LcbPage.mine);
                            },
                          ),
                        ),
                        const SizedBox(height: 16),
                        LcbRail(
                          height: landscapeHeight + 9 + 20 + 4 + 16,
                          artHeight: landscapeHeight,
                          cardWidth: landscapeWidth,
                          gap: railGap,
                          leading: pad,
                          itemCount: continueWatching.length,
                          itemBuilder: (_, i) {
                            final c = continueWatching[i];
                            return LandscapeCard(
                              item: c.media,
                              episodeLabel: c.episodeLabel,
                              positionLabel: c.positionLabel,
                              progress: c.progress,
                              width: landscapeWidth,
                              // 卡片上写的是第39集，点进去就该停在第39集；
                              // 以前一律落到第1集，和卡片自己说的对不上。
                              onTap: () => LcbDetailScope.openOf(
                                context,
                                c.media,
                                episodeIndex: c.episodeIndex,
                              ),
                            );
                          },
                        ),
                      ],
                      for (var si = 0; si < sections.length; si++) ...[
                        // 手机端第一段紧跟轮播图，不需要再留 35px 的分隔带；
                        // 后续片单之间仍按 35px 分节。
                        SizedBox(
                          height:
                              phone && si == 0 && continueWatching.isEmpty
                                  ? 8
                                  : sectionGap,
                        ),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: pad),
                          child: SectionHeader(
                            title: sections[si].title,
                            // 影院库（挂载）这类不是站点分类，没有 id 就不该
                            // 假装点得进去；直播分组虽然没有站点分类，频道
                            // 却已经随首页拿到了，可以把整组铺成网格。
                            onMore: sections[si].typeId != null
                                ? () => LcbGridScope.openOf(
                                    context,
                                    sections[si].title,
                                    sections[si].typeId,
                                  )
                                : store.hasLiveHome
                                ? () => LcbGridScope.openLocalOf(
                                    context,
                                    sections[si].title,
                                    sections[si].items,
                                  )
                                : null,
                          ),
                        ),
                        const SizedBox(height: 17),
                        Builder(builder: (_) {
                          // 直播分组用原版的横向台标卡，影视仍是 2:3 海报；
                          // 一个分组里全是直播或全是点播，按第一条判定即可。
                          final firstItem = sections[si].items.isEmpty
                              ? null
                              : sections[si].items.first;
                          final live = firstItem != null && isLiveCard(firstItem);
                          final artHeight = live
                              ? LiveCard.artHeightFor(posterWidth)
                              : posterWidth * 1.5;
                          return LcbRail(
                            height: live
                                ? liveRailHeight(posterWidth)
                                : posterWidth * 1.5 + 10 + 20,
                            artHeight: artHeight,
                            cardWidth: posterWidth,
                            gap: railGap,
                            leading: pad,
                            itemCount: sections[si].items.length,
                            itemBuilder: (_, i) {
                              final item = sections[si].items[i];
                              if (live) {
                                return LiveCard(
                                  item: item,
                                  width: posterWidth,
                                  // 直播没有详情页的意义（没有剧集/选集），
                                  // 点卡片直接起播；item 自带 playLines，
                                  // _playItem 不会再走一次详情补拉。
                                  onTap: () =>
                                      LcbPlayScope.playOf(context, item),
                                );
                              }
                              return PosterCard(
                                item: item,
                                width: posterWidth,
                                onTap: () =>
                                    LcbDetailScope.openOf(context, item),
                              );
                            },
                          );
                        }),
                      ],
                    ],
                  ),
                );
              },
            ),
            // Script sources load categories in batches on scroll. Centered so
            // it reads as the end of the feed rather than a stray row;
            // only script sources show it, and only once rails are on screen.
            if (showFooter)
              SizedBox(
                width: double.infinity,
                child: Padding(
                  // Same gap the sections use, so the note reads as one more
                  // section. The page's bottom clearance lives below it.
                  padding: const EdgeInsets.fromLTRB(0, sectionGap, 0, 44),
                  child: (_loadingMore || (_feedLoading && !_feedComplete))
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: LcbColors.primaryDim,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text('正在加载更多…',
                                style: TextStyle(
                                    fontSize: LcbType.body,
                                    color: LcbColors.textSecondary)),
                          ],
                        )
                      : _feedComplete
                          ? Text(
                              '已经到底了',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: LcbType.body,
                                  color: LcbColors.textTertiary),
                            )
                          : const SizedBox(height: 0),
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }
}

/// The line above cached rails when this round's refresh failed: the page keeps
/// showing what the source said last time, and says exactly that instead of
/// either pretending the fetch worked or throwing the page away.
/// Builds the home page's failure notice. Kept as a pure helper so the rule
/// that an unsupported architecture gets no install shortcut is testable
/// against the exact widget the page renders.
HomeNotice homeFailureNotice({
  required String? error,
  required bool mounted,
  required VoidCallback onInstall,
  required VoidCallback onRetry,
  required VoidCallback onPickSite,
}) {
  final nodeIssue = isNodeSetupError(error);
  final installable = canInstallNode(error);
  // 「站点没答上来」和「站点答了但没片单」是两件事，不能共用一句文案：
  // 前者的补救是重试/换网络，把它说成「这个站点没有推荐内容」会让人一直去
  // 换站点，把真正的故障藏起来。这里按有没有失败原因分成两类。
  final reason = (error ?? '').trim();
  final failed = reason.isNotEmpty;
  return HomeNotice(
    icon: CupertinoIcons.exclamationmark_triangle,
    title: nodeIssue ? '猫源还不能工作' : (failed ? '加载失败' : '这里空空如也'),
    subtitle: nodeIssue
        ? (failed ? reason : '宿主请求超时，可能平台暂时不可用。')
        : failed
            ? _failureReason(reason)
            : SourceCatalogue.noContent,
    // An unsupported ABI has nothing to download. Keep only the plain
    // statement above: no path hint and no button that can never work.
    hint: installable
        ? '到「设置 → 第三方环境插件配置 → Node.js 运行环境」安装一次，猫源就能用了。'
        : null,
    onInstallNode: installable ? onInstall : null,
    // A missing runtime will not fix itself on retry. Only offer the two
    // source-level remedies when the source itself failed.
    onRetry: nodeIssue ? null : onRetry,
    onPickSite: nodeIssue || mounted ? null : onPickSite,
  );
}

/// 数据层的失败串为了诊断带着「首页加载失败：」前缀，而页面的标题已经说了
/// 「加载失败」，正文只留原因本身，否则一句话里会出现两次「加载失败」。
String _failureReason(String error) {
  const prefix = '首页加载失败：';
  return error.startsWith(prefix) ? error.substring(prefix.length) : error;
}

/// What the home screen says when a source cannot answer or cannot be reached.
/// Stated plainly -- an empty page with no explanation reads as a broken app,
/// and fixtures read as working content. Spider/script sources that simply
/// answered with no rails stay silent, as 1.1.9 does.
class HomeNotice extends StatelessWidget {
  const HomeNotice({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.hint,
    this.onRetry,
    this.onPickSite,
    this.onInstallNode,
    this.onPrimaryAction,
    this.primaryActionLabel = '去添加',
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? hint;
  final VoidCallback? onRetry;
  final VoidCallback? onInstallNode;

  /// The filled call-to-action used by the no-source state, matching the
  /// original's 「去添加」 button. Kept separate from the quiet text buttons
  /// so only the actionable empty state shouts at the user.
  final VoidCallback? onPrimaryAction;
  final String primaryActionLabel;

  /// Opens the site chip's picker. This is the remedy the empty state names,
  /// so it sits right under the sentence instead of only in the header.
  final VoidCallback? onPickSite;

  @override
  Widget build(BuildContext context) {
    final gutter = LcbMetrics.pagePaddingFor(MediaQuery.sizeOf(context).width);
    // 手机端页边距本身就是 16，不再额外加到 32；卡片内边距同步收窄，
    // 避免窄屏双重留白把原因文案挤成孤字换行。
    final phone = gutter < 32;
    final actions = <Widget>[];
    if (onPrimaryAction != null) {
      actions.add(
        _NoticeAction(
          label: primaryActionLabel,
          onTap: onPrimaryAction!,
          primary: true,
        ),
      );
    } else if (onInstallNode != null) {
      actions.add(
        _NoticeAction(
          label: '去安装 Node.js',
          onTap: onInstallNode!,
          primary: true,
        ),
      );
    } else if (onRetry != null) {
      actions.add(
        _NoticeAction(label: '重试', onTap: onRetry!, primary: true),
      );
    }
    // 「重试」已有更重要的主动作（如安装运行环境）时退成次级按钮，
    // 避免同一排出现两个同样的主按钮。
    if (onRetry != null && (onPrimaryAction != null || onInstallNode != null)) {
      actions.add(
        _NoticeAction(label: '重试', onTap: onRetry!, primary: false),
      );
    }
    if (onPickSite != null) {
      actions.add(
        _NoticeAction(label: '换个平台', onTap: onPickSite!, primary: false),
      );
    }

    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            key: const ValueKey('home-notice-card'),
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(
              phone ? 20 : 28,
              32,
              phone ? 20 : 28,
              28,
            ),
            decoration: BoxDecoration(
              color: LcbColors.card,
              borderRadius: BorderRadius.circular(LcbRadius.sheet),
              border: Border.all(color: LcbColors.divider),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: LcbColors.accentTint,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 28, color: LcbColors.primary),
                ),
                const SizedBox(height: 20),
                LText(
                  title,
                  style: TextStyle(
                    fontFamily: LcbText.body,
                    fontSize: LcbType.heading,
                    fontWeight: FontWeight.w600,
                    color: LcbColors.text,
                  ),
                ),
                const SizedBox(height: 8),
                LText(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: LcbType.title,
                    height: 1.6,
                    color: LcbColors.settingsQuiet,
                  ),
                ),
                if (hint != null) ...[
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          CupertinoIcons.info_circle,
                          size: 15,
                          color: LcbColors.primaryDim,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: LText(
                          hint!,
                          style: TextStyle(
                            fontSize: LcbType.bodyLarge,
                            height: 1.5,
                            color: LcbColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    runSpacing: 12,
                    children: actions,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 空态/错误卡片里的胶囊按钮：主动作实心紫底，其余用淡紫底承接，
/// 和首页其它主按钮保持同一套圆角与字重。
class _NoticeAction extends StatelessWidget {
  const _NoticeAction({
    required this.label,
    required this.onTap,
    required this.primary,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final background = primary ? LcbColors.primary : LcbColors.primaryContainer;
    final foreground = primary ? Colors.white : LcbColors.primary;
    return SizedBox(
      height: 44,
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          minimumSize: const Size(88, 44),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: LcbRadius.pill(44)),
        ),
        child: LText(
          label,
          style: TextStyle(
            fontSize: LcbType.title,
            fontWeight: FontWeight.w600,
            color: foreground,
          ),
        ),
      ),
    );
  }
}

/// The hero's footprint while a source's first page is in flight, so the rails
/// below do not jump up and then get pushed back down.
class _HeroPlaceholder extends StatefulWidget {
  const _HeroPlaceholder({required this.wheelchair});

  /// 1.1.9「轮椅加载动画」：开时首页取片单显示旋转轮椅，关时用普通转圈。
  final bool wheelchair;

  @override
  State<_HeroPlaceholder> createState() => _HeroPlaceholderState();
}

class _HeroPlaceholderState extends State<_HeroPlaceholder>
    with SingleTickerProviderStateMixin {
  // 只在需要轮椅动画时创建。late 懒初始化会在 build 前就被 dispose 时
  // 于 dispose() 里首次创建 ticker，此时 element 已失效，hot restart 会抛
  // “Looking up a deactivated widget's ancestor is unsafe”。
  AnimationController? _controller;

  @override
  void initState() {
    super.initState();
    if (widget.wheelchair) {
      _controller = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1100),
      )..repeat();
    }
  }

  @override
  void didUpdateWidget(_HeroPlaceholder old) {
    super.didUpdateWidget(old);
    if (widget.wheelchair == old.wheelchair) return;
    // 设置里中途切换轮椅动画：按需创建/回收，保持与当前开关一致。
    if (widget.wheelchair && _controller == null) {
      _controller = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1100),
      )..repeat();
    } else if (!widget.wheelchair) {
      _controller?.dispose();
      _controller = null;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The page wraps this in a Center, so the footprint no longer needs to
    // impersonate the hero's height -- just one clearly visible spinner.
    const size = 56.0;
    return SizedBox(
      width: size,
      height: size,
      child: widget.wheelchair && _controller != null
          ? RotationTransition(
              turns: _controller!,
              child: Icon(
                Icons.accessible,
                size: size,
                color: LcbColors.primary,
              ),
            )
          : CircularProgressIndicator(
              strokeWidth: 3.2,
              color: LcbColors.primary,
            ),
    );
  }
}

/// Shown when the site answered but had nothing to put on the home screen.
///
/// Names the site instead of the whole source -- the site is what the user just
/// picked, and the sentence under it is the original's own advice: pick another
/// one. Nothing here suggests the app is broken when a single site is dry.
/// A mounted library the user added but that holds no videos yet. Spider and
/// script sources that answered with no rails stay silent like 1.1.9, so this
/// notice is mount-only and deliberately has no switch-site button.
class _EmptyCatalogue extends StatelessWidget {
  const _EmptyCatalogue({required this.siteName});

  final String siteName;

  @override
  Widget build(BuildContext context) {
    final name = siteName.isEmpty ? '这个平台' : siteName;
    return SizedBox(
      height: 260,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$name 的影片库里还没有内容',
              style: TextStyle(
                fontSize: LcbType.subtitle,
                color: LcbColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '在服务器上添加电影或剧集后，重新选择一次这个源即可刷新',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: LcbType.bodyLarge,
                color: LcbColors.textSecondary.withValues(alpha: 0.75),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
