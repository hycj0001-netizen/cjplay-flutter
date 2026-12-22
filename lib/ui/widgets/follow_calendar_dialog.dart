/// 1.1.9 短剧追更日历弹框（详情页点「追更」的主入口）。
///
/// 原版是一张竖屏 sheet：顶部作品信息（海报 / 标题 / 播放资源胶囊含橙色
/// 播放钮与 ⇄ 切换钮 / 说明），中间可翻月的日历（周日开头、追更日红点），
/// 底部「+ 加入追更」灰色胶囊 + 圆形 X 关闭钮。形态与设置类弹框不同，
/// 因此不套 LcbDialogShell，保持原版这张卡片的独立外观。
library;

import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../services/short_drama_follow.dart';
import '../../services/store.dart';
import 'notice_dialog.dart' show showLcbNoticeDialog;
import 'poster_art.dart';
import 'remote_dialog_scope.dart';
import 'show_follow_platform_dialog.dart';
import 'remote_focusable.dart';
import '../../core/theme.dart';

/// 日历弹框的样式与行为断言锚点。
const shortDramaFollowSheetKey = Key('short_drama_follow_sheet');
const shortDramaFollowCloseKey = Key('short_drama_follow_close');
const shortDramaFollowSwitchKey = Key('short_drama_follow_switch');
const shortDramaFollowPlayKey = Key('short_drama_follow_play');
const shortDramaFollowJoinKey = Key('short_drama_follow_join');
const shortDramaFollowPrevMonthKey = Key('short_drama_follow_prev_month');
const shortDramaFollowNextMonthKey = Key('short_drama_follow_next_month');

/// 打开短剧追更日历弹框。
///
/// [onPlay] 传入详情页的真实播放回调；「播放资源」胶囊里的播放钮点它。
Future<void> showShortDramaFollowDialog(
  BuildContext context, {
  required MediaItem item,
  required AppStore store,
  VoidCallback? onPlay,
}) => showRemoteDialog<void>(
  context: context,
  builder: (_) =>
      _ShortDramaFollowSheet(item: item, store: store, onPlay: onPlay),
);

class _ShortDramaFollowSheet extends StatefulWidget {
  const _ShortDramaFollowSheet({
    required this.item,
    required this.store,
    this.onPlay,
  });

  final MediaItem item;
  final AppStore store;
  final VoidCallback? onPlay;

  @override
  State<_ShortDramaFollowSheet> createState() => _ShortDramaFollowSheetState();
}

class _ShortDramaFollowSheetState extends State<_ShortDramaFollowSheet> {
  late DateTime _month;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month, 1);
  }

  String get _key => ShortDramaFollow.keyOf(widget.item);

  bool get _followed => widget.store.isShortDramaFollowed(_key);

  /// 用真实追更记录标记红点：加入日的 addedAt 与最近一次发现更新的
  /// lastFoundAt 都算。没有记录就一个点都不画。
  Set<int> get _markedDays {
    final days = <int>{};
    for (final entry in widget.store.shortDramaFollows) {
      if (entry.key != _key) continue;
      for (final ms in [entry.addedAt, entry.lastFoundAt]) {
        if (ms <= 0) continue;
        final t = DateTime.fromMillisecondsSinceEpoch(ms);
        if (t.year == _month.year && t.month == _month.month) {
          days.add(t.day);
        }
      }
    }
    return days;
  }

  Future<void> _toggleJoin() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final followed = widget.store.isShortDramaFollowed(_key);
      if (followed) {
        await widget.store.removeShortDramaFollow(_key);
      } else {
        if ((widget.item.siteKey ?? '').isEmpty || widget.item.id.isEmpty) {
          if (mounted) {
            await showLcbNoticeDialog(
              context: context,
              title: '短剧追更',
              message: '这个作品没有可用的播放资源，不能加入短剧追更',
            );
          }
          return;
        }
        await widget.store.addShortDramaFollow(
          ShortDramaFollow.fromMedia(
            widget.item,
            nowMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta, 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final marked = _markedDays;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final firstWeekday = DateTime(_month.year, _month.month, 1).weekday % 7;
    final cells = <Widget>[
      for (var i = 0; i < firstWeekday; i++) const SizedBox(height: 44),
      for (var day = 1; day <= daysInMonth; day++)
        SizedBox(
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(
                '$day',
                style: TextStyle(
                  fontSize: LcbType.section,
                  fontWeight: FontWeight.w600,
                  color: LcbColors.dialogTitle,
                ),
              ),
              if (marked.contains(day))
                Positioned(
                  bottom: 3,
                  child: CircleAvatar(
                    radius: 2.5,
                    backgroundColor: LcbColors.sysRed,
                  ),
                ),
            ],
          ),
        ),
    ];

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        key: shortDramaFollowSheetKey,
        width: 420,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          color: LcbColors.sheetSurface,
          borderRadius: BorderRadius.circular(LcbRadius.sheetLarge),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(LcbRadius.card),
                  child: SizedBox(
                    width: 82,
                    height: 104,
                    child: PosterArt(image: widget.item.image),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1.1.9：标题与「播放资源」胶囊同一行，胶囊靠右。
                      Row(
                        children: [
                          Flexible(
                            // flex 必须为 0，否则与 Spacer 同权各分一半剩余空间，
                            // 胶囊组被推到中间，最右边就空出来了。
                            flex: 0,
                            child: Text(
                              widget.item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: LcbType.heading,
                                fontWeight: FontWeight.w700,
                                color: LcbColors.dialogTitle,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFD9D9DE),
                              borderRadius: BorderRadius.circular(LcbRadius.panel),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ClickGestureDetector(
                                  key: shortDramaFollowPlayKey,
                                  onTap: () {
                                    Navigator.of(context).pop();
                                    widget.onPlay?.call();
                                  },
                                  child: Container(
                                    width: 20,
                                    height: 20,
                                    decoration: BoxDecoration(
                                      color: LcbColors.sysOrange,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.play_arrow,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                ClickGestureDetector(
                                  key: shortDramaFollowSwitchKey,
                                  onTap: () => showFollowPlatformDialog(
                                    context,
                                    item: widget.item,
                                    store: widget.store,
                                  ),
                                  child: Icon(
                                    Icons.swap_horiz,
                                    size: 16,
                                    color: LcbColors.dialogQuiet,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // ignore: prefer_const_constructors
                          SizedBox(width: 8),
                          Text(
                            '播放资源',
                            style: TextStyle(
                              fontSize: LcbType.bodyLarge,
                              color: LcbColors.quietLabel,
                            ),
                          ),
                        ],
                      ),
                      // ignore: prefer_const_constructors
                      SizedBox(height: 8),
                      Text(
                        '从原资源跟踪季数与集数；开通云预约后也会查询短剧之家目录。',
                        style: TextStyle(
                          fontSize: LcbType.body,
                          height: 1.35,
                          color: LcbColors.dialogQuiet,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                IconButton(
                  key: shortDramaFollowPrevMonthKey,
                  onPressed: () => _shiftMonth(-1),
                  icon: const Icon(Icons.chevron_left, size: 20),
                  color: LcbColors.quietLabel,
                ),
                Expanded(
                  child: Text(
                    '${_month.year}年${_month.month}月',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: LcbType.section,
                      fontWeight: FontWeight.w700,
                      color: LcbColors.dialogTitle,
                    ),
                  ),
                ),
                IconButton(
                  key: shortDramaFollowNextMonthKey,
                  onPressed: () => _shiftMonth(1),
                  icon: const Icon(Icons.chevron_right, size: 20),
                  color: LcbColors.quietLabel,
                ),
              ],
            ),
            Row(
              children: [
                for (final label in ['周日', '周一', '周二', '周三', '周四', '周五', '周六'])
                  Expanded(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: LcbType.labelSmall,
                        color: LcbColors.quietLabel,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1,
              children: cells,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      key: shortDramaFollowJoinKey,
                      onPressed: _busy ? null : _toggleJoin,
                      icon: const Icon(Icons.add, size: 16),
                      label: Text(_followed ? '已加入追更' : '加入追更'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFD7D7D8),
                        foregroundColor: LcbColors.dialogTitle,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: LcbRadius.pill(48),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 48,
                  height: 48,
                  child: ClickGestureDetector(
                    key: shortDramaFollowCloseKey,
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      // ignore: prefer_const_constructors
                      decoration: BoxDecoration(
                        // ignore: prefer_const_constructors
                        color: Color(0xFFD7D7D8),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.close,
                        size: 18,
                        color: LcbColors.dialogQuiet,
                      ),
                    ),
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
