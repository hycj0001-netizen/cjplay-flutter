import 'package:flutter/widgets.dart';

/// Lets a page drive the shell's top bar.
///
/// The original's top bar is contextual: it shows the page title, plus a back
/// arrow on sub-pages (settings → 外观 renders `← 外观`). Pages therefore need
/// to own the title while the shell owns the chrome.
class LcbPageHeader extends ChangeNotifier {
  LcbPageHeader(this._title);

  String _title;
  String? _subtitle;
  VoidCallback? _onBack;
  bool _showSearch = true;

  /// Optional page-specific action for the title-adjacent magnifier. The
  /// settings page uses it to open 搜索设置 instead of the global movie search.
  VoidCallback? _onTitleAction;

  /// Optional trailing action for sub-pages; the 1.1.9 字体与字号 page uses it
  /// for the "+" font import button.
  IconData? _extraActionIcon;
  VoidCallback? _onExtraAction;

  /// 1.1.9 下载管理页头有两枚动作：滑杆进下载设置、文件夹打开本机目录。
  IconData? _extra2ActionIcon;
  String? _extra2SemanticLabel;
  VoidCallback? _onExtra2Action;

  /// 1.1.9 的「播放页按钮布局」把「恢复默认」作为标题右侧的文字动作。
  /// 与右侧图标动作分开，避免为了显示文字硬塞一个图标。
  String? _inlineActionLabel;
  VoidCallback? _onInlineAction;

  /// Second contextual action on sub-pages with a three-glyph header. The
  /// 1.1.9 组件 page uses it for the trailing "+", alongside search and ✓.
  VoidCallback? _onSecondAction;

  String get title => _title;

  /// Small line under the title; the 1.1.9 page editor shows "N 个组件" here.
  String? get subtitle => _subtitle;

  /// Non-null when the page is a sub-page and the bar should show a back arrow.
  VoidCallback? get onBack => _onBack;

  /// Whether the bar keeps its search field. The detail page drops it.
  bool get showSearch => _showSearch;

  /// Page-specific action bound to the title-adjacent search glyph, or null
  /// when the glyph should fall back to the global movie search.
  VoidCallback? get onTitleAction => _onTitleAction;

  IconData? get extraActionIcon => _extraActionIcon;
  VoidCallback? get onExtraAction => _onExtraAction;
  IconData? get extra2ActionIcon => _extra2ActionIcon;
  String? get extra2SemanticLabel => _extra2SemanticLabel;
  VoidCallback? get onExtra2Action => _onExtra2Action;
  VoidCallback? get onSecondAction => _onSecondAction;
  String? get inlineActionLabel => _inlineActionLabel;
  VoidCallback? get onInlineAction => _onInlineAction;

  void setInlineAction({
    required String label,
    required VoidCallback action,
  }) {
    if (_inlineActionLabel == label && _onInlineAction == action) return;
    _inlineActionLabel = label;
    _onInlineAction = action;
    notifyListeners();
  }

  void clearInlineAction() {
    if (_inlineActionLabel == null && _onInlineAction == null) return;
    _inlineActionLabel = null;
    _onInlineAction = null;
    notifyListeners();
  }

  void setExtraAction({
    required IconData icon,
    required VoidCallback action,
  }) {
    if (_extraActionIcon == icon && _onExtraAction == action) return;
    _extraActionIcon = icon;
    _onExtraAction = action;
    notifyListeners();
  }

  void clearExtraAction() {
    if (_extraActionIcon == null && _onExtraAction == null) return;
    _extraActionIcon = null;
    _onExtraAction = null;
    notifyListeners();
  }

  void setExtra2Action({
    required IconData icon,
    required String semanticLabel,
    required VoidCallback action,
  }) {
    if (_extra2ActionIcon == icon &&
        _extra2SemanticLabel == semanticLabel &&
        _onExtra2Action == action) {
      return;
    }
    _extra2ActionIcon = icon;
    _extra2SemanticLabel = semanticLabel;
    _onExtra2Action = action;
    notifyListeners();
  }

  void clearExtra2Action() {
    if (_extra2ActionIcon == null && _onExtra2Action == null) return;
    _extra2ActionIcon = null;
    _extra2SemanticLabel = null;
    _onExtra2Action = null;
    notifyListeners();
  }

  void setSubtitle(String? subtitle) {
    if (_subtitle == subtitle) return;
    _subtitle = subtitle;
    notifyListeners();
  }

  /// Bound at tap time like [setTitleAction], so no rebuild is needed.
  void setSecondAction(VoidCallback? action) => _onSecondAction = action;

  void clearSecondAction() => _onSecondAction = null;

  /// Bind without notifying. The magnifier's onTap reads [onTitleAction] at
  /// tap time, so no rebuild is needed; avoiding notify lets the settings page
  /// bind from didChangeDependencies (build phase) safely.
  void setTitleAction(VoidCallback? action) => _onTitleAction = action;

  /// Shows a sub-page title with a back arrow.
  void push(String title, VoidCallback onBack, {bool showSearch = true}) {
    if (_title == title && _onBack != null && _showSearch == showSearch) return;
    _title = title;
    _subtitle = null;
    _onBack = onBack;
    _showSearch = showSearch;
    notifyListeners();
  }

  /// Returns to a root-level title without a back arrow.
  void reset(String title, {bool showSearch = true}) {
    if (_title == title && _onBack == null && _showSearch == showSearch) return;
    _title = title;
    _subtitle = null;
    _onBack = null;
    _showSearch = showSearch;
    notifyListeners();
  }

  void goBack() => _onBack?.call();
}

class LcbPageHeaderScope extends InheritedNotifier<LcbPageHeader> {
  const LcbPageHeaderScope({
    super.key,
    required LcbPageHeader controller,
    required super.child,
  }) : super(notifier: controller);

  static LcbPageHeader of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<LcbPageHeaderScope>();
    assert(scope != null, 'LcbPageHeaderScope missing above this widget');
    return scope!.notifier!;
  }
}
