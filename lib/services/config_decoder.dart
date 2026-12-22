/// Config-body decoding, mirroring FongMi/TV's `Decoder.verify`.
///
/// TVBox subscriptions are frequently disguised: a `image/x-ms-bmp` response
/// is really a JPEG header with a base64-encoded JSON document appended after
/// an `XXXXXXXX**` marker, and some providers wrap the JSON in AES-CBC behind
/// a `2423` hex marker. The upstream catvod client decodes all of these before
/// handing the text to Gson; without the same steps our strict JSON parser
/// sees binary junk and fails to find any sites.
///
/// Mirrors FongMi/TV's `Decoder.verify` byte for byte, including the `2423`
/// AES-CBC branch (many subscriptions use it). Only dart:convert and the
/// pure-Dart pointycastle AES engine are used, so Windows and Android decode
/// identically and the decoder is unit-testable against real fixtures.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// 8 alphanumerics followed by `**`, e.g. `ZtHuXsxs**`.
final _base64Prefix = RegExp(r'[A-Za-z0-9]{8}\*\*');

/// Decodes a fetched config body into strict-ish JSON/JSONC text.
///
/// Returns [data] unchanged when it is already a JSON object/array or when no
/// known encoding marker is present, so ordinary configs and live lists are
/// never touched.
String decodeConfigBody(String data) {
  if (data.isEmpty) return data;
  final head = data.trimLeft();
  // Already a plain document: never re-encode it.
  if (head.startsWith('{') || head.startsWith('[')) return data;

  var result = data;
  // FongMi: if (data.contains("**")) data = base64(data);
  final match = _base64Prefix.firstMatch(result);
  if (match != null && match.end < result.length) {
    final encoded = result.substring(match.end);
    final decoded = _tryBase64(encoded);
    if (decoded != null) result = decoded;
  }
  // FongMi: if (data.startsWith("2423")) data = cbc(...).
  final cbcHead = result.trimLeft();
  if (cbcHead.startsWith('2423')) {
    final decoded = _tryCbc(cbcHead.replaceAll(RegExp(r'\s+'), ''));
    if (decoded != null) result = decoded;
  }
  return result;
}

/// Replicates `Decoder.cbc()` from catvod's Decoder.java:
///
/// ```text
/// decode = new String(hex2byte(data), UTF_8).toLowerCase()
/// key    = padEnd(decode[$# .. #$])
/// iv     = padEnd(decode[last 13])
/// data   = data[after "2324" .. length-26]
/// plain  = AES/CBC/PKCS5Padding(key, iv, hex2byte(data))
/// ```
///
/// Key and IV are ASCII strings padded with trailing zeros to 16 bytes; the
/// trailing 13 hex chars of the envelope encode the IV tail. A malformed
/// envelope returns null so the caller falls back to the untouched body
/// instead of throwing and killing source loading.
String? _tryCbc(String hex) {
  try {
    // FongMi decodes the whole hex envelope as UTF-8 text (marker/key/IV are
    // ASCII inside it) and lower-cases before slicing.
    final envelope = utf8.decode(_hexToBytes(hex), allowMalformed: true)
        .toLowerCase();
    final keyStart = envelope.indexOf(r'$#');
    final keyEnd = envelope.indexOf(r'#$');
    if (keyStart < 0 || keyEnd <= keyStart + 2) return null;
    final key = _padEnd(envelope.substring(keyStart + 2, keyEnd));
    if (envelope.length < 13) return null;
    final iv = _padEnd(envelope.substring(envelope.length - 13));

    final marker = hex.indexOf('2324');
    if (marker < 0 || hex.length <= marker + 4 + 26) return null;
    final cipherText = _hexToBytes(hex.substring(marker + 4, hex.length - 26));
    if (cipherText.isEmpty || cipherText.length % 16 != 0) return null;

    final cipher = PaddedBlockCipherImpl(
      PKCS7Padding(),
      CBCBlockCipher(AESEngine()),
    );
    cipher.init(
      false,
      PaddedBlockCipherParameters(
        ParametersWithIV(
          KeyParameter(Uint8List.fromList(utf8.encode(key))),
          Uint8List.fromList(utf8.encode(iv)),
        ),
        null,
      ),
    );
    // A successful AES/PKCS7 unwrap is itself the validity proof: upstream
    // feeds the result straight to Gson. Do not require a leading '{' — many
    // real subscriptions begin with // comments (JSONC), which the downstream
    // jsonc parser handles.
    return utf8.decode(cipher.process(cipherText), allowMalformed: true);
  } on Object {
    return null;
  }
}

/// Java `padEnd`: append zeros from a 16-char zero string until length 16.
String _padEnd(String value) {
  if (value.length >= 16) return value.substring(0, 16);
  return value + '0000000000000000'.substring(value.length);
}

Uint8List _hexToBytes(String hex) {
  final bytes = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return bytes;
}

String? _tryBase64(String encoded) {
  // Strip whitespace/newlines the transport may have inserted.
  var clean = encoded.replaceAll(RegExp(r'\s+'), '');
  if (clean.isEmpty) return null;
  // Java's decoder -- which upstream hands these bodies to -- accepts a
  // payload whose tail padding was dropped, and providers do strip it. Dart's
  // requires length % 4 == 0, so pad instead of refusing the whole body; a
  // length of 4n+1 cannot be a valid tail and still fails below.
  final remainder = clean.length % 4;
  if (remainder == 1) return null;
  if (remainder != 0) clean = clean.padRight(clean.length + 4 - remainder, '=');
  try {
    final bytes = base64.decode(clean);
    final text = utf8.decode(bytes);
    // No BOM guard here on purpose: utf8.decode already drops a leading BOM,
    // so the check would be dead code (a test asserts this).
    final head = text.trimLeft();
    return head.startsWith('{') || head.startsWith('[') ? text : null;
  } on Object {
    return null;
  }
}
