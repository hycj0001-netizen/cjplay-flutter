import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/models.dart';
import 'network_settings.dart';

/// 追更账号（Trakt / Bangumi）的真实 API 客户端。
///
/// 原版把「加入追更」记到 Trakt watchlist 或 Bangumi 收藏（type=3 在看）。
/// 这里按公开文档接真接口，没有账号时上层如实空态，绝不写假追更记录。
///
/// 所有网络请求走 [requestBody]，测试可替换成假响应验证授权流程、错误码
/// 与解析，不需要真账号或网络。默认实现用 [NetworkSettings] 的 HttpClient，
/// 与系统代理设置保持一致。
class FollowClient {
  FollowClient._({
    required this.platform,
    required this.token,
    required this.clientId,
    required this.requestBody,
  });

  /// 生产构造。Trakt 用内置 Client ID（用户自建应用，硬编码让来催吧与
  /// BieCuiLe 共用同一个 OAuth 应用，追更列表在两端互通）；Bangumi 用 token。
  /// [clientId] 仅在测试注入假响应时显式传，生产不要覆盖。
  factory FollowClient({
    required FollowPlatform platform,
    required String token,
    String clientId = traktClientId,
    Future<String> Function(Uri uri, String method, Map<String, String> headers, String body)?
        requestBody,
  }) => FollowClient._(
    platform: platform,
    token: token,
    clientId: clientId,
    requestBody: requestBody ?? _defaultRequestBody,
  );

  /// 用户自建 Trakt 应用的 Client ID（公开标识，不是密钥）。两端共用同一
  /// 应用，Trakt 账号的 watchlist 在 BieCuiLe 与来催吧之间自动同步。
  static const traktClientId = 'knLGpCjmH00vOMJaWTGw_poOs4RCJateg8tzkexqsJY';

  static const traktAuthBase = 'https://auth.trakt.tv';
  static const traktApiBase = 'https://api.trakt.tv';
  static const bangumiApiBase = 'https://api.bgm.tv';

  final FollowPlatform platform;
  final String token;
  final String clientId;

  /// (uri, method, headers, body) → 响应文本。非 2xx 由实现抛 [HttpException]，
  /// 设备码轮询的待授权状态例外：用 [DeviceTokenResult] 显式表达。
  final Future<String> Function(
    Uri uri,
    String method,
    Map<String, String> headers,
    String body,
  ) requestBody;

  Map<String, String> get _traktHeaders => {
    'Content-Type': 'application/json',
    'trakt-api-version': '2',
    'trakt-api-key': clientId,
    if (token.isNotEmpty) 'Authorization': 'Bearer $token',
  };

  Map<String, String> get _bangumiHeaders => {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
    'User-Agent': NetworkSettings.userAgent('LaiCuiBa/1.0'),
    if (token.isNotEmpty) 'Authorization': 'Bearer $token',
  };

  // ---------------------------------------------------------------------------
  // Trakt 设备码授权
  // ---------------------------------------------------------------------------

  /// 第一步：申请设备码。返回用户在浏览器里要输入的验证码与授权地址。
  Future<TraktDeviceCode> requestDeviceCode() async {
    if (clientId.trim().isEmpty) {
      throw const FormatException('请先填写 Trakt Client ID');
    }
    final body = await requestBody(
      Uri.parse('$traktAuthBase/oauth/device/code'),
      'POST',
      const {'Content-Type': 'application/json'},
      jsonEncode({'client_id': clientId}),
    );
    final data = _decodeMap(body, 'Trakt 设备码');
    final deviceCode = data['device_code'] as String? ?? '';
    final userCode = data['user_code'] as String? ?? '';
    if (deviceCode.isEmpty || userCode.isEmpty) {
      throw const FormatException('Trakt 没有返回验证码');
    }
    return TraktDeviceCode(
      deviceCode: deviceCode,
      userCode: userCode,
      verificationUrl: data['verification_url'] as String? ??
          'https://auth.trakt.tv/activate',
      expiresIn: (data['expires_in'] as num?)?.toInt() ?? 600,
      interval: (data['interval'] as num?)?.toInt() ?? 5,
    );
  }

  /// 第二步：轮询授权结果。[authorization_pending] 时上层继续等，
  /// [slow_down] 要放慢轮询，[expired_token]/[access_denied] 则终止。
  Future<DeviceTokenResult> pollDeviceToken(String deviceCode) async {
    String body;
    try {
      body = await requestBody(
        Uri.parse('$traktAuthBase/oauth/device/token'),
        'POST',
        const {'Content-Type': 'application/json'},
        jsonEncode({
          'code': deviceCode,
          'client_id': clientId,
        }),
      );
    } on HttpException catch (error) {
      // 待授权状态 Trakt 返回 400/409/410，正文里有 error 字段；
      // 这里把状态交给 [_decodeMap] 统一解析，不把 pending 当失败。
      body = error.message;
    }
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return const DeviceTokenResult.pending();
    }
    if (decoded is! Map) return const DeviceTokenResult.pending();
    final error = decoded['error'] as String?;
    if (error != null) {
      return switch (error) {
        'authorization_pending' => const DeviceTokenResult.pending(),
        'slow_down' => const DeviceTokenResult.slowDown(),
        'expired_token' => const DeviceTokenResult.expired(),
        'access_denied' => const DeviceTokenResult.denied(),
        _ => DeviceTokenResult.failure('Trakt 授权失败：$error'),
      };
    }
    final token = decoded['access_token'] as String? ?? '';
    if (token.isEmpty) return const DeviceTokenResult.failure('Trakt 没有返回令牌');
    return DeviceTokenResult.success(
      token: token,
      refreshToken: decoded['refresh_token'] as String? ?? '',
      expiresIn: (decoded['expires_in'] as num?)?.toInt() ?? 0,
    );
  }

  /// 取当前登录用户名，用于「已登录 Trakt：xxx」回显。
  Future<String> traktUsername() async {
    final body = await requestBody(
      Uri.parse('$traktApiBase/users/me'),
      'GET',
      _traktHeaders,
      '',
    );
    final data = _decodeMap(body, 'Trakt 账号');
    return (data['username'] as String?) ?? '';
  }

  /// 刷新过期的 access token（Trakt token 有效期 7 天）。
  Future<DeviceTokenResult> refreshTraktToken(String refreshToken) async {
    final body = await requestBody(
      Uri.parse('$traktAuthBase/oauth/token'),
      'POST',
      const {'Content-Type': 'application/json'},
      jsonEncode({
        'refresh_token': refreshToken,
        'client_id': clientId,
        'grant_type': 'refresh_token',
      }),
    );
    final data = _decodeMap(body, 'Trakt 刷新令牌');
    final token = data['access_token'] as String? ?? '';
    if (token.isEmpty) return const DeviceTokenResult.failure('Trakt 没有返回令牌');
    return DeviceTokenResult.success(
      token: token,
      refreshToken: data['refresh_token'] as String? ?? refreshToken,
      expiresIn: (data['expires_in'] as num?)?.toInt() ?? 0,
    );
  }

  // ---------------------------------------------------------------------------
  // Bangumi 账号
  // ---------------------------------------------------------------------------

  /// 用个人 Access Token 验证 Bangumi 账号，返回用户名。
  Future<String> bangumiUsername() async {
    final body = await requestBody(
      Uri.parse('$bangumiApiBase/v0/me'),
      'GET',
      _bangumiHeaders,
      '',
    );
    final data = _decodeMap(body, 'Bangumi 账号');
    return (data['username'] as String?) ?? '';
  }

  // ---------------------------------------------------------------------------
  // 追更列表
  // ---------------------------------------------------------------------------

  /// 取追更列表。Trakt 用 watchlist(shows)，Bangumi 用「在看」(type=3) 收藏。
  Future<List<FollowEntry>> fetchFollows() async {
    if (platform == FollowPlatform.trakt) {
      final body = await requestBody(
        Uri.parse('$traktApiBase/sync/watchlist/shows'),
        'GET',
        _traktHeaders,
        '',
      );
      final list = jsonDecode(body);
      if (list is! List) return const [];
      final out = <FollowEntry>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        final show = raw['show'] is Map ? raw['show'] as Map : raw;
        final ids = show['ids'] is Map ? show['ids'] as Map : const {};
        final traktId = ids['trakt']?.toString() ?? '';
        if (traktId.isEmpty) continue;
        out.add(FollowEntry(
          key: 'follow-trakt-$traktId',
          title: show['title'] as String? ?? '',
          platform: FollowPlatform.trakt,
          externalId: traktId,
          tmdbId: ids['tmdb']?.toString() ?? '',
        ));
      }
      return out;
    }
    if (platform == FollowPlatform.bangumi) {
      final uri = Uri.parse(
        '$bangumiApiBase/v0/users/-/collections?subject_type=2&type=3&limit=100',
      );
      final body = await requestBody(uri, 'GET', _bangumiHeaders, '');
      final list = jsonDecode(body);
      if (list is! List) return const [];
      final out = <FollowEntry>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        final subject = raw['subject'] is Map ? raw['subject'] as Map : const {};
        final id = subject['id']?.toString() ?? raw['subject_id']?.toString() ?? '';
        if (id.isEmpty) continue;
        out.add(FollowEntry(
          key: 'follow-bangumi-$id',
          title: subject['name_cn'] as String? ?? subject['name'] as String? ?? '',
          platform: FollowPlatform.bangumi,
          externalId: id,
          poster: subject['images'] is Map
              ? (subject['images'] as Map)['common'] as String? ?? ''
              : '',
        ));
      }
      return out;
    }
    return const [];
  }

  /// 加入追更。[tmdbId] 只用于 Trakt 的 id 匹配，Bangumi 用 subject id。
  Future<void> addFollow({
    required String externalId,
    String tmdbId = '',
    String title = '',
  }) async {
    if (platform == FollowPlatform.trakt) {
      // Trakt 支持直接用 tmdb id 加入，没有就用 trakt id。
      final idKey = tmdbId.isNotEmpty ? 'tmdb' : 'trakt';
      final idValue = tmdbId.isNotEmpty ? tmdbId : externalId;
      await requestBody(
        Uri.parse('$traktApiBase/sync/watchlist'),
        'POST',
        _traktHeaders,
        jsonEncode({'shows': [{'ids': {idKey: idValue}}]}),
      );
      return;
    }
    if (platform == FollowPlatform.bangumi) {
      // type=3 即「在看」，对应原版「加入追更」。
      await requestBody(
        Uri.parse('$bangumiApiBase/v0/users/-/collections/$externalId'),
        'POST',
        _bangumiHeaders,
        jsonEncode({'type': 3, 'private': false}),
      );
    }
  }

  /// 取消追更。Trakt 从 watchlist 删除；Bangumi 标为搁置(type=4)，
  /// 与 1.1.9 明文「已在 Bangumi 标为搁置」一致。
  Future<void> removeFollow({
    required String externalId,
    String tmdbId = '',
  }) async {
    if (platform == FollowPlatform.trakt) {
      final idKey = tmdbId.isNotEmpty ? 'tmdb' : 'trakt';
      final idValue = tmdbId.isNotEmpty ? tmdbId : externalId;
      await requestBody(
        Uri.parse('$traktApiBase/sync/watchlist/remove'),
        'POST',
        _traktHeaders,
        jsonEncode({'shows': [{'ids': {idKey: idValue}}]}),
      );
      return;
    }
    if (platform == FollowPlatform.bangumi) {
      await requestBody(
        Uri.parse('$bangumiApiBase/v0/users/-/collections/$externalId'),
        'POST',
        _bangumiHeaders,
        jsonEncode({'type': 4, 'private': false}),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // 追剧日历
  // ---------------------------------------------------------------------------

  /// 取未来 [days] 天内追更剧集的更新。Trakt 用
  /// /calendars/my/shows/{start_date}/{days}，Bangumi 用「在看」收藏里
  /// 每条的 eps 时间与章节号拼出来（v0 没有统一日历端点）。
  Future<List<FollowCalendarEntry>> fetchCalendar({
    required int nowMs,
    int days = 7,
    List<FollowEntry> follows = const [],
  }) async {
    if (platform == FollowPlatform.trakt) {
      final start = DateTime.fromMillisecondsSinceEpoch(nowMs).toUtc();
      final date = _dateOnly(start);
      final body = await requestBody(
        Uri.parse('$traktApiBase/calendars/my/shows/$date/$days'),
        'GET',
        _traktHeaders,
        '',
      );
      final list = jsonDecode(body);
      if (list is! List) return const [];
      final out = <FollowCalendarEntry>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        final show = raw['show'] is Map ? raw['show'] as Map : const {};
        final episode = raw['episode'] is Map ? raw['episode'] as Map : const {};
        final ids = show['ids'] is Map ? show['ids'] as Map : const {};
        final traktId = ids['trakt']?.toString() ?? '';
        final key = 'follow-trakt-$traktId';
        out.add(FollowCalendarEntry(
          followKey: key,
          showTitle: show['title'] as String? ?? '',
          episodeTitle: episode['title'] as String? ?? '',
          season: (episode['season'] as num?)?.toInt() ?? 0,
          episode: (episode['number'] as num?)?.toInt() ?? 0,
          airDate: raw['air_date'] as String? ?? '',
        ));
      }
      return out;
    }
    // Bangumi 的日历靠「在看」条目自身带的下一集播出时间，
    // 没有就如实空态，不编造更新日期。
    final out = <FollowCalendarEntry>[];
    for (final follow in follows) {
      final uri = Uri.parse('$bangumiApiBase/v0/users/-/collections/${follow.externalId}');
      String body;
      try {
        body = await requestBody(uri, 'GET', _bangumiHeaders, '');
      } on Object {
        continue;
      }
      final data = jsonDecode(body);
      if (data is! Map) continue;
      final eps = data['eps'] is num ? (data['eps'] as num).toInt() : 0;
      final watched = data['watched_eps'] is num
          ? (data['watched_eps'] as num).toInt()
          : 0;
      final next = watched + 1;
      if (eps <= 0 || next > eps) continue;
      final date = data['eps_time'] is Map
          ? (data['eps_time'] as Map)[next.toString()]?.toString() ?? ''
          : '';
      if (date.isEmpty) continue;
      out.add(FollowCalendarEntry(
        followKey: follow.key,
        showTitle: follow.title,
        episodeTitle: '第 $next 集',
        season: 1,
        episode: next,
        airDate: date,
        poster: follow.poster,
      ));
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // 内部
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> _decodeMap(String body, String what) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw FormatException('$what 返回了无效数据');
    }
    if (decoded is! Map) throw FormatException('$what 返回了无效数据');
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// 默认网络实现。非 2xx 时把状态与正文一起塞进 HttpException，
  /// 让设备码轮询能从正文里读到 authorization_pending 等状态。
  static Future<String> _defaultRequestBody(
    Uri uri,
    String method,
    Map<String, String> headers,
    String body,
  ) async {
    final client = NetworkSettings.createHttpClient(
      connectionTimeout: const Duration(seconds: 15),
    );
    try {
      final request = await client.openUrl(method, uri);
      headers.forEach((key, value) => request.headers.set(key, value));
      if (body.isNotEmpty) {
        request.write(body);
      }
      final response = await request.close().timeout(const Duration(seconds: 20));
      final text = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          text.isNotEmpty ? text : 'HTTP ${response.statusCode}',
          uri: uri,
        );
      }
      return text;
    } finally {
      client.close();
    }
  }
}

/// 设备码申请结果。用户要在浏览器打开 [authorizationUrl] 授权。
class TraktDeviceCode {
  const TraktDeviceCode({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUrl,
    required this.expiresIn,
    required this.interval,
  });

  final String deviceCode;
  final String userCode;
  final String verificationUrl;

  /// 设备码有效期（秒）。
  final int expiresIn;

  /// 建议轮询间隔（秒）。
  final int interval;

  /// Trakt 的 verification_url 是裸地址（如 https://trakt.tv/activate），
  /// 用户还要手动输入验证码。1.1.9 实测打开的是带 user_code 的预填链接：
  /// https://auth.trakt.tv/activate/W42HNW72
  /// 未登录时 Trakt 自己跳到 signin 并把该地址塞进 callbackURL，
  /// 所以浏览器地址栏显示的 signin 是跳转结果，不是原版拼的。
  /// 这样用户只需登录并点授权，不用抄验证码——照它拼。
  String get authorizationUrl => 'https://auth.trakt.tv/activate/$userCode';
}

/// 设备码轮询结果。[status] 之一：
/// pending / slowDown / expired / denied / success / failure。
class DeviceTokenResult {
  const DeviceTokenResult._({
    required this.status,
    this.token = '',
    this.refreshToken = '',
    this.expiresIn = 0,
    this.message = '',
  });

  final String status;
  final String token;
  final String refreshToken;
  final int expiresIn;
  final String message;

  bool get isPending => status == 'pending';
  bool get shouldSlowDown => status == 'slowDown';
  bool get isExpired => status == 'expired';
  bool get isDenied => status == 'denied';
  bool get isSuccess => status == 'success';
  bool get isFailure => status == 'failure';
  bool get isTerminal => isExpired || isDenied || isSuccess || isFailure;

  const factory DeviceTokenResult.pending() = _Pending;
  const factory DeviceTokenResult.slowDown() = _SlowDown;
  const factory DeviceTokenResult.expired() = _Expired;
  const factory DeviceTokenResult.denied() = _Denied;
  const factory DeviceTokenResult.failure(String message) = _Failure;
  const factory DeviceTokenResult.success({
    required String token,
    required String refreshToken,
    required int expiresIn,
  }) = _Success;
}

class _Pending extends DeviceTokenResult {
  const _Pending() : super._(status: 'pending');
}

class _SlowDown extends DeviceTokenResult {
  const _SlowDown() : super._(status: 'slowDown');
}

class _Expired extends DeviceTokenResult {
  const _Expired() : super._(status: 'expired');
}

class _Denied extends DeviceTokenResult {
  const _Denied() : super._(status: 'denied');
}

class _Failure extends DeviceTokenResult {
  const _Failure(String message) : super._(status: 'failure', message: message);
}

class _Success extends DeviceTokenResult {
  const _Success({
    required super.token,
    required super.refreshToken,
    required super.expiresIn,
  }) : super._(status: 'success');
}
