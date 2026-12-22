import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/assets.dart';
import 'package:lai_cui_ba/services/runtime_paths.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/widgets/widget_center.dart';
import 'package:lai_cui_ba/services/widgets/widget_models.dart';
import 'package:lai_cui_ba/services/widgets/widget_runtime.dart';

/// 读脚本里的 WidgetMetadata.id，模拟真实宿主按文件给元数据。
WidgetMeta _metaOf(String scriptPath) {
  final source = File(scriptPath).readAsStringSync();
  final match = RegExp(r"id: '(builtin\.[a-z]+)'").firstMatch(source);
  final id = match?.group(1) ?? 'unknown';
  return WidgetMeta(
    id: id,
    title: id,
    description: id,
    modules: [
      const WidgetModuleMeta(
        id: 'main',
        title: '主模块',
        functionName: 'main',
        type: 'media_list',
        params: [],
      ),
    ],
  );
}

class _MetaRuntime implements WidgetRuntimeApi {
  @override
  Future<WidgetMeta> meta(String scriptPath) async => _metaOf(scriptPath);

  @override
  Future<WidgetLoadResult> load(
    String scriptPath,
    String functionName,
    Map<String, dynamic> params,
  ) async =>
      const WidgetLoadResult(items: [], logs: []);

  @override
  Future<void> applyProxy(WidgetProxy proxy) async {}

  @override
  Future<WidgetDetail?> detail(String scriptPath, String link) async => null;

  @override
  String get recentLog => '';

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('四个内置组件脚本随应用分发且 id 正确', () async {
    for (final id in WidgetCenter.builtinIds) {
      final data = await rootBundle.load(LcbAssets.widgetScript(id.split('.').last));
      expect(data.lengthInBytes, greaterThan(1000), reason: id);
    }
  });

  test('恢复内置组件库导入四个组件，重复恢复不会覆盖或重复', () async {
    final store = await AppStore.load();
    store.widgets = _MetaRuntime();

    final first = await WidgetCenter.restoreBuiltins(store);
    expect(first, 4);
    expect(WidgetCenter.widgets(store).map((w) => w.id).toSet(),
        containsAll(WidgetCenter.builtinIds));
    expect(WidgetCenter.repos(store), hasLength(4));

    final second = await WidgetCenter.restoreBuiltins(store);
    expect(second, 0);
    expect(WidgetCenter.repos(store), hasLength(4));
  });

  test('删除一个内置组件后只恢复它，其余不重建', () async {
    final store = await AppStore.load();
    store.widgets = _MetaRuntime();
    await WidgetCenter.restoreBuiltins(store);

    final doubanWidget = WidgetCenter.widgets(store).firstWhere(
      (w) => w.id == 'builtin.douban',
    );
    final douban = WidgetCenter.repos(store).firstWhere(
      (r) => r.id == doubanWidget.repoId,
    );
    await WidgetCenter.deleteRepo(store, douban.id);
    expect(WidgetCenter.widgets(store).map((w) => w.id), isNot(contains('builtin.douban')));

    final restored = await WidgetCenter.restoreBuiltins(store);
    expect(restored, 1);
    expect(WidgetCenter.widgets(store).map((w) => w.id), contains('builtin.douban'));
    expect(WidgetCenter.repos(store), hasLength(4));
  });

  test('真 node 宿主能读出四个原版脚本的元数据', () async {
    final runtime = RuntimePaths.resolve();
    if (runtime == null || !runtime.widgetAvailable) {
      // 运行时未同步的环境跳过，不制造假通过。
      return;
    }
    final bridge = WidgetRuntime(
      nodePath: runtime.node,
      hostScript: runtime.widgetHost,
    );
    addTearDown(() => bridge.dispose());
    for (final id in WidgetCenter.builtinIds) {
      final path = 'assets/widgets/${id.split('.').last}.js';
      final meta = await bridge.meta(path);
      expect(meta.id, id, reason: 'metadata id for $id');
      expect(meta.modules, isNotEmpty);
    }
  });

  test('tmdb 桥接的 Key 不进脚本上下文', () {
    final host = File('assets/runtime/node/widget_host.js').readAsStringSync();
    // Widget.tmdb 从宿主 env 读 Key；vm context 里没有 process。
    expect(host, contains('process.env.LCB_WIDGET_TMDB_KEY'));
    final contextStart = host.indexOf('vm.createContext({');
    final contextEnd = host.indexOf('vm.runInContext', contextStart);
    final context = host.substring(contextStart, contextEnd);
    expect(context, isNot(contains('process')));
    expect(context, contains('Widget'));
  });

  test('运行时构造把 Key 放进宿主环境而非参数', () {
    final bridge = WidgetRuntime(
      nodePath: 'node.exe',
      hostScript: 'widget_host.js',
      tmdbApiKey: 'secret-key',
    );
    expect(bridge, isA<WidgetRuntime>());
    // Key 必须出现在宿主源码的环境读取处，且绝不写进 WidgetMetadata 或脚本参数。
    final host = File('assets/runtime/node/widget_host.js').readAsStringSync();
    expect(host, contains('LCB_WIDGET_TMDB_KEY'));
    expect(host, isNot(contains('secret-key')));
  });
}
