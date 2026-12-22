import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/services/store.dart';

/// 老版本的 AppSettings 出厂默认把 danmakuEnabled 写成 true，很多安装里已经
/// 持久化了这个值。只改代码默认值救不了他们——fromJson 只在键缺失时才用 false
/// 兜底。加一次性迁移把这类存量 true 归位到 false；迁移只做一次，之后用户在
/// 设置页或播放页主动开的 true 要照常保留。
void main() {
  setUp(() {
    AppStore.seedSampleUserData = false;
  });
  tearDown(() {
    AppStore.seedSampleUserData = true;
  });

  test('存量 danmakuEnabled:true 首次加载归为 false', () async {
    SharedPreferences.setMockInitialValues({
      'seeded': true,
      'settings': jsonEncode({'danmakuEnabled': true}),
    });

    final store = await AppStore.load();
    expect(
      store.settings.danmakuEnabled,
      isFalse,
      reason: '老用户升级后第一眼不该看到高亮的弹幕按钮',
    );
  });

  test('迁移只做一次：之后用户主动开的 true 不再被覆盖', () async {
    SharedPreferences.setMockInitialValues({
      'seeded': true,
      'settings': jsonEncode({'danmakuEnabled': true}),
    });

    await AppStore.load(); // 迁移，归位到 false
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'settings',
      jsonEncode({'danmakuEnabled': true}), // 模拟用户之后主动打开
    );

    final reloaded = await AppStore.load();
    expect(
      reloaded.settings.danmakuEnabled,
      isTrue,
      reason: '迁移标记已存在，用户主动开的弹幕不能被再次清掉',
    );
  });
}
