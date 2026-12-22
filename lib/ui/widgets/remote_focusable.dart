/// 让任意 GestureDetector 风格的可点控件进入焦点树。
///
/// 与 [RemoteNavFocus] 的分工：侧栏那 5 项保留显式的线性顺序（旧行为、旧测试
/// 都依赖它，shell 顶层的绑定只服务这 5 项）；顶栏按钮和内容卡片自己处理方向键，
/// 手动触发 DirectionalFocusIntent 在同一行/列或网格内按几何移动。
///
/// 为什么要手动触发：让方向键一味冒泡到 WidgetsApp 时，侧栏（竖排、屏幕左侧）
/// 按右键找不到同一行的目标，焦点会落到无回调的兜底节点——TV 上表现为紫框突然
/// 消失、确认键也没反应。这里消费掉方向键并就地触发遍历，焦点即使到不了另一个
/// 区域，也至少留在能操作的行/列里，不会被 shell 的全局绑定弹回侧栏。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey, SystemMouseCursors;

import '../../services/player/focus_navigation.dart' show isActivateKey;
import 'focus_ring.dart' show showFocusRing;

/// 已挂载的可聚焦控件登记表。
///
/// 侧栏与顶栏不在同一行，Flutter 的方向遍历按几何找不到跨区域的落点，所以
/// 侧栏按右键需要一个明确的「进入内容区」入口。登记表按挂载顺序保存节点，
/// 顶栏先于内容区构建，因此 focusFirst() 落在顶栏第一个按钮上。
class RemoteFocusRegistry {
  static final Set<FocusNode> nodes = <FocusNode>{};
  static final List<FocusNode> sidebar = <FocusNode>[];

  /// 弹窗打开时侧栏仍在 widget 树里，但被遮罩盖住。此时按左/上不能把焦点
  /// 弹到弹窗背后的侧栏，否则用户会看到"焦点消失"。
  static int dialogDepth = 0;

  static void registerSidebar(Iterable<FocusNode> values) {
    sidebar
      ..clear()
      ..addAll(values);
  }

  static void unregisterSidebar() => sidebar.clear();

  static void focusFirst() {
    for (final node in nodes) {
      if (node.parent != null) {
        node.requestFocus();
        return;
      }
    }
  }

  /// 由 shell 提供：回到离开侧栏时所在的那一项，而不是永远回首页。
  /// 缺失时退回注册表里的第一个节点（独立 widget / 测试场景）。
  static VoidCallback? focusSidebarCallback;

  /// 内容区/顶栏按左或上时，若同一行/列已经没有更近的节点，回到侧栏。
  static void focusSidebar() {
    if (dialogDepth > 0) return;
    final callback = focusSidebarCallback;
    if (callback != null) {
      callback();
      return;
    }
    for (final node in sidebar) {
      if (node.parent != null) {
        node.requestFocus();
        return;
      }
    }
  }
}

class RemoteFocusable extends StatefulWidget {
  const RemoteFocusable({
    super.key,
    required this.child,
    this.onTap,
    this.autofocus = false,
    this.focusNode,
    this.borderRadius = 8,
    this.debugLabel,
    this.showRing,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool autofocus;
  final FocusNode? focusNode;
  final double borderRadius;
  final String? debugLabel;

  /// Overrides the platform ring policy; null uses [showFocusRing].
  final bool? showRing;

  @override
  State<RemoteFocusable> createState() => _RemoteFocusableState();
}

class _RemoteFocusableState extends State<RemoteFocusable> {
  FocusNode? _owned;

  FocusNode get node => widget.focusNode ?? (_owned ??= FocusNode());

  @override
  void initState() {
    super.initState();
    RemoteFocusRegistry.nodes.add(node);
  }

  @override
  void dispose() {
    RemoteFocusRegistry.nodes.remove(node);
    _owned?.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(BuildContext context, FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    // Ctrl/Alt/Meta 组合键属于全局快捷键（例如 Ctrl+K 搜索），不能在这里被
    // 当成"确认"消费掉。
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed) {
      return KeyEventResult.ignored;
    }

    final direction = _directionFor(event.logicalKey);
    if (direction != null) {
      // 就地触发一次方向遍历：找到同一行/列或网格里的最近节点就交棒。
      final before = FocusManager.instance.primaryFocus;
      final intent = DirectionalFocusIntent(direction);
      final action = Actions.maybeFind<DirectionalFocusIntent>(
        context,
        intent: intent,
      );
      if (action != null && action.isActionEnabled) {
        Actions.invoke(context, intent);
      }
      // 同区域已经没有落点时，左/上给一个明确出口回到侧栏。弹窗打开时
      // 由 RemoteDialogScope 抑制，免得焦点跳到遮罩背后。
      if (FocusManager.instance.primaryFocus == before &&
          (direction == TraversalDirection.left ||
              direction == TraversalDirection.up)) {
        RemoteFocusRegistry.focusSidebar();
      }
      return KeyEventResult.handled;
    }

    final onTap = widget.onTap;
    if (onTap != null && isActivateKey(event.logicalKey)) {
      onTap();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  TraversalDirection? _directionFor(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.arrowUp) return TraversalDirection.up;
    if (key == LogicalKeyboardKey.arrowDown) return TraversalDirection.down;
    if (key == LogicalKeyboardKey.arrowLeft) return TraversalDirection.left;
    if (key == LogicalKeyboardKey.arrowRight) return TraversalDirection.right;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: node,
      autofocus: widget.autofocus,
      debugLabel: widget.debugLabel,
      onKeyEvent: (node, event) => _onKey(context, node, event),
      child: Builder(
        builder: (context) {
          final focused = Focus.of(context).hasFocus;
          // 手机窄屏是触屏交互，点一下就留个紫框只会被当成视觉回归；焦点
          // 功能本身照常工作，只是不画框。TV/桌面是侧栏布局（>=600），
          // 那里才需要看得见焦点落在哪。
          final wide = MediaQuery.sizeOf(context).width >= 600;
          return Container(
            decoration: focused && wide && showFocusRing(widget.showRing)
                ? BoxDecoration(
                    border: Border.all(
                      color: const Color(0xFF5B4BDB),
                      width: 2,
                    ),
                    borderRadius: BorderRadius.circular(widget.borderRadius),
                  )
                : null,
            child: widget.child,
          );
        },
      ),
    );
  }
}

/// 裸 [GestureDetector] 的直接替身：参数完全一致，额外给可点区域补手型光标。
///
/// 弹框关闭钮、确认按钮、评论/搜索历史胶囊、设置行等大量点击区域原本用裸
/// GestureDetector，鼠标移上去没有 click 光标。逐处补 MouseRegion 容易漏，
/// 这里做成一个 drop-in 替身，统一在共用层补齐。
class ClickGestureDetector extends GestureDetector {
  ClickGestureDetector({
    super.key,
    super.child,
    super.onTapDown,
    super.onTapUp,
    super.onTap,
    super.onTapMove,
    super.onTapCancel,
    super.onSecondaryTap,
    super.onSecondaryTapDown,
    super.onSecondaryTapUp,
    super.onSecondaryTapCancel,
    super.onTertiaryTapDown,
    super.onTertiaryTapUp,
    super.onTertiaryTapCancel,
    super.onDoubleTapDown,
    super.onDoubleTap,
    super.onDoubleTapCancel,
    super.onLongPressDown,
    super.onLongPressCancel,
    super.onLongPress,
    super.onLongPressStart,
    super.onLongPressMoveUpdate,
    super.onLongPressUp,
    super.onLongPressEnd,
    super.onSecondaryLongPressDown,
    super.onSecondaryLongPressCancel,
    super.onSecondaryLongPress,
    super.onSecondaryLongPressStart,
    super.onSecondaryLongPressMoveUpdate,
    super.onSecondaryLongPressUp,
    super.onSecondaryLongPressEnd,
    super.onTertiaryLongPressDown,
    super.onTertiaryLongPressCancel,
    super.onTertiaryLongPress,
    super.onTertiaryLongPressStart,
    super.onTertiaryLongPressMoveUpdate,
    super.onTertiaryLongPressUp,
    super.onTertiaryLongPressEnd,
    super.onVerticalDragDown,
    super.onVerticalDragStart,
    super.onVerticalDragUpdate,
    super.onVerticalDragEnd,
    super.onVerticalDragCancel,
    super.onHorizontalDragDown,
    super.onHorizontalDragStart,
    super.onHorizontalDragUpdate,
    super.onHorizontalDragEnd,
    super.onHorizontalDragCancel,
    super.onForcePressStart,
    super.onForcePressPeak,
    super.onForcePressUpdate,
    super.onForcePressEnd,
    super.onPanDown,
    super.onPanStart,
    super.onPanUpdate,
    super.onPanEnd,
    super.onPanCancel,
    super.onScaleStart,
    super.onScaleUpdate,
    super.onScaleEnd,
    super.behavior,
    super.excludeFromSemantics,
    super.dragStartBehavior,
    super.trackpadScrollCausesScale,
    super.trackpadScrollToScaleFactor,
    super.supportedDevices,
  });

  @override
  Widget build(BuildContext context) {
    final gesture = super.build(context);
    final clickable = onTap != null ||
        onTapDown != null ||
        onSecondaryTap != null ||
        onLongPress != null ||
        onDoubleTap != null;
    if (!clickable) return gesture;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      // 让光标铺满整行/整个按钮，包括 Row 的空白区；不拦截下层手势。
      hitTestBehavior: HitTestBehavior.translucent,
      child: gesture,
    );
  }
}

/// 顶栏那些 `MouseRegion > GestureDetector > Container` 小按钮的直接替身。
/// 把 `GestureDetector(` 换成 `RemoteGestureDetector(` 即可进入焦点树，
/// 不用把每个类的 build 重新缩进一遍。
class RemoteGestureDetector extends StatelessWidget {
  const RemoteGestureDetector({
    super.key,
    required this.child,
    this.onTap,
    this.onTapDown,
    this.onSecondaryTap,
    this.onLongPress,
    this.behavior,
    this.debugLabel,
    this.borderRadius = 8,
  });

  final Widget child;
  final VoidCallback? onTap;
  final GestureTapDownCallback? onTapDown;
  final GestureTapCallback? onSecondaryTap;
  final VoidCallback? onLongPress;
  final HitTestBehavior? behavior;
  final String? debugLabel;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final gesture = GestureDetector(
      onTap: onTap,
      onTapDown: onTapDown,
      onSecondaryTap: onSecondaryTap,
      onLongPress: onLongPress,
      behavior: behavior,
      child: child,
    );
    // 所有可点行共用这里的鼠标手型：切换资源/平台弹框、设置行、卡片等
    // 走的都是 RemoteGestureDetector，逐个弹框补 MouseRegion 既容易漏也会
    // 和外层用于 hover 底色的 MouseRegion 叠在一起。translucent 让光标覆盖
    // 整行（包括 Row 的空白区），同时不拦截下面 GestureDetector 的手势。
    final clickable = onTap != null ||
        onTapDown != null ||
        onSecondaryTap != null ||
        onLongPress != null;
    return RemoteFocusable(
      onTap: onTap,
      debugLabel: debugLabel,
      borderRadius: borderRadius,
      child: clickable
          ? MouseRegion(
              cursor: SystemMouseCursors.click,
              hitTestBehavior: HitTestBehavior.translucent,
              child: gesture,
            )
          : gesture,
    );
  }
}
