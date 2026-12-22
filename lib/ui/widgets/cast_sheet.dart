import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../services/cast/dlna.dart';
import 'lcb_dialog_shell.dart';
import 'package:lai_cui_ba/ui/widgets/remote_dialog_scope.dart';

/// 投屏设备列表。发现是真 SSDP，找不到设备就说原版那句话，不列假设备。
Future<DlnaDevice?> showCastSheet(BuildContext context) => showRemoteDialog<DlnaDevice>(
  context: context,
  builder: (_) => const _CastSheet(),
);

class _CastSheet extends StatefulWidget {
  const _CastSheet();

  @override
  State<_CastSheet> createState() => _CastSheetState();
}

class _CastSheetState extends State<_CastSheet> {
  List<DlnaDevice> _devices = const [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _discover();
  }

  Future<void> _discover() async {
    try {
      final devices = await Dlna.discover();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _loading = false;
      });
    } on DlnaException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return LcbDialogShell(
      title: '投屏',
      width: 460,
      bottomPadding: 18,
      child: Padding(
        padding: const EdgeInsets.only(top: LcbDialogShell.titleGap),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_loading)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: LcbColors.primary,
                      ),
                    ),
                  ),
                )
              else if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.sysRed),
                )
              else if (_devices.isEmpty)
                Text(
                  '没有找到设备。请确认电视/盒子和手机连着同一个 Wi-Fi，并已打开 DLNA（多屏互动、无线投屏）功能。',
                  style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.textSecondary),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _devices.length,
                    itemBuilder: (_, index) {
                      final device = _devices[index];
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.cast, size: 18),
                        title: Text(
                          device.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        onTap: () => Navigator.of(context).pop(device),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
    );
  }
}
