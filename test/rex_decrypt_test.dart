import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/widgets/rex_decrypt.dart';
import 'package:lai_cui_ba/services/widgets/widget_center.dart';
import 'package:lai_cui_ba/services/widgets/widget_models.dart';
import 'package:lai_cui_ba/services/widgets/widget_runtime.dart';

class _FakeRuntime implements WidgetRuntimeApi {
  @override
  Future<WidgetMeta> meta(String scriptPath) async => const WidgetMeta(
        id: 'fixture_widget',
        title: '解密后的组件',
        description: '本地夹具',
        modules: [
          WidgetModuleMeta(
            id: 'popular',
            title: '热门',
            functionName: 'getPopular',
            type: 'media_list',
            params: [],
          ),
        ],
      );

  @override
  Future<WidgetLoadResult> load(
    String scriptPath,
    String functionName,
    Map<String, dynamic> params,
  ) async =>
      const WidgetLoadResult(items: [], logs: []);

  @override
  Future<WidgetDetail?> detail(String scriptPath, String link) async => null;

  @override
  Future<void> applyProxy(WidgetProxy proxy) async {}

  @override
  String get recentLog => '';

  @override
  Future<void> dispose() async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    RexDecrypt.debugOverridePost(null);
  });
  tearDown(() => RexDecrypt.debugOverridePost(null));

  test('首行 REXENC 才算加密组件，普通脚本不动', () {
    expect(RexDecrypt.isEncrypted(utf8.encode('REXENC\n{"v":2}\nAAAA')), isTrue);
    expect(RexDecrypt.isEncrypted(utf8.encode('\uFEFFREXENC\n{"v":2}')), isTrue);
    expect(RexDecrypt.isEncrypted(utf8.encode('var a = 1;')), isFalse);
    expect(RexDecrypt.isEncrypted(const <int>[]), isFalse);
  });

  test('内容解密按官方协议发 content，成功取 plaintext', () async {
    Map? sent;
    RexDecrypt.debugOverridePost((url, headers, body) async {
      expect(url.toString(), RexDecrypt.endpoint);
      expect(headers['content-type'], 'application/json');
      sent = jsonDecode(utf8.decode(body)) as Map;
      return jsonEncode({'plaintext': 'var WidgetMetadata = {};'});
    });

    final result = await RexDecrypt.decryptContent(
      utf8.encode('REXENC\n{"v":2}\nAAAA'),
    );
    expect(result.ok, isTrue);
    expect(result.plaintext, 'var WidgetMetadata = {};');
    expect(sent!.containsKey('content'), isTrue);
    expect(sent!['content'], startsWith('REXENC'));
  });

  test('地址解密按官方协议发 url', () async {
    Map? sent;
    RexDecrypt.debugOverridePost((url, headers, body) async {
      sent = jsonDecode(utf8.decode(body)) as Map;
      return jsonEncode({'plaintext': 'var a = 1;'});
    });

    final result = await RexDecrypt.decryptAddress('https://example.com/a.rex');
    expect(result.ok, isTrue);
    expect(sent!['url'], 'https://example.com/a.rex');
    expect(sent!.containsKey('content'), isFalse);
  });

  test('服务端 502 与 module 集合分别给出真实原因', () async {
    RexDecrypt.debugOverridePost((url, headers, body) async {
      throw const RexHttpException(
        502,
        '{"error":"key-session 请求失败 (403)"}',
      );
    });
    var result = await RexDecrypt.decryptContent(utf8.encode('REXENC\nx'));
    expect(result.ok, isFalse);
    expect(result.statusCode, 502);
    expect(
      result.displayMessage,
      contains('模块已加密，自动解密失败，请联系模块作者获取未加密版本'),
    );
    expect(result.displayMessage, contains('key-session 请求失败 (403)'));

    RexDecrypt.debugOverridePost((url, headers, body) async => jsonEncode({
          'error': '这是一个 collection URL',
          'widgets': [
            const {'id': 'a', 'url': 'https://example.com/a.rex'},
          ],
        }));
    result = await RexDecrypt.decryptAddress('https://example.com/all.rex');
    expect(result.widgets.single.url, 'https://example.com/a.rex');
    expect(result.displayMessage, contains('请直接填写其中一个模块的地址'));
  });

  test('本地 .rex 解密成功后才落盘成组件', () async {
    final dir = Directory.systemTemp.createTempSync('lcb_rex_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final encrypted = File('${dir.path}${Platform.pathSeparator}widget.rex');
    await encrypted.writeAsString('REXENC\n{"v":2}\nAAAA');
    final sample = await File('test/fixtures/widget_sample.js').readAsString();

    RexDecrypt.debugOverridePost((url, headers, body) async {
      final payload = jsonDecode(utf8.decode(body)) as Map;
      expect(payload.containsKey('content'), isTrue);
      return jsonEncode({'plaintext': sample});
    });

    final store = await AppStore.load();
    store.widgets = _FakeRuntime();
    final repo = await WidgetCenter.importAddress(store, encrypted.path);
    expect(repo, isNotNull);
    expect(WidgetCenter.widgets(store).single.id, 'fixture_widget');
    expect(WidgetCenter.widgets(store).single.title, '解密后的组件');
  });

  test('解密失败不落盘、不生成仓库（反证）', () async {
    final dir = Directory.systemTemp.createTempSync('lcb_rex_fail_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final encrypted = File('${dir.path}${Platform.pathSeparator}bad.rex');
    await encrypted.writeAsString('REXENC\n{"v":2}\nBROKEN');

    RexDecrypt.debugOverridePost((url, headers, body) async =>
        jsonEncode({'error': 'key-session 请求失败 (403)'}));

    final store = await AppStore.load();
    store.widgets = _FakeRuntime();
    await expectLater(
      WidgetCenter.importAddress(store, encrypted.path),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('模块已加密，自动解密失败，请联系模块作者获取未加密版本'),
        ),
      ),
    );
    expect(WidgetCenter.repos(store), isEmpty);
    expect(WidgetCenter.widgets(store), isEmpty);
  });
}
