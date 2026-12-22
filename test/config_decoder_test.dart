import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/config_decoder.dart';

void main() {
  test('a plain JSON document is returned untouched', () {
    const json = '{"sites":[{"key":"a","name":"A"}]}';
    expect(decodeConfigBody(json), json);
  });

  test('a bmp-style payload after an 8-char ** marker is base64 decoded', () {
    const doc = '{"sites":[{"key":"a","name":"甲"}]}';
    final encoded = base64.encode(utf8.encode(doc));
    // A JPEG magic header followed by the marker, exactly like 饭太硬 /tv.
    final disguised = 'ffd8ffe000104a46494600ZtHuXsxs**$encoded';
    expect(decodeConfigBody(disguised), doc);
  });

  test('newlines inside the base64 payload are tolerated', () {
    const doc = '{"sites":[]}';
    final encoded = base64.encode(utf8.encode(doc));
    final wrapped = 'AbCdEfGh**${encoded.substring(0, 8)}\n${encoded.substring(8)}';
    expect(decodeConfigBody(wrapped), doc);
  });

  test('a marker whose payload is not base64 JSON is left alone', () {
    const junk = 'ZtHuXsxs**bm90IGpzb24='; // base64("not json")
    expect(decodeConfigBody(junk), junk);
  });

  test('a payload with its tail padding stripped is still decoded', () {
    // 20 bytes -> base64 ends with '='; providers that strip it send 27 chars,
    // which Dart's decoder rejects unless the tail is padded first.
    const doc = '{"sites":[{"key":"a"}]}';
    final encoded = base64.encode(utf8.encode(doc));
    expect(encoded.endsWith('='), isTrue);
    final unpadded = encoded.replaceAll(RegExp(r'=+$'), '');
    expect(unpadded.length % 4, isNot(0));
    expect(decodeConfigBody('ZtHuXsxs**$unpadded'), doc);
  });

  test('a leading BOM inside a decoded body never reaches the document check', () {
    // Guards the assumption above the `head.startsWith('{')` test: utf8.decode
    // (not this file) is what removes the BOM, so the marker path decodes a
    // BOM-prefixed document like any other.
    const doc = '{"sites":[]}';
    final encoded = base64.encode(utf8.encode('\uFEFF$doc'));
    expect(decodeConfigBody('ZtHuXsxs**$encoded'), doc);
  });

  test('binary junk without a marker is returned unchanged', () {
    final junk = String.fromCharCodes([0xff, 0xd8, 0xff, 0xe0, 0x4a, 0x46]);
    expect(decodeConfigBody(junk), junk);
  });

  // AES-128-CBC envelope built with an independent implementation (Python
  // pycryptodome) following catvod's Decoder.cbc(): key/iv padded with zeros
  // to 16 bytes, ciphertext between the "2324" marker and the last 26 hex
  // chars. Decoding it here proves our Dart path matches the upstream bytes.
  const cbcDoc = '{"sites":[{"key":"a","name":"甲","api":"csp_X","type":3}]}';
  const cbcEnvelope =
      '242332333623243f38a1dec465f85b8bfc6309889ae825434961dcfe20da6accf19dd3b172f322a1941fca2aa261f782831a72dedc29b70b435475685678a6136f008b11dfb75c31373936373936343333373336';

  test('a 2423 AES-CBC subscription is decrypted to its JSON document', () {
    expect(decodeConfigBody(cbcEnvelope), cbcDoc);
  });

  test('whitespace inside the CBC envelope is tolerated', () {
    final wrapped = '${cbcEnvelope.substring(0, 40)}\n'
        '${cbcEnvelope.substring(40, 100)}\n'
        '${cbcEnvelope.substring(100)}';
    expect(decodeConfigBody(wrapped), cbcDoc);
  });

  test('a corrupted CBC envelope is left alone instead of throwing', () {
    // Truncate the middle of the ciphertext so its length is not a multiple
    // of one AES block; the decoder must fall back, not crash source loading.
    final broken = cbcEnvelope.substring(0, 40) + cbcEnvelope.substring(60);
    expect(decodeConfigBody(broken), broken);
  });
}
