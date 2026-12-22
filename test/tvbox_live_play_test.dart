import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/play_target.dart';
import 'package:lai_cui_ba/services/tvbox_source.dart';
import 'package:lai_cui_ba/ui/shell.dart';

/// 猫源 live 站点用 `<平台>_rid:<房间号>` 当频道 id。Dart 的 Uri 不接受
/// scheme 里的下划线（`huya_rid:` 会被判成非法 scheme），经过几层降级后
/// 播放器拿到的是空格版 `huya rid:…`，源端分派不到平台、原样透传，mpv
/// 最后把它当本地文件打开。这里钉住发送前的规范化和返回值的校验。
void main() {
  group('normalizeLiveId', () {
    test('空格版还原成猫源认的下划线格式', () {
      expect(TvBoxSource.normalizeLiveId('huya rid:156843'), 'huya_rid:156843');
      expect(TvBoxSource.normalizeLiveId('bili rid:1'), 'bili_rid:1');
      expect(TvBoxSource.normalizeLiveId('douyu rid:99'), 'douyu_rid:99');
    });

    test('已经是下划线格式或普通 URL 的不动', () {
      expect(TvBoxSource.normalizeLiveId('huya_rid:156843'), 'huya_rid:156843');
      expect(
        TvBoxSource.normalizeLiveId('https://example.com/a.m3u8'),
        'https://example.com/a.m3u8',
      );
      expect(TvBoxSource.normalizeLiveId(''), '');
    });
  });

  group('playUrlOf', () {
    test('普通直链照常返回', () {
      expect(
        TvBoxSource.playUrlOf('https://cdn.example.com/live.m3u8'),
        'https://cdn.example.com/live.m3u8',
      );
    });

    test('rid 原样透传视为无效，不再交给播放器当文件路径', () {
      expect(TvBoxSource.playUrlOf('huya rid:156843'), '');
      expect(TvBoxSource.playUrlOf('huya_rid:156843'), '');
    });

    test('多线路数组取第一条 http 地址', () {
      expect(
        TvBoxSource.playUrlOf([
          '原画',
          'https://cdn.example.com/origin.m3u8',
          '超清',
          'https://cdn.example.com/hd.m3u8',
        ]),
        'https://cdn.example.com/origin.m3u8',
      );
    });

    test('数组里没有 http 地址时返回空', () {
      expect(TvBoxSource.playUrlOf(['原画', 'huya_rid:156843']), '');
      expect(TvBoxSource.playUrlOf(const []), '');
      expect(TvBoxSource.playUrlOf(null), '');
    });
  });

  group('PlayTarget live helpers', () {
    test('频道 id 与普通地址分开', () {
      expect(PlayTarget.isLiveId('huya_rid:52647'), isTrue);
      expect(PlayTarget.isLiveId('huya rid:52647'), isTrue);
      expect(PlayTarget.isLiveId('bili_rid:1'), isTrue);
      expect(PlayTarget.isLiveId('https://cdn.example/live.m3u8'), isFalse);
      expect(PlayTarget.isLiveId(''), isFalse);
    });

    test('空格版规范化只影响频道 id', () {
      expect(PlayTarget.normalizeLiveId('huya rid:52647'), 'huya_rid:52647');
      expect(
        PlayTarget.normalizeLiveId('https://cdn.example/live.m3u8'),
        'https://cdn.example/live.m3u8',
      );
    });

    test('直播源返回的 rid 原样透传不当作地址', () {
      expect(PlayTarget.playUrl('huya_rid:52647'), '');
      expect(PlayTarget.playUrl('huya rid:52647'), '');
      expect(
        PlayTarget.playUrl(['原画', 'https://cdn.example/bili.m3u8']),
        'https://cdn.example/bili.m3u8',
      );
    });
  });

  group('playerSessionIsLive', () {
    const stream = 'https://cdn.example/live.m3u8';

    test('热重载遗留的空标记不抛 Null 类型错误', () {
      expect(
        playerSessionIsLive(null, id: 'huya_rid:52647', url: stream),
        isTrue,
      );
      expect(
        playerSessionIsLive(null, id: 'movie-1', url: stream),
        isFalse,
      );
    });

    test('显式标记优先，老会话才按频道 id 兜底', () {
      expect(
        playerSessionIsLive(false, id: 'huya_rid:52647', url: stream),
        isFalse,
      );
      expect(
        playerSessionIsLive(true, id: 'movie-1', url: stream),
        isTrue,
      );
    });
  });
}
