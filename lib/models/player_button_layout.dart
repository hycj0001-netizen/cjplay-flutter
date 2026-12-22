/// 播放页顶栏 / 底栏按钮的稳定 ID 与持久化布局。
///
/// 设置里存的是 ID 而不是展示文案：以后改文案或换图标不会让老用户的布局
/// 失效。读到脏数据（未知 ID、重复、分组放错、漏项）时都归一成合法排列，
/// 漏掉的新按钮补回它的默认分组，避免升级后被旧配置吞掉。
class PlayerButtonLayout {
  const PlayerButtonLayout({
    required this.top,
    required this.bottom,
    required this.hidden,
  });

  /// 顶栏按钮 ID，顺序即播放页从左到右的默认顺序。
  static const List<String> topIds = <String>[
    'kernel',
    'decoder',
    'intro',
    'skip',
    'outro',
    'comments',
    'diagnose',
  ];

  /// 底栏按钮 ID，顺序即播放页从左到右的默认顺序（音量控件也在其中，可调位置）。
  static const List<String> bottomIds = <String>[
    'rate',
    'subtitle',
    'aspect',
    'picture',
    'info',
    'cast',
    'episodes',
    'mini',
    'volume',
    'fullscreen',
  ];

  /// 默认收在「不显示」里的底栏按钮；用户仍可在布局页把它拖回「底下一排」。
  static const List<String> hiddenIds = <String>['shot'];

  /// 上一版的默认底栏（截图还在底栏、没有音量项），只用于识别未改过的旧配置。
  static const List<String> _legacyBottomIds = <String>[
    'rate',
    'subtitle',
    'aspect',
    'picture',
    'info',
    'cast',
    'episodes',
    'mini',
    'shot',
    'fullscreen',
  ];

  static const PlayerButtonLayout defaults = PlayerButtonLayout(
    top: topIds,
    bottom: bottomIds,
    hidden: hiddenIds,
  );

  final List<String> top;
  final List<String> bottom;
  final List<String> hidden;

  static const Set<String> _topSet = <String>{
    'kernel',
    'decoder',
    'intro',
    'skip',
    'outro',
    'comments',
    'diagnose',
  };

  static const Set<String> _bottomSet = <String>{
    'rate',
    'subtitle',
    'aspect',
    'picture',
    'info',
    'cast',
    'episodes',
    'mini',
    'volume',
    'shot',
    'fullscreen',
  };

  static bool isKnown(String id) =>
      _topSet.contains(id) || _bottomSet.contains(id);

  /// 按钮在播放页上的归属栏位：top / bottom；未知 ID 返回 null。
  static String? barOf(String id) {
    if (_topSet.contains(id)) return 'top';
    if (_bottomSet.contains(id)) return 'bottom';
    return null;
  }

  factory PlayerButtonLayout.fromJson(Object? raw) {
    final map = raw is Map ? raw : const <Object?, Object?>{};
    return PlayerButtonLayout.normalized(
      top: map['top'],
      bottom: map['bottom'],
      hidden: map['hidden'],
    );
  }

  /// 把任意持久化内容整理成合法布局。缺省或损坏时退回默认布局。
  factory PlayerButtonLayout.normalized({
    Object? top,
    Object? bottom,
    Object? hidden,
  }) {
    // 没动过的旧版默认布局整体升级到新默认：截图收进「不显示」，音量按默认
    // 位置出现在全屏前。自定义过的布局保留原样，只补漏掉的新按钮。
    if (_isLegacyDefault(top, bottom, hidden)) return defaults;

    final seen = <String>{};
    List<String> readList(Object? raw, String group) {
      final out = <String>[];
      if (raw is List) {
        for (final item in raw) {
          if (item is! String) continue;
          if (!isKnown(item)) continue;
          // 顶栏与底栏的按钮结构不同，不能串栏；隐藏区可以放任意按钮。
          if (group != 'hidden' && barOf(item) != group) continue;
          if (!seen.add(item)) continue;
          out.add(item);
        }
      }
      return out;
    }

    final topOut = readList(top, 'top');
    final bottomOut = readList(bottom, 'bottom');
    final hiddenOut = readList(hidden, 'hidden');
    // 旧配置里没有的新按钮补回默认分组，不要因为漏项让用户找不到入口。
    for (final id in topIds) {
      if (seen.add(id)) topOut.add(id);
    }
    for (final id in bottomIds) {
      if (!seen.add(id)) continue;
      // 新增的底栏按钮按默认相对位置插入（如音量落在全屏前），而不是一律
      // 追到末尾；已有按钮的既有顺序不动。
      final at = bottomIds.indexOf(id);
      var insertAt = bottomOut.length;
      for (var i = at + 1; i < bottomIds.length; i++) {
        final idx = bottomOut.indexOf(bottomIds[i]);
        if (idx >= 0) {
          insertAt = idx;
          break;
        }
      }
      bottomOut.insert(insertAt, id);
    }
    for (final id in hiddenIds) {
      if (seen.add(id)) hiddenOut.add(id);
    }
    return PlayerButtonLayout(
      top: List<String>.unmodifiable(topOut),
      bottom: List<String>.unmodifiable(bottomOut),
      hidden: List<String>.unmodifiable(hiddenOut),
    );
  }

  static bool _isLegacyDefault(Object? top, Object? bottom, Object? hidden) =>
      _sameRawList(top, topIds) &&
      _sameRawList(bottom, _legacyBottomIds) &&
      (hidden == null || (hidden is List && hidden.isEmpty));

  static bool _sameRawList(Object? raw, List<String> expected) {
    if (raw is! List || raw.length != expected.length) return false;
    for (var i = 0; i < expected.length; i++) {
      if (raw[i] != expected[i]) return false;
    }
    return true;
  }

  Map<String, List<String>> toJson() => <String, List<String>>{
    'top': List<String>.from(top),
    'bottom': List<String>.from(bottom),
    'hidden': List<String>.from(hidden),
  };

  bool get isDefault => sameAs(defaults);

  bool sameAs(PlayerButtonLayout other) =>
      _sameList(top, other.top) &&
      _sameList(bottom, other.bottom) &&
      _sameList(hidden, other.hidden);

  /// 把 [id] 移到 [group] 的 [targetId] 前/后；[targetId] 为 null 时放到该组末尾。
  /// 不合法（未知按钮、跨栏、目标不在目标组）的移动原样返回，不写脏数据。
  PlayerButtonLayout move(
    String id, {
    required String group,
    String? targetId,
    bool after = false,
  }) {
    if (!isKnown(id) || (group != 'hidden' && barOf(id) != group)) return this;
    if (targetId != null && targetId == id) return this;
    final nextTop = List<String>.from(top)..remove(id);
    final nextBottom = List<String>.from(bottom)..remove(id);
    final nextHidden = List<String>.from(hidden)..remove(id);
    final list = switch (group) {
      'top' => nextTop,
      'bottom' => nextBottom,
      'hidden' => nextHidden,
      _ => null,
    };
    if (list == null) return this;
    var index = list.length;
    if (targetId != null) {
      final target = list.indexOf(targetId);
      if (target < 0) return this;
      index = after ? target + 1 : target;
    }
    list.insert(index.clamp(0, list.length), id);
    return PlayerButtonLayout(
      top: List<String>.unmodifiable(nextTop),
      bottom: List<String>.unmodifiable(nextBottom),
      hidden: List<String>.unmodifiable(nextHidden),
    );
  }

  static bool _sameList(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
