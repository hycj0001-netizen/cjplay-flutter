import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/theme.dart';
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

/// 安卓原版 Arcane mod 手机底栏固定入口：首页 / 我的 / 缓存 / 设置。
/// 右侧另有一个独立搜索圆钮（[onSearch]）。手机底栏不再跟随桌面侧栏的
/// 导航栏排序/显隐；桌面侧栏继续使用 [resolvedNavGroups]。
const List<(IconData, String, LcbPage)> arcanePhoneNavItems = [
  (CupertinoIcons.home, '首页', LcbPage.home),
  (CupertinoIcons.heart, '我的', LcbPage.mine),
  (CupertinoIcons.tray_arrow_down, '缓存', LcbPage.cache),
  (CupertinoIcons.gear, '设置', LcbPage.settings),
];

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
    this.onSearch,
    this.searchSelected = false,
  });

  final LcbPage current;
  final ValueChanged<LcbPage> onSelect;
  final List<int>? order;
  final Map<String, Object?>? enabled;

  /// Arcane mod 手机底栏最右侧的独立圆形搜索钮；为 null 时不渲染。
  final VoidCallback? onSearch;

  /// 搜索页已打开时圆钮高亮（动作与头部搜索入口一致）。
  final bool searchSelected;

  @override
  Widget build(BuildContext context) {
    // 对齐安卓原版：手机底栏固定四个入口，不受侧栏导航排序/显隐影响。
    const items = arcanePhoneNavItems;
    return ValueListenableBuilder<int>(
      valueListenable: UiLocale.revision,
      builder: (context, _, __) {
        final dark = LcbColors.isDark;
        final bottomInset = MediaQuery.paddingOf(context).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(14, 4, 14, 10 + bottomInset),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: _GlassPill(
                  key: const ValueKey('shell-bottom-nav'),
                  dark: dark,
                  child: Row(
                    children: [
                      for (final (icon, label, page) in items)
                        Expanded(
                          child: _ArcaneNavItem(
                            caretPage: page,
                            icon: icon,
                            label: UiLocale.tr(label),
                            selected: page == current,
                            dark: dark,
                            onTap: () => onSelect(page),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (onSearch != null) ...[
                const SizedBox(width: 12),
                _SearchBubble(
                  dark: dark,
                  selected: searchSelected,
                  onTap: onSearch!,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// 半透明磨砂胶囊底：对应 Arcane mod 手机底栏的玻璃胶囊（白底/深色底自适应）。
class _GlassPill extends StatelessWidget {
  const _GlassPill({super.key, required this.dark, required this.child});

  final bool dark;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(32);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: dark ? const Color(0x66000000) : const Color(0x2632465E),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            height: 64,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: dark
                    ? const Color(0x33FFFFFF)
                    : const Color(0xD9FFFFFF),
                width: 1,
              ),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: dark
                    ? const [Color(0xE6262B36), Color(0xD9181C25)]
                    : const [Color(0xF7FFFFFF), Color(0xE8EDF2FA)],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _ArcaneNavItem extends StatelessWidget {
  const _ArcaneNavItem({
    required this.caretPage,
    required this.icon,
    required this.label,
    required this.selected,
    required this.dark,
    required this.onTap,
  });

  final LcbPage caretPage;
  final IconData icon;
  final String label;
  final bool selected;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final activeColor = dark ? const Color(0xFFF1F5FB) : const Color(0xFF23364D);
    final idleColor = dark ? const Color(0xB8C9D2E0) : const Color(0xFF667586);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('shell-nav-item-${caretPage.name}'),
          borderRadius: BorderRadius.circular(28),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
            child: AnimatedContainer(
              key: selected
                  ? ValueKey('shell-nav-selected-${caretPage.name}')
                  : null,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(27),
                color: selected
                    ? (dark
                        ? const Color(0x2EFFFFFF)
                        : const Color(0xB8E2E9F2))
                    : Colors.transparent,
                border: selected
                    ? Border.all(
                        color: dark
                            ? const Color(0x3DFFFFFF)
                            : const Color(0xD9FFFFFF),
                        width: 1,
                      )
                    : null,
              ),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 22,
                      color: selected ? activeColor : idleColor,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.15,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? activeColor : idleColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Arcane mod 手机端的圆形搜索钮：与胶囊底栏并排、独立阴影与圆形高光。
class _SearchBubble extends StatelessWidget {
  const _SearchBubble({
    required this.dark,
    required this.selected,
    required this.onTap,
  });

  final bool dark;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final iconColor = dark ? const Color(0xFFF1F5FB) : const Color(0xFF23364D);
    return Semantics(
      button: true,
      label: '搜索',
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: dark ? const Color(0x66000000) : const Color(0x2632465E),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipOval(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? (dark ? const Color(0x99FFFFFF) : const Color(0xFFFFFFFF))
                      : (dark
                            ? const Color(0x33FFFFFF)
                            : const Color(0xD9FFFFFF)),
                  width: selected ? 1.5 : 1,
                ),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: dark
                      ? const [Color(0xE62A2F3A), Color(0xD9171B24)]
                      : const [Color(0xF7FFFFFF), Color(0xE8EDF2FA)],
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const ValueKey('shell-search-fab'),
                  customBorder: const CircleBorder(),
                  onTap: onTap,
                  child: Icon(Icons.search, size: 26, color: iconColor),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
