import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/idna_host.dart';

void main() {
  group('normalizeUriHost', () {
    test('Chinese domain becomes punycode so the socket layer accepts it', () {
      final uri = Uri.parse('http://www.饭太硬.cc/tv');
      // Dart stores the host percent-encoded; that is what breaks getUrl().
      expect(uri.host, 'www.%E9%A5%AD%E5%A4%AA%E7%A1%AC.cc');

      final normalized = normalizeUriHost(uri);
      expect(normalized.host, 'www.xn--sss604efuw.cc');
      expect(normalized.toString(), 'http://www.xn--sss604efuw.cc/tv');
    });

    test('already percent-encoded and already-punycode hosts are stable', () {
      final percent = Uri.parse('https://www.%E9%A5%AD%E5%A4%AA%E7%A1%AC.cc/tv');
      expect(
        normalizeUriHost(percent).host,
        'www.xn--sss604efuw.cc',
      );

      final puny = Uri.parse('https://www.xn--sss604efuw.cc/tv');
      expect(normalizeUriHost(puny), same(puny));
      expect(normalizeUriHost(puny).host, 'www.xn--sss604efuw.cc');
    });

    test('multiple Unicode labels and umlauts encode correctly', () {
      expect(
        normalizeUriHost(Uri.parse('http://例子.测试/path')).host,
        'xn--fsqu00a.xn--0zwm56d',
      );
      expect(
        normalizeUriHost(Uri.parse('https://münich.de/a')).host,
        'xn--mnich-.de',
      );
    });

    test('ASCII hosts, IPv4, IPv6 and link-local zone ids pass through', () {
      for (final raw in [
        'http://example.com/x',
        'http://127.0.0.1:8080/x',
        'http://[::1]:8080/x',
        'http://[fe80::1%25eth0]/x',
      ]) {
        final uri = Uri.parse(raw);
        expect(normalizeUriHost(uri), same(uri), reason: raw);
      }
    });

    test('query and path unicode are untouched', () {
      final uri = Uri.parse('http://例子.测试/路径?q=中文');
      final normalized = normalizeUriHost(uri);
      expect(normalized.host, 'xn--fsqu00a.xn--0zwm56d');
      expect(normalized.path, uri.path);
      expect(normalized.query, uri.query);
    });
  });
}
