import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/site_parser.dart';
import 'package:lai_cui_ba/services/live_split.dart';

void main() {
  test('live group base prefers the package group over the config file name', () {
    expect(liveGroupBase('tvbox', '小虎斑'), '小虎斑');
    expect(liveGroupBase('饭太硬', ''), '饭太硬');
    expect(liveGroupBase('  ', '  '), '');
  });

  group('liveSourcesFrom', () {
    test('one 直播 card per playlist, grouped under the parent name', () {
      final lives = [
        const LiveEntry(name: '综合', url: 'http://a.example/iptv.php'),
        const LiveEntry(name: 'Kimentanm', url: 'https://b.example/a.m3u'),
        const LiveEntry(name: '虎牙一起看', url: 'https://c.example/hy.m3u'),
      ];
      final sources = liveSourcesFrom(
        lives,
        parentId: '12345',
        parentName: '饭太硬',
      );
      expect(sources.length, 3);
      expect(sources.map((s) => s.name).toList(), [
        '综合',
        'Kimentanm',
        '虎牙一起看',
      ]);
      expect(sources.every((s) => s.type == 'live'), isTrue);
      expect(sources.every((s) => s.groupName == '饭太硬 直播'), isTrue);
      expect(sources.first.url, 'http://a.example/iptv.php');
    });

    test('ids are stable so re-checks refresh instead of duplicating', () {
      const lives = [LiveEntry(name: '综合', url: 'http://a.example/x')];
      final first = liveSourcesFrom(
        lives,
        parentId: 'p',
        parentName: '饭太硬',
      ).single;
      final second = liveSourcesFrom(
        lives,
        parentId: 'p',
        parentName: '饭太硬',
      ).single;
      expect(second.id, first.id);
      expect(second.id, 'p_live_0');
    });

    test('index-based ids stay unique across playlists', () {
      const lives = [
        LiveEntry(name: 'A', url: 'http://a'),
        LiveEntry(name: 'B', url: 'http://b'),
        LiveEntry(name: 'B', url: 'http://c'),
      ];
      final ids = liveSourcesFrom(
        lives,
        parentId: 'p',
        parentName: '饭太硬',
      ).map((s) => s.id).toList();
      expect(ids, ['p_live_0', 'p_live_1', 'p_live_2']);
    });

    test('a malformed entry is skipped without shifting later ids', () {
      const lives = [
        LiveEntry(name: '', url: 'http://a'),
        LiveEntry(name: 'B', url: 'http://b'),
      ];
      final sources = liveSourcesFrom(
        lives,
        parentId: 'p',
        parentName: '饭太硬',
      );
      expect(sources.length, 1);
      expect(sources.single.name, 'B');
      expect(sources.single.id, 'p_live_1');
    });
  });
}
