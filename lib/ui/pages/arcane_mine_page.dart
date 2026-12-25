import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/store_scope.dart';
import '../../core/nav.dart';
import '../../core/detail_nav.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/store.dart';
import '../../services/watch_activity_store.dart';
import 'common_pages.dart';
import 'follow_calendar_page.dart';

/// 安卓原版风格「我的」：本周日期条 + 观看活动卡片（今天 / 最近7天 / 本月观看）
/// + 最近观看与历史/收藏/追剧入口。
///
/// 手机窄屏走这一页；宽屏仍保留原来的三标签媒体库页面，避免桌面操作退化。
class ArcaneMinePage extends StatefulWidget {
  const ArcaneMinePage({super.key});

  @override
  State<ArcaneMinePage> createState() => _ArcaneMinePageState();
}

class _ArcaneMinePageState extends State<ArcaneMinePage> {
  final WatchActivityStore _watch = WatchActivityStore.instance;
  final PageController _cardController = PageController(
    viewportFraction: 0.985,
  );
  late DateTime _selectedDay;
  int _cardIndex = 0;
  static const _modulesKey = 'flutter.arcaneMineHiddenModules';
  DateTime _calendarMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  bool _calendarOpen = false;
  bool _managingModules = false;
  bool _showActivityCards = true;
  bool _showQuickRow = true;
  bool _showRecent = true;
  bool _showStats = true;
  bool _showCalendar = true;
  bool _showUpdates = true;

  /// 0 = 观看活动主页；1 = 历史观看；2 = 我的收藏；3 = 追剧日历。
  int _panel = 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDay = DateTime(now.year, now.month, now.day);
    _watch.addListener(_onWatchChanged);
    unawaited(_watch.ensureLoaded());
    unawaited(_loadModulePrefs());
  }

  @override
  void dispose() {
    _watch.removeListener(_onWatchChanged);
    _cardController.dispose();
    super.dispose();
  }

  void _onWatchChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadModulePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_modulesKey);
      if (raw == null || !mounted) return;
      final hidden = raw.split(',').toSet();
      setState(() {
        _showActivityCards = !hidden.contains('activity');
        _showQuickRow = !hidden.contains('quick');
        _showRecent = !hidden.contains('recent');
        _showStats = !hidden.contains('stats');
        _showCalendar = !hidden.contains('calendar');
        _showUpdates = !hidden.contains('updates');
      });
    } on Object {
      // 没有插件/偏好损坏时保持三个模块全部显示。
    }
  }

  Future<void> _saveModulePrefs() async {
    try {
      final hidden = [
        if (!_showActivityCards) 'activity',
        if (!_showQuickRow) 'quick',
        if (!_showRecent) 'recent',
        if (!_showStats) 'stats',
        if (!_showCalendar) 'calendar',
        if (!_showUpdates) 'updates',
      ];
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_modulesKey, hidden.join(','));
    } on Object {
      // 记忆失败不影响当前会话的显示状态。
    }
  }

  void _setModule(String id, bool value) {
    setState(() {
      if (id == 'activity') _showActivityCards = value;
      if (id == 'quick') _showQuickRow = value;
      if (id == 'recent') _showRecent = value;
      if (id == 'stats') _showStats = value;
      if (id == 'calendar') {
        _showCalendar = value;
        // 关掉观看日历时把展开的月历一起收起，否则留着一段无主的面板。
        if (!value) _calendarOpen = false;
      }
      if (id == 'updates') _showUpdates = value;
    });
    unawaited(_saveModulePrefs());
  }

  static DateTime _dayOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static DateTime _weekStart(DateTime day) =>
      day.subtract(Duration(days: day.weekday % 7));

  void _openPanel(int panel, AppStore store) {
    if (panel == 1) store.setMineTab(lcbMineTabHistory);
    if (panel == 2) store.setMineTab(lcbMineTabFavorites);
    if (panel == 3) store.setMineTab(lcbMineTabFollow);
    setState(() => _panel = panel);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final dark = LcbColors.isDark;
    switch (_panel) {
      case 1:
        return _PanelFrame(
          title: '历史观看',
          onBack: () => setState(() => _panel = 0),
          child: const HistoryPage(),
        );
      case 2:
        return _PanelFrame(
          title: '我的收藏',
          onBack: () => setState(() => _panel = 0),
          child: const FavoritesPage(),
        );
      case 3:
        return _PanelFrame(
          title: '追剧日历',
          onBack: () => setState(() => _panel = 0),
          child: const FollowCalendarPage(),
        );
    }
    final today = _dayOnly(DateTime.now());
    final weekStart = _weekStart(_selectedDay);
    final selected = _selectedDay;
    final history = store.history;
    final recent = [...history]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    const weekdayLabels = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFF121720), Color(0xFF0D1118)]
              : const [Color(0xFFF8FAFF), Color(0xFFECF2FA)],
        ),
      ),
      child: CustomPaint(
        painter: _ArcaneBackdropPainter(dark: dark),
        child: ListView(
          key: const ValueKey('arcane-mine-list'),
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 28),
          children: [
            SizedBox(
              height: 72,
              child: Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: _WeekDayCell(
                        date: DateTime(
                          weekStart.year,
                          weekStart.month,
                          weekStart.day + i,
                        ),
                        weekday: weekdayLabels[i],
                        selected: _sameDay(
                          DateTime(
                            weekStart.year,
                            weekStart.month,
                            weekStart.day + i,
                          ),
                          selected,
                        ),
                        isToday: _sameDay(
                          DateTime(
                            weekStart.year,
                            weekStart.month,
                            weekStart.day + i,
                          ),
                          today,
                        ),
                        dark: dark,
                        onTap: () => setState(() {
                          _selectedDay = DateTime(
                            weekStart.year,
                            weekStart.month,
                            weekStart.day + i,
                          );
                        }),
                      ),
                    ),
                  const SizedBox(width: 6),
                  if (_showCalendar)
                    IconButton(
                      key: const ValueKey('arcane-mine-calendar'),
                      tooltip: '观看日历',
                      icon: Icon(
                        CupertinoIcons.calendar,
                        size: 26,
                        color: dark
                            ? const Color(0xFFE7EDF7)
                            : const Color(0xFF1F2937),
                      ),
                      onPressed: () => setState(() {
                        _calendarOpen = !_calendarOpen;
                        if (_calendarOpen) {
                          _calendarMonth = DateTime(
                            selected.year,
                            selected.month,
                            1,
                          );
                        }
                      }),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_showCalendar && _calendarOpen) ...[
              _buildMonthCalendar(
                dark: dark,
                selected: selected,
                today: today,
              ),
              const SizedBox(height: 12),
            ],
            if (_showUpdates)
              SizedBox(
                height: 44,
                child: Center(
                  child: Text(
                    store.hasUnreadShortDramaUpdate ? '有新的更新' : '暂无更新',
                    key: const ValueKey('arcane-mine-updates'),
                    style: TextStyle(
                      fontSize: 17,
                      color: dark
                          ? const Color(0xFF9AA7BA)
                          : const Color(0xFF7C8798),
                    ),
                  ),
                ),
              ),
            if (_showActivityCards) ...[
            SizedBox(
              height: 248,
              child: PageView(
                key: const ValueKey('arcane-mine-cards'),
                controller: _cardController,
                onPageChanged: (i) => setState(() => _cardIndex = i),
                children: [
                  _ActivityCard(
                    title: _sameDay(selected, today)
                        ? '今天'
                        : '${selected.month}月${selected.day}日',
                    caption: _sameDay(selected, today)
                        ? '${selected.month}月${selected.day}日'
                        : weekdayLabels[selected.weekday % 7],
                    summary: _watch.data.summarize(selected, selected),
                    dark: dark,
                    key: const ValueKey('arcane-activity-today'),
                  ),
                  _ActivityCard(
                    title: '最近7天',
                    caption: _rangeLabel(
                      selected.subtract(const Duration(days: 6)),
                      selected,
                    ),
                    summary: _watch.data.summarize(
                      selected.subtract(const Duration(days: 6)),
                      selected,
                    ),
                    dark: dark,
                    key: const ValueKey('arcane-activity-week'),
                  ),
                  _ActivityCard(
                    title: '本月观看',
                    caption: '${selected.year}年${selected.month}月',
                    summary: _watch.data.summarize(
                      DateTime(selected.year, selected.month, 1),
                      selected,
                    ),
                    dark: dark,
                    key: const ValueKey('arcane-activity-month'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 3; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: i == _cardIndex ? 18 : 6,
                    height: 6,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      color: i == _cardIndex
                          ? (dark ? const Color(0xFFE7EDF7) : const Color(0xFF1F2937))
                          : (dark ? const Color(0x33FFFFFF) : const Color(0x33707C8E)),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
            ],
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const ValueKey('arcane-mine-manage'),
                onPressed: () => setState(
                  () => _managingModules = !_managingModules,
                ),
                child: Text(_managingModules ? '完成' : '管理显示内容'),
              ),
            ),
            if (_managingModules)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilterChip(
                      key: const ValueKey('arcane-mine-toggle-activity'),
                      label: const Text('活动卡片'),
                      selected: _showActivityCards,
                      onSelected: (value) => _setModule('activity', value),
                    ),
                    FilterChip(
                      key: const ValueKey('arcane-mine-toggle-quick'),
                      label: const Text('快捷入口'),
                      selected: _showQuickRow,
                      onSelected: (value) => _setModule('quick', value),
                    ),
                    FilterChip(
                      key: const ValueKey('arcane-mine-toggle-recent'),
                      label: const Text('最近观看'),
                      selected: _showRecent,
                      onSelected: (value) => _setModule('recent', value),
                    ),
                    FilterChip(
                      key: const ValueKey('arcane-mine-toggle-stats'),
                      label: const Text('观看统计'),
                      selected: _showStats,
                      onSelected: (value) => _setModule('stats', value),
                    ),
                    FilterChip(
                      key: const ValueKey('arcane-mine-toggle-calendar'),
                      label: const Text('观看日历'),
                      selected: _showCalendar,
                      onSelected: (value) => _setModule('calendar', value),
                    ),
                    FilterChip(
                      key: const ValueKey('arcane-mine-toggle-updates'),
                      label: const Text('更新提示'),
                      selected: _showUpdates,
                      onSelected: (value) => _setModule('updates', value),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 20),
            if (_showQuickRow) _QuickRow(
              dark: dark,
              children: [
                _QuickChip(
                  icon: CupertinoIcons.time,
                  label: '历史观看',
                  value: '${store.history.length}',
                  onTap: () => _openPanel(1, store),
                  dark: dark,
                ),
                _QuickChip(
                  icon: CupertinoIcons.heart,
                  label: '我的收藏',
                  value: '${store.favorites.length}',
                  onTap: () => _openPanel(2, store),
                  dark: dark,
                ),
                _QuickChip(
                  icon: CupertinoIcons.calendar,
                  label: '追剧日历',
                  value: '',
                  onTap: () => _openPanel(3, store),
                  dark: dark,
                ),
                _QuickChip(
                  icon: CupertinoIcons.tray_arrow_down,
                  label: '缓存',
                  value: '',
                  onTap: () {
                    final shell = LcbNavScope.maybeOf(context);
                    shell?.openPage(LcbPage.cache);
                  },
                  dark: dark,
                ),
              ],
            ),
            const SizedBox(height: 22),
            if (_showRecent) ...[
            Row(
              children: [
                Text(
                  '最近观看',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: dark ? const Color(0xFFF1F5FB) : const Color(0xFF1F2937),
                  ),
                ),
                const Spacer(),
                TextButton(
                  key: const ValueKey('arcane-mine-all-history'),
                  onPressed: () => _openPanel(1, store),
                  child: Text(
                    '全部',
                    style: TextStyle(
                      color: dark ? const Color(0xFFAFC3DE) : const Color(0xFF53657C),
                    ),
                  ),
                ),
              ],
            ),
            if (recent.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  '暂无观看记录',
                  style: TextStyle(
                    fontSize: 15,
                    color: dark ? const Color(0xFF8D9BB0) : const Color(0xFF7C8798),
                  ),
                ),
              )
            else
              for (final entry in recent.take(4))
                _RecentWatchTile(entry: entry, dark: dark),
            ],
            if (_showStats) ...[
              const SizedBox(height: 4),
              _buildStatsOverview(dark),
            ],
          ],
        ),
      ),
    );
  }

  /// 观看统计：总时长、电影/剧集数量、按观看时长的类型分布与前 3 名排行。
  Widget _buildStatsOverview(bool dark) {
    final data = _watch.data;
    var total = 0;
    var movieSeconds = 0;
    var seriesSeconds = 0;
    var movieCount = 0;
    var seriesCount = 0;
    for (final stat in data.titles.values) {
      total += stat.seconds;
      if (stat.isSeries) {
        seriesSeconds += stat.seconds;
        seriesCount++;
      } else {
        movieSeconds += stat.seconds;
        movieCount++;
      }
    }
    final top = data.topTitles(3);
    // 追剧排行：只从真实追剧列表来，按「加入时间」新到旧取前三。
    // 追剧列表为空时就如实写空态，不拿观看历史冒充追剧。
    final followTop = [
      ...StoreScope.of(context).follows,
    ]..sort((a, b) => b.addedAt.compareTo(a.addedAt));
    final followTopThree = followTop.take(3).toList();
    // 真实题材分布：源数据给了 categories 就按题材聚合，没有的归到「未分类」。
    final categoryRows = data.categoryTotals(limit: 5);
    final hasCategoryData =
        categoryRows.any((row) => row.label != '未分类' && row.seconds > 0);
    final activeDays = data.days.values.where((day) => day.isActive).length;
    final ink = dark ? const Color(0xFFF1F5FB) : const Color(0xFF1F2937);
    final quiet = dark ? const Color(0xFF9AA7BA) : const Color(0xFF7C8798);
    final accent = dark ? const Color(0xFFA9C6EE) : const Color(0xFF3E5F8C);
    final track = dark ? const Color(0x22FFFFFF) : const Color(0xFFE4EAF3);
    final divider = dark ? const Color(0x22FFFFFF) : const Color(0x1F707C8E);

    Widget miniStat(String value, String label) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: ink,
          ),
        ),
        const SizedBox(height: 3),
        Text(label, style: TextStyle(fontSize: 12, color: quiet)),
      ],
    );

    Widget ratioBar(double ratio) => ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          children: [
            Container(height: 6, color: track),
            Container(
              height: 6,
              width: box.maxWidth * ratio.clamp(0.0, 1.0),
              color: accent,
            ),
          ],
        ),
      ),
    );

    Widget typeRow(String label, int seconds) {
      final ratio = total > 0 ? seconds / total : 0.0;
      return Padding(
        padding: const EdgeInsets.only(top: 9),
        child: Column(
          children: [
            Row(
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: ink,
                  ),
                ),
                const Spacer(),
                Text(
                  '${(ratio * 100).round()}% · ${_statDuration(seconds)}',
                  style: TextStyle(fontSize: 12, color: quiet),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ratioBar(ratio),
          ],
        ),
      );
    }

    return Container(
      key: const ValueKey('arcane-mine-stats'),
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: dark ? const Color(0x24FFFFFF) : const Color(0xCCFFFFFF),
        border: Border.all(
          color: dark ? const Color(0x22FFFFFF) : const Color(0xCCFFFFFF),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '观看概览',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
              const Spacer(),
              Text(
                '$activeDays 天有观看',
                style: TextStyle(fontSize: 12, color: quiet),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: miniStat(_statDuration(total), '总时长')),
              Expanded(child: miniStat('$movieCount 部', '电影')),
              Expanded(child: miniStat('$seriesCount 部', '剧集')),
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: divider),
          const SizedBox(height: 10),
          Text(
            '类型分布',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: ink,
            ),
          ),
          Text(
            hasCategoryData ? '按作品题材累计观看时长' : '按累计观看时长',
            style: TextStyle(fontSize: 11, color: quiet),
          ),
          if (total > 0) ...[
            typeRow('电影', movieSeconds),
            typeRow('剧集', seriesSeconds),
            if (hasCategoryData) ...[
              const SizedBox(height: 8),
              for (final row in categoryRows)
                Padding(
                  key: ValueKey('arcane-mine-category-${row.label}'),
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Text(
                            row.label,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: quiet,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            _statDuration(row.seconds),
                            style: TextStyle(fontSize: 11.5, color: quiet),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      ratioBar(
                        total > 0 ? row.seconds / total : 0,
                      ),
                    ],
                  ),
                ),
            ],
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '开始观看后按实际时长显示电影、剧集与题材分布',
                style: TextStyle(fontSize: 12, color: quiet),
              ),
            ),
          const SizedBox(height: 12),
          Divider(height: 1, color: divider),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                '刷剧排行',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
              const Spacer(),
              Text(
                '按累计时长 · 前 3 名',
                style: TextStyle(fontSize: 11, color: quiet),
              ),
            ],
          ),
          if (top.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '暂无排行',
                style: TextStyle(fontSize: 12, color: quiet),
              ),
            )
          else
            for (var i = 0; i < top.length; i++)
              Padding(
                key: ValueKey('arcane-mine-top-${i + 1}'),
                padding: const EdgeInsets.only(top: 9),
                child: Row(
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: track,
                      ),
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            top[i].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LayoutBuilder(
                              builder: (context, box) => Stack(
                                children: [
                                  Container(height: 4, color: track),
                                  Container(
                                    height: 4,
                                    width:
                                        box.maxWidth *
                                        (top.first.seconds > 0
                                            ? top[i].seconds / top.first.seconds
                                            : 0),
                                    color: accent,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _statDuration(top[i].seconds),
                      style: TextStyle(fontSize: 12, color: quiet),
                    ),
                  ],
                ),
              ),
          const SizedBox(height: 12),
          Divider(height: 1, color: divider),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                '追剧排行',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
              const Spacer(),
              Text(
                '按加入时间 · 前 3 名',
                style: TextStyle(fontSize: 11, color: quiet),
              ),
            ],
          ),
          if (followTopThree.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '还没有追剧，详情页点「追剧」加入',
                key: const ValueKey('arcane-mine-follow-empty'),
                style: TextStyle(fontSize: 12, color: quiet),
              ),
            )
          else
            for (var i = 0; i < followTopThree.length; i++)
              InkWell(
                key: ValueKey('arcane-mine-follow-${i + 1}'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => _openFollow(followTopThree[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: track,
                        ),
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          followTopThree[i].title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _followPlatformLabel(followTopThree[i].platform),
                        style: TextStyle(fontSize: 11.5, color: quiet),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  /// 点追剧排行打开详情：用追剧条目里记的平台 id 与标题起详情页，
  /// 与追剧日历里打开原资源是同一条路径。
  void _openFollow(FollowEntry entry) {
    LcbDetailScope.openOf(
      context,
      MediaItem(
        id: entry.externalId.isEmpty ? entry.key : entry.externalId,
        title: entry.title,
        sourceName: entry.platform.label,
        image: entry.poster.isEmpty ? null : entry.poster,
      ),
    );
  }

  /// 排行右侧的平台标签：Trakt / Bangumi 用原名，未登录平台不显示。
  String _followPlatformLabel(FollowPlatform platform) => platform.label;

  /// 观看活动月历：可切换月份、点选任意一天回填卡片；有观看记录的日期带圆点。
  Widget _buildMonthCalendar({
    required bool dark,
    required DateTime selected,
    required DateTime today,
  }) {
    final ink = dark ? const Color(0xFFF1F5FB) : const Color(0xFF1F2937);
    final quiet = dark ? const Color(0xFF9AA7BA) : const Color(0xFF7C8798);
    final accent = dark ? const Color(0xFFE98CA8) : const Color(0xFFD76C8B);
    final month = DateTime(_calendarMonth.year, _calendarMonth.month, 1);
    final leading = month.weekday % 7;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final cells = ((leading + daysInMonth + 6) ~/ 7) * 7;
    return Container(
      key: const ValueKey('arcane-mine-month-calendar'),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: dark ? const Color(0x24FFFFFF) : const Color(0xCCFFFFFF),
        border: Border.all(
          color: dark ? const Color(0x22FFFFFF) : const Color(0xCCFFFFFF),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                key: const ValueKey('arcane-calendar-prev'),
                tooltip: '上个月',
                icon: Icon(
                  CupertinoIcons.chevron_left,
                  size: 20,
                  color: quiet,
                ),
                onPressed: () => setState(
                  () => _calendarMonth = DateTime(month.year, month.month - 1, 1),
                ),
              ),
              Expanded(
                child: Text(
                  '${month.year}年${month.month}月',
                  key: const ValueKey('arcane-calendar-title'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey('arcane-calendar-today'),
                onPressed: () => setState(() {
                  _selectedDay = today;
                  _calendarOpen = false;
                  _calendarMonth = DateTime(today.year, today.month, 1);
                }),
                child: Text(
                  '今天',
                  style: TextStyle(fontSize: 13, color: quiet),
                ),
              ),
              IconButton(
                key: const ValueKey('arcane-calendar-next'),
                tooltip: '下个月',
                icon: Icon(
                  CupertinoIcons.chevron_right,
                  size: 20,
                  color: quiet,
                ),
                onPressed: () => setState(
                  () => _calendarMonth = DateTime(month.year, month.month + 1, 1),
                ),
              ),
            ],
          ),
          Row(
            children: [
              for (final label in ['日', '一', '二', '三', '四', '五', '六'])
                Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(fontSize: 12, color: quiet),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisExtent: 40,
            ),
            itemCount: cells,
            itemBuilder: (context, index) {
              final day = index - leading + 1;
              if (day < 1 || day > daysInMonth) {
                return const SizedBox.shrink();
              }
              final date = DateTime(month.year, month.month, day);
              final isSelected = _sameDay(date, selected);
              final isToday = _sameDay(date, today);
              final hasData =
                  _watch.data.days[WatchActivityData.dayKey(date)]?.isActive ??
                  false;
              return InkWell(
                key: ValueKey(
                  'arcane-calendar-day-${date.year}-${date.month}-${date.day}',
                ),
                borderRadius: BorderRadius.circular(20),
                onTap: () => setState(() {
                  _selectedDay = date;
                  _calendarOpen = false;
                  _calendarMonth = DateTime(date.year, date.month, 1);
                }),
                child: Container(
                  margin: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected
                        ? (dark
                              ? const Color(0x33FFFFFF)
                              : const Color(0xFFE4E8EF))
                        : null,
                    border: isToday && !isSelected
                        ? Border.all(color: accent.withValues(alpha: 0.55))
                        : null,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$day',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isSelected || isToday
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: isSelected
                              ? ink
                              : (isToday ? accent : quiet),
                        ),
                      ),
                      const SizedBox(height: 1),
                      if (hasData)
                        Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accent,
                          ),
                        )
                      else
                        const SizedBox(height: 4),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  static String _rangeLabel(DateTime start, DateTime end) {
    if (start.year == end.year && start.month == end.month) {
      return '${start.month}月${start.day}日 - ${end.day}日';
    }
    return '${start.month}月${start.day}日 - ${end.month}月${end.day}日';
  }
}

class _WeekDayCell extends StatelessWidget {
  const _WeekDayCell({
    required this.date,
    required this.weekday,
    required this.selected,
    required this.isToday,
    required this.dark,
    required this.onTap,
  });

  final DateTime date;
  final String weekday;
  final bool selected;
  final bool isToday;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = dark ? const Color(0xFFF1F5FB) : const Color(0xFF1F2937);
    final quiet = dark ? const Color(0xFF9AA7BA) : const Color(0xFF7C8798);
    final activeWeekday = dark ? const Color(0xFFE98CA8) : const Color(0xFFD76C8B);
    return InkWell(
      key: ValueKey('arcane-day-${date.month}-${date.day}'),
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? (dark ? const Color(0x33FFFFFF) : const Color(0xFFE4E8EF))
              : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${date.day}',
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  weekday,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: selected ? activeWeekday : quiet,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    super.key,
    required this.title,
    required this.caption,
    required this.summary,
    required this.dark,
  });

  final String title;
  final String caption;
  final WatchRangeSummary summary;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final ink = dark ? const Color(0xFFF1F5FB) : const Color(0xFF1F2937);
    final quiet = dark ? const Color(0xFF9AA7BA) : const Color(0xFF737F90);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: dark ? const Color(0x33FFFFFF) : const Color(0xCFFFFFFF),
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0x332A3445), Color(0x1F131A25)]
              : const [Color(0xF2FFFFFF), Color(0xD9E8EDF4)],
        ),
        boxShadow: [
          BoxShadow(
            color: dark ? const Color(0x33000000) : const Color(0x1432465E),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: quiet,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    caption,
                    maxLines: 1,
                    style: TextStyle(fontSize: 14, color: quiet),
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            summary.hours.toStringAsFixed(2),
                            style: TextStyle(
                              fontSize: 40,
                              height: 1.0,
                              fontWeight: FontWeight.w700,
                              color: ink,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '小时',
                            style: TextStyle(fontSize: 16, color: quiet),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '${summary.movies}',
                            style: TextStyle(
                              fontSize: 28,
                              height: 1.05,
                              fontWeight: FontWeight.w500,
                              color: ink,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '部电影',
                            style: TextStyle(fontSize: 15, color: quiet),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '${summary.episodes}',
                            style: TextStyle(
                              fontSize: 28,
                              height: 1.05,
                              fontWeight: FontWeight.w500,
                              color: ink,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '集剧',
                            style: TextStyle(fontSize: 15, color: quiet),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 1,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 64,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _HourlyDotsPainter(
                          hourly: summary.hourly,
                          dark: dark,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        for (final (i, label) in [
                          '00:00',
                          '12:00',
                          '24:00',
                        ].indexed)
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: i == 0
                                  ? Alignment.centerLeft
                                  : (i == 1
                                        ? Alignment.center
                                        : Alignment.centerRight),
                              child: Text(
                                label,
                                style: TextStyle(fontSize: 11, color: quiet),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 24 列小圆点构成的柱状图：每列最多 8 个点，按该小时观看秒数占比点亮。
class _HourlyDotsPainter extends CustomPainter {
  _HourlyDotsPainter({required this.hourly, required this.dark});

  final List<int> hourly;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final maxValue = hourly.fold<int>(0, (a, b) => b > a ? b : a);
    final idle = Paint()
      ..color = dark ? const Color(0x33FFFFFF) : const Color(0x4D738199);
    final active = Paint()
      ..color = dark ? const Color(0xFFAFC8EC) : const Color(0xFF2C4868);
    const rows = 8;
    final colWidth = size.width / 24;
    final radius = (colWidth * 0.26).clamp(1.0, 2.4);
    final rowStep = size.height / rows;
    for (var h = 0; h < 24; h++) {
      final value = h < hourly.length ? hourly[h] : 0;
      final litRows = maxValue <= 0
          ? 0
          : ((value / maxValue) * rows).ceil().clamp(0, rows);
      for (var r = 0; r < rows; r++) {
        final cx = h * colWidth + colWidth / 2;
        final cy = size.height - (r + 0.5) * rowStep;
        canvas.drawCircle(
          Offset(cx, cy),
          radius,
          r < litRows ? active : idle,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HourlyDotsPainter oldDelegate) =>
      oldDelegate.hourly != hourly || oldDelegate.dark != dark;
}

class _QuickRow extends StatelessWidget {
  const _QuickRow({required this.dark, required this.children});

  final bool dark;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final child in children)
              SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    required this.dark,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final ink = dark ? const Color(0xFFE7EDF7) : const Color(0xFF243246);
    final quiet = dark ? const Color(0xFF9AA7BA) : const Color(0xFF748196);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('arcane-mine-chip-$label'),
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: dark
                ? const Color(0x24FFFFFF)
                : const Color(0xCCFFFFFF),
            border: Border.all(
              color: dark ? const Color(0x26FFFFFF) : const Color(0x99FFFFFF),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22, color: ink),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value.isEmpty ? label : '$label $value',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: quiet,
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

class _RecentWatchTile extends StatelessWidget {
  const _RecentWatchTile({required this.entry, required this.dark});

  final HistoryEntry entry;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final ink = dark ? const Color(0xFFE7EDF7) : const Color(0xFF1F2937);
    final quiet = dark ? const Color(0xFF9AA7BA) : const Color(0xFF7C8798);
    final percent = (entry.progress * 100).round();
    final time = DateTime.fromMillisecondsSinceEpoch(entry.updatedAt);
    final stamp =
        '${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')} '
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: dark ? const Color(0x24FFFFFF) : const Color(0xCCFFFFFF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: dark ? const Color(0x22FFFFFF) : const Color(0x99FFFFFF),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dark ? const Color(0x33FFFFFF) : const Color(0xFFE7EDF5),
            ),
            child: Icon(
              entry.isFavorite ? CupertinoIcons.heart_fill : CupertinoIcons.play_arrow,
              size: 20,
              color: dark ? const Color(0xFFE7EDF7) : const Color(0xFF3E5876),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${entry.episode.isEmpty ? '正片' : entry.episode} · 已看 $percent% · $stamp',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: quiet),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PanelFrame extends StatelessWidget {
  const _PanelFrame({
    required this.title,
    required this.onBack,
    required this.child,
  });

  final String title;
  final VoidCallback onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = LcbColors.isDark;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
          child: Row(
            children: [
              IconButton(
                key: const ValueKey('arcane-mine-panel-back'),
                onPressed: onBack,
                icon: const Icon(CupertinoIcons.chevron_back),
                color: dark ? const Color(0xFFE7EDF7) : const Color(0xFF243246),
              ),
              Text(
                title,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: dark ? const Color(0xFFF1F5FB) : const Color(0xFF1F2937),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

/// 安卓原版浅色「我的」背景上的斜向柔和光带。
class _ArcaneBackdropPainter extends CustomPainter {
  _ArcaneBackdropPainter({required this.dark});

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = dark ? const Color(0x12FFFFFF) : const Color(0x8CFFFFFF);
    final path = Path()
      ..moveTo(size.width * 0.55, -20)
      ..lineTo(size.width + 40, -20)
      ..lineTo(size.width + 40, size.height * 0.46)
      ..close();
    canvas.drawPath(path, paint);
    final second = Paint()
      ..color = dark ? const Color(0x0FFFFFFF) : const Color(0x66E3ECF9);
    final band = Path()
      ..moveTo(-40, size.height * 0.56)
      ..lineTo(size.width * 0.52, size.height * 0.30)
      ..lineTo(size.width * 0.66, size.height * 0.46)
      ..lineTo(-40, size.height * 0.86)
      ..close();
    canvas.drawPath(band, second);
  }

  @override
  bool shouldRepaint(covariant _ArcaneBackdropPainter oldDelegate) =>
      oldDelegate.dark != dark;
}

String _statDuration(int seconds) {
  if (seconds <= 0) return '0 分钟';
  if (seconds < 60) return '$seconds 秒';
  if (seconds < 3600) return '${(seconds / 60).round()} 分钟';
  return '${(seconds / 3600).toStringAsFixed(2)} 小时';
}
