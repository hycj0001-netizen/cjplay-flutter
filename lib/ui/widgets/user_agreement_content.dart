import 'package:flutter/cupertino.dart';

import '../../core/theme.dart';
import 'l10n_text.dart';

/// 1.1.9「用户协议」子页结构（九节、卡片与项目符号）对齐原版。
///
/// 正文按 LaiCuiBa 自身情况重写，不复用原版文案。
/// 这是静态说明页，没有开关、没有确认动作，也不依赖任何设置。
class UserAgreementContent extends StatelessWidget {
  const UserAgreementContent({super.key});

  static const _sections = <_AgreementSection>[
    _AgreementSection(
      title: '1. 接受条款',
      paragraphs: [
        '安装或使用来催吧（LaiCuiBa）即视为您已阅读并同意本协议。若您不接受其中任何条款，请停止使用。',
      ],
    ),
    _AgreementSection(
      title: '2. 服务说明',
      paragraphs: [
        '来催吧是一款本地播放客户端，只负责连接和播放，不上传、不托管、不提供任何影视资源：',
      ],
      bullets: [
        '接入您自行配置的 Emby、Jellyfin、飞牛影视等媒体库',
        '读取您添加或导入的片源、直播列表、插件与网络挂载',
        '播放上述来源中的视频与音频，并记录本地使用状态',
        '在本机管理播放参数、历史、收藏与下载入口',
        '可将播放内容投送到兼容的接收设备',
      ],
      trailing:
          '所有可播放内容均由您自行提供；来催吧及开发者不拥有也不对这些内容负责。软件按现状提供，不作任何明示或默示保证。',
    ),
    _AgreementSection(
      title: '3. 用户责任',
      paragraphs: ['使用本应用时，请您自行确认：'],
      bullets: [
        '您对访问和播放的内容拥有相应授权',
        '添加来源前已判断其合法性与可靠性',
        '遵守媒体服务、片源以及第三方平台的规则',
        '使用行为符合所在地区的法律法规',
        '妥善保管服务器、网盘等账号凭据',
        '自行备份重要数据，避免因设备或网络问题造成损失',
      ],
    ),
    _AgreementSection(
      title: '4. 禁止用途',
      paragraphs: ['请勿将来催吧用于以下行为：'],
      bullets: [
        '访问或传播未经授权的影视内容',
        '任何违反法律法规的活动',
        '向无关人员共享账号或访问凭据',
        '侵犯他人版权、商标权等合法权益',
        '以商业方式向他人分发内容或服务',
      ],
    ),
    _AgreementSection(
      title: '5. 知识产权',
      paragraphs: [
        '来催吧的界面设计、程序代码与相关文档受法律保护。',
        '本应用仅授予您个人使用的权利，并未出售任何权利。通过本应用访问的内容，其权利仍归原权利人所有。',
      ],
    ),
    _AgreementSection(
      title: '6. 第三方服务与数据来源',
      paragraphs: [
        '来催吧仅作为播放工具，连接您自行提供的服务器、片源和接口：',
      ],
      bullets: [
        '我们不对第三方来源的稳定性、合法性或内容承担责任',
        '第三方服务有各自的条款与隐私政策',
        '我们不会审核、推荐或为任何第三方内容背书',
        '使用外部来源产生的风险由您自行承担',
        '如认为某来源侵犯权益，请联系该来源的提供者处理',
      ],
    ),
    _AgreementSection(
      title: '7. 免责声明',
      paragraphs: [
        '在法律允许的范围内，来催吧按现状提供，不对以下事项作出保证：',
      ],
      bullets: [
        '适销性',
        '特定用途的适用性',
        '不侵犯第三方权利',
        '始终可用、无故障或完全安全',
        '与所有设备、系统或服务器的兼容性',
      ],
    ),
    _AgreementSection(
      title: '8. 责任限制',
      paragraphs: [
        '在法律允许的最大范围内，来催吧开发者对以下情形不承担责任：',
      ],
      bullets: [
        '因您添加、播放或分享内容引发的争议与损失',
        '本地数据、收藏或配置的丢失',
        '网络中断、服务器不可用等外部原因',
        '间接、附带或后续产生的损失',
      ],
    ),
    _AgreementSection(
      title: '9. 协议变更',
      paragraphs: [
        '本协议可能随版本更新而调整。更新后的条款会在应用内展示；继续使用来催吧，即表示您接受修改后的内容。',
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _dateCard(),
          const SizedBox(height: 12),
          for (final section in _sections) ...[
            _SectionCard(section: section),
            const SizedBox(height: 12),
          ],
        ],
      );

  Widget _dateCard() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: LcbColors.dialogGroup,
          borderRadius: BorderRadius.circular(LcbRadius.panel),
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: LcbColors.accentTint,
                borderRadius: BorderRadius.circular(LcbRadius.sm),
              ),
              child: Icon(
                CupertinoIcons.calendar,
                size: 16,
                color: LcbColors.primaryDim,
              ),
            ),
            const SizedBox(width: 10),
            LText(
              '最后更新：2026-12-04',
              style: TextStyle(
                fontSize: LcbType.bodyLarge,
                color: LcbColors.dialogQuiet,
              ),
            ),
          ],
        ),
      );
}

class _AgreementSection {
  const _AgreementSection({
    required this.title,
    required this.paragraphs,
    this.bullets = const [],
    this.trailing,
  });

  final String title;
  final List<String> paragraphs;
  final List<String> bullets;
  final String? trailing;
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.section});

  final _AgreementSection section;

  static TextStyle get _body => TextStyle(
        fontSize: LcbType.bodyLarge,
        height: 1.55,
        color: LcbColors.dialogQuiet,
      );

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: LcbColors.dialogGroup,
          borderRadius: BorderRadius.circular(LcbRadius.panel),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LText(
              section.title,
              style: TextStyle(
                fontSize: LcbType.section,
                fontWeight: FontWeight.w700,
                color: LcbColors.dialogTitle,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 4),
            for (final paragraph in section.paragraphs) ...[
              LText(paragraph, style: _body),
              const SizedBox(height: 6),
            ],
            for (final bullet in section.bullets) ...[
              _Bullet(text: bullet),
              const SizedBox(height: 2),
            ],
            if (section.trailing != null) ...[
              const SizedBox(height: 6),
              LText(section.trailing!, style: _body),
            ],
          ],
        ),
      );
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 14,
            child: Text('•', style: _SectionCard._body),
          ),
          Expanded(child: LText(text, style: _SectionCard._body)),
        ],
      );
}
