import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/detail_nav.dart';
import '../../core/nav.dart' show lcbFollowCalendarRefresh;
import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/follow_client.dart';
import '../../services/short_drama_follow.dart';
import '../../services/store.dart';
import '../widgets/follow_account_dialogs.dart';

/// 追剧页：追更列表与剧集更新日历。
///
/// 原版明文「把作品加入追更，更新会显示在这里的日历上」「日 没有追更的剧集更新」。
/// 这里按账号真实拉取：未登录时给出去哪登录的说明，不显示假日历；
/// 已登录但没有更新时如实空态。
class FollowCalendarPage extends StatefulWidget {
  const FollowCalendarPage({super.key, this.clientFactory});

  /// 测试可注入假 client；生产用 store 里的账号构造。
  final FollowClient Function(FollowAccount account)? clientFactory;

  @override
  State<FollowCalendarPage> createState() => _FollowCalendarPageState();
}

class _FollowCalendarPageState extends State<FollowCalendarPage> {
  List<FollowCalendarEntry> _calendar = const [];
  bool _loading = false;
  String? _error;
  FollowPlatform? _loadedFor;
  bool _shortChecking = false;
  String? _shortMessage;
  bool _readMarked = false;

  @override
  void initState() {
    super.initState();
    // 「我的 → 追剧」页头的刷新按钮只发这个信号；真正的重拉取由本页完成，
    // 不画一个转一圈却什么都没请求的假刷新。
    lcbFollowCalendarRefresh.addListener(_onRefreshRequested);
  }

  @override
  void dispose() {
    lcbFollowCalendarRefresh.removeListener(_onRefreshRequested);
    super.dispose();
  }

  void _onRefreshRequested() => unawaited(_refresh());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 1.1.9「发现更新后『我的』显示红点，进入后自动已读」。进入追剧页即清
    // 导航红点，只清标记、保留「已更新 / 最后更新」文案。
    if (!_readMarked) {
      _readMarked = true;
      final store = StoreScope.of(context);
      // 必须等这一帧 build 完再 notifyListeners，否则 InheritedNotifier 在
      // build 中途变脏会触发 framework 的 !_dirty 断言。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(store.markShortDramaRead());
      });
    }
    _loadIfNeeded();
  }

  Future<void> _loadIfNeeded() async {
    final store = StoreScope.of(context);
    final platform = store.followPlatform;
    final account = platform == FollowPlatform.none
        ? null
        : store.followAccount(platform);
    if (account == null || !account.isLoggedIn) {
      if (_loadedFor != null) {
        setState(() {
          _loadedFor = null;
          _calendar = const [];
          _error = null;
        });
      }
      return;
    }
    if (_loadedFor == platform && !_loading) return;
    _loadedFor = platform;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = widget.clientFactory?.call(account) ??
          FollowClient(
            platform: platform,
            token: account.accessToken,
          );
      final entries = await client.fetchCalendar(
        nowMs: DateTime.now().millisecondsSinceEpoch,
        follows: store.follows,
      );
      if (!mounted) return;
      setState(() {
        _calendar = entries;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        // Trakt token 有效期 7 天；401 时明确引导重新登录，不让用户以为没更新。
        _error = '$error'.contains('401')
            ? '账号登录已失效，请到 设置 → 账号管理 重新登录'
            : '没有取到日历：$error';
      });
    }
  }

  Future<void> _refresh() async {
    _loadedFor = null;
    await _loadIfNeeded();
  }

  /// 「立即检查短剧更新」：用资源标识重新拉真实详情，比对季集快照。
  /// 失败的那条保留原记录，并如实显示有多少条没查成。
  Future<void> _checkShortDrama() async {
    if (_shortChecking) return;
    final store = StoreScope.of(context);
    final follows = store.shortDramaFollows;
    if (follows.isEmpty) return;
    setState(() {
      _shortChecking = true;
      _shortMessage = null;
    });
    final checker = ShortDramaChecker(
      detailFetcher: (item) => store.detailReal(item),
    );
    final result = await checker.checkAll(
      follows,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (!mounted) return;
    await store.replaceShortDramaFollows(
      result.entries,
      markRead: true,
    );
    if (!mounted) return;
    setState(() {
      _shortChecking = false;
      _shortMessage = result.failedKeys.isEmpty
          ? result.updatedCount == 0
              ? '短剧暂无新集'
              : '发现 ${result.updatedCount} 部短剧有更新'
          : '检查完成，${result.failedKeys.length} 部暂时查不到（保留原记录）';
    });
  }

  /// 「最后更新」用发现更新的时刻，没查过就退化到检查时刻，都没有就不显示。
  String _shortDramaSubtitle(ShortDramaFollow follow) {
    final buffer = StringBuffer('已记录 ${follow.episode} 集');
    if (follow.latest.isNotEmpty) buffer.write(' · ${follow.latest}');
    final label = follow.updateLabel;
    if (label.isNotEmpty) buffer.write(' · $label');
    final at = follow.lastFoundAt > 0 ? follow.lastFoundAt : follow.checkedAt;
    if (at > 0) {
      final dt = DateTime.fromMillisecondsSinceEpoch(at);
      final mm = dt.month.toString().padLeft(2, '0');
      final dd = dt.day.toString().padLeft(2, '0');
      final hh = dt.hour.toString().padLeft(2, '0');
      final mi = dt.minute.toString().padLeft(2, '0');
      buffer.write(' · 最后更新：$mm-$dd $hh:$mi');
    }
    buffer.write(' · 点击打开原资源 · 长按取消追更');
    return buffer.toString();
  }

  Future<void> _openShortDramaSource(ShortDramaFollow follow) async {
    if (follow.siteKey.isEmpty || follow.vodId.isEmpty) return;
    LcbDetailScope.openOf(
      context,
      MediaItem(
        id: follow.vodId,
        title: follow.title,
        siteKey: follow.siteKey,
        sourceName: follow.sourceName,
      ),
    );
  }

  Future<void> _removeShortDrama(String key) async {
    final store = StoreScope.of(context);
    await store.removeShortDramaFollow(key);
  }

  /// 空态的登录按钮：让用户选平台，走真授权/真令牌校验，结果写进 store。
  Future<void> _chooseLogin(BuildContext context, AppStore store) async {
    final platform = await showLoginPlatformDialog(context, store: store);
    if (platform == null || !context.mounted) return;
    FollowAccount? account;
    if (platform == FollowPlatform.trakt) {
      account = await showTraktLoginDialog(
        context,
        buildClient: () => FollowClient(
          platform: platform,
          token: '',
        ),
      );
    } else if (platform == FollowPlatform.bangumi) {
      account = await showBangumiLoginDialog(
        context,
        buildClient: (token) => FollowClient(
          platform: platform,
          token: token,
        ),
      );
    }
    if (account == null || !mounted) return;
    await store.saveFollowAccount(account);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    // 与历史/收藏页共用同一条左边距：桌面 40、手机 16。原先硬编码 24 让
    // 追剧页的标题行与分隔线比前两页靠左 16px。
    final pad = LcbMetrics.pagePaddingFor(MediaQuery.sizeOf(context).width);
    final platform = store.followPlatform;
    final account = platform == FollowPlatform.none
        ? null
        : store.followAccount(platform);
    final shortFollows = store.shortDramaFollows;
    final loggedIn = account != null && account.isLoggedIn;

    // 短剧追更不需要账号：没登录平台时也要能看到、能检查，而不是整页空态。
    if (!loggedIn && shortFollows.isEmpty) {
      return Center(
        child: _EmptyHint(
          icon: CupertinoIcons.calendar,
          title: '还没有登录 Trakt 或 Bangumi',
          subtitle: '登录任意一个后，在影视详情页点「追更」把作品加入追更，'
              '更新会显示在这里的日历上。到 设置 → 账号管理 登录。'
              '也可以直接把作品按「短剧」追更，不用账号。',
          action: Padding(
            padding: const EdgeInsets.only(top: 22),
            child: SizedBox(
              width: 168,
              height: 42,
              child: ElevatedButton(
                onPressed: () => _chooseLogin(context, store),
                style: ElevatedButton.styleFrom(
                  backgroundColor: LcbColors.primaryDim,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(LcbRadius.card),
                  ),
                ),
                child: const Text(
                  '去登录',
                  style: TextStyle(fontSize: LcbType.subtitle, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: true),
      child: ListView(
        padding: EdgeInsets.fromLTRB(pad, 16, pad, 24),
        children: [
          if (shortFollows.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    '短剧追更  ${shortFollows.length} 部',
                    style: TextStyle(
                      fontSize: LcbType.title,
                      color: LcbColors.textSecondary,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _shortChecking ? null : _checkShortDrama,
                  icon: _shortChecking
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 16),
                  label: const Text('立即检查短剧更新'),
                ),
              ],
            ),
            if (_shortMessage != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  _shortMessage!,
                  style: TextStyle(
                    fontSize: LcbType.body,
                    color: LcbColors.primary,
                  ),
                ),
              ),
            for (final follow in shortFollows)
              ListTile(
                dense: true,
                leading: Container(
                  width: 44,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: LcbColors.primaryContainer,
                    borderRadius: BorderRadius.circular(LcbRadius.chip),
                  ),
                  child: Text(
                    'S${follow.season}',
                    style: TextStyle(
                      fontSize: LcbType.labelSmall,
                      color: LcbColors.primaryDim,
                    ),
                  ),
                ),
                title: Row(
                  children: [
                    Expanded(child: Text(follow.title)),
                    if (follow.hasUpdate)
                      Container(
                        width: 7,
                        height: 7,
                        margin: const EdgeInsets.only(left: 6),
                        decoration: const BoxDecoration(
                          color: Colors.red,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
                subtitle: Text(
                  _shortDramaSubtitle(follow),
                  style: TextStyle(
                    fontSize: LcbType.caption,
                    color: LcbColors.textSecondary,
                  ),
                ),
                // 1.1.9「打开追更时的资源」：把加入时的站点 + 资源 id 交回
                // 真源层重拉详情，回到用户追更的那部作品。
                onTap: () => _openShortDramaSource(follow),
                onLongPress: () => _removeShortDrama(follow.key),
              ),
            const Divider(height: 24),
          ],
          if (loggedIn) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '追更中  ${store.follows.length} 部 · ${platform.label}',
                      style: TextStyle(
                        fontSize: LcbType.title,
                        color: LcbColors.textSecondary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '刷新日历',
                    icon: const Icon(Icons.refresh, size: 18),
                    onPressed: _loading ? null : _refresh,
                  ),
                ],
              ),
            ),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_error != null)
              _EmptyHint(
                icon: CupertinoIcons.wifi_slash,
                title: _error!,
                subtitle: '点右上角刷新重试',
              )
            else if (_calendar.isEmpty)
              const _EmptyHint(
                icon: CupertinoIcons.calendar,
                title: '没有追更的剧集更新',
                subtitle: '追更的作品有新集播出时会出现在这里',
              )
            else
              for (final entry in _calendar)
                ListTile(
                  dense: true,
                  leading: Container(
                    width: 44,
                    alignment: Alignment.center,
                    child: Text(
                      entry.airDate.length >= 10
                          ? entry.airDate.substring(5, 10)
                          : entry.airDate,
                      style: TextStyle(
                        fontSize: LcbType.caption,
                        color: LcbColors.textSecondary,
                      ),
                    ),
                  ),
                  title: Text(
                    entry.showTitle,
                    style: const TextStyle(fontSize: LcbType.title),
                  ),
                  subtitle: Text(
                    '${entry.episodeLabel} ${entry.episodeTitle}',
                    style: TextStyle(
                      fontSize: LcbType.caption,
                      color: LcbColors.textSecondary,
                    ),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

/// 与收藏页共用的空态提示（本文件内私有，避免跨文件耦合）。
class _EmptyHint extends StatelessWidget {
  const _EmptyHint({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 48),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 52, color: LcbColors.textSecondary.withAlpha(120)),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: LcbType.section, color: LcbColors.text),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: LcbType.body,
            color: LcbColors.textSecondary,
            height: 1.5,
          ),
        ),
        if (action != null) action!,
      ],
    ),
  );
}
