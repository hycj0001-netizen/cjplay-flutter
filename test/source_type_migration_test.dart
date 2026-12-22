import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';

/// 猫源过去和 TVBox 影视源一起存成 `type: 'tvbox'`，靠 `.md5` 地址在运行时
/// 偷偷区分。这导致落盘的身份字段说谎，每个读它的地方都得再推断一遍。
/// 一次性迁移只把「地址确实是猫源 bundle 的 tvbox 源」归正为 `cat`，
/// 真正的配置源和本地脚本源都不碰。
void main() {
  setUp(() {
    AppStore.seedSampleUserData = false;
  });
  tearDown(() {
    AppStore.seedSampleUserData = true;
  });

  List<Map<String, dynamic>> storedTypes(AppStore store) =>
      store.sources.map((s) => {'id': s.id, 'type': s.type}).toList();

  Future<void> seed(List<SourceInfo> sources) async {
    SharedPreferences.setMockInitialValues({
      'seeded': true,
      'sources': jsonEncode(sources.map((s) => s.toJson()).toList()),
    });
  }

  test('bundle 地址的 tvbox 源首次加载归正为 cat', () async {
    await seed([
      const SourceInfo(
        id: 'cat-1',
        type: 'tvbox',
        name: '豆儿猫源',
        url: 'https://example.com/douer/index.js.md5',
      ),
    ]);

    final store = await AppStore.load();
    expect(
      store.sources.single.type,
      'cat',
      reason: '落盘身份必须说真话，别再让每个读者推断地址',
    );
  });

  test('index.js 直链同样归正', () async {
    await seed([
      const SourceInfo(
        id: 'cat-2',
        type: 'tvbox',
        name: '猫源直链',
        url: 'https://example.com/douer/index.js',
      ),
    ]);

    final store = await AppStore.load();
    expect(store.sources.single.type, 'cat');
  });

  test('普通 TVBox 配置源保持 tvbox', () async {
    await seed([
      const SourceInfo(
        id: 'tv-1',
        type: 'tvbox',
        name: '配置源',
        url: 'https://example.com/config.json',
      ),
      const SourceInfo(
        id: 'tv-2',
        type: 'tvbox',
        name: '文本配置',
        url: '/local/sites.txt',
      ),
    ]);

    final store = await AppStore.load();
    expect(store.sources.map((s) => s.type).toSet(), {'tvbox'});
  });

  test('已经归正的 cat 源和其它类型不被改写', () async {
    await seed([
      const SourceInfo(
        id: 'already-cat',
        type: 'cat',
        name: '猫源',
        url: 'https://example.com/douer/index.js.md5',
      ),
      const SourceInfo(
        id: 'script',
        type: 'py',
        name: '脚本源',
        url: 'https://example.com/main.py',
      ),
    ]);

    final store = await AppStore.load();
    expect(storedTypes(store), [
      {'id': 'already-cat', 'type': 'cat'},
      {'id': 'script', 'type': 'py'},
    ]);
  });

  test('迁移结果写回落盘，重载后仍是 cat', () async {
    await seed([
      const SourceInfo(
        id: 'cat-3',
        type: 'tvbox',
        name: '豆儿猫源',
        url: 'https://example.com/douer/index.js.md5',
      ),
    ]);

    await AppStore.load();
    final reloaded = await AppStore.load();
    expect(
      reloaded.sources.single.type,
      'cat',
      reason: '迁移必须持久化，否则下次启动又会看到 tvbox',
    );
  });

  test('cat 身份仍能启动猫源宿主、参与搜索聚合', () async {
    await seed([
      const SourceInfo(
        id: 'cat-4',
        type: 'cat',
        name: '豆儿猫源',
        url: 'https://example.com/douer/index.js.md5',
        sites: [
          SiteInfo(key: 'a', name: '站点 A', api: 'nodejs_a'),
        ],
      ),
      const SourceInfo(
        id: 'cat-5',
        type: 'cat',
        name: '另一猫源',
        url: 'https://example.com/other/index.js.md5',
        sites: [
          SiteInfo(key: 'b', name: '站点 B', api: 'nodejs_b'),
        ],
      ),
    ]);

    final store = await AppStore.load();
    final catSource = store.sources.firstWhere((s) => s.id == 'cat-4');
    expect(
      store.spiderAddressOf(catSource),
      'https://example.com/douer/index.js.md5',
      reason: '改成 cat 后不能把猫源宿主的大门关上',
    );
    // 聚合按 type 收集：选中一个 cat 源应把另一个 cat 源也纳入搜索。
    final aggregated = store.sitesForSearch(
      {'cat-4'},
      aggregate: true,
    );
    expect(aggregated.map((s) => s.name), containsAll(['站点 A', '站点 B']));
  });
}
