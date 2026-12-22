import 'package:flutter/material.dart';

import '../../core/nav.dart';
import '../../models/models.dart';
import '../../services/ui_locale.dart';

/// Material 3's compact breakpoint. Below this the fixed 224px sidebar leaves
/// too little room for page content — measured on a 411dp-wide phone it caused
/// a `RIGHT OVERFLOWED BY 56 PIXELS` warning. The original solves the same
/// problem with a platform sidebar (`PlatformSidebar` / `BottomBarTabItem` in
/// its AOT snapshot); here the compact form is a bottom navigation bar.
bool shellUsesBottomNav(double width) => width < 600;

/// Flat list behind [ShellBottomNav]. Group captions belong to the desktop
/// rail only; the bottom bar keeps the same pages in the same order.
///
/// With no arguments it is the 1.1.9 default (tests and standalone callers).
/// The shell passes the live [navOrder] / [enabled] so hiding or dragging an
/// entry in 设置 → 导航栏 changes both the bottom bar and the desktop rail.
List<(IconData, String, LcbPage)> shellNavItems([
  List<int>? order,
  Map<String, Object?>? enabled,
]) =>
    resolvedNavItems(
      order ?? const [0, 2, 1, 3],
      enabled ?? const {},
    );

/// Phone-navigation strip. Kept public and free of app state so the platform
/// switch can be tested without pumping the whole Shell (which needs a store
/// and a media kit player).
class ShellBottomNav extends StatelessWidget {
  const ShellBottomNav({
    super.key,
    required this.current,
    required this.onSelect,
    this.order,
    this.enabled,
  });

  final LcbPage current;
  final ValueChanged<LcbPage> onSelect;
  final List<int>? order;
  final Map<String, Object?>? enabled;

  @override
  Widget build(BuildContext context) {
    final items = shellNavItems(order, enabled);
    final selected = items.indexWhere((item) => item.$3 == current);
    return ValueListenableBuilder<int>(
      valueListenable: UiLocale.revision,
      builder: (context, _, __) => NavigationBar(
        key: const ValueKey('shell-bottom-nav'),
        selectedIndex: selected < 0 ? 0 : selected,
        onDestinationSelected: (index) => onSelect(items[index].$3),
        destinations: [
          for (final (icon, label, _) in items)
            NavigationDestination(icon: Icon(icon), label: UiLocale.tr(label)),
        ],
      ),
    );
  }
}
