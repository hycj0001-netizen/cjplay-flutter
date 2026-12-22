import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/follow_client.dart';
import '../../services/store.dart';
import '../../services/system_browser.dart';
import 'lcb_dialog_shell.dart';
import 'remote_dialog_scope.dart';
import 'remote_focusable.dart';

const traktLoginShellKey = Key('trakt-login-shell');
const traktLoginCloseKey = Key('trakt-login-close');
const bangumiLoginShellKey = Key('bangumi-login-shell');
const bangumiLoginCloseKey = Key('bangumi-login-close');

/// 追剧页空态「去登录」的平台选择弹框断言锚点。
const loginPlatformShellKey = Key('login-platform-shell');
const loginPlatformCloseKey = Key('login-platform-close');
const loginPlatformTraktKey = Key('login-platform-trakt');
const loginPlatformBangumiKey = Key('login-platform-bangumi');

/// 浏览器打开的可替换 seam：测试与无浏览器环境下不会真的唤起外部应用。
void Function(String url)? followOpenBrowserOverride;

/// 追剧页空态「去登录」的平台选择弹框。
///
/// 1.1.9「选择平台」弹框（明文 46785 行）与详情页「追更平台」三卡片弹框同一
/// 视觉语言：558 白卡 + 灰卡片分组 + 平台图标 + 真实登录状态 + 右箭头。这里
/// 只放 Trakt / Bangumi 两张卡——此处没有作品上下文，不塞「手动搜索 / 短剧」
/// 行。点整张卡返回对应平台，由调用方走真授权 / 真令牌校验；右上关闭钮是
/// 唯一取消入口。状态全部读真实 store，不造假。
Future<FollowPlatform?> showLoginPlatformDialog(
  BuildContext context, {
  required AppStore store,
}) => showRemoteDialog<FollowPlatform>(
  context: context,
  builder: (_) => _LoginPlatformDialog(store: store),
);

class _LoginPlatformDialog extends StatelessWidget {
  const _LoginPlatformDialog({required this.store});

  final AppStore store;

  String _status(FollowPlatform platform) {
    final account = store.followAccount(platform);
    if (account == null) return '还没有登录（设置 → 账号管理）';
    return '已登录 ${account.username} · 追更 ${store.follows.where((f) => f.platform == platform).length} 部';
  }

  Widget _card({
    required BuildContext context,
    required Key key,
    required IconData icon,
    required Color iconColor,
    required Color iconBackground,
    required String name,
    required FollowPlatform platform,
  }) {
    final status = _status(platform);
    return Container(
      key: key,
      decoration: BoxDecoration(
        color: LcbColors.dialogGroup,
        borderRadius: BorderRadius.circular(LcbRadius.panel),
      ),
      child: ClickGestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).pop(platform),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
          child: Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: iconBackground,
                child: Icon(icon, size: 17, color: iconColor),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: LcbType.title,
                        fontWeight: FontWeight.w600,
                        color: LcbColors.dialogTitle,
                      ),
                    ),
                    // ignore: prefer_const_constructors
                    SizedBox(height: 3),
                    Text(
                      status,
                      style: TextStyle(
                        fontSize: LcbType.label,
                        color: LcbColors.dialogQuiet,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: LcbColors.quietLabel,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LcbDialogShell(
    shellKey: loginPlatformShellKey,
    closeKey: loginPlatformCloseKey,
    title: '选择平台',
    bottomPadding: 20,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: LcbDialogShell.titleGap),
        _card(
          context: context,
          key: loginPlatformTraktKey,
          icon: Icons.check,
          iconColor: Colors.white,
          iconBackground: const Color(0xFFFF3B30),
          name: 'Trakt',
          platform: FollowPlatform.trakt,
        ),
        const SizedBox(height: 12),
        _card(
          context: context,
          key: loginPlatformBangumiKey,
          icon: Icons.tv,
          iconColor: const Color(0xFFFF6B6B),
          iconBackground: const Color(0xFFFFE5E5),
          name: 'Bangumi',
          platform: FollowPlatform.bangumi,
        ),
      ],
    ),
  );
}

/// Trakt 设备码登录弹窗。
///
/// 按原版 1.1.9 的交互：点登录直接走设备码授权——申请验证码 → 展示并允许
/// 复制 → 按 interval 轮询 → 成功保存 account。Client ID 用 [FollowClient]
/// 内置的常量（两端共用同一 OAuth 应用），用户不需要填写任何参数。
///
/// [client] 由调用方注入（可换假实现做测试），真正的持久化由调用方写进 store，
/// 弹窗只负责交互与流程。
Future<FollowAccount?> showTraktLoginDialog(
  BuildContext context, {
  required FollowClient Function() buildClient,
  Future<String> Function(String token)? usernameLookup,
}) => showRemoteDialog<FollowAccount>(
  context: context,
  builder: (_) => _TraktLoginDialog(
    buildClient: buildClient,
    usernameLookup: usernameLookup,
  ),
);

class _TraktLoginDialog extends StatefulWidget {
  const _TraktLoginDialog({
    required this.buildClient,
    this.usernameLookup,
  });

  final FollowClient Function() buildClient;
  final Future<String> Function(String token)? usernameLookup;

  @override
  State<_TraktLoginDialog> createState() => _TraktLoginDialogState();
}

class _TraktLoginDialogState extends State<_TraktLoginDialog> {
  TraktDeviceCode? _device;
  String? _error;
  bool _requesting = false;
  int _remaining = 0;
  Timer? _pollTimer;
  Timer? _tickTimer;
  bool _polling = false;

  FollowClient get _client => widget.buildClient();

  @override
  void initState() {
    super.initState();
    _requesting = true;
    _start();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _tickTimer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _requesting = true;
      _error = null;
    });
    try {
      final device = await _client.requestDeviceCode();
      if (!mounted) return;
      setState(() {
        _device = device;
        _requesting = false;
        _remaining = device.expiresIn;
      });
      _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {
          if (_remaining > 0) _remaining--;
        });
        if (_remaining <= 0) {
          _tickTimer?.cancel();
          _pollTimer?.cancel();
          setState(() => _error = '验证码已过期，请重新登录');
        }
      });
      _pollTimer = Timer.periodic(
        Duration(seconds: device.interval < 1 ? 1 : device.interval),
        (_) => _poll(),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _requesting = false;
        _error = 'Trakt 登录失败：$error';
      });
    }
  }

  Future<void> _poll() async {
    final device = _device;
    if (device == null || _polling || _remaining <= 0) return;
    setState(() => _polling = true);
    try {
      final result = await _client.pollDeviceToken(device.deviceCode);
      if (!mounted) return;
      if (result.isSuccess) {
        _pollTimer?.cancel();
        _tickTimer?.cancel();
        String username = '';
        if (widget.usernameLookup != null) {
          try {
            username = await widget.usernameLookup!(result.token);
          } on Object {
            // 用户名只是回显，拿不到不阻断登录。
          }
        }
        if (!mounted) return;
        Navigator.of(context).pop(FollowAccount(
          platform: FollowPlatform.trakt,
          accessToken: result.token,
          refreshToken: result.refreshToken,
          expiresAt: DateTime.now().millisecondsSinceEpoch +
              result.expiresIn * 1000,
          username: username,
          clientId: FollowClient.traktClientId,
        ));
        return;
      }
      if (result.isExpired) {
        _pollTimer?.cancel();
        _tickTimer?.cancel();
        setState(() => _error = '验证码已过期，请重新登录');
        return;
      }
      if (result.isDenied) {
        _pollTimer?.cancel();
        _tickTimer?.cancel();
        setState(() => _error = '你在 Trakt 上拒绝了授权');
        return;
      }
      if (result.isFailure) {
        _pollTimer?.cancel();
        _tickTimer?.cancel();
        setState(() => _error = result.message);
        return;
      }
      // slowDown：本轮跳过即可，下一轮 interval 后再试。
    } on Object catch (error) {
      if (!mounted) return;
      // 单次轮询的网络错误不终止流程，继续等。
      debugPrint('Trakt device poll: $error');
    } finally {
      if (mounted) setState(() => _polling = false);
    }
  }

  Future<void> _copyCode() async {
    final device = _device;
    if (device == null) return;
    await Clipboard.setData(ClipboardData(text: device.userCode));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('已复制验证码')),
    );
  }

  /// 原版倒计时用「分:秒」（如 6:29），不是裸秒数。
  String get _countdownLabel {
    final m = _remaining ~/ 60;
    final s = _remaining % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => LcbDialogShell(
    title: 'Trakt 追更',
    shellKey: traktLoginShellKey,
    closeKey: traktLoginCloseKey,
    bottomPadding: 20,
    child: Padding(
      padding: const EdgeInsets.only(top: LcbDialogShell.titleGap),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_requesting)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_device != null) ...[
            // 原版授权卡片：顶部小标题 + 大号验证码 + 倒计时 + 两个并排按钮。
            Container(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
              decoration: BoxDecoration(
                color: LcbColors.dialogGroup,
                borderRadius: BorderRadius.circular(LcbRadius.panel),
              ),
              child: Column(
                children: [
                  Text(
                    '在浏览器中授权',
                    style: TextStyle(
                      fontSize: LcbType.bodyLarge,
                      color: LcbColors.dialogQuiet,
                    ),
                  ),
                  const SizedBox(height: 12),
                  // 原版点验证码即复制（明文「已复制验证码」），不额外占按钮。
                  ClickGestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _copyCode,
                    child: Text(
                      _device!.userCode,
                      style: TextStyle(
                        fontSize: LcbType.hero,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2,
                        color: LcbColors.dialogTitle,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      // ignore: prefer_const_constructors
                      SizedBox(width: 8),
                      Text(
                        '等待授权 剩余 $_countdownLabel',
                        style: TextStyle(
                          fontSize: LcbType.body,
                          color: LcbColors.dialogQuiet,
                        ),
                      ),
                    ],
                  ),
                  // 1.1.9 实拍（154022.png）：双按钮在灰卡片内并排，各 238×50，
                  // 间距 13；取消 #E4E4E7 / 打开授权页 #9186C2。原版明确有
                  // 「取消」，故这里保留，右上关闭钮同时存在。
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: LcbDialogButton(
                          label: '取消',
                          onPressed: () => Navigator.of(context).pop(),
                          fill: const Color(0xFFE4E4E7),
                          foreground: LcbColors.dialogTitle,
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: LcbDialogButton(
                          label: '打开授权页',
                          onPressed: () =>
                              _openBrowser(_device!.authorizationUrl),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '请在浏览器里登录（没有账号可以先注册），在倒计时结束前点授权。'
              '应用放在后台即可，授权后会自动完成登录。',
              style: TextStyle(fontSize: LcbType.body, color: LcbColors.textSecondary),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(fontSize: LcbType.body, color: LcbColors.sysRed),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _start,
              style: FilledButton.styleFrom(
                backgroundColor: LcbColors.primaryDim,
                foregroundColor: Colors.white,
              ),
              child: const Text('重试'),
            ),
          ],
        ],
      ),
    ),
  );

  void _openBrowser(String url) {
    final opener = followOpenBrowserOverride;
    if (opener != null) {
      opener(url);
      return;
    }
    openInSystemBrowser(Uri.parse(url));
  }
}

/// Bangumi Access Token 登录弹窗。原版明文「在 Bangumi 网页登录后创建一个
/// 个人令牌（Access Token）」「请先在设置里登录 Bangumi」。token 只存本机。
Future<FollowAccount?> showBangumiLoginDialog(
  BuildContext context, {
  required FollowClient Function(String token) buildClient,
}) => showRemoteDialog<FollowAccount>(
  context: context,
  builder: (_) => _BangumiLoginDialog(buildClient: buildClient),
);

class _BangumiLoginDialog extends StatefulWidget {
  const _BangumiLoginDialog({required this.buildClient});

  final FollowClient Function(String token) buildClient;

  @override
  State<_BangumiLoginDialog> createState() => _BangumiLoginDialogState();
}

class _BangumiLoginDialogState extends State<_BangumiLoginDialog> {
  final _controller = TextEditingController();
  bool _verifying = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final token = _controller.text.trim();
    if (token.isEmpty) {
      setState(() => _error = '请填写 Access Token');
      return;
    }
    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      final username = await widget.buildClient(token).bangumiUsername();
      if (!mounted) return;
      Navigator.of(context).pop(FollowAccount(
        platform: FollowPlatform.bangumi,
        accessToken: token,
        username: username,
      ));
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _error = 'Bangumi 登录失败：$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) => LcbDialogShell(
    title: '登录 Bangumi',
    shellKey: bangumiLoginShellKey,
    closeKey: bangumiLoginCloseKey,
    bottomPadding: 20,
    child: Padding(
      padding: const EdgeInsets.only(top: LcbDialogShell.titleGap),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '在 bangumi.tv 网页登录后创建一个个人令牌（Access Token），'
            '粘贴到下面。令牌只保存在本机，不进备份。',
            style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.dialogQuiet),
          ),
          const SizedBox(height: 16),
          // 输入框底色用外层 49px 容器兜住，TextField 透明叠加，
          // 避免 InputDecorator 在 dense 布局下只画 20px 底色。
          Container(
            height: 49,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: LcbColors.dialogField,
              borderRadius: BorderRadius.circular(LcbRadius.field),
            ),
            child: TextField(
              controller: _controller,
              obscureText: true,
              onSubmitted: (_) => _verify(),
              decoration: InputDecoration(
                hintText: '粘贴 Access Token',
                hintStyle: TextStyle(
                  fontSize: LcbType.title,
                  color: LcbColors.fieldHint,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              style: TextStyle(fontSize: LcbType.title, color: LcbColors.dialogTitle),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: TextStyle(fontSize: LcbType.body, color: LcbColors.sysRed),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: LcbDialogButton(
                  label: '取消',
                  onPressed: () => Navigator.of(context).pop(),
                  fill: const Color(0xFFE4E4E7),
                  foreground: LcbColors.dialogTitle,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: LcbDialogButton(
                  label: _verifying ? '验证中…' : '登录',
                  onPressed: _verifying ? null : _verify,
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
