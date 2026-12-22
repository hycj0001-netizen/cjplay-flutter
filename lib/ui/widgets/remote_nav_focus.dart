/// 把方向键/确认键接到一组线性导航项上的 widget 胶水层。
///
/// 策略在 [FocusNavigation]（纯 Dart，单测覆盖），这里只负责三件事：
/// 1. 给每个导航项建一个 [FocusNode] 并用 [Focus] 包起来 —— shell 的导航项
///    原来是 GestureDetector，不进焦点树，遥控器方向键没有任何可移动目标；
/// 2. 把方向键/确认键翻译成移动 + [FocusNode.requestFocus] + 激活回调；
/// 3. 画一个可见的焦点框，让电视上能看出焦点落在哪一项。
///
/// 不依赖 Shell / store / mpv：测试可以单独 pump 这个 widget，发真实按键，
/// 断言焦点移动和激活 —— 修复前的裸 GestureDetector 结构会真实失败。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, LogicalKeyboardKey;

import '../../services/player/focus_navigation.dart';
import '../../core/theme.dart';
import 'focus_ring.dart' show showFocusRing;

class RemoteNavFocus {
  RemoteNavFocus({required this.length, required this.onActivate})
    : _nav = FocusNavigation(length: length),
      nodes = [
        for (var i = 0; i < length; i++) FocusNode(debugLabel: 'LcbNavItem$i'),
      ];

  final int length;
  final ValueChanged<int> onActivate;
  final FocusNavigation _nav;
  final List<FocusNode> nodes;

  int get index => _nav.index;

  /// CallbackShortcuts 绑定表：只保留上下左右移动。
  ///
  /// 确认键不放在这里：CallbackShortcuts 挂在整棵 shell 之上，会把输入框里
  /// 的回车/空格/k 也当成「激活当前导航项」，于是搜索框里一按回车就切回首页。
  /// 导航项自己的 [wrap] 已经用 onKeyEvent 处理确认键，焦点不在导航项时不该
  /// 由全局快捷键代按。
  Map<ShortcutActivator, VoidCallback> get bindings => {
    const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
        _move(FocusMove.previous),
    const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
        _move(FocusMove.previous),
    const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
        _move(FocusMove.next),
    const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
        _move(FocusMove.next),
  };

  void _move(FocusMove direction) {
    final next = _nav.move(direction);
    nodes[next].requestFocus();
  }

  /// 外部点击/选中某项时同步内部索引，使方向键从那项继续，而不总从第 0 项起。
  void select(int value) {
    _nav.select(value);
  }

  /// 把物理焦点交给指定项，并同步内部索引。
  ///
  /// 点侧栏切页时必须调用：否则 [select] 只改了键盘起点，物理焦点还留在旧项，
  /// 旧项继续画焦点框（首页紫框 + 资源紫底两个高亮同时出现）。
  void focusIndex(int index) {
    if (index < 0 || index >= nodes.length) return;
    _nav.select(index);
    final node = nodes[index];
    // 手机底栏节点不挂树（context 为 null），交给 Material NavigationBar。
    if (node.context != null) node.requestFocus();
  }

  /// 进入页面时把焦点交给首项（电视上打开就有可见焦点）。
  void focusFirst() => focusIndex(0);

  /// 用 Focus 包住第 [index] 个导航项，画焦点框，并在获得焦点时同步索引。
  ///
  /// onKey 只处理确认键；方向键返回 ignored 冒泡给 WidgetsApp 的方向键遍历，
  /// 这样焦点才能按几何走到顶栏和网格，而不再被侧栏独占。旧调用方若自己在
  /// 外层挂了 [bindings]，方向键会先被那层消费，行为保持不变。
  Widget wrap(
    int index,
    Widget child, {
    Color? focusColor,
    bool? showRing,
  }) {
    return Focus(
      focusNode: nodes[index],
      onFocusChange: (focused) {
        if (focused) _nav.select(index);
      },
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isAltPressed ||
            HardwareKeyboard.instance.isMetaPressed) {
          return KeyEventResult.ignored;
        }
        if (isActivateKey(event.logicalKey)) {
          onActivate(index);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Builder(
        builder: (context) {
          final focused = Focus.of(context).hasFocus;
          return Container(
            decoration: focused && showFocusRing(showRing)
                ? BoxDecoration(
                    border: Border.all(
                      color: focusColor ?? const Color(0xFF5B4BDB),
                      width: 2,
                    ),
                    borderRadius: BorderRadius.circular(LcbRadius.sm),
                  )
                : null,
            child: child,
          );
        },
      ),
    );
  }

  void dispose() {
    for (final node in nodes) {
      node.dispose();
    }
  }
}
