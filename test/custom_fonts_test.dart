import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:lai_cui_ba/services/custom_fonts.dart';

void main() {
  late Directory scratch;
  late Directory fontsDir;
  late List<String> loaded;
  late CustomFonts fonts;

  setUp(() async {
    scratch = await Directory.systemTemp.createTemp('lcb-fonts-');
    fontsDir = Directory(p.join(scratch.path, 'fonts'));
    await fontsDir.create(recursive: true);
    loaded = [];
    fonts = CustomFonts(
      directoryOverride: fontsDir,
      loader: (family, path) async => loaded.add('$family:$path'),
    );
  });

  tearDown(() async {
    if (scratch.existsSync()) scratch.deleteSync(recursive: true);
  });

  /// 只写 sfnt 头：导入校验只查魔数，不解析字形。
  Future<File> writeFont(String name, List<int> signature) async {
    final file = File(p.join(scratch.path, name));
    await file.writeAsBytes([...signature, ...List<int>.filled(16, 0)]);
    return file;
  }

  test('导入 ttf/otf/ttc 三类魔数都接受，族名取文件名', () async {
    for (final entry in {
      'myfont.ttf': [0x00, 0x01, 0x00, 0x00],
      'serif.otf': [0x4f, 0x54, 0x54, 0x4f], // OTTO
      'collection.ttc': [0x74, 0x74, 0x63, 0x66], // ttcf
    }.entries) {
      final file = await writeFont(entry.key, entry.value);
      final result = await fonts.importFile(file.path);
      expect(result.family, p.basenameWithoutExtension(entry.key));
      expect(result.fileName, entry.key);
      expect(File(p.join(fontsDir.path, entry.key)).existsSync(), isTrue);
    }
  });

  test('非字体文件 / 未知扩展名 / 不存在都给原版文案', () async {
    final fake = await writeFont('fake.ttf', [0x50, 0x4b, 0x03, 0x04]); // ZIP
    expect(
      () => fonts.importFile(fake.path),
      throwsA(isA<CustomFontException>()
          .having((e) => e.message, 'message', '这不是有效的字体文件')),
    );
    final txt = await writeFont('note.txt', [0x00, 0x01, 0x00, 0x00]);
    expect(
      () => fonts.importFile(txt.path),
      throwsA(isA<CustomFontException>()
          .having((e) => e.message, 'message', '这不是有效的字体文件')),
    );
    expect(
      () => fonts.importFile(p.join(scratch.path, 'missing.ttf')),
      throwsA(isA<CustomFontException>()
          .having((e) => e.message, 'message', '无法读取这个字体文件')),
    );
  });

  test('超过 60 MB 拒绝导入', () async {
    // 不真写 60MB：用一个稀疏占位文件设置长度即可，校验在读内容前就返回。
    final big = File(p.join(scratch.path, 'big.ttf'));
    final randomAccess = await big.open(mode: FileMode.write);
    await randomAccess.setPosition(60 * 1024 * 1024 + 1);
    await randomAccess.writeFrom(const [0]);
    await randomAccess.close();
    expect(
      () => fonts.importFile(big.path),
      throwsA(isA<CustomFontException>()
          .having((e) => e.message, 'message', '字体文件不能超过 60 MB')),
    );
  });

  test('索引往返：读 JSON → 列表 → 编码，坏条目跳过', () async {
    final raw = jsonEncode([
      {'family': 'A', 'fileName': 'a.ttf'},
      {'family': '', 'fileName': 'bad.ttf'},
      'not an object',
      {'family': 'B', 'fileName': 'b.otf'},
    ]);
    final parsed = fonts.readIndex(raw);
    expect(parsed.map((f) => f.family).toList(), ['A', 'B']);
    expect(fonts.readIndex('not json'), isEmpty);
    expect(fonts.readIndex(''), isEmpty);
    expect(jsonDecode(fonts.encodeIndex(parsed))[0]['family'], 'A');
  });

  test('加载走注入的 loader；文件丢失给原版文案', () async {
    final file = await writeFont('loaded.ttf', [0x00, 0x01, 0x00, 0x00]);
    final font = await fonts.importFile(file.path);
    await fonts.load(font);
    expect(loaded, hasLength(1));
    expect(loaded.single, contains('loaded:'));

    const missing = CustomFont(family: 'gone', fileName: 'gone.ttf');
    expect(
      () => fonts.load(missing),
      throwsA(isA<CustomFontException>()
          .having((e) => e.message, 'message', '字体文件已丢失，长按删除')),
    );
  });

  test('删除只删文件，索引由上层管', () async {
    final file = await writeFont('gone.ttf', [0x00, 0x01, 0x00, 0x00]);
    final font = await fonts.importFile(file.path);
    expect(fonts.exists(font), isTrue);
    await fonts.remove(font);
    expect(fonts.exists(font), isFalse);
  });
}
