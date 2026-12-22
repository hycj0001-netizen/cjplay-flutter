import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/node_channel.dart';

void main() {
  Map<String, dynamic> readyState({
    bool installed = true,
    bool supported = true,
  }) =>
      {
        'installed': installed,
        'abi': 'arm64-v8a',
        'supported': supported,
        'version': '18.20.4',
        'size': 123456,
        'running': false,
        'error': null,
      };

  test('state 把 MethodChannel 应答映射为 NodeState', () async {
    final channel = NodeChannel(
      invoke: <T>(method, [args]) async {
        expect(method, 'state');
        return readyState() as T;
      },
    );
    final state = await channel.state();
    expect(state.installed, isTrue);
    expect(state.supported, isTrue);
    expect(state.abi, 'arm64-v8a');
    expect(state.version, '18.20.4');
    expect(state.size, 123456);
    expect(state.ready, isTrue);
  });

  test('install 传 path 给原生并返回新的 state', () async {
    Object? captured;
    final channel = NodeChannel(
      invoke: <T>(method, [args]) async {
        expect(method, 'install');
        captured = args;
        return readyState() as T;
      },
    );
    final state = await channel.install('/sdcard/node.zip');
    expect(state.installed, isTrue);
    expect(captured, {'path': '/sdcard/node.zip'});
  });

  test('uninstall 调原生卸载并返回卸载后的 state', () async {
    final channel = NodeChannel(
      invoke: <T>(method, [args]) async {
        expect(method, 'uninstall');
        expect(args, isNull, reason: '卸载不需要路径参数');
        return readyState(installed: false) as T;
      },
    );
    final state = await channel.uninstall();
    expect(state.installed, isFalse);
    expect(state.ready, isFalse);
  });

  test('load 返回源 HTTP 端口，非法端口报错', () async {
    final good = NodeChannel(
      invoke: <T>(method, [args]) async {
        expect(method, 'load');
        expect(args, {'id': 'cat1', 'dir': '/data/cat1'});
        return 34567 as T;
      },
    );
    expect(await good.load('cat1', '/data/cat1'), 34567);

    final bad = NodeChannel(invoke: <T>(method, [args]) async => 0 as T);
    expect(() => bad.load('cat1', '/data/cat1'), throwsA(isA<NodeChannelException>()));
  });

  test('AndroidCatHost 未安装时给出明确错误，不假装就绪', () async {
    final host = AndroidCatHost(
      channel: NodeChannel(
        invoke: <T>(method, [args]) async =>
            readyState(installed: false) as T,
      ),
    );
    expect(
      () => host.start(),
      throwsA(isA<NodeChannelException>().having(
        (e) => e.message,
        'message',
        contains('还没有安装 Node.js'),
      )),
    );
    expect(host.isRunning, isFalse);
  });

  test('AndroidCatHost 设备不支持时说明架构原因', () async {
    final host = AndroidCatHost(
      channel: NodeChannel(
        invoke: <T>(method, [args]) async =>
            readyState(supported: false) as T,
      ),
    );
    expect(
      () => host.start(),
      throwsA(isA<NodeChannelException>().having(
        (e) => e.message,
        'message',
        contains('没有对应的 Node.js'),
      )),
    );
  });

  test('AndroidCatHost start/load/unload/stop 走同一 channel', () async {
    final calls = <String>[];
    final host = AndroidCatHost(
      channel: NodeChannel(
        invoke: <T>(method, [args]) async {
          calls.add(method);
          switch (method) {
            case 'state':
              return readyState() as T;
            case 'load':
              return 40123 as T;
            default:
              return null as T;
          }
        },
      ),
    );
    await host.start();
    expect(await host.loadSource('cat2', '/data/cat2'), 40123);
    expect(host.isRunning, isTrue);
    await host.unloadSource('cat2');
    await host.stop();
    expect(host.isRunning, isFalse);
    expect(calls, ['state', 'load', 'unload']);
  });
}
