import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/play_target.dart';

void main() {
  group('PlayTarget.headersOf', () {
    test('TVBox 源的 JSON 字符串请求头会被解码', () {
      final headers = PlayTarget.headersOf(
        '{"User-Agent":"okhttp/4.12.0","Referer":"https://example.com/"}',
      );
      expect(headers['User-Agent'], 'okhttp/4.12.0');
      expect(headers['Referer'], 'https://example.com/');
    });

    test('已经是对象的请求头保持原样', () {
      final headers = PlayTarget.headersOf({'User-Agent': 'LcbTV'});
      expect(headers, {'User-Agent': 'LcbTV'});
    });

    test('坏字符串、空串和非对象都当作没有请求头', () {
      expect(PlayTarget.headersOf('User-Agent=okhttp/4.12.0'), isEmpty);
      expect(PlayTarget.headersOf('{"User-Agent"'), isEmpty);
      expect(PlayTarget.headersOf('   '), isEmpty);
      expect(PlayTarget.headersOf(123), isEmpty);
      expect(PlayTarget.headersOf(['User-Agent']), isEmpty);
    });
  });

  group('PlayTarget 播出地址的 IDNA', () {
    // Dart 的 Uri 把中文 host 留成 %E9%A5%AD...，socket 层把那个 % 当成 IPv6
    // zone id 直接拒绝——源给的地址能用其它链路（封面、配置）拉取，却放不出来。
    test('中文域名转成 punycode', () {
      expect(
        PlayTarget.normalizePlayUrl('https://www.饭太硬.cc/vod/1.m3u8'),
        'https://www.xn--sss604efuw.cc/vod/1.m3u8',
      );
      expect(
        PlayTarget.normalizePlayUrl(
          'https://www.%E9%A5%AD%E5%A4%AA%E7%A1%AC.cc/vod/1.m3u8',
        ),
        'https://www.xn--sss604efuw.cc/vod/1.m3u8',
      );
    });

    test('不需要转换的地址原样返回，签名参数一个字节都不动', () {
      const signed =
          'https://cdn.example/x.m3u8?sign=AbC%2F123&t=1700000000&zh=中文';
      expect(PlayTarget.normalizePlayUrl(signed), signed);
      const plain = 'http://1.2.3.4:8080/a/b.mp4?x=1';
      expect(PlayTarget.normalizePlayUrl(plain), plain);
    });

    test('本地路径、直播频道 id 和 magnet 不当成 URL', () {
      expect(PlayTarget.normalizePlayUrl(r'C:\视频\a.mp4'), r'C:\视频\a.mp4');
      expect(PlayTarget.normalizePlayUrl('huya_rid:52647'), 'huya_rid:52647');
      expect(
        PlayTarget.normalizePlayUrl('magnet:?xt=urn:btih:abc'),
        'magnet:?xt=urn:btih:abc',
      );
      expect(PlayTarget.normalizePlayUrl(''), '');
    });

    test('PlayTarget 构造时就已规范化，playUrl 也一样', () {
      final target = PlayTarget(url: 'https://www.饭太硬.cc/x.m3u8');
      expect(target.url, 'https://www.xn--sss604efuw.cc/x.m3u8');
      expect(
        PlayTarget.playUrl(['https://www.饭太硬.cc/x.m3u8']),
        'https://www.xn--sss604efuw.cc/x.m3u8',
      );
      // 直播 id 仍然不是地址。
      expect(PlayTarget.playUrl('huya_rid:1'), '');
    });
  });
}
