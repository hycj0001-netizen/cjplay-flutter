import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/image_disk_cache.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/detail_page.dart';
import 'package:lai_cui_ba/ui/widgets/poster_art.dart';

/// 真实猫源给的是 `vod_pic` 网络地址。详情页以前用 Image.asset 画它，
/// 于是首页「继续观看」卡片有封面、点进详情却是一块灰底。
/// 海报位和模糊背景都必须走 PosterArt（网络地址交给磁盘缓存 / 网络图）。
void main() {
  setUp(() {
    ImageDiskCache.testFetcher = (_, _) async => null;
    ImageDiskCache.testDirectory = null;
    ImageDiskCache.resetForTesting();
  });
  tearDown(() {
    ImageDiskCache.testFetcher = null;
    ImageDiskCache.testDirectory = null;
    ImageDiskCache.resetForTesting();
  });

  testWidgets('详情页把网络 vod_pic 交给 PosterArt 而非本地资源', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();

    const item = MediaItem(
      id: '575857',
      title: '尚公主',
      image: 'https://img.example.com/poster.webp',
      posterSeed: 42,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          child: const DetailPage(item: item),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(PosterArt), findsNWidgets(2));
    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(
      images.where((i) => i.image is AssetImage),
      isEmpty,
      reason: '网络 URL 不能再被当作本地资源',
    );
  });

  Future<void> pumpPhoneDetail(WidgetTester tester, MediaItem item) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(store: store, child: DetailPage(item: item)),
      ),
    );
    await tester.pump();
  }

  testWidgets('手机详情页直播封面 contain 居中，影视封面仍 cover', (tester) async {
    const liveItem = MediaItem(
      id: 'cctv1',
      title: 'CCTV1',
      image: 'https://img.example.com/cctv1.png',
      posterSeed: 42,
      live: true,
    );
    await pumpPhoneDetail(tester, liveItem);

    final poster = tester.widget<PosterArt>(find.byKey(const ValueKey('detail-poster')));
    expect(poster.fit, BoxFit.contain, reason: '直播台标不能被裁切放大');
    expect(poster.alignment, Alignment.center);
  });

  testWidgets('手机详情页影视封面保持 cover，不受直播改动影响', (tester) async {
    const film = MediaItem(
      id: 'film',
      title: '尚公主',
      image: 'https://img.example.com/poster.webp',
      posterSeed: 42,
    );
    await pumpPhoneDetail(tester, film);

    final poster = tester.widget<PosterArt>(find.byKey(const ValueKey('detail-poster')));
    expect(poster.fit, BoxFit.cover);
    expect(poster.alignment, Alignment.topCenter);
  });
}
