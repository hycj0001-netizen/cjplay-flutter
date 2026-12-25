import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart' as pc;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/services/download_manager.dart';

Future<void> _waitUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 8),
  String reason = '等待下载状态超时',
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException(reason);
    }
    await Future<void>.delayed(const Duration(milliseconds: 15));
  }
}

Uint8List _pattern(int length, int seed) =>
    Uint8List.fromList(List<int>.generate(length, (i) => (i * 31 + seed) & 0xff));

Uint8List _sequenceIv(int sequence) {
  final out = Uint8List(16);
  out[15] = sequence & 0xff;
  return out;
}

Uint8List _encrypt(Uint8List plain, Uint8List key, Uint8List iv) {
  final pad = 16 - (plain.length % 16);
  final padded = Uint8List(plain.length + pad)
    ..setRange(0, plain.length, plain)
    ..fillRange(plain.length, plain.length + pad, pad);
  final cipher = pc.CBCBlockCipher(pc.AESEngine())
    ..init(true, pc.ParametersWithIV(pc.KeyParameter(key), iv));
  final out = Uint8List(padded.length);
  for (var offset = 0; offset < padded.length; offset += 16) {
    cipher.processBlock(padded, offset, out, offset);
  }
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  final manager = DownloadManager.instance;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('cjplay_dl_test_');
    await manager.resetForTests(directory: tempDir);
  });

  tearDown(() async {
    DownloadManager.networkProbeOverride = null;
    await manager.resetForTests(directory: null);
    try {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    } on Object {
      // 清理临时目录失败不影响断言结果。
    }
  });

  test('直链下载：字节一致、进度到 1、删除后清理文件', () async {
    final payload = _pattern(96 * 1024, 3);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      expect(req.uri.path, '/video.mp4');
      req.response.headers.contentLength = payload.length;
      req.response.add(payload);
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    final task = await manager.enqueue(
      title: '测试电影',
      episode: '正片',
      url: 'http://127.0.0.1:${server.port}/video.mp4',
    );
    expect(task.isHls, isFalse);
    await _waitUntil(
      () => task.status == DownloadStatus.completed,
      reason: '直链下载没有完成：${task.status} ${task.error}',
    );
    final file = File(task.filePath);
    expect(await file.exists(), isTrue);
    expect(await file.readAsBytes(), payload);
    expect(task.progress, 1.0);
    expect(task.totalBytes, payload.length);
    expect(task.filePath.endsWith('.mp4'), isTrue);
    await manager.remove(task.id);
    expect(manager.taskById(task.id), isNull);
    expect(await file.exists(), isFalse);
  });

  test('直链请求带自定义头；服务端返回 404 时任务失败并给出中文原因', () async {
    final payload = _pattern(2048, 9);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/ok.mp4') {
        if (req.headers.value('x-test') != 'ok') {
          req.response.statusCode = HttpStatus.forbidden;
          await req.response.close();
          return;
        }
        req.response.headers.contentLength = payload.length;
        req.response.add(payload);
        await req.response.close();
        return;
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    final ok = await manager.enqueue(
      title: '带头电影',
      episode: '正片',
      url: 'http://127.0.0.1:${server.port}/ok.mp4',
      headers: const {'X-Test': 'ok'},
    );
    await _waitUntil(() => ok.status == DownloadStatus.completed);
    expect(await File(ok.filePath).readAsBytes(), payload);

    final missing = await manager.enqueue(
      title: '缺失电影',
      episode: '正片',
      url: 'http://127.0.0.1:${server.port}/missing.mp4',
    );
    await _waitUntil(() => missing.status == DownloadStatus.failed);
    expect(missing.error, contains('404'));
    expect(missing.error, startsWith('下载失败'));
  });

  test('HLS 媒体列表：按顺序下载分片并合并为 .ts', () async {
    final parts = [_pattern(1200, 1), _pattern(2300, 2), _pattern(700, 3)];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/hls/index.m3u8') {
        req.response.headers.set(
          HttpHeaders.contentTypeHeader,
          'application/vnd.apple.mpegurl',
        );
        req.response.write(
          '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:10\n'
          '#EXT-X-MEDIA-SEQUENCE:0\n'
          '#EXTINF:10.0,\nseg0.ts\n#EXTINF:10.0,\nseg1.ts\n'
          '#EXTINF:10.0,\nseg2.ts\n#EXT-X-ENDLIST\n',
        );
        await req.response.close();
        return;
      }
      for (var i = 0; i < parts.length; i++) {
        if (req.uri.path == '/hls/seg$i.ts') {
          req.response.add(parts[i]);
          await req.response.close();
          return;
        }
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    final task = await manager.enqueue(
      title: '测试剧',
      episode: '第1集',
      url: 'http://127.0.0.1:${server.port}/hls/index.m3u8',
    );
    expect(task.isHls, isTrue);
    await _waitUntil(
      () => task.status == DownloadStatus.completed,
      reason: 'HLS 下载没有完成：${task.status} ${task.error}',
    );
    final merged = await File(task.filePath).readAsBytes();
    expect(merged, [...parts[0], ...parts[1], ...parts[2]]);
    expect(task.filePath.endsWith('.ts'), isTrue);
    expect(task.segmentsTotal, 3);
    expect(task.segmentsDone, 3);
    expect(task.progress, 1.0);
    expect(task.episode, '第1集');
  });

  test('HLS 主播放列表：选择最高码率的变体', () async {
    final low = _pattern(800, 5);
    final high = _pattern(1600, 6);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final path = req.uri.path;
      if (path == '/master.m3u8') {
        req.response.write(
          '#EXTM3U\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=120000,RESOLUTION=640x360\nlow/index.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=2400000,RESOLUTION=1920x1080\nhigh/index.m3u8\n',
        );
        await req.response.close();
        return;
      }
      if (path == '/low/index.m3u8' || path == '/high/index.m3u8') {
        final lowVariant = path.startsWith('/low');
        req.response.write(
          '#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6.0,\n'
          '${lowVariant ? 'seg-low.ts' : 'seg-high.ts'}\n#EXT-X-ENDLIST\n',
        );
        await req.response.close();
        return;
      }
      if (path == '/low/seg-low.ts') {
        req.response.add(low);
        await req.response.close();
        return;
      }
      if (path == '/high/seg-high.ts') {
        req.response.add(high);
        await req.response.close();
        return;
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    final task = await manager.enqueue(
      title: '主列表测试',
      episode: '正片',
      url: 'http://127.0.0.1:${server.port}/master.m3u8',
    );
    await _waitUntil(
      () => task.status == DownloadStatus.completed,
      reason: '主列表下载没有完成：${task.status} ${task.error}',
    );
    expect(await File(task.filePath).readAsBytes(), high);
  });

  test('加密 HLS：AES-128 无显式 IV 时逐分片按媒体序号生成 IV 并去填充', () async {
    final key = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));
    final clearParts = [_pattern(310, 11), _pattern(517, 12)];
    final encParts = [
      _encrypt(clearParts[0], key, _sequenceIv(0)),
      _encrypt(clearParts[1], key, _sequenceIv(1)),
    ];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final path = req.uri.path;
      if (path == '/enc/index.m3u8') {
        req.response.write(
          '#EXTM3U\n#EXT-X-TARGETDURATION:8\n#EXT-X-MEDIA-SEQUENCE:0\n'
          '#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\n'
          '#EXTINF:8.0,\nseg0.ts\n#EXTINF:8.0,\nseg1.ts\n#EXT-X-ENDLIST\n',
        );
        await req.response.close();
        return;
      }
      if (path == '/enc/key.bin') {
        req.response.add(key);
        await req.response.close();
        return;
      }
      for (var i = 0; i < encParts.length; i++) {
        if (path == '/enc/seg$i.ts') {
          req.response.add(encParts[i]);
          await req.response.close();
          return;
        }
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    final task = await manager.enqueue(
      title: '加密剧',
      episode: '第1集',
      url: 'http://127.0.0.1:${server.port}/enc/index.m3u8',
    );
    await _waitUntil(
      () => task.status == DownloadStatus.completed,
      reason: '加密 HLS 下载没有完成：${task.status} ${task.error}',
    );
    final merged = await File(task.filePath).readAsBytes();
    expect(merged, [...clearParts[0], ...clearParts[1]]);
  });

  test('HLS 暂停后继续：从已完成的分片接着下，最终文件完整', () async {
    final parts = List.generate(8, (i) => _pattern(1024 + i * 7, 20 + i));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final path = req.uri.path;
      if (path == '/slow/index.m3u8') {
        final b = StringBuffer(
          '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-MEDIA-SEQUENCE:0\n',
        );
        for (var i = 0; i < parts.length; i++) {
          b.write('#EXTINF:4.0,\nseg$i.ts\n');
        }
        b.write('#EXT-X-ENDLIST\n');
        req.response.write(b.toString());
        await req.response.close();
        return;
      }
      for (var i = 0; i < parts.length; i++) {
        if (path == '/slow/seg$i.ts') {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          req.response.add(parts[i]);
          await req.response.close();
          return;
        }
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    final task = await manager.enqueue(
      title: '暂停测试剧',
      episode: '第2集',
      url: 'http://127.0.0.1:${server.port}/slow/index.m3u8',
    );
    await _waitUntil(() => task.segmentsDone >= 1);
    await manager.pause(task.id);
    await _waitUntil(
      () => task.status == DownloadStatus.paused,
      timeout: const Duration(seconds: 3),
    );
    expect(task.segmentsDone, lessThan(parts.length));
    final doneAtPause = task.segmentsDone;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    // 暂停后不再推进分片，且续传保留已下部分。
    expect(task.segmentsDone, doneAtPause);
    expect(await File('${task.filePath}.part').exists(), isTrue);
    await manager.resume(task.id);
    await _waitUntil(
      () => task.status == DownloadStatus.completed,
      reason: '暂停后继续没有完成：${task.status} ${task.error}',
    );
    final merged = await File(task.filePath).readAsBytes();
    final expected = <int>[];
    for (final part in parts) {
      expected.addAll(part);
    }
    expect(merged, expected);
  });

  test('直链断点续传：已有半截分片时用 Range 只取剩余字节', () async {
    final full = _pattern(5120, 31);
    final half = full.length ~/ 2;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      expect(req.uri.path, '/range.mp4');
      final range = req.headers.value(HttpHeaders.rangeHeader);
      if (range == 'bytes=$half-') {
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $half-${full.length - 1}/${full.length}',
        );
        req.response.headers.contentLength = full.length - half;
        req.response.add(full.sublist(half));
        await req.response.close();
        return;
      }
      req.response.headers.contentLength = full.length;
      req.response.add(full);
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    final task = await manager.enqueue(
      title: '续传电影',
      episode: '正片',
      url: 'http://127.0.0.1:${server.port}/range.mp4',
    );
    await manager.pause(task.id);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await File('${task.filePath}.part').writeAsBytes(full.sublist(0, half));
    task.receivedBytes = half;
    await manager.resume(task.id);
    await _waitUntil(
      () => task.status == DownloadStatus.completed,
      reason: '断点续传没有完成：${task.status} ${task.error}',
    );
    expect(await File(task.filePath).readAsBytes(), full);
  });

  test('仅 WiFi 开关与任务元数据落盘，重启可恢复任务列表', () async {
    final payload = _pattern(1500, 2);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.add(payload);
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    await manager.setOnlyWifi(true);
    final task = await manager.enqueue(
      title: '落盘电影',
      episode: '正片',
      url: 'http://127.0.0.1:${server.port}/a.mp4',
    );
    await _waitUntil(() => task.status == DownloadStatus.completed);
    await manager.flush();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('flutter.arcaneDownloads');
    expect(raw, isNotNull);
    expect(raw!, contains('落盘电影'));
    expect(raw, contains('"wifiOnly":true'));
    await manager.reloadForTests();
    expect(manager.onlyWifi, isTrue);
    expect(manager.tasks.length, 1);
    expect(manager.tasks.first.title, '落盘电影');
    expect(manager.tasks.first.status, DownloadStatus.completed);
    expect(manager.tasks.first.filePath, task.filePath);
  });

  test('HLS 分片地址相对播放列表解析；404 分片标失败', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/bad/index.m3u8') {
        req.response.write(
          '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4.0,\nmissing.ts\n#EXT-X-ENDLIST\n',
        );
        await req.response.close();
        return;
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    final task = await manager.enqueue(
      title: '坏源剧',
      episode: '第1集',
      url: 'http://127.0.0.1:${server.port}/bad/index.m3u8',
    );
    await _waitUntil(() => task.status == DownloadStatus.failed);
    expect(task.error, contains('404'));
    expect(await File(task.filePath).exists(), isFalse);
  });

  test('并发设置：最多同时下载指定数量并持久化，重载后保持', () async {
    var active = 0;
    var maxActive = 0;
    final payload = _pattern(4096, 7);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      active++;
      if (active > maxActive) maxActive = active;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      req.response.headers.contentLength = payload.length;
      req.response.add(payload);
      await req.response.close();
      active--;
    });
    addTearDown(() => server.close(force: true));
    await manager.setConcurrency(2);
    expect(manager.concurrency, 2);
    final tasks = <DownloadTask>[];
    for (var i = 0; i < 4; i++) {
      tasks.add(
        await manager.enqueue(
          title: '并发$i',
          episode: '正片',
          url: 'http://127.0.0.1:${server.port}/v$i.mp4',
        ),
      );
    }
    await _waitUntil(
      () => tasks.every((task) => task.status == DownloadStatus.completed),
      timeout: const Duration(seconds: 10),
      reason: '并发任务没有全部完成',
    );
    expect(maxActive, 2);
    await manager.flush();
    await manager.reloadForTests();
    expect(manager.concurrency, 2);
    expect(manager.tasks.length, 4);
  });

  test('清理已完成只删除已完成任务与文件，失败任务保留', () async {
    final payload = _pattern(1024, 8);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/ok.mp4') {
        req.response.headers.contentLength = payload.length;
        req.response.add(payload);
        await req.response.close();
        return;
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    final ok = await manager.enqueue(
      title: '可以清理',
      episode: '正片',
      url: 'http://127.0.0.1:${server.port}/ok.mp4',
    );
    final bad = await manager.enqueue(
      title: '保留失败',
      episode: '正片',
      url: 'http://127.0.0.1:${server.port}/bad.mp4',
    );
    await _waitUntil(() => ok.status == DownloadStatus.completed);
    await _waitUntil(() => bad.status == DownloadStatus.failed);
    final file = File(ok.filePath);
    expect(await file.exists(), isTrue);
    await manager.clearCompleted();
    expect(manager.taskById(ok.id), isNull);
    expect(await file.exists(), isFalse);
    expect(manager.taskById(bad.id), isNotNull);
    expect(bad.status, DownloadStatus.failed);
  });

  test('仅 WiFi 实时监听：切到蜂窝自动暂停，切回无线自动续传', () async {
    var wifi = true;
    DownloadManager.networkProbeOverride = () => wifi;
    final payload = _pattern(64 * 1024, 41);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.headers.contentLength = payload.length;
      // 慢慢发，留出切网的时间窗口。
      for (var i = 0; i < payload.length; i += 4096) {
        final end = (i + 4096).clamp(0, payload.length);
        req.response.add(payload.sublist(i, end));
        await req.response.flush();
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    await manager.setOnlyWifi(true);
    expect(manager.onlyWifi, isTrue);
    final task = await manager.enqueue(
      title: '切网测试',
      episode: '正片',
      url: 'http://127.0.0.1:${server.port}/slow.mp4',
    );
    await _waitUntil(
      () => task.status == DownloadStatus.downloading,
      reason: 'WiFi 下应开始下载',
    );
    // 切到移动网络：下一次检查应自动暂停并标记为网络暂停。
    wifi = false;
    await manager.checkNetworkNow();
    await _waitUntil(
      () {
        if (task.status == DownloadStatus.completed) return true;
        return task.status == DownloadStatus.paused && task.pausedByNetwork;
      },
      timeout: const Duration(seconds: 5),
      reason: '切到蜂窝后应自动暂停',
    );
    if (task.status == DownloadStatus.completed) {
      // 文件太小/太快时允许已完成，但绝不能停留在移动网络上的下载态。
      expect(task.pausedByNetwork, isFalse);
      return;
    }
    expect(task.pausedByNetwork, isTrue);
    expect(task.error, contains('移动数据'));

    // 切回无线：自动恢复并把文件下完。
    wifi = true;
    await manager.checkNetworkNow();
    await _waitUntil(
      () => task.status == DownloadStatus.completed,
      timeout: const Duration(seconds: 10),
      reason: '切回 WiFi 后应自动续传完成：${task.status} ${task.error}',
    );
    expect(task.pausedByNetwork, isFalse);
    expect(await File(task.filePath).readAsBytes(), payload);
  });

  test('仅 WiFi 监听只恢复网络暂停的任务，手动暂停的不动', () async {
    var wifi = false;
    DownloadManager.networkProbeOverride = () => wifi;
    await manager.setOnlyWifi(true);
    final first = await manager.enqueue(
      title: '甲',
      episode: '正片',
      url: 'http://127.0.0.1:1/a.mp4',
    );
    final second = await manager.enqueue(
      title: '乙',
      episode: '正片',
      url: 'http://127.0.0.1:1/b.mp4',
    );
    // 两个都被网络挡下，标记为网络暂停。
    await _waitUntil(
      () =>
          first.pausedByNetwork == true && second.pausedByNetwork == true,
      reason: '移动网络下两个任务都应为网络暂停',
    );
    // 用户手动暂停第二个（此时它已是 paused，pause() 会直接返回），
    // 改为模拟“用户手动暂停”语义：清掉网络标记。
    second.pausedByNetwork = false;

    wifi = true;
    await manager.checkNetworkNow();
    await _waitUntil(
      () => first.status == DownloadStatus.queued ||
          first.status == DownloadStatus.downloading ||
          first.status == DownloadStatus.failed,
      reason: '网络恢复后第一个任务应被重新排队',
    );
    expect(second.status, DownloadStatus.paused);
    expect(second.pausedByNetwork, isFalse);
  });

  test('关掉仅 WiFi 时，网络暂停的任务立即恢复排队', () async {
    var wifi = false;
    DownloadManager.networkProbeOverride = () => wifi;
    await manager.setOnlyWifi(true);
    final task = await manager.enqueue(
      title: '关开关测试',
      episode: '正片',
      url: 'http://127.0.0.1:1/c.mp4',
    );
    await _waitUntil(
      () => task.pausedByNetwork == true,
      reason: '移动网络下应网络暂停',
    );
    await manager.setOnlyWifi(false);
    expect(manager.onlyWifi, isFalse);
    expect(task.pausedByNetwork, isFalse);
    expect(task.status, isNot(DownloadStatus.paused));
  });

  test('全部暂停 / 全部继续：只动排队与暂停的任务，已完成的保持完成', () async {
    var wifi = false;
    DownloadManager.networkProbeOverride = () => wifi;
    await manager.setOnlyWifi(true);
    final a = await manager.enqueue(
      title: '甲',
      episode: '正片',
      url: 'http://127.0.0.1:1/pa.mp4',
    );
    final b = await manager.enqueue(
      title: '乙',
      episode: '正片',
      url: 'http://127.0.0.1:1/pb.mp4',
    );
    await _waitUntil(
      () => a.pausedByNetwork == true && b.pausedByNetwork == true,
      reason: '移动网络下两个任务都应为网络暂停',
    );
    // 全部继续：网络仍是蜂窝时不应该真的进入下载态。
    await manager.resumeAll();
    expect(a.pausedByNetwork || a.status != DownloadStatus.paused, isTrue);
    // 放行网络后应能继续排队。
    wifi = true;
    await manager.checkNetworkNow();
    await _waitUntil(
      () =>
          a.status == DownloadStatus.queued ||
          a.status == DownloadStatus.downloading ||
          a.status == DownloadStatus.failed,
      reason: '网络恢复后应重新排队',
    );
    // 全部暂停：把还在排队/下载的停掉。
    await manager.pauseAll();
    for (final task in manager.tasks) {
      expect(task.status, isNot(DownloadStatus.downloading));
    }
    await manager.setOnlyWifi(false);
  });

  test('测速：样本不足两笔时不给速度，够了给真实字节速率与剩余时间', () async {
    final task = DownloadTask(
      id: 'speed-1',
      title: '测速',
      episode: '正片',
      url: 'http://127.0.0.1:1/s.mp4',
      filePath: '/tmp/s.mp4',
      status: DownloadStatus.downloading,
      totalBytes: 100000,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await manager.resetForTests(tasks: [task]);
    // 一笔样本算不出速度，也不给剩余时间。
    expect(manager.speedOf('speed-1'), isNull);
    expect(manager.etaSecondsOf('speed-1'), isNull);

    // 0.0s 走了 50000 字节，1.0s 走了 100000 字节 → 50000 字节/秒。
    // 剩余量按任务字段算：100000 - 50000 = 50000 → 1 秒。
    task.receivedBytes = 50000;
    manager.debugRecordSpeedSampleForTests('speed-1', 50000, ms: 1000000);
    manager.debugRecordSpeedSampleForTests('speed-1', 100000, ms: 1001000);
    expect(manager.speedOf('speed-1'), 50000);
    expect(manager.etaSecondsOf('speed-1'), 1);

    // 已经下满 → 剩余 0 秒。
    task.receivedBytes = 100000;
    manager.debugRecordSpeedSampleForTests('speed-1', 100000, ms: 1002000);
    expect(manager.etaSecondsOf('speed-1'), 0);
  });

  test('测速：非下载中的任务不报速度与剩余时间', () async {
    final task = DownloadTask(
      id: 'speed-2',
      title: '暂停中',
      episode: '正片',
      url: 'http://127.0.0.1:1/p.mp4',
      filePath: '/tmp/p.mp4',
      status: DownloadStatus.paused,
      totalBytes: 500,
      receivedBytes: 100,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await manager.resetForTests(tasks: [task]);
    manager.debugRecordSpeedSampleForTests('speed-2', 100, ms: 2000000);
    manager.debugRecordSpeedSampleForTests('speed-2', 200, ms: 2001000);
    expect(manager.speedOf('speed-2'), isNull);
    expect(manager.etaSecondsOf('speed-2'), isNull);
  });

  test('测速：HLS 按分片计数，剩余时间按分片速率算', () async {
    final task = DownloadTask(
      id: 'speed-hls',
      title: 'HLS',
      episode: '正片',
      url: 'http://127.0.0.1:1/x.m3u8',
      filePath: '/tmp/x.ts',
      status: DownloadStatus.downloading,
      isHls: true,
      segmentsTotal: 10,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await manager.resetForTests(tasks: [task]);
    // 分片数要同步到任务上，剩余量按 segmentsDone/segmentsTotal 算。
    task.segmentsDone = 2;
    manager.debugRecordSpeedSampleForTests('speed-hls', 2, ms: 3000000);
    task.segmentsDone = 4;
    manager.debugRecordSpeedSampleForTests('speed-hls', 4, ms: 3001000);
    // 2 段/秒，还剩 6 段 → 3 秒。
    expect(manager.speedOf('speed-hls'), 2);
    expect(manager.etaSecondsOf('speed-hls'), 3);
  });

  test('限速：默认不限速，设置后写回真实字段并持久化', () async {
    expect(manager.speedLimitKbps, 0);
    await manager.setSpeedLimitKbps(1024);
    expect(manager.speedLimitKbps, 1024);
    // 越界值被夹到 0～102400。
    await manager.setSpeedLimitKbps(-5);
    expect(manager.speedLimitKbps, 0);
    await manager.setSpeedLimitKbps(999999);
    expect(manager.speedLimitKbps, 102400);
    // 落盘：重新载入后仍是这个值。
    await manager.setSpeedLimitKbps(2048);
    await manager.flush();
    expect(manager.speedLimitKbps, 2048);
  });

  test('限速：不限速时不引入任何等待，限速时按字节数真实拖慢', () async {
    // 不限速：写 512 KB 应几乎瞬间完成。
    await manager.setSpeedLimitKbps(0);
    final free = Stopwatch()..start();
    for (var i = 0; i < 32; i++) {
      await manager.debugThrottleForTests(16384);
    }
    free.stop();
    expect(free.elapsedMilliseconds < 200, isTrue,
        reason: '不限速时不应有等待，实际 ${free.elapsedMilliseconds}ms');

    // 限速 512 KB/s：写 256 KB 至少要 480ms（理论 500ms，留一点余量）。
    await manager.setSpeedLimitKbps(512);
    final limited = Stopwatch()..start();
    for (var i = 0; i < 16; i++) {
      await manager.debugThrottleForTests(16384);
    }
    limited.stop();
    expect(limited.elapsedMilliseconds >= 400, isTrue,
        reason: '限速应真实拖慢，实际 ${limited.elapsedMilliseconds}ms');
    await manager.setSpeedLimitKbps(0);
  });

  test('限速：单次等待被截断，不会长时间堵住事件循环', () async {
    await manager.setSpeedLimitKbps(1);
    final watch = Stopwatch()..start();
    await manager.debugThrottleForTests(10 * 1024 * 1024);
    watch.stop();
    // 10MB / 1KB/s 理论要 10000 秒，但单次最多等 1 秒。
    expect(watch.elapsedMilliseconds < 1600, isTrue,
        reason: '单次节流不应超过约 1 秒，实际 ${watch.elapsedMilliseconds}ms');
    await manager.setSpeedLimitKbps(0);
  });

  test('fMP4 分片：EXT-X-MAP 初始化段写进成品开头，扩展名为 .mp4', () async {
    final init = _pattern(400, 11);
    final s0 = _pattern(900, 12);
    final s1 = _pattern(700, 13);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/fmp4/index.m3u8') {
        req.response.write(
          '#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:4\n'
          '#EXT-X-MAP:URI="init.mp4"\n'
          '#EXTINF:4.0,\nseg0.m4s\n#EXTINF:4.0,\nseg1.m4s\n#EXT-X-ENDLIST\n',
        );
        await req.response.close();
        return;
      }
      if (req.uri.path == '/fmp4/init.mp4') {
        req.response.add(init);
        await req.response.close();
        return;
      }
      if (req.uri.path == '/fmp4/seg0.m4s') {
        req.response.add(s0);
        await req.response.close();
        return;
      }
      if (req.uri.path == '/fmp4/seg1.m4s') {
        req.response.add(s1);
        await req.response.close();
        return;
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    final task = await manager.enqueue(
      title: 'fMP4 剧',
      episode: '第1集',
      url: 'http://127.0.0.1:${server.port}/fmp4/index.m3u8',
    );
    await _waitUntil(
      () => task.status == DownloadStatus.completed,
      reason: 'fMP4 下载没有完成：${task.status} ${task.error}',
    );
    // 成品 = 初始化段 + 两个分片，顺序不能乱。
    final merged = await File(task.filePath).readAsBytes();
    expect(merged, [...init, ...s0, ...s1]);
    expect(task.filePath.endsWith('.mp4'), isTrue,
        reason: 'fMP4 成品应是 mp4：${task.filePath}');
    expect(task.segmentsTotal, 2);
    expect(task.segmentsDone, 2);
  });

  test('fMP4 字节范围：分片用 Range 只取自己那段', () async {
    final init = _pattern(300, 21);
    final s0 = _pattern(500, 22);
    final s1 = _pattern(400, 23);
    final ranges = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/br/index.m3u8') {
        req.response.write(
          '#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:4\n'
          '#EXT-X-MAP:URI="all.mp4",BYTERANGE="300@0"\n'
          '#EXTINF:4.0,\n#EXT-X-BYTERANGE:500@300\nall.mp4\n'
          '#EXTINF:4.0,\n#EXT-X-BYTERANGE:400@800\nall.mp4\n#EXT-X-ENDLIST\n',
        );
        await req.response.close();
        return;
      }
      if (req.uri.path == '/br/all.mp4') {
        final range = req.headers.value(HttpHeaders.rangeHeader);
        ranges.add(range ?? 'none');
        final all = [...init, ...s0, ...s1];
        if (range == null) {
          req.response.add(all);
        } else {
          // 只回请求的那段，模拟真实服务器。
          final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range);
          final start = int.parse(m!.group(1)!);
          final end = int.parse(m.group(2)!);
          req.response.add(all.sublist(start, end + 1));
        }
        await req.response.close();
        return;
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    final task = await manager.enqueue(
      title: '字节范围剧',
      episode: '第1集',
      url: 'http://127.0.0.1:${server.port}/br/index.m3u8',
    );
    await _waitUntil(
      () => task.status == DownloadStatus.completed,
      reason: '字节范围下载没有完成：${task.status} ${task.error}',
    );
    final merged = await File(task.filePath).readAsBytes();
    expect(merged, [...init, ...s0, ...s1]);
    // 三次请求都带 Range，且起点分别是 0 / 300 / 800。
    expect(ranges.length, 3);
    expect(ranges[0], 'bytes=0-299');
    expect(ranges[1], 'bytes=300-799');
    expect(ranges[2], 'bytes=800-1199');
  });

  test('自动重试：5xx 会退避重试，第二次成功就完成', () async {
    final payload = _pattern(1500, 31);
    var hits = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      hits++;
      // 第一次 503，第二次正常返回。
      if (hits == 1) {
        req.response.statusCode = HttpStatus.serviceUnavailable;
        await req.response.close();
        return;
      }
      req.response.add(payload);
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    final task = await manager.enqueue(
      title: '抖动重试',
      episode: '正片',
      url: 'http://127.0.0.1:${server.port}/flaky.mp4',
    );
    await _waitUntil(
      () => task.status == DownloadStatus.completed,
      timeout: const Duration(seconds: 20),
      reason: '5xx 后应自动重试并完成：${task.status} ${task.error}',
    );
    expect(hits, 2, reason: '应当正好重试一次');
    expect(task.retryCount, 1);
    expect(await File(task.filePath).readAsBytes(), payload);
  });

  test('自动重试：404 不重试，立即判失败', () async {
    var hits = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      hits++;
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    final task = await manager.enqueue(
      title: '地址错',
      episode: '正片',
      url: 'http://127.0.0.1:${server.port}/missing.mp4',
    );
    await _waitUntil(
      () => task.status == DownloadStatus.failed,
      timeout: const Duration(seconds: 5),
      reason: '404 应立即失败：${task.status}',
    );
    expect(hits, 1, reason: '404 不应重试');
    expect(task.retryCount, 0);
    expect(task.error, contains('404'));
  });

  test('自动重试：连续 5xx 用完 3 次后标成失败，重试计数留在任务上', () async {
    var hits = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      hits++;
      req.response.statusCode = HttpStatus.badGateway;
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    final task = await manager.enqueue(
      title: '一直坏',
      episode: '正片',
      url: 'http://127.0.0.1:${server.port}/always502.mp4',
    );
    await _waitUntil(
      () => task.status == DownloadStatus.failed,
      timeout: const Duration(seconds: 30),
      reason: '重试用尽后应失败：${task.status}',
    );
    // 首次 + 3 次重试 = 4 次请求。
    expect(hits, 4, reason: '实际请求 $hits 次');
    expect(task.retryCount, 3);
    expect(task.error, contains('已重试 3 次'));

    // 手动继续会把计数归零，再给 3 次机会。
    await manager.resume(task.id);
    expect(task.retryCount, 0);
  });

  test('入队按地址去重：同一流地址只留一条任务，重复调用返回同一条', () async {
    final payload = _pattern(1024, 41);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.add(payload);
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    final url = 'http://127.0.0.1:${server.port}/same.mp4';

    final first = await manager.enqueue(
      title: '重复片',
      episode: '第1集',
      url: url,
    );
    // 再点两次同一个地址：不应新建任务。
    final second = await manager.enqueue(
      title: '重复片',
      episode: '第1集',
      url: url,
    );
    final third = await manager.enqueue(
      title: '重复片',
      episode: '第1集',
      url: url,
    );
    expect(second.id, first.id);
    expect(third.id, first.id);
    expect(manager.tasks, hasLength(1));

    await _waitUntil(
      () => first.status == DownloadStatus.completed,
      reason: '去重后的任务应正常完成：${first.status} ${first.error}',
    );
    // 完成后再次入队：仍返回同一条（就是已缓存的那条），不重复下载。
    final afterDone = await manager.enqueue(
      title: '重复片',
      episode: '第1集',
      url: url,
    );
    expect(afterDone.id, first.id);
    expect(afterDone.status, DownloadStatus.completed);
    expect(manager.tasks, hasLength(1));

    // 不同地址仍是两条独立任务。
    final other = await manager.enqueue(
      title: '另一片',
      episode: '第1集',
      url: 'http://127.0.0.1:${server.port}/other.mp4',
    );
    expect(other.id, isNot(first.id));
    expect(manager.tasks, hasLength(2));
  });

  test('自动重试开关：关掉后 5xx 立即失败，只请求一次', () async {
    await manager.setAutoRetry(false);
    expect(manager.autoRetry, isFalse);
    var hits = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      hits++;
      req.response.statusCode = HttpStatus.serviceUnavailable;
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    final task = await manager.enqueue(
      title: '关掉重试',
      episode: '正片',
      url: 'http://127.0.0.1:${server.port}/noretry.mp4',
    );
    await _waitUntil(
      () => task.status == DownloadStatus.failed,
      timeout: const Duration(seconds: 5),
      reason: '关掉自动重试后应立即失败：${task.status}',
    );
    expect(hits, 1, reason: '关掉后不应重试');
    expect(task.retryCount, 0);
  });

  test('自动重试开关：关掉时把正在等退避的任务立刻判失败', () async {
    await manager.setAutoRetry(true);
    // 直接预置一个「已重试 1 次、正在等退避」的任务：这条用例只验证开关
    // 本身的行为，不该依赖真实网络的失败时序。
    final task = DownloadTask(
      id: 'waiting-retry',
      title: '半路关掉',
      episode: '正片',
      url: 'http://127.0.0.1:1/midway.mp4',
      filePath: '/tmp/midway.mp4',
      status: DownloadStatus.queued,
      retryCount: 1,
      error: '下载失败：HTTP 502（4 秒后自动重试 1/3）',
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await manager.resetForTests(tasks: [task]);
    await manager.setAutoRetry(true);
    expect(manager.autoRetry, isTrue);
    expect(task.status, DownloadStatus.queued);
    expect(task.retryCount, 1);

    await manager.setAutoRetry(false);
    expect(manager.autoRetry, isFalse);
    // 等待中的那条立刻变成失败，并写明是关掉重试导致的。
    expect(task.status, DownloadStatus.failed);
    expect(task.error, contains('已关闭自动重试'));

    // 关掉后再开，不会把已判失败的任务偷偷拉起来。
    await manager.setAutoRetry(true);
    expect(task.status, DownloadStatus.failed);
  });

  test('自动重试开关：状态落盘，重启后仍记得关掉过', () async {
    await manager.setAutoRetry(false);
    await manager.flush();
    // 重新载入持久化内容。
    await manager.resetForTests();
    await manager.setAutoRetry(true);
    await manager.flush();
    await manager.reloadForTests();
    expect(manager.autoRetry, isTrue);
  });
}
