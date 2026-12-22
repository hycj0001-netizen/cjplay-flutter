import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/models.dart';
import 'play_target.dart';
import 'source_host.dart';
import 'source_probe.dart';
import 'spider_client.dart';

/// One TVBox **script** source, spoken to through [SourceHost].
///
/// The same class drives a Python `main.py` and a TVBox-style `main.js`: both
/// runtimes answer the same protocol and both ecosystems use catvod's field
/// names, so there is one mapping instead of two drifting apart.
///
/// A TVBox `json` source is just an address pointing at a `main.py`; the module
/// exposes `homeContent / categoryContent / detailContent / searchContent /
/// playerContent` and answers with catvod-shaped dictionaries (the two
/// ecosystems share their field names — `vod_play_from`, `vod_play_url`, …),
/// so [SpiderClient.vodToItem] does the row mapping here too instead of a
/// second implementation drifting apart.
///
/// The host hands back the source's raw body as a string; this class is what
/// turns that into models, which keeps [SourceHost] free of model knowledge and
/// makes the JSON contract testable on its own.
class TvBoxSource {
  TvBoxSource({
    required this.host,
    required this.key,
    required this.path,
    this.api = '',
    this.ext = '',
    this.siteKey,
  });

  final SourceHost host;

  /// Stable id for this source; the host keys its loaded instances on it, so
  /// changing it means `init()` runs again.
  final String key;

  /// Absolute path or jar address the host loads for this source (`.py`/`.js`
  /// file, or the config's `spider` address for `csp_*`).
  final String path;

  /// The site `api` the current host binding was created for. A changed `api`
  /// under the same `path` must refresh the cached spider instance.
  final String api;

  /// The `extend` string TVBox passes to `init`.
  final String ext;

  /// The site these rows belong to, when the source came out of a config with
  /// several of them. Every [MediaItem] this class produces is tagged with it,
  /// because detail and play need to come back to the same site's api.
  final String? siteKey;

  /// `home` → categories. A TVBox source may also declare `filters`; the
  /// browse panel shows them when it does, and just the categories when not.
  Future<List<SpiderClass>> home() async =>
      (await homeFull())?.classes ?? const [];

  Future<SpiderHome?> homeFull() async {
    final json = await _map('home', [true]);
    if (json == null) return null;
    final classes = (json['class'] as List?) ?? const [];
    return SpiderHome(
      classes: [
        for (final raw in classes)
          if (raw is Map)
            SpiderClass(
              typeId: '${raw['type_id'] ?? ''}',
              name: '${raw['type_name'] ?? ''}',
            ),
      ].where((c) => c.name.isNotEmpty).toList(growable: false),
      filters: SpiderClient.parseFilters(json['filters']),
    );
  }

  Future<SpiderList> category(
    String tid, {
    String page = '1',
    bool filter = true,
    Map<String, dynamic> extend = const {},
  }) => _list('category', [tid, page, filter, extend]);

  Future<SpiderList> search(
    String keyword, {
    bool quick = false,
    String page = '1',
  }) => _list('search', [keyword, quick, page]);

  /// Hands a card's raw `action` string to the source verbatim (catvod
  /// `Spider.action`). Config-panel sources own the meaning of their own
  /// instructions; the shell never enumerates or reinterprets them.
  ///
  /// A source may not implement `action` at all (older jars raise on an
  /// unknown verb). That is "no answer", never a crash into the UI.
  ///
  /// Config-panel jars answer most actions with an empty body after opening
  /// their own dialog (e.g. `网盘排序`). That is a successful hand-off, not a
  /// refusal: only a failed host call means the source did not respond.
  ///
  /// The same card tapped again joins the call already running instead of
  /// starting a second one: a jar action can poll for minutes inside its own
  /// loop (`csp_ConfigCAT`'s `Config.dowork`), and repeating it would stack
  /// identical waits on the host's worker pool without doing anything new.
  /// Different cards stay independent -- blocking them would turn one slow
  /// panel into a dead site, which is worse than the risk it avoids.
  Future<Map<String, dynamic>?> action(String instruction) {
    final ticket = '$key\u0000$instruction';
    final running = _actionsInFlight[ticket];
    if (running != null) return running;
    final attempt = _runAction(instruction);
    _actionsInFlight[ticket] = attempt;
    return attempt.whenComplete(() {
      if (identical(_actionsInFlight[ticket], attempt)) {
        _actionsInFlight.remove(ticket);
      }
    });
  }

  Future<Map<String, dynamic>?> _runAction(String instruction) async {
    try {
      return await _actionOnce(instruction);
    } on TimeoutException {
      // A login/QR panel that stayed open past the budget is a successful
      // hand-off: the source already drew its UI, the user simply did not
      // finish. catvod's own Dialog suspends its timeout while open, but jars
      // that build an AlertDialog themselves (B站/UC/百度 login) do not, so the
      // call only unwinds when the panel is gone. Reporting 「源没有响应」 here
      // would be a late false alarm from an action that clearly responded.
      return const <String, dynamic>{};
    } on Object catch (e) {
      // Config jars can fail their very first panel while ActivityThread still
      // holds a stale/null ActivityClientRecord from the startup permission
      // request; the next call works. Retry once before telling the user the
      // source did not answer, without enumerating or changing the instruction.
      debugPrint('LcbAction first attempt [$instruction]: $e');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      try {
        return await _actionOnce(instruction);
      } on Object catch (retryError) {
        debugPrint('LcbAction error [$instruction]: $retryError');
        return null;
      }
    }
  }

  /// Channel budget for one action, 30s beyond the host's own ten-minute
  /// `JarBridge.ACTION_TIMEOUT_MILLIS`. The host therefore always answers
  /// first (an expired action comes back as an empty success); this timer only
  /// fires when the plugin channel itself goes silent, and [_runAction] treats
  /// that expiry the same way instead of reporting 「源没有响应」.
  static const Duration _actionChannelTimeout =
      Duration(minutes: 10, seconds: 30);

  /// Actions still running, keyed by source id + instruction.
  static final Map<String, Future<Map<String, dynamic>?>> _actionsInFlight =
      <String, Future<Map<String, dynamic>?>>{};

  Future<Map<String, dynamic>> _actionOnce(String instruction) async {
    final body = await host.call(
      key: key,
      path: path,
      method: 'action',
      ext: ext,
      args: [instruction],
      // A login/QR panel waits for the user, not for the network. The host
      // enforces the real ten-minute action budget and force-releases the call
      // with an empty success; this channel budget sits 30s beyond it, so the
      // tap never turns into 「源没有响应」 while a panel is still open.
      timeout: _actionChannelTimeout,
    );
    final trimmed = body.trim();
    // Config-panel jars usually answer `action` by opening their own dialog
    // and returning null (`JSONObject.NULL` arrives as the string "null").
    // That is a successful hand-off, not a refusal: only a failed host call
    // means the source did not respond.
    if (trimmed.isEmpty || trimmed == 'null') {
      return const <String, dynamic>{};
    }
    final decoded = jsonDecode(trimmed);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
  }

  /// The full record for [item], with play lines. Returns null when the source
  /// has nothing for that id (a removed title, a dead site).
  Future<MediaItem?> detail(MediaItem item) async {
    final json = await _map('detail', [item.id]);
    final list = (json?['list'] as List?) ?? const [];
    for (final raw in list) {
      if (raw is! Map) continue;
      final full = SpiderClient.vodToItem(
        Map<String, dynamic>.from(raw),
        item.siteKey ?? siteKey,
      );
      // Play lines are the point of this call; a body without them means the
      // source knows the title but cannot play it, which is worth surfacing as
      // "no result" rather than an empty player.
      if (full.playLines.isEmpty) continue;
      return full.withSiteKey(item.siteKey ?? siteKey);
    }
    return null;
  }

  /// `playerContent` → a playable URL plus the headers it asked for, or null
  /// when the source wants a browser parser instead (`parse: 1`, i.e. a vip/jx
  /// URL we cannot resolve).
  ///
  /// Most TVBox sources answer `parse: 0` with a playable `url`; anything else
  /// needs a jx parser the app does not have yet, so it says so by returning
  /// null instead of handing the player an unusable address. One call answers
  /// both questions -- asking twice per play would run the source's own
  /// resolution twice, and some of those cost a network round-trip.
  Future<TvBoxPlay?> playTarget({
    required String flag,
    required String id,
    List<String> vipFlags = const [],
  }) async {
    final json = await _map('player', [flag, normalizeLiveId(id), vipFlags]);
    if (json == null) return null;
    final parse = json['parse'];
    final parseFlag = parse is num ? parse.toInt() : int.tryParse('$parse') ?? 0;
    final url = playUrlOf(json['url']);
    if (url.isEmpty || parseFlag != 0) return null;
    return TvBoxPlay(url: url, headers: _headersOf(json['header']));
  }

  /// 直播站点用 `<平台>_rid:<房间号>` 当频道 id（猫源的 `TJt()` 只认这个
  /// 格式）。有些路径把它写成 `<平台> rid:…`（空格），源端分派不到平台时
  /// 会把 id 原样塞回 `url`，mpv 便把它当本地文件打开，报「No such file
  /// or directory」。这里在发请求前把空格规范回下划线。
  static String normalizeLiveId(String id) => PlayTarget.normalizeLiveId(id);

  /// `playerContent` 的 `url` 在直播源里可能是字符串，也可能是「清晰度 +
  /// 地址」交错的数组（B 站直播给出原画/超清/高清多行）。播放器只接受
  /// 一个地址，取第一条 http(s) 的即可；rid 标识不是地址，一律丢弃。
  static String playUrlOf(Object? raw) => PlayTarget.playUrl(raw);

  /// The URL alone, for callers that do not need the headers.
  Future<String?> play({
    required String flag,
    required String id,
    List<String> vipFlags = const [],
  }) async {
    final target = await playTarget(flag: flag, id: id, vipFlags: vipFlags);
    return target?.url;
  }

  /// Request headers the source attached to the play URL (`header`).
  Future<Map<String, String>> playHeaders({
    required String flag,
    required String id,
    List<String> vipFlags = const [],
  }) async {
    final target = await playTarget(flag: flag, id: id, vipFlags: vipFlags);
    return target?.headers ?? const {};
  }

  static Map<String, String> _headersOf(Object? raw) =>
      PlayTarget.headersOf(raw);

  /// Boots the source and reads enough of it to answer 检测: how many
  /// categories it declares and how many titles its first one holds.
  ///
  /// Same shape as [SourceProbe]'s answer for a 猫源 -- a first-screen count, not
  /// a library total -- so the card reads the same whichever runtime served it.
  Future<ProbeReport> probe({int siteCount = 0}) async {
    final watch = Stopwatch()..start();
    try {
      final classes = await home();
      var count = 0;
      if (classes.isNotEmpty) {
        final page = await category(classes.first.typeId);
        count = page.items.map((item) => item.id).toSet().length;
      }
      return ProbeReport(
        latencyMs: watch.elapsedMilliseconds,
        movieCount: count,
        showCount: classes.length,
        siteCount: siteCount,
        note: classes.isEmpty ? '源没有返回分类' : null,
      );
    } on Object catch (e) {
      return ProbeReport.failure('$e', latencyMs: watch.elapsedMilliseconds);
    }
  }

  Future<SpiderList> _list(String method, List<Object?> args) async {
    final json = await _map(method, args);
    final raw = (json?['list'] as List?) ?? const [];
    final items = <MediaItem>[];
    for (final row in raw) {
      if (row is! Map) continue;
      items.add(
        SpiderClient.vodToItem(Map<String, dynamic>.from(row), siteKey),
      );
    }
    return SpiderList(
      items: items,
      page: int.tryParse('${json?['page'] ?? 1}') ?? 1,
      pageCount: int.tryParse('${json?['pagecount'] ?? 1}') ?? 1,
      total: int.tryParse('${json?['total'] ?? items.length}') ?? items.length,
    );
  }

  Future<Map<String, dynamic>?> _map(
    String method,
    List<Object?> args,
  ) async {
    final body = await host.call(
      key: key,
      path: path,
      method: method,
      ext: ext,
      args: args,
    );
    if (body.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } on FormatException {
      // A source that answers HTML (a login wall, an error page) is broken, not
      // crashing: callers treat null as "no data" and stay honest about it.
      return null;
    }
  }
}

/// One `playerContent` answer: where to play from, and what to send with it.
class TvBoxPlay {
  const TvBoxPlay({required this.url, this.headers = const {}});

  final String url;
  final Map<String, String> headers;
}
