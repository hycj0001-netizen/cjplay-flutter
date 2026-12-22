import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/jar_address.dart';

/// Shared parsing vectors. Keep in sync with
/// `android/app/src/test/kotlin/app/laicuiba/jar/JarAddressTest.kt`.
void main() {
  const digest = '0123456789abcdef0123456789abcdef';

  group('JarAddress.parse', () {
    test('plain remote URL keeps its location and declares no digest', () {
      final parsed = JarAddress.parse('  https://x.example/spider.jar  ');
      expect(parsed.raw, 'https://x.example/spider.jar');
      expect(parsed.location, 'https://x.example/spider.jar');
      expect(parsed.isRemote, isTrue);
      expect(parsed.md5, isNull);
      expect(parsed.md5Url, isNull);
      expect(parsed.hasDeclaredDigest, isFalse);
    });

    test('declared md5 is lower-cased and detached from the location', () {
      final parsed = JarAddress.parse(
        'https://x.example/spider.jar;md5;0123456789ABCDEF0123456789ABCDEF',
      );
      expect(parsed.location, 'https://x.example/spider.jar');
      expect(parsed.md5, digest);
      expect(parsed.md5Url, isNull);
      expect(parsed.toAddress(), 'https://x.example/spider.jar;md5;$digest');
    });

    test('empty declared digest means no digest, not invalid', () {
      final parsed = JarAddress.parse('https://x.example/spider.jar;md5;');
      expect(parsed.location, 'https://x.example/spider.jar');
      expect(parsed.hasDeclaredDigest, isFalse);
    });

    test('a checksum URL is kept as md5Url', () {
      final parsed = JarAddress.parse(
        'https://x.example/spider.jar;md5;https://x.example/spider.jar.md5',
      );
      expect(parsed.location, 'https://x.example/spider.jar');
      expect(parsed.md5, isNull);
      expect(parsed.md5Url, 'https://x.example/spider.jar.md5');
      expect(parsed.hasDeclaredDigest, isTrue);
    });

    test('malformed digest is rejected before any download', () {
      expect(
        () => JarAddress.parse('https://x.example/spider.jar;md5;abc'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('md5'), contains('32')),
          ),
        ),
      );
      expect(
        () => JarAddress.parse(
          'https://x.example/spider.jar;md5;'
          '0123456789abcdef0123456789abcdef00',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('empty address is rejected', () {
      expect(() => JarAddress.parse('   '), throwsA(isA<FormatException>()));
      expect(
        () => JarAddress.parse(';md5;$digest'),
        throwsA(isA<FormatException>()),
      );
    });

    test('local shapes resolve without percent-decoding', () {
      expect(
        JarAddress.parse(r'file://C:\库\spider.jar').localPath,
        r'C:\库\spider.jar',
      );
      expect(
        JarAddress.parse(r'file:/C:\库\spider.jar').localPath,
        r'C:\库\spider.jar',
      );
      expect(
        JarAddress.parse(r'C:\库\spider.jar').localPath,
        r'C:\库\spider.jar',
      );
      expect(
        JarAddress.parse('FILE:///data/user/0/x/spider.jar').localPath,
        '/data/user/0/x/spider.jar',
      );
      expect(
        JarAddress.parse('file:///C:/库/spider.jar').localPath,
        'C:/库/spider.jar',
      );
      expect(
        JarAddress.parse(r'file:///C:\库\spider.jar').localPath,
        r'C:\库\spider.jar',
      );
    });
  });

  group('JarAddress.parseMd5Document', () {
    test('accepts a bare digest, md5sum lines and a BOM', () {
      expect(JarAddress.parseMd5Document(digest), digest);
      expect(
        JarAddress.parseMd5Document('0123456789ABCDEF0123456789ABCDEF  spider.jar\n'),
        digest,
      );
      expect(
        JarAddress.parseMd5Document('\uFEFF$digest\tspider.jar\r\n'),
        digest,
      );
    });

    test('rejects empty, oversized and non-hex documents', () {
      expect(
        () => JarAddress.parseMd5Document('  \n'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => JarAddress.parseMd5Document('${'a' * 4097}$digest'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('过长'),
          ),
        ),
      );
      expect(
        () => JarAddress.parseMd5Document('abc  spider.jar'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('32 位十六进制'),
          ),
        ),
      );
    });
  });

  group('JarAddress relative resolution', () {
    test('relative path resolves against the subscription URL with suffix', () {
      final parsed = JarAddress.parse('./jars/spider.jar;md5;$digest');
      expect(parsed.isRelative, isTrue);
      final resolved = parsed.resolveAgainstUrl(
        'https://x.example/tvbox/config.json',
      );
      expect(
        resolved.toAddress(),
        'https://x.example/tvbox/jars/spider.jar;md5;$digest',
      );
    });

    test('non-relative addresses are returned unchanged', () {
      final parsed = JarAddress.parse('https://x.example/a.jar');
      expect(
        identical(parsed.resolveAgainstUrl('https://x.example/'), parsed),
        isTrue,
      );
    });
  });
}
