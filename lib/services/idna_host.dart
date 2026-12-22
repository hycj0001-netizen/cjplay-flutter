/// IDNA host normalisation for user-supplied URLs.
///
/// Dart's [Uri.parse] percent-encodes non-ASCII host labels instead of
/// converting them to punycode, e.g. `www.饭太硬.cc` becomes
/// `www.%E9%A5%AD%E5%A4%AA%E7%A1%AC.cc`. That is fine for [Uri] itself, but the
/// socket layer rejects a host containing `%` unless it is an IPv6 link-local
/// address, throwing `FormatException: ... is not a valid link-local address`.
///
/// Real TVBox subscriptions are often shared as Chinese-domain URLs, so
/// [normalizeUriHost] decodes those labels back to Unicode and re-encodes them
/// as IDNA punycode (`xn--...`), which every DNS resolver and Dart's socket
/// layer accept. ASCII hosts, IPv4, IPv6 and already-punycode hosts pass through
/// unchanged, so this is safe to call on every outbound config URL.
library;

import 'dart:convert';

/// Returns [uri] with any percent-encoded Unicode host label converted to
/// punycode. Non-host components are left byte-for-byte identical.
Uri normalizeUriHost(Uri uri) {
  final host = uri.host;
  // Fast path: a plain ASCII host (IPv4, IPv6 literal, xn-- or ordinary name)
  // needs no work. An IPv6 literal is bracketed in authority form but host
  // returns it without brackets; neither path contains a percent escape.
  if (!host.contains('%')) return uri;
  final normalized = _idnaHost(host);
  if (normalized == host) return uri;
  return uri.replace(host: normalized);
}

/// Converts a host whose labels may be percent-encoded UTF-8 into IDNA
/// punycode, label by label. Labels that are already ASCII (including `xn--`)
/// are returned untouched.
String _idnaHost(String host) {
  // IPv6 link-local zone ids legitimately contain `%` (e.g. fe80::1%eth0).
  // Leave those alone; the socket layer handles them.
  if (host.contains(':') || host.startsWith('[')) return host;

  final labels = host.split('.');
  final out = <String>[];
  for (final label in labels) {
    if (label.isEmpty) {
      out.add(label);
      continue;
    }
    final decoded = _decodeLabel(label);
    if (decoded == null) {
      // Not a percent-encoded Unicode label; keep the original bytes.
      out.add(label);
      continue;
    }
    if (_isAscii(decoded)) {
      out.add(decoded);
    } else {
      out.add('xn--${_punycodeEncode(decoded)}');
    }
  }
  return out.join('.');
}

/// Percent-decodes a single label as UTF-8. Returns null when the label has no
/// `%` or the escape sequence is malformed, meaning the caller should keep the
/// label as-is.
String? _decodeLabel(String label) {
  if (!label.contains('%')) return null;
  final bytes = <int>[];
  for (var i = 0; i < label.length; i++) {
    final code = label.codeUnitAt(i);
    if (code != 0x25 /* % */ ) {
      bytes.add(code);
      continue;
    }
    if (i + 2 >= label.length) return null;
    final hi = _hex(label.codeUnitAt(i + 1));
    final lo = _hex(label.codeUnitAt(i + 2));
    if (hi == null || lo == null) return null;
    bytes.add((hi << 4) | lo);
    i += 2;
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return null;
  }
}

int? _hex(int code) {
  if (code >= 0x30 && code <= 0x39) return code - 0x30;
  if (code >= 0x41 && code <= 0x46) return code - 0x41 + 10;
  if (code >= 0x61 && code <= 0x66) return code - 0x61 + 10;
  return null;
}

bool _isAscii(String s) {
  for (var i = 0; i < s.length; i++) {
    if (s.codeUnitAt(i) > 0x7f) return false;
  }
  return true;
}

/// RFC 3492 (Bootstring) encoder with the IDNA parameter set.
///
/// Output is the basic-code-point characters followed by the delta-encoded
/// extended code points, separated by the last delimiter. For a label with no
/// non-basic characters the plain lower-cased label is returned.
String _punycodeEncode(String input) {
  const base = 36;
  const tmin = 1;
  const tmax = 26;
  const skew = 38;
  const damp = 700;
  const initialBias = 72;
  const initialN = 128;
  const delimiter = '-';

  final output = <int>[]; // basic code points
  final codePoints = <int>[];
  for (final rune in input.runes) {
    if (rune < 0x80) {
      output.add(rune);
    } else {
      codePoints.add(rune);
    }
  }
  final basicCount = output.length;
  var handle = basicCount;
  var n = initialN;
  var delta = 0;
  var bias = initialBias;

  int adapt(int delta, int numPoints, bool firstTime) {
    var d = firstTime ? delta ~/ damp : delta ~/ 2;
    d += d ~/ numPoints;
    var k = 0;
    while (d > ((base - tmin) * tmax) ~/ 2) {
      d ~/= base - tmin;
      k += base;
    }
    return k + ((base - tmin + 1) * d) ~/ (d + skew);
  }

  int digit(int d) {
    if (d < 26) return d + 0x61; // 'a'..'z'
    return d - 26 + 0x30; // '0'..'9'
  }

  while (handle < codePoints.length) {
    // Find the next code point that is >= n (lowest such).
    var m = 0x10ffff;
    for (final cp in codePoints) {
      if (cp >= n && cp < m) m = cp;
    }
    if (m - n > (0x10ffff - delta) ~/ (handle + 1)) {
      throw const FormatException('punycode overflow');
    }
    delta += (m - n) * (handle + 1);
    n = m;
    for (final cp in codePoints) {
      if (cp < n) {
        delta++;
      } else if (cp == n) {
        var q = delta;
        var k = base;
        while (true) {
          final t = k <= bias ? tmin : (k >= bias + tmax ? tmax : k - bias);
          if (q < t) break;
          output.add(digit(t + ((q - t) % (base - t))));
          q = (q - t) ~/ (base - t);
          k += base;
        }
        output.add(digit(q));
        bias = adapt(delta, handle + 1, handle == basicCount);
        delta = 0;
        handle++;
      }
    }
    delta++;
    n++;
  }

  final buffer = StringBuffer();
  for (final code in output) {
    buffer.writeCharCode(code);
  }
  if (basicCount > 0) buffer.write(delimiter);
  return buffer.toString();
}
