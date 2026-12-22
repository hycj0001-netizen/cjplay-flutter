import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/image_disk_cache.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  late List<String> attempted;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('lcb_img_cache_');
    attempted = <String>[];
    ImageDiskCache.testDirectory = dir;
  });

  tearDown(() async {
    ImageDiskCache.testDirectory = null;
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  ImageDiskCache cacheWith(Future<List<int>?> Function(String, Map<String, String>) fetch) =>
      ImageDiskCache(fetcher: fetch, gapOverride: ImageDiskCache.downloadGap);

  test('中文域名转成 punycode，Dart socket 不再把 % 当 zone id', () {
    final uri = coverUri('https://hb.小虎斑.site/assets/logo.jpg');
    expect(uri.host, 'hb.xn--yet24tmq1a.site');
    expect(uri.host, isNot(contains('%')));
    expect(uri.path, '/assets/logo.jpg');
  });

  test('ASCII 域名与非 http 部分原样保留', () {
    final uri = coverUri('https://img9.doubanio.com/p/照片.jpg?x=1');
    expect(uri.host, 'img9.doubanio.com');
    expect(uri.path, '/p/%E7%85%A7%E7%89%87.jpg');
    expect(uri.query, 'x=1');
  });

  test('同名同头只落一份，键包含请求头', () {
    final a = ImageDiskCache.keyOf('https://x/p.jpg', {'Referer': 'r1'});
    final b = ImageDiskCache.keyOf('https://x/p.jpg', {'Referer': 'r1'});
    final c = ImageDiskCache.keyOf('https://x/p.jpg', {'Referer': 'r2'});
    expect(a, b);
    expect(a, isNot(c));
  });

  test('下载一次后落盘，第二次命中不再请求网络', () async {
    final cache = cacheWith((url, headers) async {
      attempted.add(url);
      return utf8.encode('image-bytes');
    });
    const url = 'https://img.doubanio.com/p.jpg';
    final first = await cache.get(url, const {'Referer': 'https://api.douban.com/'});
    expect(first, isNotNull);
    expect(first!.existsSync(), isTrue);
    expect(attempted, [url]);

    final second = await cache.get(url, const {'Referer': 'https://api.douban.com/'});
    expect(second, isNotNull);
    expect(attempted, [url], reason: '命中磁盘不应再次下载');
  });

  test('同一 URL 的并发调用共享一次下载', () async {
    var calls = 0;
    final completer = _DelayedBytes(utf8.encode('img'));
    final cache = cacheWith((url, headers) async {
      calls++;
      return completer.future;
    });
    const url = 'https://img.doubanio.com/q.jpg';
    final futures = List.generate(8, (_) => cache.get(url, const {}));
    completer.complete();
    final results = await Future.wait(futures);
    expect(calls, 1, reason: 'in-flight 去重：8 个调用只下一次');
    expect(results.every((f) => f != null), isTrue);
  });

  test('不同 URL 串行下载，任意时刻只有一个请求在飞', () async {
    var active = 0;
    var peak = 0;
    final cache = cacheWith((url, headers) async {
      active++;
      peak = peak > active ? peak : active;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      active--;
      return utf8.encode(url);
    });
    await Future.wait([
      cache.get('https://x/a.jpg', const {}),
      cache.get('https://x/b.jpg', const {}),
      cache.get('https://x/c.jpg', const {}),
    ]);
    expect(peak, 1, reason: '串行队列避免豆瓣对短时连发风控');
  });

  test('下载失败不落盘，下次仍会重试', () async {
    var calls = 0;
    final cache = cacheWith((url, headers) async {
      calls++;
      return calls == 1 ? null : utf8.encode('ok');
    });
    const url = 'https://img.doubanio.com/r.jpg';
    expect(await cache.get(url, const {}), isNull);
    expect(File(p.join(dir.path, '${ImageDiskCache.keyOf(url, const {})}.img')).existsSync(), isFalse);
    expect(await cache.get(url, const {}), isNotNull);
    expect(calls, 2);
  });

  test('stats 与 clear 覆盖磁盘文件', () async {
    final cache = cacheWith((url, headers) async => utf8.encode('bytes-not-empty'));
    await cache.get('https://x/s.jpg', const {});
    expect(cache.stats().files, 1);
    expect(cache.stats().bytes, greaterThan(0));
    expect(cache.clear(), 1);
    expect(cache.stats().files, 0);
  });
}

class _DelayedBytes {
  _DelayedBytes(this._data);
  final List<int> _data;
  final Completer<List<int>> _completer = Completer();

  Future<List<int>?> get future => _completer.future;
  void complete() => _completer.complete(_data);
}
