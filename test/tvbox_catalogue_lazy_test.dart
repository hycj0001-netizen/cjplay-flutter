import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/source_host.dart';
import 'package:lai_cui_ba/services/tvbox_catalogue.dart';
import 'package:lai_cui_ba/services/tvbox_source.dart';

import 'support/fake_py_host.dart';

/// The home page used to fetch every category up front and wait for all of
/// them on one serial JNI worker. These tests pin the lazy contract: the first
/// paint asks for a small batch only, and the rest come on demand.
void main() {
  const classCount = 11;
  final classes = [
    for (var i = 0; i < classCount; i++)
      {'type_id': 't$i', 'type_name': '分类$i'},
  ];

  FakePyHost hostWithCategories() => FakePyHost(
        bodies: {
          'home': (_) => jsonEncode({'class': classes}),
          'category': (args) => jsonEncode({
                'list': [
                  {'vod_id': 'v${args[0]}', 'vod_name': '片${args[0]}'},
                ],
              }),
        },
      );

  TvBoxSource sourceOf(FakePyHost host) => TvBoxSource(
        host: host,
        key: 'k',
        path: 'main.py',
      );

  test('first paint fetches the source once and only the first batch', () async {
    final host = hostWithCategories();
    final catalogue = TvBoxCatalogue(sourceOf(host));

    final first = await catalogue.load();

    expect(first.ok, isTrue);
    expect(first.sections.length, TvBoxCatalogue.firstBatch);
    expect(
      host.calls.where((m) => m == 'category').length,
      TvBoxCatalogue.firstBatch,
    );
    expect(catalogue.hasMore, isTrue);
  });

  test('loadMore appends the next batch and reports when exhausted', () async {
    final host = hostWithCategories();
    final catalogue = TvBoxCatalogue(sourceOf(host));
    await catalogue.load();

    final more = await catalogue.loadMore();
    expect(more, isNotNull);
    expect(more!.sections.length, TvBoxCatalogue.nextBatch);
    expect(more.sections.first.title,
        '分类${TvBoxCatalogue.firstBatch}');

    // Drain the rest: (11 - 5 - 4) = 2 categories in the final batch.
    final last = await catalogue.loadMore();
    expect(last!.sections.length, 2);
    expect(catalogue.hasMore, isFalse);
    expect(await catalogue.loadMore(), isNull);

    // Every category was asked for exactly once across the three batches.
    expect(host.calls.where((m) => m == 'category').length, classCount);
  });

  test('categories with no titles are skipped without ending pagination',
      () async {
    final host = FakePyHost(
      bodies: {
        'home': (_) => jsonEncode({
              'class': [
                {'type_id': 't0', 'type_name': '空分类'},
                {'type_id': 't1', 'type_name': '有片分类'},
              ],
            }),
        'category': (args) => jsonEncode({
              'list': args[0] == 't0'
                  ? []
                  : [
                      {'vod_id': 'v1', 'vod_name': '片1'},
                    ],
            }),
      },
    );
    final catalogue = TvBoxCatalogue(sourceOf(host));

    final first = await catalogue.load(count: 2);

    expect(first.sections.map((e) => e.title), ['有片分类']);
    expect(catalogue.hasMore, isFalse);
  });

  test('a source that answers with no categories is not a failed refresh',
      () async {
    final host = FakePyHost(
      bodies: {'home': (_) => jsonEncode({'class': []})},
    );
    final catalogue = TvBoxCatalogue(sourceOf(host));

    final feed = await catalogue.load();

    expect(feed.ok, isTrue);
    expect(feed.sections, isEmpty);
    expect(feed.note, '这个源没有返回分类');
    expect(catalogue.hasMore, isFalse);
  });

  test('a host that never answers is still a failure', () async {
    final host = FakePyHost(
      bodies: {'home': (_) => throw StateError('源没起来')},
    );
    final catalogue = TvBoxCatalogue(sourceOf(host));

    final feed = await catalogue.load();

    expect(feed.ok, isFalse);
    expect(feed.error, '这个源这次没答上来');
  });

  test('a dead category does not block the other rails', () async {
    final host = FakePyHost(
      bodies: {
        'home': (_) => jsonEncode({
              'class': [
                {'type_id': 't0', 'type_name': '坏分类'},
                {'type_id': 't1', 'type_name': '好分类'},
              ],
            }),
        'category': (args) {
          if (args[0] == 't0') throw StateError('源挂了');
          return jsonEncode({
            'list': [
              {'vod_id': 'v1', 'vod_name': '片1'},
            ],
          });
        },
      },
    );
    final catalogue = TvBoxCatalogue(sourceOf(host));

    final feed = await catalogue.load(count: 2);

    expect(feed.sections.map((e) => e.title), ['好分类']);
  });

  test('a failure names what went wrong, not a blanket excuse', () {
    // An expired budget and a refused host are different problems with
    // different remedies; the page prints whichever one happened, prefixed by
    // the site it happened on.
    expect(
      tvboxHomeFailure(
        TimeoutException('', const Duration(seconds: 8)),
        siteName: '二小4k网盘',
      ),
      '二小4k网盘 在 8 秒内没有响应',
    );
    expect(
      tvboxHomeFailure(
        const SourceHostException('连不上兼容宿主：Connection refused'),
        siteName: '二小4k网盘',
      ),
      '二小4k网盘 连不上兼容宿主：Connection refused',
    );
    // A crashed spider and an unparsed body stay unnamed: 「没答上来」 is
    // already accurate, and an exception dump would only be noise on screen.
    expect(tvboxHomeFailure(StateError('源挂了')), '这个源这次没答上来');
    expect(tvboxHomeFailure(null), '这个源这次没答上来');
  });

  test('a host that drops the call says so on the page', () async {
    final host = FakePyHost(
      bodies: {
        'home': (_) =>
            throw const SourceHostException('连不上兼容宿主：Connection refused'),
      },
    );
    final catalogue = TvBoxCatalogue(sourceOf(host), siteName: '二小4k网盘');

    final feed = await catalogue.load();

    expect(feed.ok, isFalse);
    expect(feed.error, '二小4k网盘 连不上兼容宿主：Connection refused');
  });

  test('dead categories are not reported as empty ones', () async {
    final host = FakePyHost(
      bodies: {
        'home': (_) => jsonEncode({
              'class': [
                {'type_id': 't0', 'type_name': '分类0'},
              ],
            }),
        'category': (_) => throw const SourceHostException('兼容宿主拒绝了请求（403）'),
      },
    );
    final catalogue = TvBoxCatalogue(sourceOf(host), siteName: '二小4k网盘');

    final feed = await catalogue.load(count: 1);

    // 「前 1 个分类下暂时没有片单」 would have sent the user looking for
    // content that was never fetched.
    expect(feed.error, '二小4k网盘 兼容宿主拒绝了请求（403）');
  });

  test('serial host fetches categories one at a time and reports each rail',
      () async {
    final host = _ScriptedHost(
      serial: true,
      delay: const Duration(milliseconds: 5),
      bodies: {
        'home': (_) => jsonEncode({'class': classes}),
        'category': (args) => jsonEncode({
              'list': [
                {'vod_id': 'v${args[0]}', 'vod_name': '片${args[0]}'},
              ],
            }),
      },
    );
    final catalogue = TvBoxCatalogue(sourceOf(host));
    final progress = <int>[];

    final feed = await catalogue.load(
      onProgress: (sections) => progress.add(sections.length),
    );

    // 串行宿主（Node `.js` 站点 / TVBox 兼容环境）一次只处理一个请求：
    // 分批发出去只会让后面的分类在队列里超过预算，被当成空分类丢掉。
    expect(host.maxActive, 1);
    expect(host.asked, ['t0', 't1', 't2', 't3', 't4']);
    expect(feed.sections.map((e) => e.title),
        ['分类0', '分类1', '分类2', '分类3', '分类4']);
    // 每完成一个分类就报一次，页面可以立刻画出前面的 rail。
    expect(progress, [1, 2, 3, 4, 5]);
  });

  test('parallel host still fetches a batch concurrently', () async {
    final gate = Completer<void>();
    final host = _ScriptedHost(
      bodies: {
        'home': (_) => jsonEncode({'class': classes}),
        'category': (args) => jsonEncode({
              'list': [
                {'vod_id': 'v${args[0]}', 'vod_name': '片${args[0]}'},
              ],
            }),
      },
      hold: gate,
    );
    final catalogue = TvBoxCatalogue(sourceOf(host));

    final loading = catalogue.load();
    for (var i = 0; i < 50 && host.asked.length < TvBoxCatalogue.firstBatch; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(host.maxActive, greaterThan(1));
    expect(host.asked.length, TvBoxCatalogue.firstBatch);

    gate.complete();
    final feed = await loading;
    expect(feed.sections.length, TvBoxCatalogue.firstBatch);
  });

  test('a category that fails once is retried before its rail is dropped',
      () async {
    final host = _ScriptedHost(
      failFirst: true,
      bodies: {
        'home': (_) => jsonEncode({'class': classes}),
        'category': (args) => jsonEncode({
              'list': [
                {'vod_id': 'v${args[0]}', 'vod_name': '片${args[0]}'},
              ],
            }),
      },
    );

    final feed = await TvBoxCatalogue(sourceOf(host)).load(count: 2);

    expect(feed.sections.map((e) => e.title), ['分类0', '分类1']);
    expect(host.attempts['t0'], 2);
    expect(host.attempts['t1'], 2);
  });

  test('a category that times out is not retried on a serial host', () async {
    final host = _ScriptedHost(
      serial: true,
      timeoutTids: const {'t0'},
      bodies: {
        'home': (_) => jsonEncode({'class': classes}),
        'category': (args) => jsonEncode({
              'list': [
                {'vod_id': 'v${args[0]}', 'vod_name': '片${args[0]}'},
              ],
            }),
      },
    );
    final catalogue = TvBoxCatalogue(sourceOf(host));

    final feed = await catalogue.load(count: 2);

    // 已超时的分类不会重试：再等一轮只会继续占住串行队列。
    expect(feed.sections.map((e) => e.title), ['分类1']);
    expect(host.attempts['t0'], 1);
    expect(host.attempts['t1'], 1);
    expect(catalogue.lastBatchStalled, isTrue);
  });

  test('serial batch stops at its budget and leaves the rest for loadMore',
      () async {
    final host = _ScriptedHost(
      serial: true,
      delay: const Duration(milliseconds: 40),
      bodies: {
        'home': (_) => jsonEncode({'class': classes}),
        'category': (args) => jsonEncode({
              'list': [
                {'vod_id': 'v${args[0]}', 'vod_name': '片${args[0]}'},
              ],
            }),
      },
    );
    final catalogue = TvBoxCatalogue(sourceOf(host));

    final first = await catalogue.load(
      count: 3,
      batchBudget: const Duration(milliseconds: 30),
    );

    // 第一个分类已完成的 rail 保留，游标退回到未发送的分类。
    expect(first.sections.map((e) => e.title), ['分类0']);
    expect(host.asked, ['t0']);
    expect(catalogue.hasMore, isTrue);
    expect(catalogue.lastBatchStalled, isTrue);

    final more = await catalogue.loadMore(
      count: 2,
      batchBudget: const Duration(seconds: 5),
    );
    expect(more!.sections.map((e) => e.title), ['分类1', '分类2']);
    expect(host.asked, ['t0', 't1', 't2']);
    expect(catalogue.lastBatchStalled, isFalse);
  });

  test('cancel stops an abandoned batch from sending further categories',
      () async {
    final gate = Completer<void>();
    final host = _ScriptedHost(
      serial: true,
      hold: gate,
      bodies: {
        'home': (_) => jsonEncode({'class': classes}),
        'category': (args) => jsonEncode({
              'list': [
                {'vod_id': 'v${args[0]}', 'vod_name': '片${args[0]}'},
              ],
            }),
      },
    );
    final catalogue = TvBoxCatalogue(sourceOf(host));

    final loading = catalogue.load();
    for (var i = 0; i < 50 && host.asked.isEmpty; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(host.asked, ['t0']);
    catalogue.cancel();
    gate.complete();
    final feed = await loading;

    // 切换平台后旧批次不应继续往宿主队列塞请求。
    expect(host.asked, ['t0']);
    expect(feed.sections, isEmpty);
  });
}

/// A [FakePyHost] whose calls can be held, delayed or failed on demand so the
/// catalogue's scheduling contract is observable.
class _ScriptedHost extends FakePyHost {
  _ScriptedHost({
    required super.bodies,
    this.serial = false,
    this.delay = Duration.zero,
    this.hold,
    this.failFirst = false,
    this.timeoutTids = const {},
  });

  final bool serial;
  final Duration delay;
  Completer<void>? hold;
  final bool failFirst;
  final Set<String> timeoutTids;

  final List<String> asked = [];
  final Map<String, int> attempts = {};
  int active = 0;
  int maxActive = 0;

  @override
  bool get serializesCalls => serial;

  @override
  Future<String> call({
    required String key,
    required String path,
    required String method,
    String ext = '',
    List<Object?> args = const [],
    Duration? timeout,
  }) async {
    if (method == 'category') {
      final tid = '${args.first}';
      asked.add(tid);
      attempts[tid] = (attempts[tid] ?? 0) + 1;
    }
    active++;
    if (active > maxActive) maxActive = active;
    try {
      if (method == 'category' && hold != null) await hold!.future;
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      if (method == 'category' && timeoutTids.contains('${args.first}')) {
        throw TimeoutException('分类超时', const Duration(seconds: 15));
      }
      if (method == 'category' &&
          failFirst &&
          attempts['${args.first}'] == 1) {
        throw StateError('源第一次挂了');
      }
      return await super.call(
        key: key,
        path: path,
        method: method,
        ext: ext,
        args: args,
        timeout: timeout,
      );
    } finally {
      active--;
    }
  }
}
