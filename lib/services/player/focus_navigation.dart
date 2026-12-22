/// 遥控器/键盘方向键的焦点导航策略。
///
/// 平台无关、无 Widget 依赖：只管「当前第几项 + 上下左右怎么走 + 确认打谁」。
/// 这样方向键行为能在不启动 Shell / mpv / store 的情况下单测，TV 与桌面共用
/// 同一套逻辑（TV 遥控器发的是同一个 LogicalKeyboardKey）。
///
/// 为什么不用 Flutter 默认的 FocusTraversalPolicy：shell 里的导航项是
/// GestureDetector，不进焦点树；而且默认 traversal 的走位依赖 widget 几何，
/// 在侧栏（竖排）与底栏（横排）上方向不一致，也测不稳。显式策略让上下左右
/// 在一条线性序列上移动，语义确定、可反证。
library;

import 'package:flutter/services.dart' show LogicalKeyboardKey;

/// 一个方向键动作。
enum FocusMove { previous, next }

/// 把物理按键翻译成焦点移动；确认键单独处理（见 [isActivateKey]）。
///
/// 左右也映射到相邻项：线性导航序列里，底栏是横排、侧栏是竖排，两个方向都
/// 走同一条序列，遥控器上不管先按左右还是上下都能遍历到全部入口。
FocusMove? focusMoveFor(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.arrowUp ||
      key == LogicalKeyboardKey.arrowLeft) {
    return FocusMove.previous;
  }
  if (key == LogicalKeyboardKey.arrowDown ||
      key == LogicalKeyboardKey.arrowRight) {
    return FocusMove.next;
  }
  return null;
}

/// 电视遥控器的确认键：中间键发 select，部分遥控器发 enter/space。
bool isActivateKey(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.select ||
    key == LogicalKeyboardKey.enter ||
    key == LogicalKeyboardKey.space ||
    key == LogicalKeyboardKey.keyK; // 与 Ctrl+K 同一物理键，无修饰时当确认

/// 焦点在一组导航项之间移动的状态机。不持有 FocusNode，UI 层收到 [onChanged]
/// 后把焦点交给对应节点即可，便于注入与测试。
class FocusNavigation {
  FocusNavigation({required this.length, int initial = 0, this.wrap = false})
    : assert(length > 0, '导航项不能为空'),
      assert(initial >= 0 && initial < length, '初始索引越界'),
      _index = initial;

  final int length;
  final bool wrap;
  int _index;

  int get index => _index;

  /// 移动焦点，返回新索引。默认在两端停住（不回绕），避免遥控器按过头时
  /// 从「设置」突然跳回「首页」这种迷惑行为；需要环形时可设 [wrap]。
  int move(FocusMove direction) {
    final delta = direction == FocusMove.next ? 1 : -1;
    var next = _index + delta;
    if (wrap) {
      next = (next + length) % length;
    } else if (next < 0 || next >= length) {
      return _index;
    }
    _index = next;
    return _index;
  }

  /// 把外部点击的索引同步进来，使方向键从当前选中项继续，而不是总从第 0 项起。
  void select(int value) {
    if (value >= 0 && value < length) _index = value;
  }
}
