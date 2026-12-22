/// 弹窗的遥控器焦点作用域。
///
/// 两个作用：
/// 1. 弹窗打开时把焦点交给第一个可聚焦控件。Material 的 TextButton 本身就在
///    焦点树里，原生方向键遍历和 select/enter 激活都能工作，但默认打开时焦点
///    停在 route 的 FocusScope 上，TV 用户得先盲按一次方向键才知道焦点在哪。
/// 2. 抑制 [RemoteFocusRegistry.focusSidebar]：弹窗盖住了侧栏，内容区按左/上
///    不能把焦点跳到遮罩背后。
library;

import 'package:flutter/material.dart';

import 'remote_focusable.dart' show RemoteFocusRegistry;

class RemoteDialogScope extends StatefulWidget {
  const RemoteDialogScope({super.key, required this.child});

  final Widget child;

  @override
  State<RemoteDialogScope> createState() => _RemoteDialogScopeState();
}

class _RemoteDialogScopeState extends State<RemoteDialogScope> {
  @override
  void initState() {
    super.initState();
    RemoteFocusRegistry.dialogDepth++;
  }

  @override
  void dispose() {
    RemoteFocusRegistry.dialogDepth = RemoteFocusRegistry.dialogDepth > 0
        ? RemoteFocusRegistry.dialogDepth - 1
        : 0;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !context.mounted) return;
          final scope = FocusScope.of(context);
          // 已经落在弹窗内某个控件上就不抢焦点，避免覆盖弹窗自己的 autofocus。
          if (scope.focusedChild != null) return;
          final first = FocusTraversalGroup.of(context).findFirstFocus(scope);
          if (first != null && first != scope && first.context != null) {
            first.requestFocus();
          }
        });
        return widget.child;
      },
    );
  }
}

/// [showDialog] 的遥控器安全替身。只改调用点，不改动弹窗内容本身。
Future<T?> showRemoteDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useSafeArea = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  Offset? anchorPoint,
  TraversalEdgeBehavior? traversalEdgeBehavior,
}) {
  return showDialog<T>(
    context: context,
    builder: (ctx) => RemoteDialogScope(child: builder(ctx)),
    barrierDismissible: barrierDismissible,
    barrierColor: barrierColor,
    barrierLabel: barrierLabel,
    useSafeArea: useSafeArea,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    anchorPoint: anchorPoint,
    traversalEdgeBehavior: traversalEdgeBehavior,
  );
}
