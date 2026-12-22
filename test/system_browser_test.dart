import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/system_browser.dart';

void main() {
  test('windows hands the exact loopback panel URL to ShellExecute', () {
    expect(
      windowsBrowserArguments(Uri.parse('http://127.0.0.1:2334/website')),
      <String>['/c', 'start', '', 'http://127.0.0.1:2334/website'],
    );
  });

  test('the empty start title keeps the URL as the thing being opened', () {
    // `start` takes an optional quoted title. Without the empty placeholder a
    // URL with a colon would be parsed as the title and nothing would open.
    final args = windowsBrowserArguments(Uri.parse('https://example.com/x'));
    expect(args[0], '/c');
    expect(args[1], 'start');
    expect(args[2], '');
    expect(args.last, 'https://example.com/x');
  });

  test('query ampersands are escaped so cmd does not split the URL', () {
    // URLs with `&` separators (the old QQ invite link, and any query string)
    // break under cmd: a bare `&` splits commands, so `start` opened a
    // truncated URL while the tail failed and looked like a failed launch.
    // The fix stays useful even though the current invite link is a short URL.
    const url =
        'http://qm.qq.com/cgi-bin/qm/qr?_wv=1027&k=ABC&authKey=x%2Fy&group_code=1135140690';
    final args = windowsBrowserArguments(Uri.parse(url));
    expect(args.last, contains('^&k=ABC'));
    expect(args.last, contains('^&authKey=x%2Fy'));
    expect(args.last, contains('^&group_code=1135140690'));
    // Percent-encoded bytes must survive untouched — cmd only expands %NAME%.
    expect(args.last, contains('%2F'));
  });

  test('cmd escape doubles carets first and leaves plain URLs unchanged', () {
    expect(escapeUrlForCmd('https://example.com/x'), 'https://example.com/x');
    expect(escapeUrlForCmd('a^b&c|d<e>f(g)h'), 'a^^b^&c^|d^<e^>f^(g^)h');
  });
}
