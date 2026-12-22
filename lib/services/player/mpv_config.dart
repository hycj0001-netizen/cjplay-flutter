/// 1.1.9「自定义 mpv.conf」的解析。
///
/// 原版明文：`一行一个，写法同 mpv.conf，例如：hwdec=mediacodec-copy /
/// video-sync=display-resample。在其它设置之后应用，可以覆盖它们。
/// # 开头的行是注释。`
///
/// 这里只做「文本 → 有序键值」这一步，应用交给播放页：
/// - 空行、`#` 注释、缺 `=`、空 key、带空格的 key 都是坏行，跳过；
/// - 后出现的同名 key 覆盖先出现的，和 mpv.conf 的覆盖语义一致；
/// - 值按原样保留（数字也是字符串），由 mpv 自己解析类型。
///
/// 除输出目标外不做白名单：mpv 不认识的属性会自己忽略，不能因为一行写错
/// 挡住播放。但 vo / gpu-api / gpu-context 必须忽略——media_kit 靠
/// VideoController 设 vo=libmpv 把画面画进 Flutter Texture，自定义配置在内置
/// 设置之后应用，一旦写 vo=gpu 之类就让 libmpv 脱离 Texture 自己开原生窗口
/// （标题 package:media_kit），画面飞到 App 外面。
class MpvConfig {
  const MpvConfig._();

  /// 会改变视频输出目标、把画面踢出 Flutter Texture 的属性，一律忽略。
  /// 比较时转小写，mpv 属性名大小写不敏感。
  static const blockedKeys = <String>{'vo', 'gpu-api', 'gpu-context'};

  static Map<String, String> parse(String text) {
    final result = <String, String>{};
    for (final raw in text.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final eq = line.indexOf('=');
      if (eq < 1) continue;
      final key = line.substring(0, eq).trim();
      if (key.isEmpty || key.contains(RegExp(r'\s'))) continue;
      if (blockedKeys.contains(key.toLowerCase())) continue;
      final value = line.substring(eq + 1).trim();
      result[key] = value;
    }
    return result;
  }
}
