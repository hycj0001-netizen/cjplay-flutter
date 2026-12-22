import 'dart:convert';

import '../network_settings.dart';

/// 调用 Rex 在线解密服务处理 REXENC 加密组件。
///
/// 原版 1.1.9 `services/widgets/rex_decrypt.dart` 走的是同一个 HTTP 接口：
/// POST JSON `{url: ...}` 或 `{content: ...}`，成功返回 `{plaintext: JS 源码}`，
/// 失败返回 `{error: ..., widgets?: [...]}`。解密在服务端完成，本模块不持有
/// 任何密钥，也不尝试本地破译。
class RexDecrypt {
  RexDecrypt._();

  /// 与官方解密页 `rex-decrypt.pages.dev` 的前端常量一致。
  static const String endpoint =
      'https://rex-decrypt.jsforbaby.workers.dev/decrypt';

  /// 原版失败提示；服务端不可用时也用同一句，不假装本地能解密。
  static const String failureMessage =
      '模块已加密，自动解密失败，请联系模块作者获取未加密版本';

  static const int maxContentBytes = 8 * 1024 * 1024;

  /// 测试缝：把 HTTP 换成可控实现，生产环境走 [NetworkSettings]。
  static RexHttpPost? _override;
  static void debugOverridePost(RexHttpPost? post) => _override = post;

  /// REXENC 文件首行就是魔数（加密工具也会识别 BOM 前的空白）。
  static bool isEncrypted(List<int> bytes) {
    if (bytes.isEmpty) return false;
    final head = bytes.length > 128 ? bytes.sublist(0, 128) : bytes;
    final text = utf8.decode(head, allowMalformed: true).trimLeft();
    return text.startsWith('REXENC');
  }

  static Future<RexDecryptResult> decryptAddress(String url) =>
      _send(<String, String>{'url': url});

  static Future<RexDecryptResult> decryptContent(List<int> bytes) {
    if (bytes.isEmpty) {
      return Future.value(RexDecryptResult.failed('加密内容为空'));
    }
    if (bytes.length > maxContentBytes) {
      return Future.value(RexDecryptResult.failed('加密组件文件过大'));
    }
    return _send(<String, String>{
      'content': utf8.decode(bytes, allowMalformed: true),
    });
  }

  static Future<RexDecryptResult> _send(Map<String, String> payload) async {
    late final String response;
    try {
      response = await (_override ?? _post)(
        Uri.parse(endpoint),
        <String, String>{'content-type': 'application/json'},
        utf8.encode(jsonEncode(payload)),
      );
    } on RexHttpException catch (error) {
      return RexDecryptResult.failed(_serverDetail(error.body), error.statusCode);
    } on Object catch (error) {
      return RexDecryptResult.failed('$error');
    }

    Object? decoded;
    try {
      decoded = jsonDecode(response);
    } on Object catch (_) {
      return RexDecryptResult.failed('解密服务返回的不是 JSON');
    }
    if (decoded is! Map) {
      return RexDecryptResult.failed('解密服务返回格式不对');
    }
    final data = decoded;
    final plaintext = data['plaintext'];
    if (plaintext is String && plaintext.trim().isNotEmpty) {
      return RexDecryptResult.success(plaintext);
    }
    final widgets = <RexWidget>[];
    final rawWidgets = data['widgets'];
    if (rawWidgets is List) {
      for (final entry in rawWidgets) {
        if (entry is Map && entry['url'] is String) {
          widgets.add(RexWidget(
            id: '${entry['id'] ?? ''}',
            url: entry['url'] as String,
          ));
        }
      }
    }
    final error = data['error'];
    return RexDecryptResult.failed(
      error is String && error.isNotEmpty
          ? error
          : '解密服务没有返回源码',
      null,
      widgets,
    );
  }

  static String _serverDetail(String body) {
    if (body.isEmpty) return '';
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is String) {
        return decoded['error'] as String;
      }
    } on Object catch (_) {
      // 非 JSON 上游错误原样留一小段，便于判断是哪一层挂了。
    }
    return body.length > 120 ? '${body.substring(0, 120)}…' : body;
  }

  static Future<String> _post(
    Uri url,
    Map<String, String> headers,
    List<int> body,
  ) async {
    final client = NetworkSettings.createHttpClient(
      connectionTimeout: const Duration(seconds: 15),
    );
    try {
      final request = await client.postUrl(url);
      headers.forEach(request.headers.set);
      request.contentLength = body.length;
      request.add(body);
      final response = await request.close().timeout(const Duration(seconds: 90));
      final text = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw RexHttpException(response.statusCode, text);
      }
      return text;
    } finally {
      client.close();
    }
  }
}

/// 注入用的 HTTP 函数类型，参数依次是 URL、请求头与请求体。
typedef RexHttpPost = Future<String> Function(
  Uri url,
  Map<String, String> headers,
  List<int> body,
);

class RexHttpException implements Exception {
  const RexHttpException(this.statusCode, this.body);

  final int statusCode;
  final String body;

  @override
  String toString() => 'Rex decrypt HTTP $statusCode';
}

class RexWidget {
  const RexWidget({required this.id, required this.url});

  final String id;
  final String url;
}

class RexDecryptResult {
  const RexDecryptResult._({
    this.plaintext,
    this.error,
    this.statusCode,
    this.widgets = const <RexWidget>[],
  });

  factory RexDecryptResult.success(String plaintext) =>
      RexDecryptResult._(plaintext: plaintext);

  factory RexDecryptResult.failed(
    String error, [
    int? statusCode,
    List<RexWidget> widgets = const <RexWidget>[],
  ]) =>
      RexDecryptResult._(
        error: error,
        statusCode: statusCode,
        widgets: widgets,
      );

  final String? plaintext;
  final String? error;
  final int? statusCode;
  final List<RexWidget> widgets;

  bool get ok => plaintext != null;

  /// 给用户看的提示：固定用原版文案，再附上服务端真实原因。
  String get displayMessage {
    final detail = error?.trim() ?? '';
    if (detail.isEmpty) return RexDecrypt.failureMessage;
    if (widgets.isNotEmpty) {
      return '${RexDecrypt.failureMessage};这是模块集合，请直接填写其中一个模块的地址';
    }
    return '${RexDecrypt.failureMessage}（$detail）';
  }
}
