import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/script_runtime.dart' show isPyApi;
import '../../services/store.dart';
import 'source_switch_dialog.dart'
    show SourceSwitchTab, showSourceSwitchDialog;

/// 手机首页的「选择首页」面板：对齐安卓原版 Arcane mod 的站源选择底部面板。
/// 搜索、全部/HTTP/Python 分段、默认/影/4K/盘/短/漫/直 分组、两列站源网格、
/// 回到顶部/直达底部 悬浮钮、右上角站源设置（切到既有详细切换弹框）。
Future<void> showArcaneHomePicker(BuildContext context) {
  final store = StoreScope.of(context);
  final callerContext = context;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x99000000),
    builder: (sheetContext) => ArcaneHomePicker(
      store: store,
      onOpenSettings: () {
        Navigator.of(sheetContext).pop();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (callerContext.mounted) {
            unawaited(
              showSourceSwitchDialog(
                callerContext,
                initialTab: SourceSwitchTab.platform,
              ),
            );
          }
        });
      },
    ),
  );
}

/// 安卓原版首页的 7 个站源分组；默认分组显示全部。
const List<String> arcaneHomeGroups = ['默认', '影', '4K', '盘', '短', '漫', '直'];

/// 从站名里识别原版分组标签（`[4K]`、`[影]` 等）。
String arcaneHomeGroupOf(String name) {
  for (final group in ['影', '4K', '盘', '短', '漫', '直']) {
    if (name.contains('[$group]') ||
        name.contains('【$group】') ||
        name.contains('[${group.toLowerCase()}]')) {
      return group;
    }
  }
  return '默认';
}

class ArcaneHomePicker extends StatefulWidget {
  const ArcaneHomePicker({
    super.key,
    required this.store,
    required this.onOpenSettings,
  });

  final AppStore store;
  final VoidCallback onOpenSettings;

  @override
  State<ArcaneHomePicker> createState() => _ArcaneHomePickerState();
}

class _ArcaneHomePickerState extends State<ArcaneHomePicker> {
  final TextEditingController _search = TextEditingController();
  final ScrollController _scroll = ScrollController();
  String _query = '';
  int _segment = 0; // 0 全部 / 1 仅 HTTP / 2 仅 Python
  String _group = '默认';

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  static bool _isPython(SiteInfo site) {
    if (isPyApi(site.api)) return true;
    final uri = Uri.tryParse(site.api);
    return uri != null && uri.path.toLowerCase().endsWith('.py');
  }

  List<SiteInfo> get _sites => widget.store.activeSites;

  List<SiteInfo> get _visible {
    final q = _query.trim().toLowerCase();
    return _sites.where((site) {
      final python = _isPython(site);
      if (_segment == 1 && python) return false;
      if (_segment == 2 && !python) return false;
      if (_group != '默认' && arcaneHomeGroupOf(site.name) != _group) {
        return false;
      }
      if (q.isNotEmpty &&
          !site.name.toLowerCase().contains(q) &&
          !site.key.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  void _jump(bool toTop) {
    if (!_scroll.hasClients) return;
    final target = toTop ? 0.0 : _scroll.position.maxScrollExtent;
    unawaited(
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      ),
    );
  }

  Future<void> _pick(SiteInfo site) async {
    await widget.store.selectHomeSite(site.key);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final dark = LcbColors.isDark;
    final ink = dark ? const Color(0xFFF1F5FB) : const Color(0xFF1F2937);
    final quiet = dark ? const Color(0xFF9AA7BA) : const Color(0xFF6B788B);
    final sheetBg = dark
        ? const [Color(0xFF202733), Color(0xFF151B24)]
        : const [Color(0xFFFFFFFF), Color(0xFFF1F5FB)];
    final all = _sites;
    final pythonCount = all.where(_isPython).length;
    final httpCount = all.length - pythonCount;
    final visible = _visible;
    final currentKey = widget.store.homeSite?.key;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return AnimatedPadding(
      padding: EdgeInsets.only(bottom: keyboard),
      duration: const Duration(milliseconds: 160),
      child: Container(
        key: const ValueKey('arcane-home-picker'),
        height: MediaQuery.sizeOf(context).height * 0.88,
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          border: Border.all(
            color: dark ? const Color(0x33FFFFFF) : const Color(0xFFFFFFFF),
          ),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: sheetBg,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 30,
              offset: Offset(0, -8),
            ),
          ],
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: dark ? const Color(0x4DFFFFFF) : const Color(0x4D7C8798),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('arcane-picker-locate'),
                    tooltip: '定位当前站源',
                    icon: Icon(CupertinoIcons.square_grid_2x2, size: 22, color: quiet),
                    onPressed: () {
                      setState(() {
                        _query = '';
                        _search.clear();
                        _segment = 0;
                        _group = '默认';
                      });
                      final index = _visible.indexWhere(
                        (site) => site.key == currentKey,
                      );
                      if (index >= 0 && _scroll.hasClients) {
                        final row = index ~/ 2;
                        final target = (row * 62.0).clamp(
                          0.0,
                          _scroll.position.maxScrollExtent,
                        );
                        unawaited(
                          _scroll.animateTo(
                            target,
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOut,
                          ),
                        );
                      }
                    },
                  ),
                  Expanded(
                    child: Text(
                      '选择首页',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('arcane-picker-settings'),
                    tooltip: '站源设置',
                    icon: Icon(Icons.settings_outlined, size: 22, color: ink),
                    onPressed: widget.onOpenSettings,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Container(
                height: 44,
                decoration: BoxDecoration(
                  color: dark ? const Color(0x24FFFFFF) : const Color(0xFFE9EDF3),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    Icon(Icons.search, size: 21, color: quiet),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('arcane-picker-search'),
                        controller: _search,
                        onChanged: (value) => setState(() => _query = value),
                        style: TextStyle(fontSize: 15, color: ink),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: '搜索名称、拼音或首字母',
                          hintStyle: TextStyle(fontSize: 15, color: quiet),
                        ),
                      ),
                    ),
                    if (_query.isNotEmpty)
                      IconButton(
                        key: const ValueKey('arcane-picker-clear'),
                        icon: Icon(Icons.close, size: 18, color: quiet),
                        onPressed: () => setState(() {
                          _query = '';
                          _search.clear();
                        }),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                height: 46,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: dark ? const Color(0x1FFFFFFF) : const Color(0xFFECF0F5),
                  borderRadius: BorderRadius.circular(23),
                ),
                child: Row(
                  children: [
                    _SegmentButton(
                      key: const ValueKey('arcane-picker-seg-all'),
                      label: '全部 ${all.length}',
                      selected: _segment == 0,
                      dark: dark,
                      onTap: () => setState(() => _segment = 0),
                    ),
                    _SegmentButton(
                      key: const ValueKey('arcane-picker-seg-http'),
                      label: 'HTTP $httpCount',
                      selected: _segment == 1,
                      dark: dark,
                      onTap: () => setState(() => _segment = 1),
                    ),
                    _SegmentButton(
                      key: const ValueKey('arcane-picker-seg-python'),
                      label: 'Python $pythonCount',
                      selected: _segment == 2,
                      dark: dark,
                      onTap: () => setState(() => _segment = 2),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 38,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    for (final group in arcaneHomeGroups) ...[
                      _GroupChip(
                        key: ValueKey('arcane-picker-group-$group'),
                        label: group,
                        selected: _group == group,
                        dark: dark,
                        onTap: () => setState(() => _group = group),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Stack(
                children: [
                  if (visible.isEmpty)
                    Center(
                      child: Text(
                        '暂无匹配的站源',
                        key: const ValueKey('arcane-picker-empty'),
                        style: TextStyle(fontSize: 15, color: quiet),
                      ),
                    )
                  else
                    GridView.builder(
                      key: const ValueKey('arcane-picker-grid'),
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 4, 64, 24),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            mainAxisExtent: 52,
                          ),
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final site = visible[index];
                        return _SiteTile(
                          key: ValueKey('arcane-picker-site-${site.key}'),
                          site: site,
                          selected: site.key == currentKey,
                          dark: dark,
                          onTap: () => _pick(site),
                        );
                      },
                    ),
                  Positioned(
                    right: 10,
                    bottom: 14,
                    child: Column(
                      children: [
                        _RoundJumpButton(
                          key: const ValueKey('arcane-picker-top'),
                          icon: Icons.keyboard_arrow_up,
                          dark: dark,
                          onTap: () => _jump(true),
                        ),
                        const SizedBox(height: 10),
                        _RoundJumpButton(
                          key: const ValueKey('arcane-picker-bottom'),
                          icon: Icons.keyboard_arrow_down,
                          dark: dark,
                          onTap: () => _jump(false),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    super.key,
    required this.label,
    required this.selected,
    required this.dark,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = dark ? const Color(0xFFF1F5FB) : const Color(0xFF1F2937);
    final quiet = dark ? const Color(0xFF9AA7BA) : const Color(0xFF6B788B);
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected
                  ? (dark ? const Color(0x33FFFFFF) : const Color(0xFFFFFFFF))
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              boxShadow: selected
                  ? const [
                      BoxShadow(
                        color: Color(0x14000000),
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? ink : quiet,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupChip extends StatelessWidget {
  const _GroupChip({
    super.key,
    required this.label,
    required this.selected,
    required this.dark,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = dark ? const Color(0xFFF1F5FB) : const Color(0xFF1F2937);
    final quiet = dark ? const Color(0xFF9AA7BA) : const Color(0xFF6B788B);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? (dark ? const Color(0x33FFFFFF) : const Color(0xFFE7ECF3))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
              color: selected ? ink : quiet,
            ),
          ),
        ),
      ),
    );
  }
}

class _SiteTile extends StatelessWidget {
  const _SiteTile({
    super.key,
    required this.site,
    required this.selected,
    required this.dark,
    required this.onTap,
  });

  final SiteInfo site;
  final bool selected;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = dark ? const Color(0xFFF1F5FB) : const Color(0xFF1F2937);
    return Material(
      color: selected
          ? (dark ? const Color(0x33A9C6EE) : const Color(0xFFEDF3FC))
          : (dark ? const Color(0x1FFFFFFF) : const Color(0xFFF2F4F8)),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? (dark ? const Color(0x66A9C6EE) : const Color(0xFF5B7DA8))
                  : Colors.transparent,
              width: selected ? 1.2 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  site.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: ink,
                  ),
                ),
              ),
              if (selected)
                Icon(
                  CupertinoIcons.checkmark_alt,
                  size: 16,
                  color: dark ? const Color(0xFFA9C6EE) : const Color(0xFF3E5F8C),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundJumpButton extends StatelessWidget {
  const _RoundJumpButton({
    super.key,
    required this.icon,
    required this.dark,
    required this.onTap,
  });

  final IconData icon;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = dark ? const Color(0xFFF1F5FB) : const Color(0xFF374151);
    return Material(
      color: dark ? const Color(0xCC343D4D) : const Color(0xD9FFFFFF),
      shape: const CircleBorder(),
      elevation: 3,
      shadowColor: const Color(0x33000000),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, size: 24, color: ink),
        ),
      ),
    );
  }
}
