import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/chaquopy_py_host.dart';
import 'package:lai_cui_ba/services/js_host.dart';
import 'package:lai_cui_ba/services/py_host.dart';
import 'package:lai_cui_ba/services/remote_jar_host.dart';
import 'package:lai_cui_ba/services/source_host.dart';

/// The home catalogue decides whether to send categories one at a time or as
/// a concurrent batch from [SourceHost.serializesCalls]. These assertions pin
/// each real host to the scheduling its runtime actually has and keep the
/// default per-category budget in place.
void main() {
  test('only runtimes that answer calls in order are marked serial', () {
    expect(
      SourceHost(executable: '', script: '', label: 'test').serializesCalls,
      isFalse,
    );
    // Python host: one thread per request.
    expect(
      PyHost(pythonPath: 'python', hostScript: 'py_host.py').serializesCalls,
      isFalse,
    );
    expect(
      ChaquopyPyHost(exec: (_) async => '{}').serializesCalls,
      isFalse,
    );

    // Node `.js` host: single promise queue.
    expect(
      JsHost(
        nodePath: 'node',
        hostScript: 'js_site_host.js',
        dataDir: 'data',
      ).serializesCalls,
      isTrue,
    );
    // Compat guest: one RPC at a time.
    expect(
      RemoteJarHost(
        rpcUri: Uri.parse('http://127.0.0.1:9979/rpc'),
        token: 'token',
        jarPathFor: (_) async => '/guest/a.jar',
      ).serializesCalls,
      isTrue,
    );
  });

  test('hosts without a native bridge budget keep the 15s default', () {
    expect(
      PyHost(pythonPath: 'python', hostScript: 'py_host.py')
          .categoryCallTimeout,
      const Duration(seconds: 15),
    );
    expect(
      ChaquopyPyHost(exec: (_) async => '{}').categoryCallTimeout,
      const Duration(seconds: 15),
    );
  });
}
