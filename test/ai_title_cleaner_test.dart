import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/ai/ai_title_cleaner.dart';

void main() {
  group('AiTitleCleaner 降级', () {
    test('未配置时用本地规则，并标记 fallback', () async {
      const config = AiTitleConfig(baseUrl: '', model: '', apiKey: '');
      final r = await AiTitleCleaner.cleanEpisodes(
        ['生活%大 炸1季12', '第7集'],
        config,
      );
      expect(r.usedFallback, isTrue);
      expect(r.items, ['生活大炸 S01E12', '第7集']);
    });

    test('接口打不开时退回本地规则，不影响结果', () async {
      const config = AiTitleConfig(
        baseUrl: 'http://127.0.0.1:1/v1',
        model: 'x',
        apiKey: 'k',
      );
      final r = await AiTitleCleaner.cleanTitles(['某某电影 1080P 中字'], config);
      expect(r.usedFallback, isTrue);
      expect(r.items, ['某某电影']);
    });

    test('只要集数模式的本地兜底', () async {
      const config = AiTitleConfig(baseUrl: '', model: '', apiKey: '');
      final r = await AiTitleCleaner.cleanEpisodes(
        ['生活大爆炸 S01E12'],
        config,
        onlyEpisodeNumber: true,
      );
      expect(r.items, ['第12集']);
    });

    test('空列表不标记 fallback', () async {
      const config = AiTitleConfig(baseUrl: '', model: '', apiKey: '');
      final r = await AiTitleCleaner.cleanEpisodes([], config);
      expect(r.usedFallback, isFalse);
      expect(r.items, isEmpty);
    });
  });
}
