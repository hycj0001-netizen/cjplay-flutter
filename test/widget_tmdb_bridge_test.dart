import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/runtime_paths.dart';
import 'package:lai_cui_ba/services/widgets/widget_runtime.dart';

/// 给 tmdb.js 用的最小脚本：只暴露 Widget.tmdb.get，返回原始结果。
/// 放在临时目录，测试结束删掉。
const _probeScript = '''
var WidgetMetadata = {
  id: 'test.tmdb.bridge',
  title: 'TMDB 桥接探针',
  modules: [{ id: 'probe', title: '探针', functionName: 'probe', type: 'media_list', params: [] }]
};
async function probe() {
  var data = await Widget.tmdb.get('movie/popular', { params: { language: 'zh-CN' } });
  return [{ id: 'probe', title: String(data.marker || 'no-marker'), mediaType: 'movie' }];
}
''';

void main() {
  test('Widget.tmdb.get 自动带上应用侧 Key，脚本拿不到 Key', () async {
    final runtime = RuntimePaths.resolve();
    if (runtime == null || !runtime.widgetAvailable) return;

    // 本地假 TMDB：记录请求里的 api_key，回一个可辨认的 marker。
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    String? seenKey;
    String? seenPath;
    server.listen((request) async {
      seenKey = request.uri.queryParameters['api_key'];
      seenPath = request.uri.path;
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"marker":"tmdb-bridge-ok","results":[]}');
      await request.response.close();
    });
    addTearDown(() async => server.close());

    final tempDir = await Directory.systemTemp.createTemp('lcb-tmdb-bridge');
    addTearDown(() => tempDir.delete(recursive: true));
    final script = File('${tempDir.path}/probe.js')..writeAsStringSync(_probeScript);

    final bridge = WidgetRuntime(
      nodePath: runtime.node,
      hostScript: runtime.widgetHost,
      tmdbApiKey: 'test-secret-key',
      tmdbBaseUrl: 'http://127.0.0.1:${server.port}/',
    );
    addTearDown(() => bridge.dispose());

    final result = await bridge.load(script.path, 'probe', {});
    expect(result.items, hasLength(1));
    expect(result.items.first['title'], 'tmdb-bridge-ok');
    expect(seenKey, 'test-secret-key', reason: 'Key must be injected by the host');
    expect(seenPath, '/movie/popular', reason: 'endpoint path must pass through');
  });
}
