@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/jar_stager.dart';
import 'package:lai_cui_ba/services/remote_jar_host.dart';

/// End-to-end against the running compat host (emulator-5570, com.langhuan.tv).
/// Not part of `flutter test` by default -- needs `--tags live`.
Future<String> _adb(List<String> args) async {
  final proc = await Process.run('adb', ['-s', 'emulator-5570', ...args]);
  if (proc.exitCode != 0) {
    throw JarStagerException('${proc.stderr}'.trim());
  }
  return '${proc.stdout}'.trim();
}

void main() {
  test('stages a real jar and drives a real spider', () async {
    final tokenFile = File('../.tmp/bcl_token.txt');
    final jarFile = File('../.tmp/spider.jar');
    if (!tokenFile.existsSync() || !jarFile.existsSync()) {
      markTestSkipped('需要 .tmp/bcl_token.txt 与 .tmp/spider.jar');
      return;
    }
    final token = tokenFile.readAsStringSync().trim();

    final stager = JarStager(adb: _adb);
    final guestPath = await stager.stage('file://${jarFile.absolute.path}');

    final host = RemoteJarHost(
      rpcUri: Uri.parse('http://127.0.0.1:26730/rpc'),
      token: token,
      jarPathFor: (_) async => guestPath,
    );
    await host.start();
    host.bind('probe', jar: 'file://${jarFile.absolute.path}', api: 'csp_HBApp99CAT');
    final home = await host.call(
      key: 'probe',
      path: '',
      method: 'home',
      ext: '{"host":"http://103.217.190.91:19987/app/bn","name":"半日闲"}',
      args: [true],
    );
    final decoded = jsonDecode(home);
    expect(decoded, isA<Map>());
    expect(decoded['class'], isA<List>());
  });
}
