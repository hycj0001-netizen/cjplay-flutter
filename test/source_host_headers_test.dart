import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/source_host.dart';

/// `/proxy` replies carry their headers as an object whose values are either
/// one string or a list of strings -- catvod's own proxies do both. The decoder
/// must keep that shape instead of stringifying: a list flattened with
/// `'${entry.value}'` becomes `[a, b]`, which no HTTP client can read.
void main() {
  group('SourceHost.headersOf', () {
    test('keeps every value of a repeated header', () {
      final headers = SourceHost.headersOf({
        'set-cookie': ['a=1; Path=/', 'b=2; Path=/'],
        'content-type': ['text/html; charset=utf-8'],
      });

      expect(headers['set-cookie'], ['a=1; Path=/', 'b=2; Path=/']);
      expect(headers['content-type'], ['text/html; charset=utf-8']);
    });

    test('a single string becomes a one-element list', () {
      final headers = SourceHost.headersOf({'content-type': 'text/html'});

      expect(headers, {
        'content-type': ['text/html'],
      });
    });

    test('non-string scalars are read the way they are written', () {
      final headers = SourceHost.headersOf({'content-length': 12});

      expect(headers['content-length'], ['12']);
    });

    test('a JSON string body is decoded before it is read', () {
      final headers = SourceHost.headersOf(
        '{"X-Source":["a","b"],"X-One":"1"}',
      );

      expect(headers['X-Source'], ['a', 'b']);
      expect(headers['X-One'], ['1']);
    });

    test('nothing useful in stays nothing out', () {
      expect(SourceHost.headersOf(null), isEmpty);
      expect(SourceHost.headersOf('   '), isEmpty);
      expect(SourceHost.headersOf('not json'), isEmpty);
      expect(SourceHost.headersOf(42), isEmpty);
    });

    test('a nameless header is dropped rather than sent', () {
      final headers = SourceHost.headersOf({'': 'x', 'X-Kept': 'y'});

      expect(headers, {
        'X-Kept': ['y'],
      });
    });
  });
}
