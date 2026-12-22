import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Android release manifest', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml');

    test('exists', () {
      expect(manifest.existsSync(), isTrue);
    });

    test('declares INTERNET so a release APK can reach any source', () {
      // debug/ and profile/ declare this for hot reload, but a release APK is
      // built from main/ only. Missing it makes every HTTP call fail with
      // "No address associated with hostname", which reads like a dead mirror.
      final xml = manifest.readAsStringSync();
      expect(
        xml.contains('<uses-permission android:name="android.permission.INTERNET"/>'),
        isTrue,
        reason: 'release APK needs INTERNET for sources, Node downloads and playback',
      );
    });

    test('allows cleartext so 127.0.0.1 Node control and http sources work', () {
      // NodeRuntime drives cat_host over http://127.0.0.1:<port>; Dart's
      // HttpClient, spider_client and plain-http sources are all cleartext.
      // targetSdk 36 makes Android 9+ block them by default. The original
      // 1.1.9 APK declares this too. Without it a release install fails with
      // "Cleartext HTTP traffic to 127.0.0.1 not permitted".
      final xml = manifest.readAsStringSync();
      expect(
        xml.contains('android:usesCleartextTraffic="true"'),
        isTrue,
        reason: 'cleartext is required for in-process Node host and http sources',
      );
    });
  });
}
