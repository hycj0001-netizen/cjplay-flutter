/// 自定义页面 / 组件区域的模型。
///
/// 原版对应 `services/widgets/widget_models.dart`。页面由「组件区域」组成，
/// 一个区域 = 展示方式 + 数据来源。文案取自 `so_strings_utf16.txt`：
/// `点下方 + 新增组件区域：先选展示方式，再选数据来自哪个组件仓库、TMDB 或资源的分类。`
library;

/// 区域展示方式，slug 会写进设置，中文只用于界面。
/// 视图文案按 1.1.9「选择视图」弹框对齐；slug 保持旧值不动，存量设置照常读。
/// rail 画横版封面卡片、grid 画 2:3 竖版海报、list 是左侧海报+右侧信息，
/// hero 是页面顶部的轮播，四种都有真实渲染，不是占位。
enum SectionView {
  rail('rail', '横向卡片'),
  grid('grid', '竖向卡片'),
  list('list', '侧边信息卡'),
  hero('hero', '轮播图');

  const SectionView(this.slug, this.label);

  final String slug;
  final String label;

  static SectionView parse(String raw) =>
      SectionView.values.firstWhere(
        (view) => view.slug == raw,
        orElse: () => SectionView.rail,
      );
}

/// 卡片大小，对应 1.1.9「视图调整 → 卡片大小」的小 / 中 / 大。
/// 只存 slug，界面文案单独维护。
enum CardSize {
  small('small', '小', 0.82),
  medium('medium', '中', 1.0),
  large('large', '大', 1.18);

  const CardSize(this.slug, this.label, this.scale);

  final String slug;
  final String label;

  /// 相对基准卡片宽度的倍率，渲染层据此缩放海报。
  final double scale;

  static CardSize parse(String raw) => CardSize.values.firstWhere(
    (size) => size.slug == raw,
    orElse: () => CardSize.small,
  );
}

/// 区域数据来源。组件仓库和 TMDB 还没有真数据源时，界面照原版摆出这两个
/// 选项，但会明说「还没接」，不拿假数据冒充。
enum SectionSource {
  category('category', '资源分类'),
  widget('widget', '组件仓库'),
  tmdb('tmdb', 'TMDB');

  const SectionSource(this.slug, this.label);

  final String slug;
  final String label;

  static SectionSource parse(String raw) =>
      SectionSource.values.firstWhere(
        (source) => source.slug == raw,
        orElse: () => SectionSource.category,
      );
}

class PageSection {
  const PageSection({
    required this.id,
    this.title = '',
    this.view = SectionView.rail,
    this.source = SectionSource.category,
    this.categoryId = '',
    this.categoryName = '',
    this.widgetId = '',
    this.moduleId = '',
    this.params = const {},
    this.showSort = false,
    this.showTitle = true,
    this.showYear = true,
    this.cardSize = CardSize.small,
  });

  final String id;
  final String title;
  final SectionView view;
  final SectionSource source;

  /// 数据来源是资源分类时的 `type_id` 和界面上显示的分类名。
  final String categoryId;
  final String categoryName;

  /// 数据来源是组件仓库时的组件 id 与模块 id。
  final String widgetId;
  final String moduleId;

  /// 数据源函数的运行时参数（搜索框等填进来的值）。
  final Map<String, dynamic> params;

  /// 1.1.9「视图调整」：排序/标题/年份开关与卡片大小，真正影响渲染。
  final bool showSort;
  final bool showTitle;
  final bool showYear;
  final CardSize cardSize;

  PageSection copyWith({
    String? title,
    SectionView? view,
    SectionSource? source,
    String? categoryId,
    String? categoryName,
    String? widgetId,
    String? moduleId,
    Map<String, dynamic>? params,
    bool? showSort,
    bool? showTitle,
    bool? showYear,
    CardSize? cardSize,
  }) => PageSection(
    id: id,
    title: title ?? this.title,
    view: view ?? this.view,
    source: source ?? this.source,
    categoryId: categoryId ?? this.categoryId,
    categoryName: categoryName ?? this.categoryName,
    widgetId: widgetId ?? this.widgetId,
    moduleId: moduleId ?? this.moduleId,
    params: params ?? this.params,
    showSort: showSort ?? this.showSort,
    showTitle: showTitle ?? this.showTitle,
    showYear: showYear ?? this.showYear,
    cardSize: cardSize ?? this.cardSize,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'view': view.slug,
    'source': source.slug,
    'categoryId': categoryId,
    'categoryName': categoryName,
    'widgetId': widgetId,
    'moduleId': moduleId,
    'params': params,
    'showSort': showSort,
    'showTitle': showTitle,
    'showYear': showYear,
    'cardSize': cardSize.slug,
  };

  factory PageSection.fromJson(Map<String, dynamic> json) => PageSection(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    view: SectionView.parse(json['view'] as String? ?? ''),
    source: SectionSource.parse(json['source'] as String? ?? ''),
    categoryId: json['categoryId'] as String? ?? '',
    categoryName: json['categoryName'] as String? ?? '',
    widgetId: json['widgetId'] as String? ?? '',
    moduleId: json['moduleId'] as String? ?? '',
    params: {
      for (final entry in ((json['params'] as Map?) ?? const {}).entries)
        if (entry.key is String) '${entry.key}': entry.value,
    },
    // 旧设置没有这四个键：回退到原版默认（排序关、标题/年份开、小卡片）。
    showSort: json['showSort'] as bool? ?? false,
    showTitle: json['showTitle'] as bool? ?? true,
    showYear: json['showYear'] as bool? ?? true,
    cardSize: CardSize.parse(json['cardSize'] as String? ?? ''),
  );
}

/// 自定义页面顶部的轮播图配置。1.1.9 的页面编辑器在「轮播图」分组里给
/// 「启用轮播图」开关和「数据源」两行；数据来自组件仓库 / TMDB / 资源分类，
/// 与组件区域共用同一套取数出口，而不是另造一条假数据源。
class CarouselConfig {
  const CarouselConfig({this.enabled = false, this.section});

  final bool enabled;
  final PageSection? section;

  CarouselConfig copyWith({bool? enabled, PageSection? section}) =>
      CarouselConfig(
        enabled: enabled ?? this.enabled,
        section: section ?? this.section,
      );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    if (section != null) 'section': section!.toJson(),
  };

  factory CarouselConfig.fromJson(Object? json) {
    if (json is! Map) return const CarouselConfig();
    final raw = json['section'];
    return CarouselConfig(
      enabled: json['enabled'] as bool? ?? false,
      section: raw is Map
          ? PageSection.fromJson(Map<String, dynamic>.from(raw))
          : null,
    );
  }
}

class CustomPage {
  const CustomPage({
    required this.id,
    this.name = '',
    this.iconId = '',

    /// 从本机图片选的页面图标：IconPacks 复制后的绝对路径。内置图标包用
    /// [iconId]，本机图片用这里，二者互斥。
    this.iconPath = '',
    this.translucent = false,
    this.carousel = const CarouselConfig(),
    this.sections = const [],
  });

  final String id;
  final String name;
  final String iconId;
  final String iconPath;

  /// 原版「页面底色会变成半透明，背景图从下面透出来；…只保存在本机」。
  final bool translucent;

  /// 页面顶部的轮播图。默认关闭，关闭后首页直接展示内容分区。
  final CarouselConfig carousel;
  final List<PageSection> sections;

  CustomPage copyWith({
    String? name,
    String? iconId,
    String? iconPath,
    bool? translucent,
    CarouselConfig? carousel,
    List<PageSection>? sections,
  }) => CustomPage(
    id: id,
    name: name ?? this.name,
    iconId: iconId ?? this.iconId,
    iconPath: iconPath ?? this.iconPath,
    translucent: translucent ?? this.translucent,
    carousel: carousel ?? this.carousel,
    sections: sections ?? this.sections,
  );

  String get displayName => name.trim().isEmpty ? '未命名页面' : name.trim();

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'iconId': iconId,
    'iconPath': iconPath,
    'translucent': translucent,
    'carousel': carousel.toJson(),
    'sections': [for (final section in sections) section.toJson()],
  };

  factory CustomPage.fromJson(Map<String, dynamic> json) => CustomPage(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    iconId: json['iconId'] as String? ?? '',
    iconPath: json['iconPath'] as String? ?? '',
    translucent: json['translucent'] as bool? ?? false,
    carousel: CarouselConfig.fromJson(json['carousel']),
    sections: [
      for (final raw in (json['sections'] as List?) ?? const [])
        if (raw is Map) PageSection.fromJson(Map<String, dynamic>.from(raw)),
    ],
  );
}

String newPageId() => 'page-${DateTime.now().microsecondsSinceEpoch}';

String newSectionId() => 'section-${DateTime.now().microsecondsSinceEpoch}';

/// 一个组件仓库：脚本地址、JSON 索引或本地导入的文件，最终都落到本机脚本副本。
class WidgetRepo {
  const WidgetRepo({
    required this.id,
    required this.address,
    this.name = '',
    this.localPath = '',
    this.widgetIds = const [],
  });

  final String id;
  final String address;
  final String name;
  final String localPath;
  final List<String> widgetIds;

  String get displayName => name.trim().isEmpty ? '未命名组件仓库' : name.trim();

  Map<String, dynamic> toJson() => {
    'id': id,
    'address': address,
    'name': name,
    'localPath': localPath,
    'widgetIds': widgetIds,
  };

  factory WidgetRepo.fromJson(Map<String, dynamic> json) => WidgetRepo(
    id: json['id'] as String? ?? '',
    address: json['address'] as String? ?? '',
    name: json['name'] as String? ?? '',
    localPath: json['localPath'] as String? ?? '',
    widgetIds: [
      for (final raw in (json['widgetIds'] as List?) ?? const [])
        if (raw is String) raw,
    ],
  );
}

class WidgetModule {
  const WidgetModule({
    required this.id,
    required this.title,
    required this.functionName,
    this.type = 'media_list',
    this.params = const [],
  });

  final String id;
  final String title;
  final String functionName;
  final String type;

  /// WidgetMetadata.modules[].params，搜索表单按它生成输入框。
  final List<Map<String, dynamic>> params;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'functionName': functionName,
    'type': type,
    'params': params,
  };

  factory WidgetModule.fromJson(Map<String, dynamic> json) => WidgetModule(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    functionName: json['functionName'] as String? ?? '',
    type: json['type'] as String? ?? 'media_list',
    params: [
      for (final raw in (json['params'] as List?) ?? const [])
        if (raw is Map) Map<String, dynamic>.from(raw),
    ],
  );
}

/// 仓库里的一只组件（脚本 + 从 WidgetMetadata 读出的模块列表）。
class WidgetInfo {
  const WidgetInfo({
    required this.id,
    required this.repoId,
    required this.scriptPath,
    this.title = '',
    this.description = '',
    this.version = '',
    this.author = '',
    this.icon = '',
    this.group = '',
    this.modules = const [],
  });

  final String id;
  final String repoId;
  final String scriptPath;
  final String title;
  final String description;
  final String version;
  final String author;
  final String icon;
  final String group;
  final List<WidgetModule> modules;

  String get displayName => title.trim().isEmpty ? '未命名组件' : title.trim();

  WidgetInfo copyWith({String? group}) => WidgetInfo(
    id: id,
    repoId: repoId,
    scriptPath: scriptPath,
    title: title,
    description: description,
    version: version,
    author: author,
    icon: icon,
    group: group ?? this.group,
    modules: modules,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'repoId': repoId,
    'scriptPath': scriptPath,
    'title': title,
    'description': description,
    'version': version,
    'author': author,
    'icon': icon,
    'group': group,
    'modules': [for (final module in modules) module.toJson()],
  };

  factory WidgetInfo.fromJson(Map<String, dynamic> json) => WidgetInfo(
    id: json['id'] as String? ?? '',
    repoId: json['repoId'] as String? ?? '',
    scriptPath: json['scriptPath'] as String? ?? '',
    title: json['title'] as String? ?? '',
    description: json['description'] as String? ?? '',
    version: json['version'] as String? ?? '',
    author: json['author'] as String? ?? '',
    icon: json['icon'] as String? ?? '',
    group: json['group'] as String? ?? '',
    modules: [
      for (final raw in (json['modules'] as List?) ?? const [])
        if (raw is Map) WidgetModule.fromJson(Map<String, dynamic>.from(raw)),
    ],
  );
}

/// 组件代理。配置只保存在本机，不随备份同步（原版同一句说明）。
class WidgetProxy {
  const WidgetProxy({this.url = '', this.username = '', this.password = ''});

  final String url;
  final String username;
  final String password;

  bool get enabled => url.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
    'url': url,
    'username': username,
    'password': password,
  };

  factory WidgetProxy.fromJson(Map<String, dynamic> json) => WidgetProxy(
    url: json['url'] as String? ?? '',
    username: json['username'] as String? ?? '',
    password: json['password'] as String? ?? '',
  );
}
