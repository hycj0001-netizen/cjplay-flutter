import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/ui/pages/player_page.dart';

/// media_kit needs the native libmpv DLL before a PlayerPage can be mounted,
/// which unit tests do not ship. Guard the exact lifecycle regression here:
/// StoreScope is inherited, so the one-shot open must start from
/// didChangeDependencies rather than initState.
void main() {
  test('播放页开播不放在 initState', () {
    final source = File('lib/ui/pages/player_page.dart').readAsStringSync();

    final initStart = source.indexOf('void initState()');
    final initEnd = source.indexOf('\n  }', initStart);
    final initBody = source.substring(initStart, initEnd);

    final depsStart = source.indexOf('void didChangeDependencies()');
    final depsEnd = source.indexOf('\n  }', depsStart);
    final depsBody = source.substring(depsStart, depsEnd);

    expect(initBody, isNot(contains('_open(')));
    expect(depsBody, contains('_open()'));
    expect(depsBody, contains('_opened'));
  });

  test('mpv 内核属性是纯数字，不带 widget 描述串也不碰 vo', () {
    final props = mpvKernelProps(
      maxBufferMB: 400,
      maxBufferSeconds: 300,
    );
    expect(props['demuxer-max-bytes'], '419430400');
    expect(props['demuxer-readahead-secs'], '300');
    // vo 必须留给 media_kit 的 vo=libmpv：写 gpu 会让 libmpv 脱离 texture
    // 自己开原生窗口，画面变成独立弹窗（package:media_kit）。
    expect(props.containsKey('vo'), isFalse);
    // 每个写给 mpv 的数值属性都必须能被解析成数字，绝不能混进对象 toString。
    for (final key in ['demuxer-max-bytes', 'demuxer-readahead-secs']) {
      expect(num.tryParse(props[key]!), isNotNull, reason: '$key 必须是数字');
    }
  });
}
