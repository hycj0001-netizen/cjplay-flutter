/// Lenient JSON (JSONC) support for TVBox config documents.
///
/// FongMi/TV parses subscriptions with Gson's `JsonParser.parseString()`, which
/// runs in lenient mode: it accepts `//` and `/* */` comments, unquoted keys
/// and trailing commas. Real-world TVBox configs rely on this -- sites are
/// frequently commented out with a leading `//` and a trailing comma is left
/// after the last entry. Dart's `jsonDecode` is strict and rejects all of that,
/// which used to send a perfectly good config down the `$`-line fallback and
/// turn it into a handful of garbage sites.
///
/// [stripJsoncComments] removes comments while respecting string literals, so
/// `https://example.com` and escaped quotes are left byte-for-byte intact.
/// [stripTrailingCommas] then removes commas that are followed only by
/// whitespace and a closing `}` or `]`. The result is strict-JSON parseable.
library;

/// Removes `//` line comments and `/* */` block comments from [text].
///
/// Characters inside a JSON string are copied verbatim: a URL such as
/// `https://x` or an escaped quote `\"` never starts a comment. Newlines that
/// a line comment swallows are preserved so error offsets stay meaningful.
String stripJsoncComments(String text) {
  final out = StringBuffer();
  var i = 0;
  var inString = false;
  var escaped = false;
  while (i < text.length) {
    final ch = text[i];
    if (inString) {
      out.write(ch);
      if (escaped) {
        escaped = false;
      } else if (ch == r'\') {
        escaped = true;
      } else if (ch == '"') {
        inString = false;
      }
      i++;
      continue;
    }
    if (ch == '"') {
      inString = true;
      out.write(ch);
      i++;
      continue;
    }
    if (ch == r'/' && i + 1 < text.length) {
      final next = text[i + 1];
      if (next == r'/') {
        // Line comment: skip until newline, but keep the newline itself.
        i += 2;
        while (i < text.length && text[i] != '\n' && text[i] != '\r') {
          i++;
        }
        continue;
      }
      if (next == '*') {
        // Block comment: skip to the closing */, preserving newlines.
        i += 2;
        while (i + 1 < text.length && !(text[i] == '*' && text[i + 1] == '/')) {
          if (text[i] == '\n' || text[i] == '\r') out.write(text[i]);
          i++;
        }
        if (i + 1 < text.length) i += 2;
        continue;
      }
    }
    out.write(ch);
    i++;
  }
  return out.toString();
}

/// Removes trailing commas before a closing `}` or `]` outside strings.
String stripTrailingCommas(String text) {
  final out = StringBuffer();
  var i = 0;
  var inString = false;
  var escaped = false;
  while (i < text.length) {
    final ch = text[i];
    if (inString) {
      out.write(ch);
      if (escaped) {
        escaped = false;
      } else if (ch == r'\') {
        escaped = true;
      } else if (ch == '"') {
        inString = false;
      }
      i++;
      continue;
    }
    if (ch == '"') {
      inString = true;
      out.write(ch);
      i++;
      continue;
    }
    if (ch == ',') {
      // Look ahead past whitespace to the next significant character.
      var j = i + 1;
      while (j < text.length && _isJsonWhitespace(text[j])) {
        j++;
      }
      if (j < text.length && (text[j] == '}' || text[j] == ']')) {
        // Drop this comma; the closing bracket will be written next loop.
        i++;
        continue;
      }
    }
    out.write(ch);
    i++;
  }
  return out.toString();
}

bool _isJsonWhitespace(String ch) =>
    ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r';

bool _isKeyStart(String ch) {
  final code = ch.codeUnitAt(0);
  return (code >= 0x41 && code <= 0x5A) || // A-Z
      (code >= 0x61 && code <= 0x7A) || // a-z
      ch == '_' ||
      ch == r'$';
}

bool _isKeyChar(String ch) {
  final code = ch.codeUnitAt(0);
  return _isKeyStart(ch) ||
      (code >= 0x30 && code <= 0x39) || // 0-9
      ch == '-' ||
      ch == '.';
}

/// Quotes bare object keys, matching Gson's lenient reader (`{key: "a"}` is
/// read as `{"key": "a"}`). Real subscriptions carry these: a hand-written
/// config often omits quotes, and the `ext` field of a csp site is exchanged
/// in exactly this shape.
///
/// Only an identifier sitting in *key position* -- directly after `{`, or
/// after a comma whose innermost container is an object -- and immediately
/// followed by `:` is rewritten. Values are therefore never touched: the
/// `http` in `"api": http://x` stays where it is, and anything inside a string
/// is copied verbatim.
String quoteUnquotedKeys(String text) {
  final out = StringBuffer();
  // One entry per open container: true when it is an object.
  final objects = <bool>[];
  var expectKey = false;
  var i = 0;
  var inString = false;
  var escaped = false;
  while (i < text.length) {
    final ch = text[i];
    if (inString) {
      out.write(ch);
      if (escaped) {
        escaped = false;
      } else if (ch == r'\') {
        escaped = true;
      } else if (ch == '"') {
        inString = false;
      }
      i++;
      continue;
    }
    if (ch == '"') {
      inString = true;
      expectKey = false;
      out.write(ch);
      i++;
      continue;
    }
    if (ch == '{') {
      objects.add(true);
      expectKey = true;
      out.write(ch);
      i++;
      continue;
    }
    if (ch == '[') {
      objects.add(false);
      expectKey = false;
      out.write(ch);
      i++;
      continue;
    }
    if (ch == '}' || ch == ']') {
      if (objects.isNotEmpty) objects.removeLast();
      expectKey = false;
      out.write(ch);
      i++;
      continue;
    }
    if (ch == ',') {
      expectKey = objects.isNotEmpty && objects.last;
      out.write(ch);
      i++;
      continue;
    }
    if (_isJsonWhitespace(ch)) {
      // Whitespace between `{` and its first key must not clear the state.
      out.write(ch);
      i++;
      continue;
    }
    if (expectKey && _isKeyStart(ch)) {
      var nameEnd = i;
      while (nameEnd < text.length && _isKeyChar(text[nameEnd])) {
        nameEnd++;
      }
      var colon = nameEnd;
      while (colon < text.length && _isJsonWhitespace(text[colon])) {
        colon++;
      }
      if (colon < text.length && text[colon] == ':') {
        out.write('"${text.substring(i, nameEnd)}"');
        i = nameEnd;
        expectKey = false;
        continue;
      }
    }
    expectKey = false;
    out.write(ch);
    i++;
  }
  return out.toString();
}

/// Returns [text] with JSONC comments and trailing commas removed so Dart's
/// strict [jsonDecode] can parse it, matching Gson's lenient mode.
String jsoncToJson(String text) =>
    quoteUnquotedKeys(stripTrailingCommas(stripJsoncComments(text)));
