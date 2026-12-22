import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/script_runtime.dart';

/// `supportsJar` 曾经只问「factory 是不是空的」。Android 的 factory 只认
/// `py`（在进程内跑 Python），对 `jar` 一律回答 null——非空却什么也交不出来。
/// 于是 Android 上被判成「能跑 jar 站」，用户选完站点才在 _startHost 里看到
/// 「没有可用的 jar 运行时」，而真正的原因是这一版根本没有 jar 运行时。
///
/// 现在能力可以由装配处显式声明；不声明才回落到「factory 非空」的老判据。
const _source = SourceInfo(
  id: 's1',
  type: 'tvbox',
  name: '源',
  url: '',
  spider: 'https://example.com/spider.jar;md5;abc',
);

const _jarSite = SiteInfo(key: 'k1', name: 'jar 站', api: 'csp_Demo');

ScriptRuntime _runtime({bool? jarAvailable}) => ScriptRuntime(
  pythonPath: '',
  hostScript: '',
  cacheDir: Directory.systemTemp,
  // 非空 factory，但对每一种 kind 都回答 null——Android 装配的真实形状。
  hostFactory: (kind) => null,
  jarAvailable: jarAvailable,
);

void main() {
  test('factory 非空不等于能跑 jar：显式声明优先', () {
    expect(_runtime(jarAvailable: false).supportsJar, isFalse);
    expect(_runtime(jarAvailable: true).supportsJar, isTrue);
  });

  test('没声明时仍按 factory 是否注入推断，桌面端行为不变', () {
    expect(_runtime().supportsJar, isTrue);
  });

  test('平台不含 jar 时，csp_ 站点给出的是原因而不是缺运行时', () async {
    final runtime = _runtime(jarAvailable: false);
    addTearDown(runtime.dispose);

    final host = await runtime.sourceFor(source: _source, site: _jarSite);

    expect(host, isNull);
    expect(runtime.lastError, contains('本版不含 jar 运行时'));
    expect(runtime.lastError, contains('csp_Demo'));
  });
}
