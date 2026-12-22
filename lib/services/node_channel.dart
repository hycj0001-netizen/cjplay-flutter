import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'cat_control.dart';

/// Dart client for the Android `langhuan/node` MethodChannel, ported from the
/// original APK's NodeRuntime (same channel and method names).
///
/// The native side dlopen()s a user-installed nodejs-mobile libnode.so and runs
/// our cat_host.js in-process. This class only drives the lifecycle
/// (`state` / `install` / `load` / `unload`); source queries still go straight
/// to the returned HTTP port via [SpiderClient], exactly as on desktop.
///
/// Every method is injectable via [invoke] so the protocol can be tested on the
/// desktop without a MethodChannel.
/// Single source of truth for the install status shown in Settings. Both the
/// Node.js sub-page (which performs the install) and the parent plugin-list
/// row (which displays 未安装/已安装) listen to this, so a successful install
/// updates the parent immediately instead of leaving a stale 未安装 behind.
/// Initial null means "not probed yet"; listeners treat it as 未安装.
final ValueNotifier<NodeState?> nodeStatus = ValueNotifier<NodeState?>(null);

class NodeChannel {
  NodeChannel({Future<T?> Function<T>(String method, [Object? args])? invoke})
      : _invoke = invoke ?? _platformInvoke;

  static const channel = MethodChannel('langhuan/node');

  final Future<T?> Function<T>(String method, [Object? args]) _invoke;

  static Future<T?> _platformInvoke<T>(String method, [Object? args]) =>
      channel.invokeMethod<T>(method, args);

  NodeState _stateFrom(Map<dynamic, dynamic> raw) => NodeState(
        installed: raw['installed'] == true,
        abi: '${raw['abi'] ?? ''}',
        supported: raw['supported'] == true,
        version: '${raw['version'] ?? ''}',
        size: (raw['size'] as num?)?.toInt() ?? 0,
        running: raw['running'] == true,
        error: raw['error']?.toString(),
      );

  /// `{installed, abi, supported, version, size, running, error}`.
  Future<NodeState> state() async {
    final raw = await _invoke<Map<dynamic, dynamic>>('state');
    if (raw == null) throw const NodeChannelException('Node 宿主没有应答 state');
    return _stateFrom(raw);
  }

  /// Installs a nodejs-mobile libnode.so (raw .so or a release zip) from
  /// [path]. Native verifies the SHA256 and returns the new [NodeState].
  Future<NodeState> install(String path) async {
    final raw = await _invoke<Map<dynamic, dynamic>>('install', {'path': path});
    if (raw == null) throw const NodeChannelException('安装没有应答');
    return _stateFrom(raw);
  }

  /// Deletes the verified runtime from the app's private storage. Only the
  /// Node.js bytes go away: source configs are untouched. Native returns the
  /// fresh state, so callers can update [nodeStatus] from one round trip.
  Future<NodeState> uninstall() async {
    final raw = await _invoke<Map<dynamic, dynamic>>('uninstall');
    if (raw == null) throw const NodeChannelException('卸载没有应答');
    return _stateFrom(raw);
  }

  /// Loads a bundle directory and returns the source's HTTP port.
  Future<int> load(String id, String dir) async {
    final port = await _invoke<dynamic>('load', {'id': id, 'dir': dir});
    if (port is int && port > 0) return port;
    throw NodeChannelException('加载源失败：$port');
  }

  Future<void> unload(String id) async {
    await _invoke<dynamic>('unload', {'id': id});
  }
}

class NodeState {
  const NodeState({
    required this.installed,
    required this.abi,
    required this.supported,
    required this.version,
    required this.size,
    required this.running,
    this.error,
  });

  final bool installed;
  final String abi;
  final bool supported;
  final String version;
  final int size;
  final bool running;
  final String? error;

  bool get ready => installed && supported;

  /// A one-click download is only meaningful on a supported device that has
  /// no verified runtime yet. Reinstalling is a separate, explicit action
  /// (local file overwrite), never a tap on the "installed" row.
  bool get canDownload => supported && !ready;
}

class NodeChannelException implements Exception {
  const NodeChannelException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Plain-language reason shown when the Android Node.js runtime is absent or
/// unsupported. Kept distinct from raw platform errors: users need to know
/// what to do, not read `PlatformException(NODE, ...)`.
const String nodeMissingNotice = '这台设备还没安装猫源运行环境（Node.js）';
const String nodeUnsupportedNotice = '这台设备的架构暂不支持 Node.js 运行环境！';

/// Converts a raw runtime failure into a user-facing reason. Returns null for
/// anything that is not a Node.js setup problem, so callers keep their own
/// wording for ordinary network/parse failures.
String? nodeSetupReason(Object? error) {
  final text = error?.toString() ?? '';
  if (text.contains('还没有安装 Node.js 运行环境')) return nodeMissingNotice;
  if (text.contains('没有对应的 Node.js')) return nodeUnsupportedNotice;
  // A PlatformException(NODE, ...) is NOT necessarily a missing install. The
  // runtime file can be present and verified yet fail to start — dlopen of
  // libnode/libnodeshim, dlsym of node::Start, missing c++_shared, a 15s ping
  // timeout, or the process exiting. The old blanket translation turned all
  // of those into "还没安装", which contradicted the settings page showing
  // 已安装 and sent users to re-download a runtime they already had. Surface
  // the native detail verbatim (minus the PlatformException wrapper) so the
  // real failure is actionable. It intentionally does not match
  // isNodeSetupError, so the home page no longer offers a useless reinstall.
  if (error is PlatformException && error.code == 'NODE') {
    final detail = error.message?.toString().trim() ?? '';
    if (detail.isNotEmpty) return detail;
  }
  return null;
}

/// Whether [message] is one of the normalised setup notices above. The home
/// page uses this to offer the install shortcut instead of a useless retry.
bool isNodeSetupError(String? message) =>
    message == nodeMissingNotice || message == nodeUnsupportedNotice;

/// Only a missing runtime can be installed by the user. An unsupported
/// architecture has no compatible build to download, so the home notice must
/// explain the situation without offering a 去安装 button that can never work.
bool canInstallNode(String? message) => message == nodeMissingNotice;

/// A [CatControl] backed by the in-process Android Node host, used by
/// [SpiderSession] in place of the desktop [CatHost].
class AndroidCatHost implements CatControl {
  AndroidCatHost({NodeChannel? channel}) : _channel = channel ?? NodeChannel();

  final NodeChannel _channel;
  int? _port;

  @override
  bool get isRunning => _port != null;

  @override
  Future<int> start({int controlPort = 0}) async {
    final state = await _channel.state();
    if (!state.ready) {
      throw NodeChannelException(
        state.supported
            ? '还没有安装 Node.js 运行环境'
            : '这台设备的架构（${state.abi}）没有对应的 Node.js',
      );
    }
    return controlPort; // Native picks its own control port; value unused.
  }

  @override
  Future<int> loadSource(String id, String dir) async {
    final port = await _channel.load(id, dir);
    _port = port;
    return port;
  }

  @override
  Future<void> unloadSource(String id) => _channel.unload(id);

  @override
  Future<void> stop() async {
    _port = null;
    // The native host is a process-wide singleton and is intentionally kept
    // alive across sessions (restarting Node in-process is unsafe), matching
    // the original's behaviour.
  }
}
