/// 1.1.9「账号管理」及其四个子页、四个弹框。
///
/// 形态按原版：账号管理本身是子页；TMDB / 服务代理 / 字幕网站 / 短剧追更
/// 都是继续往里推的子页；MDBList、Trakt、Bangumi、豆瓣是弹框。截图里的
/// 文案逐字照抄，未接后端的项只保存本机设置或给诚实提示，不伪造已登录 /
/// 已开通 / 已连接状态。
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart' show AppSettings, FollowAccount, FollowPlatform;
import '../../services/data_locale.dart';
import '../../services/follow_client.dart' show FollowClient;
import '../../services/store.dart' show AppStore;
import '../../services/system_browser.dart' show openInSystemBrowser;
import '../../services/tmdb.dart' show TmdbService;
import '../../services/tmdb_cache.dart' show TmdbCache;
import '../widgets/follow_account_dialogs.dart'
    show showTraktLoginDialog;
import 'confirm_dialog.dart' show showLcbConfirmDialog;
import 'l10n_text.dart' show LText;
import 'lcb_dialog_shell.dart' show LcbDialogShell;
import 'remote_dialog_scope.dart' show showRemoteDialog;
import 'remote_focusable.dart';

Color get _fill => LcbColors.dialogGroup;
/// 1.1.9 输入框底色比卡片深一档，边界靠这块底色而不是描边。
Color get _fieldFill => LcbColors.dialogField;
/// 1.1.9 卡片内部分割线：#EDEDF0，比卡底 #F6F6F8 有明显对比。
Color get _rowDivider => LcbColors.dialogDivider;
Color get _placeholder => LcbColors.inputPlaceholder;

/// 账号管理里真正保存本机配置的新键都放在 AppSettings.extra：
/// 它们是账号凭据 / 代理地址，既不参与界面语言，也不该被当成普通播放设置。
Future<void> _saveExtra(AppStore store, Map<String, dynamic> patch) async {
  await store.updateSettings(
    store.settings.copyWith(extra: <String, dynamic>{
      ...store.settings.extra,
      ...patch,
    }),
  );
}

String _extraString(AppSettings settings, String key, [String fallback = '']) {
  final value = settings.extra[key];
  return value is String ? value : fallback;
}

bool _extraBool(AppSettings settings, String key, [bool fallback = false]) {
  final value = settings.extra[key];
  return value is bool ? value : fallback;
}

Map<String, dynamic> _extraMap(AppSettings settings, String key) {
  final value = settings.extra[key];
  return value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: LText(message), duration: const Duration(seconds: 2)),
  );
}

/// 账号管理主列表。两组八行，顺序、文案、右侧状态照 1.1.9。
class AccountSettingsContent extends StatelessWidget {
  const AccountSettingsContent({super.key, required this.onOpen});

  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final tmdbReady = store.settings.tmdbApiKey.trim().isNotEmpty;
    final mdblist = _extraString(store.settings, 'mdblistApiKey');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _GroupLabel('资料与网络'),
        _Card(
          children: [
            _Row(
              icon: Icons.key,
              color: LcbColors.sysTeal,
              title: 'TMDB',
              subtitle: '影片资料、海报与推荐',
              value: tmdbReady ? '已配置' : '未配置',
              onTap: () => onOpen('TMDB'),
            ),
            const _Divider(),
            _Row(
              icon: Icons.public,
              color: LcbColors.sysBlue,
              title: '服务代理',
              subtitle: 'TMDB、Trakt、Bangumi 各自的 HTTP / SOCKS5 代理',
              onTap: () => onOpen('服务代理'),
            ),
            const _Divider(),
            _Row(
              icon: CupertinoIcons.chat_bubble_fill,
              color: LcbColors.sysOrange,
              title: '字幕网站',
              subtitle: '播放页搜索在线字幕用的 SubHD、射手网、OpenSubtitles',
              onTap: () => onOpen('账号字幕网站'),
            ),
            const _Divider(),
            _Row(
              icon: Icons.star,
              color: const Color(0xFFF5C518),
              title: 'MDBList 评分',
              subtitle: '填了 API Key 后评分那一排多出 IMDb、烂番茄、爆米花、Metacritic',
              value: mdblist.isEmpty ? '未填写' : '已填写',
              onTap: () => showMdblistDialog(context),
            ),
          ],
        ),
        const SizedBox(height: 22),
        const _GroupLabel('影视服务'),
        _Card(
          children: [
            _Row(
              icon: Icons.video_collection,
              color: LcbColors.sysOrange,
              title: '短剧追更',
              subtitle: '云预约开通码、连接检测与后台更新',
              value: '未开通',
              onTap: () => onOpen('短剧追更'),
            ),
            const _Divider(),
            _Row(
              icon: Icons.tv,
              color: LcbColors.sysRed,
              title: 'Trakt 追更',
              subtitle: '追剧列表与剧集更新日历',
              value: _accountValue(store, FollowPlatform.trakt),
              onTap: () => showTraktAccountDialog(context),
            ),
            const _Divider(),
            _Row(
              icon: Icons.animation,
              color: LcbColors.sysPink,
              title: 'Bangumi',
              subtitle: '番剧计划、讨论、收藏（以后）',
              value: _accountValue(store, FollowPlatform.bangumi),
              onTap: () => showBangumiAccountDialog(context),
            ),
            const _Divider(),
            _Row(
              icon: CupertinoIcons.chat_bubble_2_fill,
              color: LcbColors.sysGreen,
              title: '豆瓣',
              subtitle: '豆瓣短评（登录后可看最新短评）',
              value: '未登录',
              onTap: () => showDoubanDialog(context),
            ),
          ],
        ),
      ],
    );
  }
}

String _accountValue(AppStore store, FollowPlatform platform) {
  final account = store.followAccount(platform);
  if (account?.isLoggedIn != true) return '未登录';
  final username = account!.username;
  return username.isEmpty ? '已登录' : username;
}

/// MDBList API Key：原版是弹框，不是一个子页。
Future<void> showMdblistDialog(BuildContext context) async {
  final store = StoreScope.of(context);
  final controller = TextEditingController(
    text: _extraString(store.settings, 'mdblistApiKey'),
  );
  final key = await showRemoteDialog<String>(
    context: context,
    builder: (_) => LcbDialogShell(
      title: 'MDBList API Key',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ignore: prefer_const_constructors
          SizedBox(height: 12),
          LText(
            '评分那一排免设置就有 TMDB、Trakt、豆瓣。在 mdbList.com 登录后到 '
            'Preferences 里免费申请 API Key 填在这里，就会再显示 IMDb、烂番茄、'
            '爆米花和 Metacritic，只保存在本机。',
            style: TextStyle(fontSize: LcbType.bodyLarge, height: 1.5, color: LcbColors.dialogQuiet),
          ),
          const SizedBox(height: 16),
          _Field(controller: controller, hint: 'API Key（留空保存即清除）'),
          const SizedBox(height: 14),
          _ActionButton(
            label: '保存',
            onTap: () => Navigator.of(context).pop(controller.text.trim()),
          ),
        ],
      ),
    ),
  );
  if (key == null) return;
  await _saveExtra(store, {'mdblistApiKey': key});
}

/// Trakt：原版弹框里只有一行「登录到 Trakt」+ 说明；真授权复用现成的
/// 设备码流程，不在这里另造一个假登录页。
Future<void> showTraktAccountDialog(BuildContext context) async {
  final store = StoreScope.of(context);
  final navigator = Navigator.of(context);
  await showRemoteDialog<void>(
    context: context,
    builder: (_) => LcbDialogShell(
      title: 'Trakt 追更',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 14),
          _Card(
            children: [
              _Row(
                icon: Icons.tv,
                color: LcbColors.sysRed,
                title: '登录到 Trakt',
                height: 56,
                onTap: () async {
                  navigator.pop();
                  await _signInTrakt(context, store);
                },
              ),
            ],
          ),
          // ignore: prefer_const_constructors
          SizedBox(height: 14),
          LText(
            '会打开浏览器的 Trakt 授权页，登录或注册后点授权即可。已授权的应用可在 '
            'Trakt 网站“设置 → 已连接应用”里查看和撤销。',
            style: TextStyle(fontSize: LcbType.bodyLarge, height: 1.5, color: LcbColors.dialogQuiet),
          ),
        ],
      ),
    ),
  );
}

Future<void> _signInTrakt(BuildContext context, AppStore store) async {
  final account = store.followAccount(FollowPlatform.trakt);
  if (account?.isLoggedIn == true) {
    final logout = await showLcbConfirmDialog(
      context: context,
      title: '退出 Trakt 账号？',
      message: '退出后追剧日历不再显示，Trakt 上的追更列表不受影响。',
      confirmLabel: '退出',
    );
    if (logout == true) {
      await store.removeFollowAccount(FollowPlatform.trakt);
      if (context.mounted) _toast(context, '已退出 Trakt');
    }
    return;
  }
  final signedIn = await showTraktLoginDialog(
    context,
    buildClient: () => FollowClient(platform: FollowPlatform.trakt, token: ''),
    usernameLookup: (token) => FollowClient(
      platform: FollowPlatform.trakt,
      token: token,
    ).traktUsername(),
  );
  if (signedIn == null) return;
  await store.saveFollowAccount(signedIn);
  if (context.mounted) _toast(context, '已登录 Trakt');
}

/// Bangumi：原版弹框带「获取令牌」和输入框，登录是真查令牌。
Future<void> showBangumiAccountDialog(BuildContext context) async {
  final store = StoreScope.of(context);
  final navigator = Navigator.of(context);
  final controller = TextEditingController();
  final token = await showRemoteDialog<String>(
    context: context,
    builder: (_) => LcbDialogShell(
      title: '登录 Bangumi',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ignore: prefer_const_constructors
          SizedBox(height: 12),
          LText(
            '1. 点“获取令牌”，在 Bangumi 网页登录后创建一个个人令牌（Access Token）。\n'
            '2. 复制令牌粘贴到下面。令牌只保存在本机。\n'
            '读取评论不需要登录。',
            style: TextStyle(fontSize: LcbType.bodyLarge, height: 1.5, color: LcbColors.dialogQuiet),
          ),
          const SizedBox(height: 16),
          _Field(
            controller: controller,
            hint: '粘贴 Access Token',
            leadingIcon: CupertinoIcons.lock,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _ActionButton(
                  label: '获取令牌',
                  color: LcbColors.primaryContainer,
                  textColor: LcbColors.primaryDim,
                  onTap: () => openInSystemBrowser(
                    Uri.parse('https://bgm.tv/settings/token'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _ActionButton(
                  label: '登录',
                  onTap: () {
                    final value = controller.text.trim();
                    if (value.isEmpty) {
                      _toast(context, '请粘贴 Access Token');
                      return;
                    }
                    navigator.pop(value);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
  if (token == null) return;
  final signedIn = await FollowClient(
    platform: FollowPlatform.bangumi,
    token: token,
  ).bangumiUsername();
  if (!context.mounted) return;
  await store.saveFollowAccount(FollowAccount(
    platform: FollowPlatform.bangumi,
    accessToken: token,
    username: signedIn,
  ));
  if (context.mounted) _toast(context, '已登录 Bangumi');
}

/// 豆瓣：本版没有凭据读取，按原版摆确认弹框并只打开官方登录页。
Future<void> showDoubanDialog(BuildContext context) async {
  final open = await showLcbConfirmDialog(
    context: context,
    title: '登录豆瓣',
    message: '将打开豆瓣官方登录页。登录后本应用只保存豆瓣返回的登录凭据（Cookie），'
        '用于查看最新短评，不会获取你的密码。',
    confirmLabel: '去登录',
    danger: false,
  );
  if (open != true) return;
  await openInSystemBrowser(Uri.parse('https://www.douban.com/'));
}

/// TMDB 子页：接口、四个功能行、保存按钮与真实刮削缓存。
class TmdbSettingsContent extends StatefulWidget {
  const TmdbSettingsContent({
    super.key,
    required this.store,
    required this.onOpen,
  });

  final AppStore store;
  final ValueChanged<String> onOpen;

  @override
  State<TmdbSettingsContent> createState() => _TmdbSettingsContentState();
}

class _TmdbSettingsContentState extends State<TmdbSettingsContent> {
  late final TextEditingController _base;
  late final TextEditingController _key;
  late final TextEditingController _proxy;
  late final TextEditingController _imageProxy;
  late final TmdbCache _cache;
  late ({int files, int bytes}) _stats;

  @override
  void initState() {
    super.initState();
    final settings = widget.store.settings;
    _base = TextEditingController(
      text: _extraString(
        settings,
        'tmdbBaseUrl',
        'https://api.themoviedb.org/3',
      ),
    );
    _key = TextEditingController(text: settings.tmdbApiKey);
    _proxy = TextEditingController(
      text: _extraString(settings, 'tmdbApiProxy'),
    );
    _imageProxy = TextEditingController(
      text: _extraString(settings, 'tmdbImageProxy'),
    );
    _cache = TmdbCache();
    _stats = _cache.stats();
  }

  @override
  void dispose() {
    _base.dispose();
    _key.dispose();
    _proxy.dispose();
    _imageProxy.dispose();
    super.dispose();
  }

  String _sizeLabel(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).ceil()} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  AppSettings _nextSettings(AppSettings current) => current.copyWith(
        tmdbApiKey: _key.text.trim(),
        extra: <String, dynamic>{
          ...current.extra,
          'tmdbBaseUrl': _base.text.trim(),
          'tmdbApiProxy': _proxy.text.trim(),
          'tmdbImageProxy': _imageProxy.text.trim(),
        },
      );

  Future<void> _save({bool test = false}) async {
    final store = StoreScope.of(context);
    await store.updateSettings(_nextSettings(store.settings));
    if (!mounted) return;
    if (!test) {
      _toast(context, 'TMDB 配置已保存');
      return;
    }
    final base = _base.text.trim().isEmpty
        ? 'https://api.themoviedb.org/3'
        : _base.text.trim();
    try {
      final uri = Uri.parse(
        '$base/configuration?api_key=${Uri.encodeComponent(_key.text.trim())}',
      );
      await TmdbService.fetchBody(uri);
      if (mounted) _toast(context, 'TMDB 连接成功');
    } on Object catch (error) {
      if (mounted) _toast(context, 'TMDB 连接失败：$error');
    }
  }

  Future<void> _clearCache() async {
    if (_stats.files == 0) {
      _toast(context, '当前没有可清除的 TMDB 缓存');
      return;
    }
    final confirmed = await showLcbConfirmDialog(
      context: context,
      title: '清除刮削缓存？',
      message: '清除后再次打开作品会重新刮削并缓存海报、剧照。',
      confirmLabel: '清除',
    );
    if (confirmed != true) return;
    _cache.clear();
    if (!mounted) return;
    setState(() => _stats = _cache.stats());
    _toast(context, 'TMDB 缓存已清理');
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _GroupLabel('接口'),
        _Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Field(
                  controller: _base,
                  hint: 'https://api.themoviedb.org/3',
                  label: 'TMDB 接口地址',
                ),
                const _Divider(indent: 50),
                const SizedBox(height: 8),
                _Field(
                  controller: _key,
                  hint: 'API Key (v3)',
                  label: 'API Key (v3)',
                  obscure: true,
                ),
                const _Divider(indent: 50),
                const SizedBox(height: 8),
                _Field(
                  controller: _proxy,
                  hint: 'https://proxy.example.com/3',
                  label: 'API 代理地址（可选）',
                ),
                const _Divider(indent: 50),
                const SizedBox(height: 8),
                _Field(
                  controller: _imageProxy,
                  hint: 'https://image.example.com/t/p',
                  label: '图片代理地址（可选）',
                ),
              ],
            ),
          ),
        ),
        const _Note(
          '使用兼容 TMDB v3 的接口。代理留空即直连；填写域名自动补 /3 或 /t/p，'
          '填写完整路径则原样使用。配置 API 代理后，Key 会发送给该代理，'
          '请只使用信任的地址。',
        ),
        const _GroupLabel('功能'),
        _Card(
          children: [
            _SwitchRow(
              icon: Icons.auto_stories,
              color: LcbColors.sysPurple,
              title: '详情元数据刮削',
              subtitle: '可靠匹配后使用高清海报、补全演员；不确定时保留源信息',
              value: _extraBool(store.settings, 'tmdbDetailScrape'),
              leadingIndent: 12,
              onChanged: (value) => _saveExtra(
                store,
                {'tmdbDetailScrape': value},
              ),
            ),
            const _Divider(),
            _Row(
              icon: Icons.public,
              color: LcbColors.sysGreen,
              title: '资料语言 / 地区',
              subtitle: '简介、片名、分集名、演员和艺术字用哪种语言；搜索匹配仍按简体中文',
              value: DataLocale.labelOf(store.settings.language),
              onTap: () => widget.onOpen('资料语言 / 地区'),
            ),
            const _Divider(),
            _SwitchRow(
              icon: Icons.play_circle_fill,
              color: LcbColors.sysPurple,
              title: '视频预览优先',
              subtitle: '先显示首张海报，再优先加载静音预览；视频裁切铺满海报，失败保留图片',
              value: _extraBool(store.settings, 'tmdbVideoPreview'),
              leadingIndent: 12,
              onChanged: (value) => _saveExtra(
                store,
                {'tmdbVideoPreview': value},
              ),
            ),
            const _Divider(),
            _SwitchRow(
              icon: Icons.home,
              color: LcbColors.sysPurple,
              title: '首页 TMDB 数据',
              subtitle: '默认显示 TMDB 推荐；点击后搜索播放资源',
              value: _extraBool(store.settings, 'tmdbHomeData'),
              leadingIndent: 12,
              onChanged: (value) => _saveExtra(
                store,
                {'tmdbHomeData': value},
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: _ActionButton(label: '保存', onTap: () => _save()),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: _ActionButton(
            label: '保存并测试',
            onTap: () => _save(test: true),
          ),
        ),
        const SizedBox(height: 22),
        const _GroupLabel('缓存'),
        _Card(
          children: [
            _Row(
              icon: Icons.save,
              color: LcbColors.sysTeal,
              title: '已缓存',
              height: 52,
              value: _sizeLabel(_stats.bytes),
            ),
            const _Divider(),
            _Row(
              icon: Icons.delete_forever,
              color: LcbColors.sysRed,
              title: '清除刮削缓存',
              height: 52,
              valueColor: LcbColors.sysRed,
              onTap: _clearCache,
            ),
          ],
        ),
        const _Note(
          '刮削过一次的作品会记住结果并缓存海报、剧照，之后打开直接使用，'
          '不再重新刮削；连载中的剧会在后台更新分集。',
        ),
        const _Note(
          'Key 保存在本机，不随普通设置备份或同步。刮削会向接口发送片名；'
          '播放器内的 TheIntroDB 匹配还会发送 TMDB ID、季/集编号与视频时长，'
          '不发送视频地址。',
        ),
        const _Note(
          'This product uses the TMDB API but is not endorsed or certified by TMDB.',
        ),
      ],
    );
  }
}

/// 服务代理：三段配置都是真写进本机设置；未接后端时不谎报“已连通”。
class ProxySettingsContent extends StatefulWidget {
  const ProxySettingsContent({super.key, required this.store});

  final AppStore store;

  @override
  State<ProxySettingsContent> createState() => _ProxySettingsContentState();
}

class _ProxySettingsContentState extends State<ProxySettingsContent> {
  static const _services = <(String, String, String)>[
    ('TMDB', '海报、简介、分集等资料', 'tmdb'),
    ('Trakt', '追更、日历', 'trakt'),
    ('Bangumi', '追更、评论', 'bangumi'),
  ];
  static const _fields = <(String, String)>[
    ('host', '代理地址'),
    ('port', '端口'),
    ('user', '账号（可不填）'),
    ('password', '密码（可不填）'),
  ];

  late Map<String, dynamic> _configs;
  final Map<String, TextEditingController> _controllers = {};

  @override
  void initState() {
    super.initState();
    final settings = widget.store.settings;
    _configs = _extraMap(settings, 'serviceProxies');
    for (final (_, _, key) in _services) {
      for (final (field, _) in _fields) {
        _controllers['$key.$field'] = TextEditingController(
          text: _read(key, field),
        );
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _service(String key) {
    final raw = _configs[key];
    return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  }

  String _read(String key, String field, [String fallback = '']) {
    final value = _service(key)[field];
    return value is String ? value : fallback;
  }

  bool _enabled(String key) {
    final value = _service(key)['enabled'];
    return value is bool ? value : false;
  }

  void _patch(String key, Map<String, dynamic> patch) {
    final current = _service(key);
    current.addAll(patch);
    _configs = <String, dynamic>{..._configs, key: current};
    setState(() {});
  }

  void _syncField(String key, String field) {
    final current = _service(key);
    current[field] = _controllers['$key.$field']!.text;
    _configs = <String, dynamic>{..._configs, key: current};
  }

  Future<void> _save() async {
    for (final (_, _, key) in _services) {
      for (final (field, _) in _fields) {
        _syncField(key, field);
      }
    }
    await _saveExtra(StoreScope.of(context), {'serviceProxies': _configs});
    if (mounted) _toast(context, '代理设置已保存');
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, subtitle, key) in _services) ...[
            _GroupLabel(label),
            _Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SwitchRow(
                      title: '使用代理',
                      subTitle: subtitle,
                      value: _enabled(key),
                      onChanged: (value) => _patch(key, {'enabled': value}),
                    ),
                    if (_enabled(key)) ...[
                      const _Divider(indent: 50),
                      const SizedBox(height: 12),
                      _Segmented(
                        options: const ['HTTP', 'HTTPS', 'SOCKS5'],
                        selected: _read(key, 'protocol', 'HTTP'),
                        onChanged: (value) => _patch(key, {'protocol': value}),
                      ),
                      const _Divider(indent: 50),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: _Field(
                              hint: '代理地址',
                              leadingIcon: CupertinoIcons.link,
                              controller: _controllers['$key.host'],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 1,
                            child: _Field(
                              hint: '端口',
                              controller: _controllers['$key.port'],
                            ),
                          ),
                        ],
                      ),
                      const _Divider(indent: 50),
                      const SizedBox(height: 12),
                      _Field(
                        hint: '账号（可不填）',
                        leadingIcon: CupertinoIcons.person,
                        controller: _controllers['$key.user'],
                      ),
                      const _Divider(indent: 50),
                      const SizedBox(height: 12),
                      _Field(
                        hint: '密码（可不填）',
                        leadingIcon: CupertinoIcons.lock,
                        obscure: true,
                        controller: _controllers['$key.password'],
                      ),
                      const _Divider(indent: 50),
                      const SizedBox(height: 12),
                      _ActionButton(label: '保存', onTap: _save),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          const _Note(
            '这里的代理只用于对应服务的域名，和资源自己的代理互不影响；'
            '不开就跟着当前资源的代理（或直连）。地址框里可以直接粘贴 '
            'socks5://账号:密码@主机:端口。代理设置只保存在本机，不进备份。',
          ),
        ],
      );
}

/// 账号里的字幕网站：原版是 SubHD / 射手网 / OpenSubtitles 三段服务，
/// 和「播放 → 字幕 → 字幕网站」里用户自建的搜索地址不是一回事。
class AccountSubtitleSitesContent extends StatefulWidget {
  const AccountSubtitleSitesContent({super.key, required this.store});

  final AppStore store;

  @override
  State<AccountSubtitleSitesContent> createState() =>
      _AccountSubtitleSitesContentState();
}

class _AccountSubtitleSitesContentState extends State<AccountSubtitleSitesContent> {
  late Map<String, dynamic> _config;
  late final TextEditingController _assrt;
  late final TextEditingController _openKey;
  late final TextEditingController _openUser;
  late final TextEditingController _openPassword;

  @override
  void initState() {
    super.initState();
    _config = _extraMap(
      widget.store.settings,
      'subtitleAccounts',
    );
    _assrt = TextEditingController(
      text: _read('assrt', 'token'),
    );
    _openKey = TextEditingController(text: _read('opensubtitles', 'apiKey'));
    _openUser = TextEditingController(text: _read('opensubtitles', 'user'));
    _openPassword = TextEditingController(
      text: _read('opensubtitles', 'password'),
    );
  }

  @override
  void dispose() {
    _assrt.dispose();
    _openKey.dispose();
    _openUser.dispose();
    _openPassword.dispose();
    super.dispose();
  }

  String _read(String service, String field) {
    final raw = _config[service];
    if (raw is! Map) return '';
    final value = raw[field];
    return value is String ? value : '';
  }

  bool _enabled(String service) {
    final raw = _config[service];
    return raw is Map && raw['enabled'] is bool
        ? raw['enabled'] as bool
        : service == 'subhd' || service == 'assrt';
  }

  void _setEnabled(String service, bool value) {
    final current = _config[service];
    final next = current is Map ? Map<String, dynamic>.from(current) : <String, dynamic>{};
    next['enabled'] = value;
    _config = <String, dynamic>{..._config, service: next};
    setState(() {});
  }

  Future<void> _save() async {
    final assrt = _config['assrt'];
    final open = _config['opensubtitles'];
    final assrtMap = assrt is Map
        ? Map<String, dynamic>.from(assrt)
        : <String, dynamic>{};
    final openMap = open is Map
        ? Map<String, dynamic>.from(open)
        : <String, dynamic>{};
    assrtMap['token'] = _assrt.text.trim();
    openMap
      ..['apiKey'] = _openKey.text.trim()
      ..['user'] = _openUser.text.trim()
      ..['password'] = _openPassword.text;
    await _saveExtra(StoreScope.of(context), {
      'subtitleAccounts': <String, dynamic>{
        ..._config,
        'assrt': assrtMap,
        'opensubtitles': openMap,
      },
    });
    if (mounted) _toast(context, '字幕网站设置已保存');
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _GroupLabel('SubHD'),
          _Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: _SwitchRow(
                title: '使用 SubHD',
                subTitle: '中文字幕最多，不用账号',
                value: _enabled('subhd'),
                onChanged: (value) {
                  _setEnabled('subhd', value);
                  _save();
                },
              ),
            ),
          ),
          const SizedBox(height: 18),
          const _GroupLabel('射手网（伪）assrt.net'),
          _Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SwitchRow(
                    title: '使用射手网',
                    value: _enabled('assrt'),
                    onChanged: (value) => _setEnabled('assrt', value),
                  ),
                  const _Divider(indent: 50),
                  const SizedBox(height: 12),
                  _Field(
                    controller: _assrt,
                    hint: 'API Token',
                    leadingIcon: CupertinoIcons.lock,
                  ),
                  const _Divider(indent: 50),
                  const SizedBox(height: 12),
                  LText(
                    '在 assrt.net 注册登录后，到“我的信息”页面复制 API Token。',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: LcbType.caption, color: LcbColors.settingsQuiet),
                  ),
                  const SizedBox(height: 12),
                  const _Divider(indent: 50),
                  const SizedBox(height: 12),
                  _ActionButton(label: '保存', onTap: _save),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          const _GroupLabel('OpenSubtitles.com'),
          _Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SwitchRow(
                    title: '使用 OpenSubtitles',
                    subTitle: '外文字幕最全',
                    value: _enabled('opensubtitles'),
                    onChanged: (value) => _setEnabled('opensubtitles', value),
                  ),
                  const _Divider(indent: 50),
                  const SizedBox(height: 12),
                  _Field(
                    controller: _openKey,
                    hint: 'API Key',
                    leadingIcon: CupertinoIcons.lock,
                  ),
                  const _Divider(indent: 50),
                  const SizedBox(height: 12),
                  _Field(
                    controller: _openUser,
                    hint: '用户名（可不填）',
                    leadingIcon: CupertinoIcons.person,
                  ),
                  const _Divider(indent: 50),
                  const SizedBox(height: 12),
                  _Field(
                    controller: _openPassword,
                    hint: '密码（可不填）',
                    leadingIcon: CupertinoIcons.lock,
                    obscure: true,
                  ),
                  const _Divider(indent: 50),
                  const SizedBox(height: 12),
                  LText(
                    '在 opensubtitles.com 注册后，到个人资料 → API Consumers 新建一个，'
                    '复制 API Key。填了账号密码时用账号的每日下载额度，'
                    '不填每天只能下很少几个。',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: LcbType.caption, color: LcbColors.settingsQuiet),
                  ),
                  const SizedBox(height: 12),
                  const _Divider(indent: 50),
                  const SizedBox(height: 12),
                  _ActionButton(label: '保存', onTap: _save),
                ],
              ),
            ),
          ),
          const _Note(
            '这些设置只保存在本机，不进备份。下载的字幕记在这一集上，'
            '下次播这一集会自动挂上。',
          ),
        ],
      );
}

/// 短剧追更：云预约后端没有接入，状态一律如实显示「未开通」；
/// 开通码只保存在本机，按钮给诚实提示，不假装已经连上短剧之家。
class ShortDramaSettingsContent extends StatefulWidget {
  const ShortDramaSettingsContent({super.key, required this.store});

  final AppStore store;

  @override
  State<ShortDramaSettingsContent> createState() =>
      _ShortDramaSettingsContentState();
}

class _ShortDramaSettingsContentState extends State<ShortDramaSettingsContent> {
  late final TextEditingController _code;

  @override
  void initState() {
    super.initState();
    _code = TextEditingController(
      text: _extraString(widget.store.settings, 'shortDramaCode'),
    );
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _GroupLabel('短剧之家云预约'),
        _Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _PlainRow(title: '云预约状态', value: '未开通'),
                const _Divider(),
                const _PlainRow(
                  title: '领取开通码',
                  subtitle: 't.me/duanjuzhijia · 发送 /getbook',
                ),
                const _Divider(indent: 50),
                const SizedBox(height: 12),
                _Field(
                  controller: _code,
                  hint: '填写新领取的临时开通码',
                  onChanged: (value) => _saveExtra(
                    store,
                    {'shortDramaCode': value.trim()},
                  ),
                ),
                const _Divider(indent: 50),
                const SizedBox(height: 12),
                _ActionButton(
                  label: '开通本设备',
                  onTap: () => _toast(context, '开通码已保存在本机'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _Card(
          children: [
            _Row(
              icon: Icons.wifi_find,
              color: LcbColors.sysBlue,
              title: '检测连接',
              height: 56,
              onTap: () => _toast(context, '短剧云预约尚未接入'),
            ),
            const _Divider(),
            _Row(
              icon: Icons.refresh,
              color: LcbColors.sysGreen,
              title: '立即检查短剧更新',
              height: 56,
              onTap: () => _toast(context, '短剧云预约尚未接入'),
            ),
          ],
        ),
        const _Note(
          '在短剧之家群发送 /getbook 领取临时开通码，30 分钟有效，只能兑换一次。'
          '开通后自动保存本设备凭证；换设备或重装需要重新领取。'
          '服务当前提示最多订阅 15 部，凭据只保存在本机，不随备份同步。',
        ),
        const _Note(
          '云目录已验证红果数据；番茄、盒马等未收录的作品使用加入追更时的'
          '播放资源检查季数和集数。网络失败时保留原记录。每次启动后台检查，'
          '发现更新后“我的”显示红点，进入后自动已读。',
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 共享外观：与原版设置卡片同一套灰底、圆角、图标圆盘和紫色按钮。
// ---------------------------------------------------------------------------

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: LText(
          text,
          style: TextStyle(
            fontSize: LcbType.bodyLarge,
            color: LcbColors.settingsQuiet,
          ),
        ),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 2),
        child: LText(
          text,
          style: TextStyle(
            fontSize: LcbType.caption,
            height: 1.5,
            color: LcbColors.settingsQuiet,
          ),
        ),
      );
}

class _Divider extends StatelessWidget {
  /// 1.1.9 卡片内分割线左端距卡片左缘 66。列表卡直接放行，缩进给 66；
  /// 表单卡外圈有 16 内边距，传 50 让线仍落在同一条竖线上。
  const _Divider({this.indent = 66});

  final double indent;

  @override
  Widget build(BuildContext context) => Divider(
        height: 1,
        thickness: 1,
        indent: indent,
        endIndent: 16,
        color: _rowDivider,
      );
}

class _Card extends StatelessWidget {
  const _Card({this.children, this.child});

  final List<Widget>? children;
  final Widget? child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: _fill,
          borderRadius: BorderRadius.circular(LcbRadius.panel),
        ),
        child: child ?? Column(children: children ?? const []),
      );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.value,
    this.valueColor,
    this.height = 68.5,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final String? value;
  final Color? valueColor;
  final double height;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ClickGestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  child: Icon(icon, size: 19, color: Colors.white),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LText(
                        title,
                        style: TextStyle(
                          fontSize: LcbType.subtitle,
                          fontWeight: FontWeight.w600,
                          color: LcbColors.text,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        LText(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: LcbType.caption,
                            color: LcbColors.settingsQuiet,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (value != null) ...[
                  const SizedBox(width: 8),
                  LText(
                    value!,
                    style: TextStyle(
                      fontSize: LcbType.bodyLarge,
                      color: valueColor ?? LcbColors.settingsQuiet,
                    ),
                  ),
                ],
                if (onTap != null) ...[
                  const SizedBox(width: 6),
                  Icon(
                    CupertinoIcons.chevron_right,
                    size: 15,
                    color: LcbColors.chevron,
                  ),
                ],
              ],
            ),
          ),
        ),
      );
}

class _PlainRow extends StatelessWidget {
  const _PlainRow({required this.title, this.subtitle, this.value});

  final String title;
  final String? subtitle;
  final String? value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LText(
                    title,
                    style: TextStyle(
                      fontSize: LcbType.subtitle,
                      fontWeight: FontWeight.w600,
                      color: LcbColors.text,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    LText(
                      subtitle!,
                      style: TextStyle(
                        fontSize: LcbType.caption,
                        color: LcbColors.settingsQuiet,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (value != null)
              LText(
                value!,
                style: TextStyle(
                  fontSize: LcbType.bodyLarge,
                  color: LcbColors.settingsQuiet,
                ),
              ),
          ],
        ),
      );
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    this.icon,
    this.color,
    required this.title,
    this.subtitle,
    String? subTitle,
    required this.value,
    required this.onChanged,
    this.leadingIndent = 0,
  }) : _secondLine = subTitle ?? subtitle;

  final IconData? icon;
  final Color? color;
  final String title;
  final String? subtitle;
  final String? _secondLine;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// 与同卡片里的 [_Row] 对齐：1.1.9 里两种行图标左缘在同一条竖线上。
  final double leadingIndent;

  @override
  Widget build(BuildContext context) => ClickGestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: leadingIndent,
            vertical: 4,
          ),
          child: Row(
            children: [
              if (icon != null) ...[
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 19, color: Colors.white),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LText(
                      title,
                      style: TextStyle(
                        fontSize: LcbType.subtitle,
                        fontWeight: FontWeight.w600,
                        color: LcbColors.text,
                      ),
                    ),
                    if (_secondLine != null) ...[
                      const SizedBox(height: 3),
                      LText(
                        _secondLine,
                        style: TextStyle(
                          fontSize: LcbType.caption,
                          color: LcbColors.settingsQuiet,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _Switch(value: value),
            ],
          ),
        ),
      );
}

class _Switch extends StatelessWidget {
  const _Switch({required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) => Container(
        width: 44,
        height: 26,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: value ? LcbColors.primaryDim : LcbColors.switchOff,
          borderRadius: BorderRadius.circular(LcbRadius.field),
        ),
        child: Align(
          alignment: Alignment(value ? 1 : -1, 0),
          widthFactor: 1,
          child: Container(
            width: 22,
            height: 22,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
        ),
      );
}

class _Field extends StatelessWidget {
  const _Field({
    this.controller,
    required this.hint,
    this.label,
    this.leadingIcon,
    this.obscure = false,
    this.onChanged,
  });

  final TextEditingController? controller;
  final String hint;
  final String? label;
  final IconData? leadingIcon;
  final bool obscure;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label != null) ...[
            LText(
              label!,
              style: TextStyle(
                fontSize: LcbType.body,
                color: LcbColors.settingsQuiet,
              ),
            ),
            // ignore: prefer_const_constructors
            SizedBox(height: 6),
          ],
          TextField(
            controller: controller,
            obscureText: obscure,
            onChanged: onChanged,
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(fontSize: LcbType.bodyLarge, color: _placeholder),
              filled: true,
              fillColor: _fieldFill,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              prefixIcon: leadingIcon == null
                  ? null
                  : Icon(leadingIcon, size: 17, color: _placeholder),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(LcbRadius.control),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(LcbRadius.control),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(LcbRadius.control),
                borderSide: BorderSide.none,
              ),
            ),
            style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.text),
          ),
        ],
      );
}

class _Segmented extends StatelessWidget {
  const _Segmented({
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<String> options;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        height: 36,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: _fill,
          borderRadius: BorderRadius.circular(LcbRadius.sm),
        ),
        child: Row(
          children: [
            for (final option in options) ...[
              Expanded(
                child: ClickGestureDetector(
                  onTap: () => onChanged(option),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: option == selected ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(LcbRadius.chip),
                      border: option == selected
                          ? Border.all(color: LcbColors.divider)
                          : null,
                    ),
                    child: LText(
                      option,
                      style: TextStyle(
                        fontSize: LcbType.bodyLarge,
                        fontWeight: option == selected
                            ? FontWeight.w600
                            : FontWeight.normal,
                        color: option == selected
                            ? LcbColors.text
                            : LcbColors.settingsQuiet,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
}

class _ActionButton extends StatelessWidget {
  // 非 const：默认按钮色取运行时主题色，切换强调色后跟着变。
  _ActionButton({
    required this.label,
    required this.onTap,
    Color? color,
    this.textColor = Colors.white,
  }) : color = color ?? LcbColors.primaryDim;

  final String label;
  final VoidCallback onTap;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) => ClickGestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(LcbRadius.control),
          ),
          child: LText(
            label,
            style: TextStyle(
              fontSize: LcbType.subtitle,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
        ),
      );
}
