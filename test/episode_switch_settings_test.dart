import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/player/gesture_position.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/ui_locale.dart';

const _verticalKey = Key('lcb_row_vertical_episode_switch');
const _twoFingerKey = Key('lcb_row_two_finger_episode_switch');

Future<void> _openPlayback(WidgetTester tester) async {
  UiLocale.debugReset();
  tester.view.physicalSize = const Size(1920, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
  await tester.tap(find.text('设置').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('播放'));
  await tester.pumpAndSettle();
}

bool _rowDisabled(WidgetTester tester, Key key) {
  final opacities = tester.widgetList<Opacity>(
    find.descendant(of: find.byKey(key), matching: find.byType(Opacity)),
  );
  return opacities.any((o) => o.opacity == 0.45);
}

void main() {
  testWidgets('双指换集依赖上下滑动换集：联动打开/关闭禁用并记住手动偏好', (
    tester,
  ) async {
    await _openPlayback(tester);
    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;

    // 初始：上下关、双指关且禁用，点双指无效。
    expect(store.settings.verticalEpisodeSwitch, isFalse);
    expect(store.settings.twoFingerEpisodeSwitch, isFalse);
    expect(_rowDisabled(tester, _twoFingerKey), isTrue);
    await tester.tap(find.byKey(_twoFingerKey));
    await tester.pumpAndSettle();
    expect(store.settings.twoFingerEpisodeSwitch, isFalse);

    // 打开上下：默认把双指一并打开，双指变为可操作。
    await tester.tap(find.byKey(_verticalKey));
    await tester.pumpAndSettle();
    expect(store.settings.verticalEpisodeSwitch, isTrue);
    expect(store.settings.twoFingerEpisodeSwitch, isTrue);
    expect(_rowDisabled(tester, _twoFingerKey), isFalse);

    // 手动关闭双指：记住偏好；关掉上下再打开时不再联动打开它，但可操作。
    await tester.tap(find.byKey(_twoFingerKey));
    await tester.pumpAndSettle();
    expect(store.settings.twoFingerEpisodeSwitch, isFalse);
    expect(store.settings.twoFingerEpisodeSwitchPreferred, isFalse);

    await tester.tap(find.byKey(_verticalKey));
    await tester.pumpAndSettle();
    expect(store.settings.verticalEpisodeSwitch, isFalse);
    expect(store.settings.twoFingerEpisodeSwitch, isFalse);
    expect(_rowDisabled(tester, _twoFingerKey), isTrue);

    await tester.tap(find.byKey(_verticalKey));
    await tester.pumpAndSettle();
    expect(store.settings.verticalEpisodeSwitch, isTrue);
    expect(store.settings.twoFingerEpisodeSwitch, isFalse);
    expect(store.settings.twoFingerEpisodeSwitchPreferred, isFalse);
    expect(_rowDisabled(tester, _twoFingerKey), isFalse);

    // 手动重新打开双指后偏好恢复为开；再关开上下又会联动打开。
    await tester.tap(find.byKey(_twoFingerKey));
    await tester.pumpAndSettle();
    expect(store.settings.twoFingerEpisodeSwitch, isTrue);
    expect(store.settings.twoFingerEpisodeSwitchPreferred, isTrue);

    await tester.tap(find.byKey(_verticalKey));
    await tester.pumpAndSettle();
    expect(store.settings.twoFingerEpisodeSwitch, isFalse);
    expect(_rowDisabled(tester, _twoFingerKey), isTrue);

    await tester.tap(find.byKey(_verticalKey));
    await tester.pumpAndSettle();
    expect(store.settings.twoFingerEpisodeSwitch, isTrue);
    expect(_rowDisabled(tester, _twoFingerKey), isFalse);
  });

  test('换集开关偏好持久化与旧数据迁移', () {
    final s = const AppSettings()
        .copyWith(
          verticalEpisodeSwitch: true,
          twoFingerEpisodeSwitch: false,
          twoFingerEpisodeSwitchPreferred: false,
        );
    final restored = AppSettings.fromJson(s.toJson());
    expect(restored.verticalEpisodeSwitch, isTrue);
    expect(restored.twoFingerEpisodeSwitch, isFalse);
    expect(restored.twoFingerEpisodeSwitchPreferred, isFalse);

    // 旧数据缺偏好字段：上下开着且双指关着时，按当时双指实际值当偏好。
    final legacyOff = AppSettings.fromJson({
      'verticalEpisodeSwitch': true,
      'twoFingerEpisodeSwitch': false,
    });
    expect(legacyOff.twoFingerEpisodeSwitchPreferred, isFalse);

    // 上下原本关着：没有偏好记录，默认偏好为开。
    final legacyClosed = AppSettings.fromJson({
      'verticalEpisodeSwitch': false,
      'twoFingerEpisodeSwitch': false,
    });
    expect(legacyClosed.twoFingerEpisodeSwitchPreferred, isTrue);
  });

  test('换集模式：上下滑动关着时双指的残余值不生效', () {
    expect(
      episodeSwitchModeFor(
        verticalEpisodeSwitch: false,
        twoFingerEpisodeSwitch: true,
      ),
      EpisodeSwitchMode.none,
    );
    expect(
      episodeSwitchModeFor(
        verticalEpisodeSwitch: true,
        twoFingerEpisodeSwitch: false,
      ),
      EpisodeSwitchMode.singleCenter,
    );
    expect(
      episodeSwitchModeFor(
        verticalEpisodeSwitch: true,
        twoFingerEpisodeSwitch: true,
      ),
      EpisodeSwitchMode.twoFinger,
    );
  });
}
