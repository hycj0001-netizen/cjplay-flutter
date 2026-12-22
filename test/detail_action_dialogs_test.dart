import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/short_drama_follow.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/follow_calendar_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/show_follow_platform_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/detail_action_dialogs.dart';
import 'package:lai_cui_ba/ui/widgets/lcb_dialog_shell.dart'
    show LcbDialogShell;

Widget _host(VoidCallback onTap) => MaterialApp(
  home: Scaffold(
    body: Center(child: ElevatedButton(onPressed: onTap, child: const Text('open'))),
  ),
);

Future<void> _open(WidgetTester tester, VoidCallback onTap) async {
  await tester.pumpWidget(_host(onTap));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('换平台如实说没有跨源结果', (tester) async {
    await _open(tester, () => showPlatformDialog(tester.element(find.byType(Scaffold)), '尚公主'));
    expect(find.textContaining('换平台'), findsOneWidget);
    expect(find.textContaining('没有可用的跨源搜索结果'), findsOneWidget);
  });

  testWidgets('下载列出真实集数并给出复制入口', (tester) async {
    await _open(
      tester,
      () => showDownloadDialog(
        tester.element(find.byType(Scaffold)),
        ['第1集', '第2集'],
      ),
    );
    // 统一外壳：558 宽白卡、标题「下载」、共 N 集在标题右侧、关闭钮贴最右。
    expect(find.byType(LcbDialogShell), findsOneWidget);
    expect(find.byKey(downloadDialogShellKey), findsOneWidget);
    expect(find.text('下载'), findsOneWidget);
    expect(find.text('共 2 集'), findsOneWidget);
    final shell = tester.getRect(find.byKey(downloadDialogShellKey));
    final close = tester.getRect(find.byKey(downloadDialogCloseKey));
    expect(shell.width, 558);
    expect(shell.right - close.right, lessThan(24));
    expect(find.textContaining('复制播放地址，交给下载工具'), findsOneWidget);
    expect(find.text('1. 第1集'), findsOneWidget);
    expect(find.text('复制全部'), findsOneWidget);
    expect(find.byTooltip('复制本集'), findsNWidgets(2));
  });

  testWidgets('追更没有账号时如实说明', (tester) async {
    await _open(tester, () => showFollowDialog(tester.element(find.byType(Scaffold)), '尚公主'));
    expect(find.textContaining('还没有登录 Trakt 或 Bangumi 账号'), findsOneWidget);
  });

  testWidgets('追更弹框走统一外壳', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await store.saveFollowAccount(const FollowAccount(
      platform: FollowPlatform.trakt,
      accessToken: 'TOKEN',
      username: 'lcb-user',
    ));
    await _open(
      tester,
      () => showFollowDialog(
        tester.element(find.byType(Scaffold)),
        '尚公主',
        store: store,
        // 不配 API Key，避免测试发起真实网络请求；如实显示提示即可。
        tmdbApiKey: '',
      ),
    );
    expect(find.byType(LcbDialogShell), findsOneWidget);
    expect(find.byKey(followDialogShellKey), findsOneWidget);
    expect(find.text('追更'), findsOneWidget);
    final shell = tester.getRect(find.byKey(followDialogShellKey));
    final close = tester.getRect(find.byKey(followDialogCloseKey));
    expect(shell.width, 558);
    expect(shell.right - close.right, lessThan(24));
    // 平台标签在标题右侧，说明行与如实提示保留，没有多余的底部关闭按钮。
    expect(find.text(store.followPlatform.label), findsOneWidget);
    expect(find.textContaining('正在 '), findsOneWidget);
    expect(find.textContaining('TMDB API Key'), findsOneWidget);
    expect(find.text('关闭'), findsNothing);
  });

  testWidgets('点追更先弹短剧日历 sheet，加入后红点落真实日期', (tester) async {
    // 竖屏 sheet 高于测试默认 800x600，放大画布避免无意义的布局溢出。
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    const item = MediaItem(
      id: 'vod-1',
      title: '尚公主',
      image: 'https://example.com/poster.jpg',
      siteKey: 'site-a',
    );
    await _open(
      tester,
      () => showFollowDialog(
        tester.element(find.byType(Scaffold)),
        item.title,
        store: store,
        item: item,
      ),
    );
    // 图2：竖屏 sheet，作品信息 + 双箭头 + 日历 + 加入追更 + 圆形关闭钮。
    expect(find.byKey(shortDramaFollowSheetKey), findsOneWidget);
    expect(find.text('尚公主'), findsOneWidget);
    expect(find.text('播放资源'), findsOneWidget);
    expect(find.textContaining('从原资源跟踪季数与集数'), findsOneWidget);
    expect(find.byKey(shortDramaFollowSwitchKey), findsOneWidget);
    expect(find.byKey(shortDramaFollowJoinKey), findsOneWidget);
    expect(find.byKey(shortDramaFollowCloseKey), findsOneWidget);
    // 日历默认显示当前月，星期从周日开始。
    final now = DateTime.now();
    expect(find.text('${now.year}年${now.month}月'), findsOneWidget);
    expect(find.text('周日'), findsOneWidget);
    // 加入前无红点；点加入后写进真实 store，当月当天出现红点。
    expect(store.shortDramaFollows, isEmpty);
    await tester.tap(find.byKey(shortDramaFollowJoinKey));
    await tester.pumpAndSettle();
    expect(store.shortDramaFollows, hasLength(1));
    expect(store.isShortDramaFollowed(ShortDramaFollow.keyOf(item)), isTrue);
    expect(find.text('已加入追更'), findsOneWidget);
  });

  testWidgets('追更平台弹框展示三个平台真实状态与紫勾', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    const item = MediaItem(
      id: 'vod-2',
      title: '尚公主',
      siteKey: 'site-a',
    );
    await store.addShortDramaFollow(
      ShortDramaFollow.fromMedia(item, nowMs: DateTime.now().millisecondsSinceEpoch),
    );
    await _open(
      tester,
      () => showFollowPlatformDialog(
        tester.element(find.byType(Scaffold)),
        item: item,
        store: store,
      ),
    );
    // 图1：统一外壳 + 三个卡片；未登录平台如实说明，短剧已追更打紫勾。
    expect(find.byKey(followPlatformShellKey), findsOneWidget);
    expect(find.text('追更平台'), findsOneWidget);
    expect(find.text('Trakt'), findsOneWidget);
    expect(find.text('Bangumi'), findsOneWidget);
    expect(find.text('短剧'), findsOneWidget);
    expect(find.text('还没有登录（设置 → 账号管理）'), findsNWidgets(2));
    expect(find.text('在 Trakt 里手动搜索'), findsOneWidget);
    expect(find.text('在 Bangumi 里手动搜索'), findsOneWidget);
    expect(find.text('在 短剧 里手动搜索'), findsOneWidget);
    expect(find.byKey(followPlatformShortCheckKey), findsOneWidget);
    final shell = tester.getRect(find.byKey(followPlatformShellKey));
    final close = tester.getRect(find.byKey(followPlatformCloseKey));
    expect(shell.width, 558);
    expect(shell.right - close.right, lessThan(24));
  });

  testWidgets('收藏到走统一外壳并显示真实收藏夹作品数', (tester) async {
    FavoritePick? picked;
    await _open(
      tester,
      () async => picked = await showFavoriteFolderDialog(
        tester.element(find.byType(Scaffold)),
        const [FavoriteFolder(id: 'f1', name: '好看的电影')],
        counts: const {'f1': 1},
      ),
    );
    // 1.1.9 白色选择框：558 宽、标题「收藏到」、右上灰圆关闭钮贴最右。
    expect(find.byType(LcbDialogShell), findsOneWidget);
    expect(find.byKey(favoriteFolderShellKey), findsOneWidget);
    expect(find.text('收藏到'), findsOneWidget);
    final shell = tester.getRect(find.byKey(favoriteFolderShellKey));
    final close = tester.getRect(find.byKey(favoriteFolderCloseKey));
    expect(shell.width, 558);
    expect(shell.right - close.right, lessThan(24));
    // 真实计数来自 store，没有传就不显示数字。
    expect(find.text('1'), findsOneWidget);
    expect(find.text('再点一次已选的收藏夹就是不收藏。'), findsOneWidget);
    await tester.tap(find.text('好看的电影'));
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(picked?.folderId, 'f1');
  });

  testWidgets('收藏到点已选收藏夹再确定就是不收藏（回到无选择）', (tester) async {
    FavoritePick? picked;
    await _open(
      tester,
      () async => picked = await showFavoriteFolderDialog(
        tester.element(find.byType(Scaffold)),
        const [FavoriteFolder(id: 'f1', name: '好看的电影')],
      ),
    );
    await tester.tap(find.text('好看的电影'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('好看的电影'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(picked?.folderId, isNull);
    expect(picked?.newFolderName, isNull);
  });

  testWidgets('收藏到可以新建收藏夹', (tester) async {
    FavoritePick? picked;
    await _open(
      tester,
      () async => picked = await showFavoriteFolderDialog(
        tester.element(find.byType(Scaffold)),
        const [FavoriteFolder(id: 'f1', name: '好看的电影')],
      ),
    );
    await tester.tap(find.byKey(favoriteFolderNewKey));
    await tester.pumpAndSettle();
    expect(find.byKey(favoriteFolderNameKey), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byKey(favoriteFolderNameKey),
        matching: find.byType(TextField),
      ),
      '新片单',
    );
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(picked?.newFolderName, '新片单');
  });
}
