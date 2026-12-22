/// 键盘翻页：给页面区域一个入口，让 PageUp/PageDown 能滚到当前那棵树里的
/// 第一个滚动容器，而不用给每个页面塞 ScrollController。
///
/// 只处理翻页键，不碰方向键 —— 方向键归侧栏/卡片的焦点导航，TV 遥控器靠它
/// 遍历。滚动条继续全部隐藏：它和鼠标滚轮一样依赖指针，解决不了「不用鼠标
/// 也看不到下面的内容」这个问题，只会占画面。
library;

import 'package:flutter/material.dart';

import 'remote_focusable.dart' show RemoteFocusRegistry;

const _pageFraction = 0.8;
const _duration = Duration(milliseconds: 180);

/// 深度优先找 [context] 下第一个挂载的滚动容器。
///
/// 页面区域里通常只有主体那一个 Scrollable；首页内联网格里的 GridView 明确
/// 关掉了自己的滚动，GridPage 自己的 CustomScrollView 也是先于卡片被遍历到，
/// 所以「第一个」就是用户正在看的那个列表。
ScrollableState? findPageScrollable(BuildContext context) {
  ScrollableState? found;
  void visit(Element element) {
    if (found != null) return;
    final state = element is StatefulElement ? element.state : null;
    if (state is ScrollableState) {
      found = state;
      return;
    }
    element.visitChildren(visit);
  }

  visit(context as Element);
  return found;
}

bool _primaryFocusInEditableText() {
  final focusContext = FocusManager.instance.primaryFocus?.context;
  if (focusContext == null) return false;
  return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// 输入框、弹窗和播放页都把翻页键让出去：输入框要自己处理 PageUp/PageDown，
/// 弹窗/播放页背后的内容不该跟着滚。
bool pageScrollAllowed({required bool blocked}) =>
    !blocked &&
    RemoteFocusRegistry.dialogDepth == 0 &&
    !_primaryFocusInEditableText();

/// 把 [context] 下的滚动容器按视口 80% 上下翻一屏。
Future<void> scrollPageBy(
  BuildContext context, {
  required bool down,
  bool blocked = false,
}) async {
  if (!pageScrollAllowed(blocked: blocked)) return;
  final state = findPageScrollable(context);
  if (state == null || !state.position.hasPixels) return;
  final position = state.position;
  if (position.maxScrollExtent <= position.minScrollExtent) return;

  final delta = position.viewportDimension * _pageFraction * (down ? 1 : -1);
  final target = (position.pixels + delta).clamp(
    position.minScrollExtent,
    position.maxScrollExtent,
  ).toDouble();
  if (target == position.pixels) return;
  await position.animateTo(target, duration: _duration, curve: Curves.easeOut);
}
