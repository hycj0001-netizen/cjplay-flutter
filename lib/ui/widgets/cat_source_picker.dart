/// The 猫源 picker shown when 设置 → 猫源配置与网盘登录 is tapped.
///
/// The original does not dive into a detail page: it puts up a small dialog
/// listing the configured 猫源, with the line "选择猫源，在浏览器中登录网盘或
/// 调整站点配置。登录由源自行保存。", and tapping a source opens that source's
/// own panel in the system browser. We keep the same shape and wording.
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/models.dart';
import 'lcb_dialog_shell.dart' show LcbDialogShell;
import 'remote_dialog_scope.dart';

class CatSourcePick {
  const CatSourcePick(this.source, {this.manageRuntime = false});

  final SourceInfo? source;
  final bool manageRuntime;
}

/// 1.1.9 原版弹框（590×209 截图逐像素量取）：外壳 558 宽、白底圆角 16；
/// 标题 16/右上 24 圆钮沿用 [LcbDialogShell]；说明文字 13 灰；选项行没有
/// 浅灰分组卡片，直接落白底，左侧实心紫圆直径 36（`#9186C2` + 白色地球），
/// 文字左距外壳 105、右箭头距外壳右侧约 45。
const _pickerShellKey = Key('cat_source_picker_shell');
const _pickerCloseKey = Key('cat_source_picker_close');

/// Shows the picker. Returns the tapped source, or a [CatSourcePick] with
/// [manageRuntime] when the caller supplied a runtime entry.
Future<CatSourcePick> showCatSourcePicker(
  BuildContext context, {
  required List<SourceInfo> sources,
  String? Function(SourceInfo)? subtitleOf,
  VoidCallback? onManageRuntime,
}) {
  return showRemoteDialog<CatSourcePick>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (ctx) => LcbDialogShell(
      shellKey: _pickerShellKey,
      closeKey: _pickerCloseKey,
      title: '猫源配置与网盘登录',
      bottomPadding: 34,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ignore: prefer_const_constructors
          SizedBox(height: LcbDialogShell.titleGap),
          Padding(
            // ignore: prefer_const_constructors
            padding: EdgeInsets.symmetric(horizontal: 7),
            child: Text(
              '选择猫源，在浏览器中登录网盘或调整站点配置。登录由源自行保存。',
              style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.quietLabel),
            ),
          ),
          // ignore: prefer_const_constructors
          SizedBox(height: 18),
          if (sources.isEmpty)
            Padding(
              // ignore: prefer_const_constructors
              padding: EdgeInsets.symmetric(horizontal: 7, vertical: 20),
              child: Text(
                '当前没有可配置的猫源；请先添加一个猫源订阅，再打开它的配置网页。',
                style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.quietLabel),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: sources.length,
                separatorBuilder: (_, __) => Divider(
                  height: 1,
                  thickness: 1,
                  indent: 83,
                  endIndent: 16,
                  color: LcbColors.dialogDivider,
                ),
                itemBuilder: (context, index) {
                  final source = sources[index];
                  final subtitle = subtitleOf == null ? null : subtitleOf(source);
                  return InkWell(
                    onTap: () => Navigator.of(ctx).pop(CatSourcePick(source)),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 22, right: 27),
                      child: SizedBox(
                        height: subtitle == null || subtitle.isEmpty ? 48.5 : 64,
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: LcbColors.primaryDim,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                CupertinoIcons.globe,
                                size: 19,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    source.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: LcbType.title,
                                      fontWeight: FontWeight.w600,
                                      color: LcbColors.dialogTitle,
                                    ),
                                  ),
                                  if (subtitle != null && subtitle.isNotEmpty)
                                    Padding(
                                      // ignore: prefer_const_constructors
                                      padding: EdgeInsets.only(top: 2),
                                      child: Text(
                                        subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: LcbType.caption,
                                          color: LcbColors.quietLabel,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Icon(
                              CupertinoIcons.chevron_right,
                              size: 16,
                              color: LcbColors.quietLabel,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          if (onManageRuntime != null)
            Padding(
              padding: const EdgeInsets.only(left: 22, right: 27, top: 8),
              child: SizedBox(
                height: 40,
                child: InkWell(
                  onTap: () {
                    Navigator.of(ctx).pop(
                      const CatSourcePick(null, manageRuntime: true),
                    );
                    onManageRuntime();
                  },
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.gear,
                        size: 18,
                        color: LcbColors.primaryDim,
                      ),
                      // ignore: prefer_const_constructors
                      SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          'Node 运行时状态',
                          style: TextStyle(
                            fontSize: LcbType.title,
                            fontWeight: FontWeight.w600,
                            color: LcbColors.dialogTitle,
                          ),
                        ),
                      ),
                      Icon(
                        CupertinoIcons.chevron_right,
                        size: 16,
                        color: LcbColors.quietLabel,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  ).then((pick) => pick ?? const CatSourcePick(null));
}
