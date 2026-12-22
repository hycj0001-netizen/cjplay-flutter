import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:lai_cui_ba/services/cat_bundle.dart';
import 'package:lai_cui_ba/services/script_runtime.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('lcb-cat-local-');
  });

  tearDown(() {
    if (root.existsSync()) {
      try {
        root.deleteSync(recursive: true);
      } on FileSystemException {
        // Windows may hold a handle briefly; %TEMP% is fine.
      }
    }
  });

  test('a staged file:// bundle is recognised without a network address', () {
    final index = File(p.join(root.path, 'index.js'))
      ..writeAsStringSync('var a={meta:{key:"a",name:"A",type:3},api:"x"};');
    final url = Uri.file(index.path).toString();

    expect(isCatBundleAddress(url), isTrue);
  });

  test('CatBundle loads a local bundle and parses its sites offline', () async {
    final bundle = Directory(p.join(root.path, '猫源'))..createSync();
    final index = File(p.join(bundle.path, 'index.js'))
      ..writeAsStringSync(
        'var a={meta:{key:"duoduo",name:"D",type:3},api:"x"};',
      );
    File(p.join(bundle.path, 'index.config.js')).writeAsStringSync('({})');
    final cache = Directory(p.join(root.path, 'unused-cache'))..createSync();

    final bundleResult = await CatBundle(rootDir: cache).ensure(
      Uri.file(index.path).toString(),
    );
    expect(bundleResult.ok, isTrue);
    expect(bundleResult.note, '本地猫源包');
    expect(p.normalize(bundleResult.dir), p.normalize(bundle.path));
    expect(cache.listSync(), isEmpty); // nothing downloaded into the cache

    final sites = await CatBundle(rootDir: cache).resolveSites(
      Uri.file(index.path).toString(),
    );
    expect(sites.ok, isTrue);
    expect(sites.sites.single.key, 'nodejs_duoduo');
  });

  test('a missing local index.js reports instead of fetching', () async {
    final cache = Directory(p.join(root.path, 'unused-cache'))..createSync();
    final url = Uri.file(p.join(root.path, 'index.js')).toString();

    final result = await CatBundle(rootDir: cache).ensure(url);

    expect(result.ok, isFalse);
    expect(result.error, contains('本地猫源包缺少 index.js'));
  });

  test('a proxy error page is not mistaken for a checksum', () async {
    // A dead mirror answers 200 with its own HTML page. Without the 32-hex
    // check that body is taken for the checksum and the failure surfaces as
    // "checksum mismatch", which points at the wrong culprit.
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.write('<html>gateway error</html>');
      await req.response.close();
    });
    addTearDown(() async => server.close());

    final result = await CatBundle(rootDir: root)
        .ensure('http://127.0.0.1:${server.port}/demo/index.js.md5');

    expect(result.ok, isFalse);
    expect(result.error, contains('不是 md5'));
  });

  test('a failing candidate falls through to the next one', () async {
    const js = 'var a={meta:{key:"a",name:"A",type:3},api:"x"};';
    final jsBytes = utf8.encode(js);
    final md5 = crypto.md5.convert(jsBytes).toString();

    Future<HttpServer> serve({required bool broken}) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        if (broken) {
          req.response.statusCode = 500;
        } else if (req.uri.path.endsWith('.md5')) {
          req.response.write(md5);
        } else {
          req.response.add(jsBytes);
        }
        await req.response.close();
      });
      addTearDown(() async => server.close());
      return server;
    }

    final bad = await serve(broken: true);
    final good = await serve(broken: false);

    // Two candidates, the first one refusing: the bundle must still land, which
    // is the whole point of trying mirrors before the original address.
    final bundle = CatBundle(
      rootDir: root,
      candidates: (url) {
        final path = Uri.parse(url).path;
        return [
          'http://127.0.0.1:${bad.port}$path',
          'http://127.0.0.1:${good.port}$path',
        ];
      },
    );
    final result = await bundle.ensure(
      'https://example.invalid/demo/index.js.md5',
    );

    expect(result.ok, isTrue, reason: result.error);
    expect(
      parseCatSites(File(p.join(result.dir, 'index.js')).readAsStringSync()),
      hasLength(1),
    );
  });

  test('a remote http subscription still downloads and md5-verifies', () async {
    // Non-GitHub addresses must be fetched exactly once, never sent through a
    // public mirror. This guards the mirror-retry change in _fetchBytes.
    const js = 'var a={meta:{key:"a",name:"A",type:3},api:"x"};';
    final jsBytes = utf8.encode(js);
    final md5 = crypto.md5.convert(jsBytes).toString();
    var jsHits = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/index.js.md5') {
        req.response.write(md5);
      } else if (req.uri.path == '/index.js') {
        jsHits++;
        req.response.add(jsBytes);
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });
    addTearDown(() async => server.close());

    final url = 'http://127.0.0.1:${server.port}/index.js.md5';
    final result = await CatBundle(rootDir: root).ensure(url);

    expect(result.ok, isTrue, reason: result.error);
    expect(jsHits, 1);
    expect(
      parseCatSites(File(p.join(result.dir, 'index.js')).readAsStringSync())
          .single.key,
      'nodejs_a',
    );
  });
}
