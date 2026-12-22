import 'dart:io';

import '../models/models.dart';

/// 资料语言 / 地区（原版设置里的「显示语言」）。
///
/// 原版没有 UI 界面语言切换：app.so 里 `界面语言` 零命中，所谓「显示语言」
/// 的说明是「简介、片名、分集名、演员和艺术字用哪种语言；搜索匹配仍按简体
/// 中文」。也就是说它控制的是 TMDB / Trakt / Bangumi 取资料时用的 `language`
/// 参数，App 自己的文字仍是简体中文。选项来自 app.so UTF-16 明文：
/// 简体中文（中国大陆）/ 简体中文（新加坡）/ 繁体中文 / 原文语言 / 日本語 /
/// Русский / 跟随系统。
///
/// 进程级快照，和 [NetworkSettings] 同一个模式：TmdbService 是静态服务，不持有
/// store，由 LcbApp 在加载与设置变更时刷新这里的取值。
class DataLocale {
  DataLocale._();

  /// `AppSettings.language` 的取值。默认 `zh` 对应中国大陆，保持老数据兼容。
  static const optionCodes = [
    'zh',
    'zh-SG',
    'zh-TW',
    'original',
    'ja',
    'ru',
    'system',
  ];

  static const _labels = {
    'zh': '简体中文（中国大陆）',
    'zh-SG': '简体中文（新加坡）',
    'zh-TW': '繁体中文',
    'original': '原文语言',
    'ja': '日本語',
    'ru': 'Русский',
    'system': '跟随系统',
  };

  /// 传给 TMDB v3 的 `language` 值。原文语言不传 language（TMDB 回落原始
  /// 标题），跟随系统按平台 locale 就近取一个已翻译语种。
  static const _tmdb = {
    'zh': 'zh-CN',
    'zh-SG': 'zh-SG',
    'zh-TW': 'zh-TW',
    'original': '',
    'ja': 'ja-JP',
    'ru': 'ru-RU',
  };

  /// 当前生效的 code。`apply` 之前是默认值，保证测试与首帧都可用。
  static String currentCode = 'zh';

  static void apply(AppSettings settings) {
    currentCode = normalize(settings.language);
  }

  /// 未知 / 空 code 一律回默认，不把脏值带进 URL。
  static String normalize(String code) =>
      optionCodes.contains(code) ? code : 'zh';

  static String labelOf(String code) => _labels[normalize(code)] ?? _labels['zh']!;

  /// TMDB 请求的 `language` 查询值；原文语言返回空串，调用方据此不写该参数。
  static String tmdbLanguageOf(String code) {
    final c = normalize(code);
    if (c == 'system') return tmdbLanguageForSystem(Platform.localeName);
    return _tmdb[c] ?? _tmdb['zh']!;
  }

  /// 跟随系统：只在已翻译语种里就近匹配，不匹配就落回简体中文。
  /// 抽成纯函数便于在无平台环境的测试里验证。
  static String tmdbLanguageForSystem(String locale) {
    final lower = locale.toLowerCase().replaceAll('_', '-');
    if (lower.startsWith('zh')) {
      if (lower.contains('sg') || lower.contains('hans-sg')) return 'zh-SG';
      if (lower.contains('tw') || lower.contains('hk') || lower.contains('hant')) {
        return 'zh-TW';
      }
      return 'zh-CN';
    }
    if (lower.startsWith('ja')) return 'ja-JP';
    if (lower.startsWith('ru')) return 'ru-RU';
    return 'zh-CN';
  }

  static List<({String value, String label})> get options => [
    for (final code in optionCodes) (value: code, label: _labels[code]!),
  ];
}
