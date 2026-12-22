import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/app_info.dart';
import '../../core/platform_info.dart';
import '../../core/theme.dart';

/// `window_manager` has implementations only on desktop (Windows/macOS/Linux);
/// on Android/iOS/Web it throws MissingPluginException. Delegate to the shared
/// capability whitelist so the shell and the player judge the same platform
/// identically, instead of the old `!Platform.isAndroid` which treated iOS/Web
/// as desktop. Kept as a top-level function for widget-test injection.
bool shellWindowingOnDesktop() => detectLcbPlatform().windowManagement;

/// The single 60px strip at the top of the window.
///
/// In the original the brand mark, the page title and the window buttons all
/// sit on one row, and the hairline under it starts where the sidebar ends.
/// Splitting this into a separate title bar plus a page bar pushed every page
/// down by 34px, so the two are composed here instead.
class ShellHeader extends StatefulWidget {
  const ShellHeader({super.key, required this.content, this.compact = false});

  /// Page-specific controls: back button, title, filters, search.
  final Widget content;

  /// Phone layout: no brand block, no frameless-window buttons or drag area.
  final bool compact;

  @override
  State<ShellHeader> createState() => _ShellHeaderState();
}

class _ShellHeaderState extends State<ShellHeader> with WindowListener {
  bool _maximized = false;

  bool get _desktop => !widget.compact && shellWindowingOnDesktop();

  @override
  void initState() {
    super.initState();
    if (!_desktop) return;
    try {
      windowManager.addListener(this);
      _syncMaximized();
    } catch (_) {
      // Widget tests run without a native window; chrome is inert there.
    }
  }

  @override
  void dispose() {
    if (_desktop) {
      try {
        windowManager.removeListener(this);
      } catch (_) {}
    }
    super.dispose();
  }

  Future<void> _syncMaximized() async {
    try {
      final m = await windowManager.isMaximized();
      if (mounted) setState(() => _maximized = m);
    } catch (_) {}
  }

  @override
  void onWindowMaximize() => setState(() => _maximized = true);

  @override
  void onWindowUnmaximize() => setState(() => _maximized = false);

  void _toggleMaximize() {
    if (!_desktop) return;
    if (_maximized) {
      windowManager.unmaximize();
    } else {
      windowManager.maximize();
    }
  }

  @override
  Widget build(BuildContext context) {
    final desktop = _desktop;
    return SizedBox(
      height: LcbMetrics.headerHeight,
      child: Row(
        // 手机搜索态等内容不足 60 高时，背景盒仍应铺满整条顶栏并让分割线贴底。
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (desktop)
            _DragArea(
              onDoubleTap: _toggleMaximize,
              child: Container(
                width: LcbMetrics.sidebarWidth,
                padding: const EdgeInsets.only(left: 24),
                alignment: Alignment.centerLeft,
                color: LcbColors.page,
                child: Text(
                  LcbAppInfo.name,
                  style: TextStyle(
                    fontFamily: LcbText.body,
                    fontSize: LcbType.subtitle,
                    fontWeight: FontWeight.w700,
                    color: LcbColors.text,
                  ),
                ),
              ),
            ),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: LcbColors.surface,
                border: Border(
                  bottom: BorderSide(color: LcbColors.topBarBorder),
                ),
              ),
              child: Row(
                children: [
                  Expanded(child: widget.content),
                  if (desktop) ...[
                    _WinButton(
                      icon: Icons.remove,
                      onTap: () => windowManager.minimize(),
                    ),
                    _WinButton(
                      icon: _maximized ? Icons.filter_none : Icons.crop_square,
                      iconSize: 13,
                      onTap: _toggleMaximize,
                    ),
                    _WinButton(
                      icon: Icons.close,
                      danger: true,
                      onTap: () => windowManager.close(),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Drag handle for the frameless window; double-click toggles maximise.
class _DragArea extends StatelessWidget {
  const _DragArea({required this.child, required this.onDoubleTap});

  final Widget child;
  final VoidCallback onDoubleTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: shellWindowingOnDesktop() ? (_) => windowManager.startDragging() : null,
      onDoubleTap: shellWindowingOnDesktop() ? onDoubleTap : null,
      child: child,
    );
  }
}

/// A stretch of the header that only drags the window.
class HeaderDragGap extends StatelessWidget {
  const HeaderDragGap({super.key});

  @override
  Widget build(BuildContext context) {
    final desktop = shellWindowingOnDesktop();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: desktop ? (_) => windowManager.startDragging() : null,
      onDoubleTap: desktop
          ? () => windowManager.isMaximized().then((v) {
                if (v) {
                  windowManager.unmaximize();
                } else {
                  windowManager.maximize();
                }
              })
          : null,
      child: const SizedBox(height: LcbMetrics.headerHeight),
    );
  }
}

class _WinButton extends StatefulWidget {
  const _WinButton({
    required this.icon,
    required this.onTap,
    this.danger = false,
    this.iconSize = 15,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool danger;
  final double iconSize;

  @override
  State<_WinButton> createState() => _WinButtonState();
}

class _WinButtonState extends State<_WinButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    if (_hover) {
      bg = widget.danger ? const Color(0xFFE81123) : LcbColors.hoverFill;
      fg = widget.danger ? Colors.white : LcbColors.text;
    } else {
      bg = Colors.transparent;
      fg = LcbColors.textSecondary;
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          width: 46,
          height: LcbMetrics.headerHeight,
          color: bg,
          child: Icon(widget.icon, size: widget.iconSize, color: fg),
        ),
      ),
    );
  }
}
