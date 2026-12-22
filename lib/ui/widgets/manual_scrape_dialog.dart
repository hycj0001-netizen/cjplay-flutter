/// 1.1.9「手动刮削」弹框：详情页标题栏的 TMDB 按钮打开它。
///
/// 按片名在 TMDB 真实搜索，用户挑一条匹配后记在这部作品上；底部红按钮
/// 「不使用 TMDB」清除关联。没有 Key / 搜不到 / 请求失败都如实说明，
/// 不拿占位条目冒充结果。
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/store.dart';
import '../../services/tmdb.dart';
import 'lcb_dialog_shell.dart';
import 'remote_dialog_scope.dart';
import 'remote_focusable.dart';

const manualScrapeShellKey = Key('manual-scrape-shell');
const manualScrapeSearchKey = Key('manual-scrape-search');
const manualScrapeClearKey = Key('manual-scrape-clear');
const manualScrapeNoTmdbKey = Key('manual-scrape-no-tmdb');
const manualScrapeRetryKey = Key('manual-scrape-retry');

/// 打开手动刮削弹框。[title] 是详情页片名，预填进搜索框。
Future<bool> showManualScrapeDialog(
  BuildContext context,
  String title, {
  required AppStore store,
}) async {
  final changed = await showRemoteDialog<bool>(
    context: context,
    builder: (_) => _ManualScrapeDialog(title: title, store: store),
  );
  return changed ?? false;
}

class _ManualScrapeDialog extends StatefulWidget {
  const _ManualScrapeDialog({required this.title, required this.store});

  final String title;
  final AppStore store;

  @override
  State<_ManualScrapeDialog> createState() => _ManualScrapeDialogState();
}

class _ManualScrapeDialogState extends State<_ManualScrapeDialog> {
  late final TextEditingController _search = TextEditingController(
    text: widget.title,
  );
  String _kind = 'all';
  List<MediaItem> _results = const [];
  bool _searching = false;
  String? _message;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _runSearch();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final key = widget.store.settings.tmdbApiKey.trim();
    final term = _search.text.trim();
    if (key.isEmpty) {
      setState(() {
        _results = const [];
        _searching = false;
        _message = '请先在 设置 → 账号管理 配置 TMDB API Key';
      });
      return;
    }
    if (term.isEmpty) {
      setState(() {
        _results = const [];
        _searching = false;
        _message = '填写片名后再搜索';
      });
      return;
    }
    setState(() {
      _searching = true;
      _message = null;
    });
    try {
      final kinds = _kind == 'all' ? const ['tv', 'movie'] : [_kind];
      final pages = await Future.wait(
        kinds.map((k) => TmdbService.search(key, term, kind: k)),
      );
      final merged = <MediaItem>[for (final page in pages) ...page];
      if (!mounted) return;
      setState(() {
        _results = merged.take(12).toList();
        _searching = false;
        if (merged.isEmpty) _message = 'TMDB 没有找到匹配的作品，换个片名再试';
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _results = const [];
        _searching = false;
        _message = 'TMDB 搜索失败：$error';
      });
    }
  }

  Future<void> _pick(MediaItem match) async {
    if (_saving) return;
    final id = match.id.startsWith('tmdb-')
        ? match.id.substring('tmdb-'.length)
        : match.id;
    setState(() => _saving = true);
    await widget.store.saveManualTmdb(widget.title, {
      'id': id,
      'title': match.title,
      if (match.image != null && match.image!.isNotEmpty) 'image': match.image!,
      if (match.subtitle != null && match.subtitle!.isNotEmpty)
        'overview': match.subtitle!,
      if (match.year != null) 'year': '${match.year}',
    });
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('已填充 TMDB #$id')));
    Navigator.of(context).pop(true);
  }

  Future<void> _noTmdb() async {
    if (_saving) return;
    setState(() => _saving = true);
    await widget.store.saveManualTmdb(widget.title, null);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('这部作品不再使用 TMDB 资料')));
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return LcbDialogShell(
      shellKey: manualScrapeShellKey,
      title: '手动刮削',
      bottomPadding: 20,
      // 原版内容区左右距弹框 22（搜索框/胶囊/按钮都在 x22），外壳本身
      // padding 16，这里补 6，标题行仍保持 23 不受影响。
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: LcbDialogShell.titleGap),
            LcbDialogField(
              key: manualScrapeSearchKey,
              controller: _search,
              hint: '搜索片名',
              icon: CupertinoIcons.search,
              onChanged: (_) => setState(() {}),
              suffix: _search.text.isEmpty
                  ? null
                  : ClickGestureDetector(
                      key: manualScrapeClearKey,
                      onTap: () => setState(() => _search.clear()),
                      child: Padding(
padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Icon(
                          CupertinoIcons.xmark_circle_fill,
                          size: 16,
                          color: LcbColors.settingsQuiet,
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 14),
            // 1.1.9 原版：三档是小胶囊左对齐（55/53/53px，间隔 9px），不铺满。
            // 早先用 Wrap 竖排是 Column.stretch + chip 内 Center 吃满宽度所致；
            // 这里改成 Row，chip 靠自身 padding 取内容宽，保持同行不换行。
            Row(
              children: [
                for (final entry in const [
                  ('all', '全部'),
                  ('tv', '剧集'),
                  ('movie', '电影'),
                ]) ...[
                  if (entry.$1 != 'all') const SizedBox(width: 9),
                  _Chip(
                    key: ValueKey('manual-scrape-kind-${entry.$1}'),
                    label: entry.$2,
                    selected: _kind == entry.$1,
                    onTap: () {
                      if (_kind == entry.$1) return;
                      setState(() => _kind = entry.$1);
                      _runSearch();
                    },
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            // 原版胶囊底 y162 → 红按钮顶 y285 共 123px，扣掉上下 gap 得结果区 95。
            // 固定高度：Center/ListView 在 loose 约束下会撑满，必须在这一层
            // 钉死，否则弹框从原版 342 被顶到 491。
            SizedBox(
              height: 95,
              child: _searching
                  ? const Center(child: CupertinoActivityIndicator(radius: 9))
                  : _message != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          _message!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: LcbType.bodyLarge,
                            color: LcbColors.textSecondary,
                          ),
                        ),
                      ),
                    )
                  : Material(
                      type: MaterialType.transparency,
                      child: ListView.separated(
                        itemCount: _results.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final match = _results[i];
                          return ListTile(
                            dense: true,
                            key: ValueKey('manual-scrape-${match.id}'),
                            title: Text(match.title),
                            subtitle: match.year == null
                                ? null
                                : Text(
                                    '${match.year}',
                                    style: const TextStyle(fontSize: LcbType.caption),
                                  ),
                            onTap: _saving ? null : () => _pick(match),
                          );
                        },
                      ),
                    ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              key: manualScrapeNoTmdbKey,
              height: 50,
              child: ElevatedButton(
                onPressed: _saving ? null : _noTmdb,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFFE6E4),
                  foregroundColor: LcbColors.sysRed,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(LcbRadius.card),
                  ),
                  textStyle: const TextStyle(
                    fontSize: LcbType.section,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('不使用 TMDB'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ClickGestureDetector(
    onTap: onTap,
    child: Container(
      height: 35,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: selected ? LcbColors.primaryDim : LcbColors.dialogField,
        borderRadius: BorderRadius.circular(LcbRadius.sheet),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: LcbType.bodyLarge,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? Colors.white : LcbColors.text,
            ),
          ),
        ],
      ),
    ),
  );
}
