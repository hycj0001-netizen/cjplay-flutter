/// One parsed `spider` jar address, shared by every Dart-side caller.
///
/// Both platforms follow the same rules for the shapes a config can carry:
///
/// * `http(s)://…` -- a remote jar downloaded into a local cache;
/// * `url;md5;<32 hex>` -- a remote jar pinned to one content digest;
/// * `url;md5;http(s)://…` -- a remote jar whose digest lives in a checksum
///   document (catvod's JarLoader form);
/// * `file://<path>`, `file:/<path>` and bare paths -- a local jar.
///
/// The Android side mirrors these rules in
/// `android/app/src/main/kotlin/app/laicuiba/jar/JarAddress.kt`; the two test
/// vectors (`test/jar_address_test.dart` and `JarAddressTest.kt`) must be
/// kept in sync when a rule changes.
class JarAddress {
  const JarAddress({
    required this.raw,
    required this.location,
    this.md5,
    this.md5Url,
  });

  /// The trimmed address exactly as configured, including any `;md5;` suffix.
  final String raw;

  /// The URL or local path with the `;md5;` suffix stripped.
  final String location;

  /// Declared md5, normalised to lower-case 32 hex digits. Null when the
  /// address declares no digest (or declares a remote checksum document).
  final String? md5;

  /// Declared md5 reference when it is itself an `http(s)` URL.
  final String? md5Url;

  /// True for an `http(s)` address. Scheme matching is case-insensitive; the
  /// original case is preserved for fetching.
  bool get isRemote {
    final lower = location.toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  /// True for a config/package-relative path (`./…`, `../…`).
  bool get isRelative =>
      location.startsWith('./') || location.startsWith('../');

  /// True when the address pins a digest, directly or through a checksum URL.
  bool get hasDeclaredDigest => md5 != null || md5Url != null;

  /// Local filesystem path for a non-remote address. `file://x` and `file:/x`
  /// lose only the scheme; deliberately no percent-decoding (FongMi/TVBox never
  /// decodes either, and a Chinese directory would break if we did).
  String get localPath {
    final lower = location.toLowerCase();
    if (lower.startsWith('file://')) {
      return _withoutWindowsDriveSlash(location.substring(7));
    }
    if (lower.startsWith('file:/')) {
      return _withoutWindowsDriveSlash(location.substring(5));
    }
    return location;
  }

  /// `file:///C:/x` and `file:/C:/x` both denote the Windows drive path
  /// `C:/x`; strip the separator before `X:` but keep Unix absolute paths
  /// (`/data/...`) intact.
  static String _withoutWindowsDriveSlash(String path) {
    if (path.length >= 3 &&
        path[0] == '/' &&
        _isAsciiLetter(path[1]) &&
        path[2] == ':' &&
        (path.length == 3 || path[3] == '/' || path[3] == r'\')) {
      return path.substring(1);
    }
    return path;
  }

  static bool _isAsciiLetter(String ch) {
    final code = ch.codeUnitAt(0);
    return (code >= 0x41 && code <= 0x5a) || (code >= 0x61 && code <= 0x7a);
  }

  /// The address with any declared digest re-attached in canonical form.
  String toAddress() {
    if (md5 != null) return '$location;md5;$md5';
    if (md5Url != null) return '$location;md5;$md5Url';
    return location;
  }

  /// Resolves a relative address against [baseUrl] (the subscription URL),
  /// keeping the declared digest suffix.
  JarAddress resolveAgainstUrl(String baseUrl) {
    if (!isRelative) return this;
    final resolved = Uri.parse(baseUrl).resolve(location).toString();
    return JarAddress(
      raw: resolved,
      location: resolved,
      md5: md5,
      md5Url: md5Url,
    );
  }

  /// Parses [input], throwing a [FormatException] with a user-readable message
  /// when the address is empty or its declared digest is malformed.
  ///
  /// A malformed declared digest is rejected before any download starts: the
  /// old code path produced a confusing checksum mismatch after fetching a
  /// multi-megabyte jar.
  static JarAddress parse(String input) {
    final raw = input.trim();
    if (raw.isEmpty) throw const FormatException('jar 地址为空');
    final mark = raw.indexOf(';md5;');
    final location = (mark < 0 ? raw : raw.substring(0, mark)).trim();
    if (location.isEmpty) throw const FormatException('jar 地址为空');
    if (mark < 0) return JarAddress(raw: raw, location: location);

    final declared = raw.substring(mark + 5).trim();
    // An empty suffix means no digest at all, not an invalid one.
    if (declared.isEmpty) return JarAddress(raw: raw, location: location);

    final lower = declared.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return JarAddress(raw: raw, location: location, md5Url: declared);
    }
    if (!isMd5(lower)) {
      throw FormatException('jar 地址声明的 md5 不是 32 位十六进制：$declared');
    }
    return JarAddress(raw: raw, location: location, md5: lower);
  }

  /// Lenient variant for call sites that only want a parsed shape and leave
  /// malformed input untouched for the runtime layer to report.
  static JarAddress? tryParse(String input) {
    try {
      return parse(input);
    } on FormatException {
      return null;
    }
  }

  /// True when [value] is exactly a 32-digit hexadecimal md5 (case-insensitive).
  static bool isMd5(String value) =>
      RegExp(r'^[0-9a-f]{32}$').hasMatch(value.trim().toLowerCase());

  /// Maximum size accepted for a checksum document (`…;md5;https://…/x.md5`).
  static const int md5DocumentMaxBytes = 4096;

  /// Extracts the digest from a checksum document.
  ///
  /// Mirrors Android's `JarAddress.parseMd5Document`: both `hash` alone and
  /// `md5sum`-style `hash  filename` (and any whitespace/newlines around it)
  /// are accepted; a UTF-8 BOM is ignored, the first whitespace-delimited
  /// token must be 32 hex digits and is normalised to lower case.
  static String parseMd5Document(String text) {
    if (text.length > md5DocumentMaxBytes) {
      throw const FormatException('jar 的 md5 文件内容过长');
    }
    final cleaned = text.replaceFirst(RegExp('^\uFEFF'), '').trim();
    if (cleaned.isEmpty) {
      throw const FormatException('jar 的 md5 文件内容为空');
    }
    final token = cleaned.split(RegExp(r'\s+')).first.toLowerCase();
    if (!isMd5(token)) {
      throw FormatException('jar 的 md5 文件内容不是 32 位十六进制：$token');
    }
    return token;
  }
}
