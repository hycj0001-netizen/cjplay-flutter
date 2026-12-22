import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../services/player/gesture_position.dart';
import 'remote_focusable.dart';

/// 竖向拖动：`left` 是按下时落在画面左半边，`center` 是落在画面中央换集区，
/// `dy` 为本次移动的纵向位移。
typedef PictureVerticalDrag = ({bool left, bool center, double dy});

/// 播放画面上的整屏手势层：点按切控制条、双击还原小窗、滚轮调音量、
/// 长按临时倍速。
///
/// 单独成组件是为了让这些交互能脱离 media_kit（测试环境没有 libmpv）
/// 用真实的 Flutter 手势竞技场验证。对外只发成对的「长按开始 / 结束」：
/// 短按时框架也会走 onLongPressCancel，这里吞掉它，调用方不必区分。
class PictureGestureArea extends StatefulWidget {
  const PictureGestureArea({
    super.key,
    required this.onTap,
    required this.onScroll,
    required this.onLongPressStart,
    required this.onLongPressEnd,
    this.onVerticalDrag,
    this.onTwoFingerVerticalDrag,
    this.onEpisodeDragEnd,
    this.onDoubleTap,
    this.desktop = false,
    this.onPanStart,
  });

  final VoidCallback onTap;
  final ValueChanged<double> onScroll;
  final VoidCallback onLongPressStart;
  final VoidCallback onLongPressEnd;
  final ValueChanged<PictureVerticalDrag>? onVerticalDrag;

  /// 双指竖向拖动。`dy` 为两指焦点本次移动的纵向位移：负=上滑（下一集）。
  /// 只有两指同时按下才会回报，单指的 scale 事件一律吞掉。
  final ValueChanged<double>? onTwoFingerVerticalDrag;

  /// 一次换集手势抬起（单指或双指）时回调，让播放页清掉「本次已换集」闩锁。
  final VoidCallback? onEpisodeDragEnd;
  final VoidCallback? onDoubleTap;

  /// 桌面端（无边框窗口）画面拖拽是「移动窗口」，不是移动端那套调参手势：
  /// 关掉纵向拖和长按倍速，改走 [onPanStart]。滚轮调音量两端都保留。
  final bool desktop;
  final VoidCallback? onPanStart;

  @override
  State<PictureGestureArea> createState() => _PictureGestureAreaState();
}

class _PictureGestureAreaState extends State<PictureGestureArea> {
  bool _longPressed = false;
  bool? _dragLeft;
  bool? _dragCenter;

  /// 当前按下的指针及其最近一次 Y（局部坐标）。双指换集完全走 Listener
  /// 的原生指针事件自己算位移，不占 GestureDetector 的 scale recognizer
  /// ——同一个 GestureDetector 上 vertical drag 会抢赢竞技场，scale 收不到。
  final Map<int, double> _pointerY = <int, double>{};
  bool _twoFingerDragging = false;

  /// 本次连续指针手势里是否出现过两指：一旦出现，直到所有手指抬起前都
  /// 屏蔽单指拖动通道，避免双指滑动中一根手指先抬起后误调音量/亮度。
  bool _multiTouch = false;

  /// 每次手势只通知一次 onEpisodeDragEnd（最后抬手与 dragEnd 先后不定）。
  bool _episodeEndNotified = false;

  /// 手势跨过中线也不要中途换目标：按下时哪半边就一直管哪半边。
  bool _isLeft(double localX) => localX < (context.size?.width ?? 1) / 2;

  /// 中央换集区与 gesture_position.dart 共用同一份比例定义。
  bool _isCenter(double localX) =>
      inEpisodeCenterZone(localX, context.size?.width ?? 1);

  void _onPointerDown(PointerDownEvent e) {
    if (_pointerY.isEmpty) {
      _multiTouch = false;
      _episodeEndNotified = false;
    }
    _pointerY[e.pointer] = e.localPosition.dy;
    if (_pointerY.length >= 2) _multiTouch = true;
  }

  void _onPointerMove(PointerMoveEvent e) {
    final previous = _pointerY[e.pointer];
    if (previous == null) return;
    final now = e.localPosition.dy;
    _pointerY[e.pointer] = now;
    // 只有恰好两指按下才算双指换集；每根手指的位移单独算再取平均，
    // 这样无论哪根先动、动多动少，焦点位移都稳定。
    if (_pointerY.length != 2) return;
    _multiTouch = true;
    _twoFingerDragging = true;
    final dy = now - previous;
    if (dy != 0) widget.onTwoFingerVerticalDrag?.call(dy / 2);
  }

  void _notifyEpisodeDragEndOnce() {
    if (_episodeEndNotified) return;
    _episodeEndNotified = true;
    widget.onEpisodeDragEnd?.call();
  }

  void _removePointer(int pointer) {
    _pointerY.remove(pointer);
    if (_pointerY.isNotEmpty) return;
    // 所有手指抬起才算本次手势结束：双指过程中先抬起一根手指时保持
    // 多指屏蔽，剩余手指继续拖动也不会落进单指音量/亮度通道。
    final wasTwoFinger = _twoFingerDragging;
    _twoFingerDragging = false;
    _multiTouch = false;
    if (wasTwoFinger) _notifyEpisodeDragEndOnce();
  }

  void _onPointerUp(PointerUpEvent e) => _removePointer(e.pointer);
  void _onPointerCancel(PointerCancelEvent e) => _removePointer(e.pointer);

  void _startDrag(DragStartDetails details) {
    _dragLeft = _isLeft(details.localPosition.dx);
    _dragCenter = _isCenter(details.localPosition.dx);
  }

  void _updateDrag(DragUpdateDetails details) {
    // 本次手势出现过两指就吞掉单指通道，直到所有手指抬起；避免双指滑动
    // 中途先抬起一根手指后，剩余手指误调音量/亮度。
    if (_multiTouch) return;
    final left = _dragLeft ?? _isLeft(details.localPosition.dx);
    final center = _dragCenter ?? _isCenter(details.localPosition.dx);
    widget.onVerticalDrag?.call(
      (left: left, center: center, dy: details.delta.dy),
    );
  }

  void _endDrag() {
    _dragLeft = null;
    _dragCenter = null;
  }

  void _start() {
    _longPressed = true;
    widget.onLongPressStart();
  }

  void _end() {
    if (!_longPressed) return;
    _longPressed = false;
    widget.onLongPressEnd();
  }

  @override
  Widget build(BuildContext context) {
    // 桌面端把画面当成窗口的拖动把手：纵向调参和长按倍速必须整个关掉，
    // 否则同一次按压会在手势竞技场里既触发 startDragging 又改音量/倍速。
    // 滚轮（onPointerSignal）不属于拖拽，两端都留给调音量。
    final mobileGestures = !widget.desktop;
    final vertical = mobileGestures && widget.onVerticalDrag != null;
    final twoFinger = mobileGestures && widget.onTwoFingerVerticalDrag != null;
    void endDragEpisode() {
      _endDrag();
      // 双指手势由 _removePointer 在最后一根手指抬起时统一通知；单指手势
      // 没有双指屏蔽，在这里通知。两者都经 _notifyEpisodeDragEndOnce 去重。
      if (!_multiTouch && !_twoFingerDragging) _notifyEpisodeDragEndOnce();
    }

    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) widget.onScroll(event.scrollDelta.dy);
      },
      onPointerDown: twoFinger ? _onPointerDown : null,
      onPointerMove: twoFinger ? _onPointerMove : null,
      onPointerUp: twoFinger ? _onPointerUp : null,
      onPointerCancel: twoFinger ? _onPointerCancel : null,
      child: ClickGestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        // 桌面双击画面切全屏；手机端由调用方传小窗还原。
        onDoubleTap: widget.onDoubleTap,
        onLongPressStart: mobileGestures ? (_) => _start() : null,
        onLongPressEnd: mobileGestures ? (_) => _end() : null,
        onLongPressCancel: mobileGestures ? _end : null,
        onVerticalDragStart: vertical ? _startDrag : null,
        onVerticalDragUpdate: vertical ? _updateDrag : null,
        onVerticalDragEnd: vertical ? (_) => endDragEpisode() : null,
        onVerticalDragCancel: vertical ? endDragEpisode : null,
        // 桌面画面拖拽 = 移动无边框窗口；手机端不注册，交给纵向调参。
        onPanStart: widget.desktop ? (_) => widget.onPanStart?.call() : null,
      ),
    );
  }
}
