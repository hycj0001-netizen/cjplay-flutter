import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/services/download_manager.dart';
import 'package:lai_cui_ba/ui/pages/arcane_cache_page.dart';

Uint8List _pattern(int length, int seed) => Uint8List.fromList(
  List<int>.generate(length, (i) => (i * 17 + seed) & 0xff),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  final manager = DownloadManager.instance;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('cjplay_cache_ui_');
    await manager.resetForTests(directory: tempDir);
  });

  tearDown(() async {
    await manager.resetForTests(directory: null);
    try {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    } on Object {
      // 清理失败不影响测试结论。
    }
  });

  Future<void> pumpPage(WidgetTester tester, {void Function(DownloadTask)? onPlay}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ArcaneCachePage(onPlayTask: onPlay)),
      ),
    );
    await tester.pumpAndSettle();
  }


  /// 占用统计要真实读盘：必须在 runAsync 里泵页面，fake async 下这次 IO 永远
  /// 不会完成，页面会停在「正在统计缓存占用…」。
  Future<void> pumpPageAwaitingStats(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ArcaneCachePage())),
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('缓存页空态：安卓原版文案、仅 WiFi 开关可切换', (tester) async {
    await pumpPage(tester);
    expect(find.byKey(const ValueKey('arcane-cache-title')), findsOneWidget);
    expect(find.text('缓存'), findsOneWidget);
    expect(find.text('仅 WiFi 下载'), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-cache-empty-title')), findsOneWidget);
    expect(find.text('还没有缓存的剧集'), findsOneWidget);
    expect(find.byType(CupertinoSwitch), findsOneWidget);
    expect(manager.onlyWifi, isFalse);
    await tester.tap(find.byKey(const ValueKey('arcane-cache-wifi-switch')));
    await tester.pumpAndSettle();
    expect(manager.onlyWifi, isTrue);
    await tester.tap(find.byKey(const ValueKey('arcane-cache-wifi-switch')));
    await tester.pumpAndSettle();
    expect(manager.onlyWifi, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('缓存页展示已完成任务、大小与播放按钮并回调本地播放', (tester) async {
    final payload = _pattern(20000, 4);
    late HttpServer server;
    await tester.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        req.response.headers.contentLength = payload.length;
        req.response.add(payload);
        await req.response.close();
      });
    });
    addTearDown(() async => server.close(force: true));
    late DownloadTask task;
    await tester.runAsync(() async {
      task = await manager.enqueue(
        title: '缓存电影',
        episode: '正片',
        url: 'http://127.0.0.1:${server.port}/movie.mp4',
      );
      final deadline = DateTime.now().add(const Duration(seconds: 6));
      while (task.status != DownloadStatus.completed &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
      await manager.flush();
    });
    expect(task.status, DownloadStatus.completed);
    await manager.flush();
    DownloadTask? played;
    await pumpPage(tester, onPlay: (t) => played = t);
    expect(find.text('缓存电影'), findsOneWidget);
    expect(find.text('已完成'), findsOneWidget);
    expect(find.text('正片'), findsOneWidget);
    expect(find.byKey(ValueKey('arcane-cache-task-${task.id}')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-cache-empty-title')), findsNothing);
    await tester.tap(find.byKey(ValueKey('arcane-cache-play-${task.id}')));
    await tester.pump();
    expect(played?.id, task.id);
    expect(tester.takeException(), isNull);
  });

  testWidgets('缓存页失败任务显示中文原因，删除需确认并回到空态', (tester) async {
    late HttpServer server;
    await tester.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      });
    });
    addTearDown(() async => server.close(force: true));
    late DownloadTask task;
    await tester.runAsync(() async {
      task = await manager.enqueue(
        title: '坏源剧集',
        episode: '第3集',
        url: 'http://127.0.0.1:${server.port}/missing.m3u8',
      );
      final deadline = DateTime.now().add(const Duration(seconds: 6));
      while (task.status != DownloadStatus.failed &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
      await manager.flush();
    });
    expect(task.status, DownloadStatus.failed);
    await manager.flush();
    await pumpPage(tester);
    expect(find.text('坏源剧集'), findsOneWidget);
    expect(find.text('下载失败'), findsOneWidget);
    expect(find.textContaining('404'), findsWidgets);
    expect(find.text('重试'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('arcane-cache-remove-${task.id}')));
    await tester.pumpAndSettle();
    expect(find.text('删除缓存'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('arcane-cache-delete-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('坏源剧集'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('arcane-cache-remove-${task.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('arcane-cache-delete-confirm')));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();
    expect(find.text('坏源剧集'), findsNothing);
    expect(find.text('还没有缓存的剧集'), findsOneWidget);
    await manager.flush();
    expect(tester.takeException(), isNull);
  });

  testWidgets('下载中的 HLS 任务可暂停、继续并从已完成分片续传', (tester) async {
    final parts = List.generate(6, (i) => _pattern(1500 + i * 9, 50 + i));
    late HttpServer server;
    await tester.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final path = req.uri.path;
        if (path == '/ui/index.m3u8') {
          final b = StringBuffer(
            '#EXTM3U\n#EXT-X-TARGETDURATION:5\n#EXT-X-MEDIA-SEQUENCE:0\n',
          );
          for (var i = 0; i < parts.length; i++) {
            b.write('#EXTINF:5.0,\nseg$i.ts\n');
          }
          b.write('#EXT-X-ENDLIST\n');
          req.response.write(b.toString());
          await req.response.close();
          return;
        }
        for (var i = 0; i < parts.length; i++) {
          if (path == '/ui/seg$i.ts') {
            await Future<void>.delayed(const Duration(milliseconds: 90));
            req.response.add(parts[i]);
            await req.response.close();
            return;
          }
        }
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      });
    });
    addTearDown(() async => server.close(force: true));
    late DownloadTask task;
    await tester.runAsync(() async {
      task = await manager.enqueue(
        title: '缓存短剧',
        episode: '第1集',
        url: 'http://127.0.0.1:${server.port}/ui/index.m3u8',
      );
      final deadline = DateTime.now().add(const Duration(seconds: 6));
      while (task.segmentsDone < 1 &&
          task.status != DownloadStatus.failed &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
    });
    expect(task.segmentsDone, greaterThanOrEqualTo(1));
    await pumpPage(tester);
    expect(find.text('下载中'), findsOneWidget);
    expect(find.text('暂停'), findsOneWidget);
    expect(find.byKey(ValueKey('arcane-cache-task-${task.id}')), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('arcane-cache-pause-${task.id}')));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });
    await tester.pump();
    expect(task.status, DownloadStatus.paused);
    expect(find.text('已暂停'), findsOneWidget);
    expect(find.text('继续'), findsOneWidget);
    final doneAtPause = task.segmentsDone;
    expect(
      find.byKey(ValueKey('arcane-cache-resume-${task.id}')),
      findsOneWidget,
    );
    // 真实续传在真实异步环境里执行，避免界面断言测试的假时钟拖住网络超时计时器。
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await manager.resume(task.id);
      final deadline = DateTime.now().add(const Duration(seconds: 8));
      while (task.status != DownloadStatus.completed &&
          task.status != DownloadStatus.failed &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await manager.flush();
    });
    expect(task.status, DownloadStatus.completed);
    expect(task.segmentsDone, parts.length);
    expect(task.segmentsDone, greaterThanOrEqualTo(doneAtPause));
    await tester.pump();
    expect(find.text('已完成'), findsOneWidget);
    await tester.runAsync(() async => manager.flush());
    expect(tester.takeException(), isNull);
  });

  testWidgets('320 宽窄屏缓存页不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ArcaneCachePage())),
    );
    await tester.pumpAndSettle();
    expect(find.text('还没有缓存的剧集'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('缓存页并发选择：同时下载 1/2/3 项可切换并写回下载管理器', (tester) async {
    await pumpPage(tester);
    expect(find.text('同时下载'), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-cache-concurrency-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-cache-concurrency-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-cache-concurrency-3')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-cache-clear-completed')), findsOneWidget);
    expect(manager.concurrency, 1);
    await tester.tap(find.byKey(const ValueKey('arcane-cache-concurrency-2')));
    await tester.pumpAndSettle();
    expect(manager.concurrency, 2);
    await tester.runAsync(() async => manager.flush());
    expect(tester.takeException(), isNull);
  });

  testWidgets('缓存页显示真实占用：已完成文件数与磁盘体积', (tester) async {
    final payload = _pattern(20000, 6);
    late HttpServer server;
    await tester.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        req.response.headers.contentLength = payload.length;
        req.response.add(payload);
        await req.response.close();
      });
    });
    addTearDown(() async => server.close(force: true));

    late DownloadTask task;
    await tester.runAsync(() async {
      task = await manager.enqueue(
        title: '占用统计电影',
        episode: '正片',
        url: 'http://127.0.0.1:${server.port}/size.mp4',
      );
      final deadline = DateTime.now().add(const Duration(seconds: 6));
      while (task.status != DownloadStatus.completed &&
          task.status != DownloadStatus.failed &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
      await manager.flush();
    });
    expect(task.status, DownloadStatus.completed);

    await pumpPageAwaitingStats(tester);

    expect(find.byKey(const ValueKey('arcane-cache-stats')), findsOneWidget);
    expect(find.textContaining('已缓存 1 个文件'), findsOneWidget);
    expect(find.textContaining('19.5 KB'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('缓存页空占用：没有已完成文件时如实说明', (tester) async {
    await pumpPageAwaitingStats(tester);
    expect(find.byKey(const ValueKey('arcane-cache-stats-text')), findsOneWidget);
    expect(find.text('还没有已完成的缓存文件'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('缓存页批量按钮：全部暂停 / 全部继续按任务状态启用', (tester) async {
    await pumpPageAwaitingStats(tester);
    final pauseAll = find.byKey(const ValueKey('arcane-cache-pause-all'));
    final resumeAll = find.byKey(const ValueKey('arcane-cache-resume-all'));
    await tester.scrollUntilVisible(
      pauseAll,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(pauseAll, findsOneWidget);
    expect(resumeAll, findsOneWidget);
    // 没有任务时两个按钮都是禁用态。
    expect(tester.widget<TextButton>(pauseAll).onPressed, isNull);
    expect(tester.widget<TextButton>(resumeAll).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('缓存页筛选：按状态过滤任务，全部可回退', (tester) async {
    await pumpPageAwaitingStats(tester);
    // key 保持稳定（不带计数），计数在可见文字里。
    expect(find.byKey(const ValueKey('arcane-cache-filter-全部')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-cache-filter-下载中')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-cache-filter-已完成')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-cache-filter-失败')), findsOneWidget);
    expect(find.text('全部 0'), findsOneWidget);
    // 没有任务时点「失败」筛选：空态要说明是这个状态下没有，不是没缓存。
    await tester.tap(find.byKey(const ValueKey('arcane-cache-filter-失败')));
    await tester.pumpAndSettle();
    expect(find.text('这个状态下没有任务'), findsOneWidget);
    // 空态说明在标题下方 8px，可能刚好落在视口之外；ListView 是懒构建的，
    // 先滚进去再断言。
    await tester.scrollUntilVisible(
      find.textContaining('切换上面的'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('切换上面的'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('arcane-cache-filter-全部')));
    await tester.pumpAndSettle();
    expect(find.text('还没有缓存的剧集'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('缓存页区分「等待重试」与普通排队：文案带次数', (tester) async {
    // 预置两个任务：一个普通排队，一个已重试 2 次在等退避。
    final plain = DownloadTask(
      id: 'q-plain',
      title: '普通排队片',
      episode: '正片',
      url: 'http://127.0.0.1:1/a.mp4',
      filePath: '${tempDir.path}/a.mp4',
      status: DownloadStatus.queued,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    final waiting = DownloadTask(
      id: 'q-retry',
      title: '等待重试片',
      episode: '正片',
      url: 'http://127.0.0.1:1/b.mp4',
      filePath: '${tempDir.path}/b.mp4',
      status: DownloadStatus.queued,
      retryCount: 2,
      error: '下载失败：HTTP 502（4 秒后自动重试 2/3）',
      createdAt: DateTime.now().millisecondsSinceEpoch + 1,
    );
    // 只放进内存，不要让调度器真的去连接 127.0.0.1:1。
    await tester.runAsync(() async {
      await manager.resetForTests(
        directory: tempDir,
        tasks: [plain, waiting],
      );
      await manager.pauseAll();
    });
    // pauseAll 会把 queued 改成 paused，这里按测试目标恢复成需要的状态。
    plain.status = DownloadStatus.queued;
    waiting.status = DownloadStatus.queued;
    waiting.retryCount = 2;

    await pumpPageAwaitingStats(tester);

    expect(find.text('排队中'), findsOneWidget);
    expect(find.text('等待重试 2/3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('缓存页排序：按体积最大 / 按状态，并写进偏好', (tester) async {
    // 三个任务：体积不同、状态不同、加入时间不同。
    final small = DownloadTask(
      id: 's-small',
      title: '小文件',
      episode: '正片',
      url: 'http://127.0.0.1:1/s.mp4',
      filePath: '${tempDir.path}/s.mp4',
      status: DownloadStatus.completed,
      receivedBytes: 100,
      totalBytes: 100,
      createdAt: 3000,
    );
    final big = DownloadTask(
      id: 's-big',
      title: '大文件',
      episode: '正片',
      url: 'http://127.0.0.1:1/b.mp4',
      filePath: '${tempDir.path}/b.mp4',
      status: DownloadStatus.failed,
      receivedBytes: 900,
      totalBytes: 900,
      createdAt: 1000,
    );
    final mid = DownloadTask(
      id: 's-mid',
      title: '中等文件',
      episode: '正片',
      url: 'http://127.0.0.1:1/m.mp4',
      filePath: '${tempDir.path}/m.mp4',
      status: DownloadStatus.paused,
      receivedBytes: 500,
      totalBytes: 500,
      createdAt: 2000,
    );
    await tester.runAsync(() async {
      await manager.resetForTests(
        directory: tempDir,
        tasks: [small, big, mid],
      );
    });

    await pumpPageAwaitingStats(tester);

    /// 按任务容器的 key 读出真实渲染顺序，避免把统计行之类的文本算进来。
    List<String> order() => tester
        .widgetList<Container>(find.byType(Container))
        .map((w) => w.key)
        .whereType<ValueKey<String>>()
        .map((k) => k.value)
        .where((v) => v.startsWith('arcane-cache-task-'))
        .map((v) => v.substring('arcane-cache-task-'.length))
        .toList();

    // 默认「最近加入」：createdAt 3000 的小文件在最前。
    expect(order(), ['s-small', 's-mid', 's-big']);

    // 切「体积最大」：900 > 500 > 100。
    await tester.tap(find.byKey(const ValueKey('arcane-cache-sort-largest')));
    await tester.pumpAndSettle();
    expect(order(), ['s-big', 's-mid', 's-small']);

    // 切「按状态」：失败(2) → 已完成(3) → 已暂停(4)。
    await tester.tap(find.byKey(const ValueKey('arcane-cache-sort-status')));
    await tester.pumpAndSettle();
    expect(order(), ['s-big', 's-small', 's-mid']);

    // 偏好落盘，重进页面按上次的选择排序。
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('flutter.arcaneCacheSort'), 'status');
    expect(tester.takeException(), isNull);
  });
}
