import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/widgets/widget_models.dart';

void main() {
  test('页面与组件区域能原样往返 JSON', () {
    const page = CustomPage(
      id: 'page-1',
      name: '我的首页',
      iconId: 'cat',
      translucent: true,
      carousel: CarouselConfig(
        enabled: true,
        section: PageSection(
          id: 'c1',
          title: '轮播图',
          view: SectionView.hero,
          source: SectionSource.tmdb,
          categoryId: 'tv-top',
        ),
      ),
      sections: [
        PageSection(
          id: 's1',
          title: '热门',
          view: SectionView.grid,
          source: SectionSource.category,
          categoryId: '1',
          categoryName: '电影',
          widgetId: 'w1',
          moduleId: 'popular',
          showSort: true,
          showTitle: false,
          showYear: true,
          cardSize: CardSize.large,
        ),
        PageSection(
          id: 's2',
          title: '轮播',
          view: SectionView.hero,
          source: SectionSource.tmdb,
        ),
      ],
    );

    final restored = CustomPage.fromJson(page.toJson());
    expect(restored.id, 'page-1');
    expect(restored.name, '我的首页');
    expect(restored.translucent, isTrue);
    expect(restored.carousel.enabled, isTrue);
    expect(restored.carousel.section?.view, SectionView.hero);
    expect(restored.carousel.section?.categoryId, 'tv-top');
    expect(restored.sections.length, 2);
    expect(restored.sections.first.view, SectionView.grid);
    expect(restored.sections.first.categoryId, '1');
    expect(restored.sections.first.widgetId, 'w1');
    expect(restored.sections.first.moduleId, 'popular');
    expect(restored.sections.first.showSort, isTrue);
    expect(restored.sections.first.showTitle, isFalse);
    expect(restored.sections.first.showYear, isTrue);
    expect(restored.sections.first.cardSize, CardSize.large);
    expect(restored.sections.last.source, SectionSource.tmdb);
  });

  test('视图调整字段缺省按原版默认：排序关、标题/年份开、小卡片', () {
    final section = PageSection.fromJson({'id': 's'});
    expect(section.showSort, isFalse);
    expect(section.showTitle, isTrue);
    expect(section.showYear, isTrue);
    expect(section.cardSize, CardSize.small);
    // 坏 slug 也退回安全默认，不崩。
    final bad = PageSection.fromJson({'id': 's', 'cardSize': 'nonsense'});
    expect(bad.cardSize, CardSize.small);
  });

  test('老配置没有轮播字段时默认关闭，enabled 但没数据源也不画 Banner', () {
    final page = CustomPage.fromJson({'id': 'old', 'name': '旧页面'});
    expect(page.carousel.enabled, isFalse);
    expect(page.carousel.section, isNull);
    final half = CustomPage.fromJson({
      'id': 'half',
      'carousel': {'enabled': true},
    });
    expect(half.carousel.enabled, isTrue);
    expect(half.carousel.section, isNull);
  });

  test('空名字给未命名页面，坏 slug 退回可绘制的默认值', () {
    expect(const CustomPage(id: 'p').displayName, '未命名页面');
    final section = PageSection.fromJson({
      'id': 's',
      'view': 'nonsense',
      'source': 'nonsense',
    });
    expect(section.view, SectionView.rail);
    expect(section.source, SectionSource.category);
  });

  test('设置里的页面表也跟着 AppSettings 往返', () {
    const settings = AppSettings(
      customPages: [
        {'id': 'p', 'name': '第一页'},
      ],
      homePageId: 'p',
    );
    final restored = AppSettings.fromJson(settings.toJson());
    expect(restored.homePageId, 'p');
    expect(restored.customPages.single['name'], '第一页');
  });

  test('导航源的 msearch 条目标记为去搜索，普通影视不是', () {
    const nav = MediaItem(id: 'msearch:37154591', title: '泥面人');
    const vod = MediaItem(id: '37154591', title: '泥面人');
    expect(nav.isSearchLink, isTrue);
    expect(vod.isSearchLink, isFalse);
  });

  test('市场条目的 action 经首页缓存往返不丢', () {
    const item = MediaItem(
      id: '',
      title: '小虎斑本地更新',
      action: 'http://host/a.zip',
    );
    final restored = MediaItem.fromJson(item.toJson());
    expect(restored.action, 'http://host/a.zip');

    // copy 方法也要带上，刮削/补海报后不能把动作弄丢。
    expect(item.withSiteKey('测试').action, 'http://host/a.zip');
    expect(item.withDetail(title: '新名').action, 'http://host/a.zip');
  });
}
