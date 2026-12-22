import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/data_locale.dart';

void main() {
  group('资料语言 / 地区', () {
    test('每个选项映射到正确的 TMDB language，原文语言不传参数', () {
      expect(DataLocale.tmdbLanguageOf('zh'), 'zh-CN');
      expect(DataLocale.tmdbLanguageOf('zh-SG'), 'zh-SG');
      expect(DataLocale.tmdbLanguageOf('zh-TW'), 'zh-TW');
      expect(DataLocale.tmdbLanguageOf('ja'), 'ja-JP');
      expect(DataLocale.tmdbLanguageOf('ru'), 'ru-RU');
      expect(DataLocale.tmdbLanguageOf('original'), isEmpty);
    });

    test('未知 / 空 code 回默认，不把脏值带进 URL', () {
      expect(DataLocale.normalize('xx'), 'zh');
      expect(DataLocale.normalize(''), 'zh');
      expect(DataLocale.tmdbLanguageOf('xx'), 'zh-CN');
      expect(DataLocale.labelOf('xx'), '简体中文（中国大陆）');
    });

    test('跟随系统按平台 locale 就近匹配，只在已翻译语种里落', () {
      expect(DataLocale.tmdbLanguageForSystem('zh_CN'), 'zh-CN');
      expect(DataLocale.tmdbLanguageForSystem('zh-SG'), 'zh-SG');
      expect(DataLocale.tmdbLanguageForSystem('zh_TW'), 'zh-TW');
      expect(DataLocale.tmdbLanguageForSystem('zh-Hant-HK'), 'zh-TW');
      expect(DataLocale.tmdbLanguageForSystem('ja_JP'), 'ja-JP');
      expect(DataLocale.tmdbLanguageForSystem('ru_RU'), 'ru-RU');
      expect(DataLocale.tmdbLanguageForSystem('ko_KR'), 'zh-CN');
      expect(DataLocale.tmdbLanguageForSystem('en_US'), 'zh-CN');
    });

    test('选项清单覆盖 app.so 全部明文且带中文标签', () {
      expect(DataLocale.options.map((e) => e.value).toList(),
          DataLocale.optionCodes);
      expect(DataLocale.labelOf('original'), '原文语言');
      expect(DataLocale.labelOf('ru'), 'Русский');
      expect(DataLocale.labelOf('system'), '跟随系统');
    });
  });
}
