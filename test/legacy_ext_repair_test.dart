import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/models/models.dart';

/// Rows written by builds before `site_parser` encoded `ext` objects are strings
/// of Dart's `Map.toString()` shape. The spiders read them with Gson, where a
/// bare `http://…` value is cut off by the `//` line comment, so `init` NPEs and
/// the whole source dies. These cases pin the read-side repair.
void main() {
  group('repairLegacyExtText', () {
    test('restores a single-quoted-free site map', () {
      const broken = '{site: http://38.76.197.172:12521/}';
      final fixed = repairLegacyExtText(broken);

      expect(jsonDecode(fixed), {'site': 'http://38.76.197.172:12521/'});
    });

    test('restores a multi-key netdisk ext', () {
      // Shape seen in 小虎斑's config: several token files plus the site.
      const broken =
          '{tyitoken: http://127.0.0.1:9978/file/TVBox/tyitoken.txt, '
          'dutoken: http://127.0.0.1:9978/file/TVBox/dutoken.txt, '
          'site: http://38.76.197.172:16969/}';
      final decoded = jsonDecode(repairLegacyExtText(broken)) as Map;

      expect(decoded['site'], 'http://38.76.197.172:16969/');
      expect(
        decoded['tyitoken'],
        'http://127.0.0.1:9978/file/TVBox/tyitoken.txt',
      );
      expect(decoded.keys, hasLength(3));
    });

    test('keeps numbers numeric and text with dots as text', () {
      // `version: 3.0.0.7` must not become a number, `decrypt: 0` must.
      const broken =
          '{host: http://122.228.193.211:18008, pkg: com.dytiantang.one, '
          'version: 3.0.0.7, decrypt: 0}';
      final decoded = jsonDecode(repairLegacyExtText(broken)) as Map;

      expect(decoded['host'], 'http://122.228.193.211:18008');
      expect(decoded['version'], '3.0.0.7');
      expect(decoded['decrypt'], 0);
    });

    test('leaves a value containing commas as text when nesting is safe', () {
      // The comma sits inside braces, so the top-level split must not break it.
      const broken = '{ua: okhttp/3.14.9, extra: {a: b, c: d}}';
      final decoded = jsonDecode(repairLegacyExtText(broken)) as Map;

      expect(decoded['ua'], 'okhttp/3.14.9');
      expect(decoded['extra'], {'a': 'b', 'c': 'd'});
    });

    test('passes through ext that is already valid JSON', () {
      const good = '{"site":"http://x/","n":1}';
      expect(repairLegacyExtText(good), good);
    });

    test('passes through plain strings and empty values', () {
      expect(repairLegacyExtText(''), '');
      expect(repairLegacyExtText('http://x/'), 'http://x/');
      expect(repairLegacyExtText('tvfan/Cloud-drive.txt'), 'tvfan/Cloud-drive.txt');
    });

    test('refuses to guess when the shape is not a flat map', () {
      // A stray segment without a colon means the split is unreliable; the
      // original must survive untouched rather than be replaced by a guess.
      const broken = '{site: http://x/, trailing}';
      expect(repairLegacyExtText(broken), broken);
    });

    test('does not touch a quoted-key payload it did not write', () {
      // Not the Map.toString() shape: bail out instead of re-quoting.
      const odd = '{"site" http://x/}';
      expect(repairLegacyExtText(odd), odd);
    });
  });

  group('SiteInfo', () {
    test('fromJson heals a legacy ext so the spider can read it', () {
      final site = SiteInfo.fromJson(const {
        'key': 'MoggCAT',
        'name': '网盘',
        'api': 'csp_MoggCAT',
        'ext': '{site: http://38.76.197.172:12521/}',
      });

      expect(site.api, 'csp_MoggCAT');
      final decoded = jsonDecode(site.ext) as Map;
      expect(decoded['site'], 'http://38.76.197.172:12521/');
    });

    test('fromJson keeps an already-correct ext byte for byte', () {
      const good = '{"site":"http://x/"}';
      final site = SiteInfo.fromJson(const {'key': 'k', 'name': 'n', 'ext': good});
      expect(site.ext, good);
    });
  });
}
