import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../core/assets.dart';
import '../models/models.dart';

/// 界面语言（1.1.9 的 `Language / 语言` 弹窗）。
///
/// 与 [DataLocale] 分开：DataLocale 控制 TMDB/Trakt/Bangumi 取资料用的
/// language 参数；这里控制 App 自己画出来的中文文案。原版 1.1.9 自带
/// assets/i18n/{en,es,it,ja,ru}.json（210 条 strings + 8 条 patterns）与
/// s2t.txt（简→繁逐字表 + 词组表），本项目资源与原版逐字节相同。
///
/// 默认简体中文：没加载表时 [tr] 原样返回，首帧与 widget test 都不依赖
/// rootBundle；切语言后 [revision] 自增，监听它的文案 widget 会重建。
class UiLocale {
  UiLocale._();

  /// 弹窗里的七个选项，顺序与 1.1.9 截图一致。语言名是固定标签，不参与翻译。
  static const options = <({String value, String label})>[
    (value: 'zh', label: '简体中文'),
    (value: 'zh-TW', label: '繁體中文'),
    (value: 'en', label: 'English'),
    (value: 'ja', label: '日本語'),
    (value: 'es', label: 'Español'),
    (value: 'it', label: 'Italiano'),
    (value: 'ru', label: 'Русский'),
  ];

  static const optionCodes = ['zh', 'zh-TW', 'en', 'ja', 'es', 'it', 'ru'];

  static String normalize(String code) =>
      optionCodes.contains(code) ? code : 'zh';

  static String labelOf(String code) => options
      .where((o) => o.value == normalize(code))
      .map((o) => o.label)
      .first;

  /// 当前生效的界面语言。apply 之前是默认值，保证首帧可用。
  ///
  /// 只在翻译表就绪后才切换：绝不能在 await 加载表的窗口里提前改，否则
  /// [tr] 会用新 code 查还没填好的表，界面闪一帧中文原文。
  static String currentCode = 'zh';

  /// 切换序号。加载期间 [currentCode] 保持旧值，只有最后一次请求才提交，
  /// 避免重复/并发切换时先完成的旧请求覆盖新目标或多发一次重建通知。
  static int _loadSeq = 0;
  static Future<void>? _loading;

  /// 仅供测试：注入可控的加载器，制造 await 窗口验证原子切换。
  static Future<void> Function()? debugLoadTables;

  /// 文案 widget 监听这个版本号；切换语言后 +1 触发重建。
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static final Map<String, Map<String, String>> _strings = {};
  static final Map<String, List<({RegExp pattern, String template})>> _patterns =
      {};
  static final Map<String, String> _phraseS2t = {};
  static final Map<int, int> _charS2t = {};
  static bool _tablesLoaded = false;

  /// 启动 / store 变更时同步 code。加载表之前不发通知，避免首帧多一次重建。
  ///
  /// 真正切语言走 [load]：那里会等表就绪再原子提交。这里只在表已就绪（或 zh
  /// 无需表）时同步，避免把 code 提前改成「新值 + 空表」的中间态。
  static void apply(AppSettings settings) {
    final code = normalize(settings.uiLanguage);
    if (code == 'zh' || _tablesLoaded) currentCode = code;
  }

  /// 切换界面语言并原子提交。zh 不需要任何资源；重复调用不会重复解析。
  ///
  /// 关键：await 加载表期间保持 [currentCode] 为旧值，`tr()` 仍用完整可用的
  /// 旧表；表就绪后再一次性切 code 并 +revision，中间不会出现「新 code + 空表」
  /// 的中文原文闪帧。并发/重复调用共享同一次加载，只有最后一次请求的目标生效。
  static Future<void> load(String code) async {
    final target = normalize(code);
    final seq = ++_loadSeq;
    final needsTables = target != 'zh' && !_tablesLoaded;
    if (needsTables) {
      final loading = _loading ??= (debugLoadTables ?? _loadTables)()
          .whenComplete(() => _loading = null);
      await loading;
      _tablesLoaded = true;
    }
    // 加载期间若又有切换请求，旧请求到此为止：不切 code、不发重建通知。
    if (seq != _loadSeq) return;
    currentCode = target;
    revision.value++;
  }

  static Future<void> _loadTables() async {
    for (final code in ['en', 'es', 'it', 'ja', 'ru']) {
      try {
        final raw = await rootBundle.loadString(LcbAssets.i18n(code));
        final json = jsonDecode(raw) as Map<String, dynamic>;
        final strings = json['strings'] as Map<String, dynamic>? ?? {};
        _strings[code] = {
          for (final entry in strings.entries)
            entry.key: entry.value.toString(),
        };
        final patterns = <({RegExp pattern, String template})>[];
        for (final rawPattern in json['patterns'] as List<dynamic>? ?? const []) {
          final pair = rawPattern as List<dynamic>;
          if (pair.length < 2) continue;
          try {
            patterns.add((
              pattern: RegExp(pair[0].toString()),
              template: pair[1].toString(),
            ));
          } on FormatException {
            // 原版自带正则都合法；真有坏规则跳过，不让启动崩。
          }
        }
        _patterns[code] = patterns;
      } on Object {
        // 资源缺失 / 解析失败：该语种保留原文，功能降级但不崩。
      }
    }
    try {
      final s2t = await rootBundle.loadString(LcbAssets.s2tTable);
      final lines = s2t.split('\n');
      // 必须用 runes 比较：表里有增补平面字符（代理对），String.length 数的是
      // UTF-16 code unit，两行的代理对数量不同会让长度误判为不等。
      final simple = lines[0].runes.toList();
      final traditional = lines[1].runes.toList();
      if (lines.length >= 2 && simple.length == traditional.length) {
        for (var i = 0; i < simple.length; i++) {
          _charS2t[simple[i]] = traditional[i];
        }
      }
      for (final line in lines.skip(2)) {
        final parts = line.split('\t');
        if (parts.length == 2 && parts[0].isNotEmpty) {
          _phraseS2t[parts[0]] = parts[1];
        }
      }
    } on Object {
      // 简繁表缺失时保持简体原文。
    }
  }

  /// 翻译一段界面文案。命中翻译表用译文，未命中原样返回，绝不编造。
  static String tr(String source) {
    if (source.isEmpty) return source;
    final code = currentCode;
    if (code == 'zh') return source;
    if (code == 'zh-TW') return toTraditional(source);

    final exact = _strings[code]?[source];
    if (exact != null) return exact;
    for (final rule in _patterns[code] ?? const []) {
      final match = rule.pattern.firstMatch(source);
      if (match == null) continue;
      var result = rule.template;
      for (var i = 1; i <= match.groupCount; i++) {
        result = result.replaceAll('{$i}', match.group(i) ?? '');
      }
      return result;
    }
    return source;
  }

  /// 简→繁转换：先换整词，再逐字。词组表来自原版 s2t.txt 的 tab 行。
  static String toTraditional(String source) {
    if (_charS2t.isEmpty && _phraseS2t.isEmpty) return source;
    var result = source;
    final phrases = _phraseS2t.keys.toList()..sort((a, b) => b.length - a.length);
    for (final phrase in phrases) {
      result = result.replaceAll(phrase, _phraseS2t[phrase]!);
    }
    if (_charS2t.isEmpty) return result;
    final buffer = StringBuffer();
    for (final rune in result.runes) {
      buffer.writeCharCode(_charS2t[rune] ?? rune);
    }
    return buffer.toString();
  }

  /// 测试注入：直接塞一份 strings 表，避免依赖 rootBundle。
  static void debugSetStrings(String code, Map<String, String> strings) {
    _strings[code] = Map<String, String>.from(strings);
    currentCode = normalize(code);
    _tablesLoaded = true;
    revision.value++;
  }

  /// 测试注入：重置成默认简体中文，避免测试间互相污染。
  static void debugReset() {
    _strings.clear();
    _patterns.clear();
    _phraseS2t.clear();
    _charS2t.clear();
    _tablesLoaded = false;
    _loadSeq++;
    _loading = null;
    debugLoadTables = null;
    currentCode = 'zh';
    revision.value++;
  }
}
