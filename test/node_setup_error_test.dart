import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/node_channel.dart';

void main() {
  group('nodeSetupReason', () {
    test('把原生 PlatformException(NODE, ...) 翻成人话', () {
      final raw = PlatformException(
        code: 'NODE',
        message: '还没有安装 Node.js 运行环境',
      );
      expect(nodeSetupReason(raw), nodeMissingNotice);
      // 反证：原文绝不能继续漏到界面上。
      expect(nodeSetupReason(raw), isNot(contains('PlatformException')));
    });

    test('架构不支持走单独的说明', () {
      expect(
        nodeSetupReason(
          PlatformException(code: 'NODE', message: '没有对应的 Node.js'),
        ),
        nodeUnsupportedNotice,
      );
      // The native side now names the ABI when it refuses to start; it must
      // still collapse to the same actionable notice, not a raw dlopen error.
      expect(
        nodeSetupReason(
          PlatformException(
            code: 'NODE',
            message: '这台设备的架构（x86_64）没有对应的 Node.js',
          ),
        ),
        nodeUnsupportedNotice,
      );
    });

    test('启动失败不再被误报成没安装，native 的真实原因露出来', () {
      // 这些失败都发生在 libnode.so 已装好、校验通过之后。
      for (final detail in [
        'Node.js 启动超时',
        'node failed to start (-1073741511)',
        'dlopen failed: library "libc++_shared.so" not found',
        'Node.js 已经退出（9），请重启应用',
      ]) {
        final raw = PlatformException(code: 'NODE', message: detail);
        final reason = nodeSetupReason(raw);
        expect(reason, detail, reason: 'native 原文应完整保留：$detail');
        expect(reason, isNot(nodeMissingNotice));
        expect(reason, isNot(contains('PlatformException')));
        // 不能再冒出「去安装 Node.js」——那是无效操作。
        expect(isNodeSetupError(reason), isFalse);
      }
    });

    test('其它异常原样不归类，交给调用方保留自己的措辞', () {
      expect(nodeSetupReason(PlatformException(code: 'HTTP', message: '500')), isNull);
      expect(nodeSetupReason('SocketException: Connection refused'), isNull);
      expect(nodeSetupReason(Exception('json decode failed')), isNull);
      expect(nodeSetupReason(null), isNull);
    });

    test('只有归一化后的文案才被认作安装引导', () {
      expect(isNodeSetupError(nodeMissingNotice), isTrue);
      expect(isNodeSetupError(nodeUnsupportedNotice), isTrue);
      expect(isNodeSetupError('PlatformException(NODE, ...)'), isFalse);
      expect(isNodeSetupError(null), isFalse);
    });

    test('只有「未安装」才给安装引导，架构不支持只如实说明', () {
      expect(nodeUnsupportedNotice, '这台设备的架构暂不支持 Node.js 运行环境！');
      expect(canInstallNode(nodeMissingNotice), isTrue);
      expect(canInstallNode(nodeUnsupportedNotice), isFalse);
      expect(canInstallNode('PlatformException(NODE, ...)'), isFalse);
      expect(canInstallNode(null), isFalse);
    });
  });
}
