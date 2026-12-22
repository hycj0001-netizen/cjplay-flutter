import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';

void main() {
  group('详情页是否需要补拉 detailContent', () {
    test('TVBox/jar 卡片已带线路，不必再问源站', () {
      const card = MediaItem(
        id: 'vod-1',
        title: '带线路的片子',
        episodes: ['第1集', '第2集'],
        playLines: [
          PlayLine(
            name: '「直」',
            episodes: [
              PlayEpisode(label: '第1集', url: 'https://e/1'),
              PlayEpisode(label: '第2集', url: 'https://e/2'),
            ],
          ),
        ],
        siteKey: 'site-a',
      );
      expect(AppStore.needsDetailLookup(card), isFalse);
    });

    test('收藏/历史轻量卡片只有标题海报，需要补拉', () {
      const card = MediaItem(
        id: 'history-key',
        title: '看过的片子',
        siteKey: 'site-a',
      );
      expect(AppStore.needsDetailLookup(card), isTrue);
    });

    test('有集名但没线路仍视为轻量卡片，需要补拉', () {
      const card = MediaItem(
        id: 'vod-2',
        title: '只有简介的卡片',
        overview: '简介',
        episodes: ['第1集'],
      );
      expect(AppStore.needsDetailLookup(card), isTrue);
    });
  });
}
