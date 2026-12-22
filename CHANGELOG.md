# Changelog

All notable changes to LaiCuiBa are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); GitHub releases read
the section whose heading matches the pushed tag.

Entries are user-facing: write them in Chinese and describe what changes for
the user, without implementation details (file names, libraries, build flags,
endpoints). The English category headings are translated to Chinese when the
release body is published.

## [0.5.7] - 2026-12-21

### 调整
- 播放页的倍速选择改成竖向档位浮层：点倍速键在按钮上方弹出 0.5 倍到 2 倍共六档，当前档位高亮，点选后立即生效并收起；顶部放不下时会翻到按钮下方，左右不会超出屏幕。倍速键收进「更多」菜单时，也能在菜单里直接选档位。之前那个横向宽面板已移除。
- 在线更新按版本类型分流：正式版只检查并推送正式版更新，不会收到内测版的更新提示；内测版走单独的更新通道，在发布页的预发布区域获取新版本，内测版里的下载和复制地址也指向对应的内测版本。

### 修复
- TVBox 兼容环境没有正常启动时，之前会一直失败、首页没有数据；现在会识别出没就绪的旧环境并重新启动一次，电脑端安装更新前也会先停掉仍在运行的兼容环境和相关进程，避免旧进程占用文件或残留。
- 首页的 TVBox 分类在部分片源上只显示前两三个、其余分类不显示的问题已修复：分类改成逐个排队加载，单个分类的超时从真正开始加载时算起，加载出一个就立刻显示一个；切换片源或站点时会取消上一批未完成的加载，不会把旧站点的数据混进来。
- TVBox 首页的一次加载超出总时间预算时，已经超时的分类不再重复排队，还没轮到的分类会留到下次上滑加载，不会卡在只显示一半，也不会在还有分类没加载时误显示「已经到底了」。

## [0.5.6] - 2026-12-20

### 新增
- 播放页的按钮现在可以自己排了：在 设置 → 播放 → 播放页按钮布局 里，顶栏和底栏的按钮都能拖动排序，也能拖进「不显示」或从里面拖回来，改完立刻在播放页生效，确认「恢复默认」后还原成默认排列。底栏的按钮顺序和显隐都按这份布局来，音量键也收进了底栏布局，可以放到自己顺手的位置；截图默认收进「不显示」，想用的话拖回底栏即可。旧版本没改过布局的会自动换成新默认（截图收起来、音量排在全屏前面），改过布局的保留原样并补上音量键。

### 调整
- 线路、清晰度、音轨的切换都并进了播放页的选集抽屉，切换线路后抽屉保持打开并展开轨道区，不用再重新点开；只剩一条线路但有多个清晰度或音轨时，选集入口仍会保留。独立的轨道面板和画面面板里的全屏、小窗、投屏入口已去掉，避免和底栏重复。
- 倍速滑杆改成在 0.5 倍、0.75 倍、1 倍、1.25 倍、1.5 倍、2 倍这些固定档位间停靠，拖动时逐档生效、松手才收起面板；之前存下的其他倍速会归到最近的一档，倍速提示里不再出现多余的小数。
- 播放页底栏的间距统一了，按钮太多时放不下的会整个收进末尾的「更多」菜单，不再被横向裁掉半截；音量键改成和其他按钮一样大的图标键，点一下在按钮上方弹出竖向音量条，上下拖动调节，再点图标或点别处收起。
- 选集抽屉、跳过片头面板和首页的悬浮按钮换上了液态玻璃效果；开启液态玻璃后，悬浮按钮背后的画面也会模糊，关闭时保持原来的样子。
- 首页分类和搜索页的源入口悬浮按钮改成描边的圆角方形，展开时边框加粗。
- 搜索栏在手机等窄屏上更紧凑：输入框、图标和「严格」筛选按钮缩小一档，间距更匀；电脑端保持横向排布，输入框略矮。清除按钮和取消按钮的实际可点范围扩大，更容易按中。
- 时长输入改用专门的数字输入框：只能填数字，带清除按钮和 30、60、90、120、180、240 秒快捷选项，最长 900 秒。
- 画面面板里重复的窗口操作和亮度说明、信息面板里的说明文字已去掉；投屏过程中再点一次底栏的投屏键即可退出投屏。

### 修复
- 设置 → 播放 里的全局跳过片头片尾开关和片头、片尾时长设置之前没有入口，已恢复；关掉开关时两个时长变灰不可调，单部剧集的单独设置保持原有作用。原来那行无法挑选具体剧集的批量清除入口已去掉。
- 把播放页按钮样式设为文字或图标时，顶栏按钮和底栏的画中画、全屏键之前不会跟着变，现在整个播放页的按钮统一用同一种样式。
- 电脑端窗口失去焦点再切回来后，输入法有时打不出字或候选框不出现，已修正。
- 手机端详情页、分类页和搜索页的页头背景与分隔线没有撑满整条栏，分隔线会紧贴标题或上方留缝，已修正。
- 窄窗口下详情页的选集筛选栏会横向溢出、按钮被挤掉，现在会自动换行。
- 手机端首页的分类悬浮按钮之前不见了，已恢复显示。

## [0.5.5] - 2026-12-19

### 修复
- 关闭或重启应用后再打开 TVBox 兼容环境时，有时会因为上一次的模拟器没有完全退出而启动失败、页面没有数据。现在会复用仍在运行的模拟器，并在启动前先重置宿主。
- 部分片源里标成目录的卡片点进去只显示空壳，现在会直接打开它的下级片单；详情里没有剧集时，会再按同一个编号尝试一次分类列表。
- 片源作者更换爬虫包地址、改成相对地址或只修改爬虫类名后，应用有时仍继续使用旧爬虫，要重启兼容环境才恢复。现在每次调用前都按订阅里的最新地址解析，地址无效时回退到导入时保存的地址，爬虫类名变化也会刷新已加载的实例。
- 兼容环境的爬虫包缓存规则已统一：声明了校验值的按内容校验、不按时间过期，没有校验值的按 24 小时有效期复用；文件损坏、过期或修改时间异常时会重新下载。下载增加了超时与失败清理，失败不会留下坏文件；同时下载同一文件会合并为一次，新文件就绪后清理旧缓存，正在写入的文件不会被误删。

## [0.5.4] - 2026-12-15

### 新增
- 播放时新增上下滑动换集和双指滑动换集两种手势，可在 设置 → 播放 里开关。双指换集需要先开启上下滑动换集，关闭上下滑动换集时会一起关闭并禁用；下次重新开启时按上次手动设置恢复。
- 设置搜索的结果现在会直接打开对应子页并把匹配的那一项滚到眼前，停稳后会闪一下标出位置。

### 变更
- 统一了界面里的圆角与字号。之前同一类卡片在不同页面会差一两像素，看着像没对齐，其实是逐页对着截图手调留下的；现在按类别归到同一档，同类控件看起来一致了。
- 圆形和胶囊按钮的圆度改为跟着按钮高度走，以后调整按钮尺寸也不会出现「不够圆」的方角。
- 设置页、设置子页和各类弹窗按原版重新对齐：弹窗标题、关闭按钮和内容边距保持一致；按键设置、滑块类设置以及播放日志、字幕选择等弹窗换成同一套外观，最大缓冲大小、最大缓冲时长、长按倍速和预载时长上限改用同一种简洁滑杆。
- 资源页筛选、收藏搜索和设置搜索的输入框统一成同一款样式，图标、清除按钮和间距一致。
- 手机端首页顶栏的源和平台入口直接显示当前名称，太长时会省略；分类入口收起，把位置留给当前源和平台，分类仍可从资源页进入。

### 修复
- 首页加载片单失败时，如果有最近观看就只展示最近观看，不再整页弹出错误块；没有最近观看时按原版保持空白。只有设备缺少猫源运行环境或架构不支持这类软件自身的问题，才显示错误卡片和对应的安装指引。
- 重新排版了错误卡片：位置略微靠上，窄屏下说明文字不会再被挤成单个字换行，架构不支持的说明也改得更简短清楚。
- 错误提示、日历上的标记点、状态图标这类颜色在暗色模式下不变色的问题已修正，现在会跟着主题走。

## [0.5.3] - 2026-12-14

### 新增
- 一集播完会自动接着放下一集，不用再回选集页点一次；设置 → 播放 里有开关，默认开着。电影和最后一集放完停在最后一帧，不会自己跳走。
- 猫源包可以直接从文件夹或 ZIP 导入：一个包里带的多个猫源会分成多张卡片，各自的站点一起进来，不用再逐个挑 js 文件；包里用到的辅助文件不会再被当成单独的源。

### 修复
- 升级之后兼容环境有时候起不来：上一次的联网占用还没释放，连接片源的转发建不起来。现在会先自己清掉旧连接再试一次，真的被别的程序占着才会停下来，并说明该怎么做。
- 猫源包放在名字带中文的目录里时，以前会报「没有端口回传」起不来，已修正。
- 订阅地址指向 GitHub 的猫源以前会一直连不上，现在会先走镜像、最后才回原地址；站名里带 emoji 之类的特殊写法也不会再让整份站点列表消失。

## [0.5.2] - 2026-12-14

### 新增
- 电脑端可以通过「TVBox 兼容环境」插件运行需要 jar 的 TVBox 源：在设置里从文件安装环境插件，装好后启动模拟器、投屏窗口和源配置都在同一页，不用再单独准备安卓设备。这类源以前只有安卓端能跑。

### 修复
- 在电脑上选到需要 jar 的源时，如果兼容环境还没装好，提示会说清「这一版没有 jar 运行时、它由 Windows 端的兼容环境插件提供」，而不是报一句像是安装坏了的「没有可用的运行时」。
- 兼容环境装了但没启动时，报错里现在会带上要连的端口和「设置 → TVBox 兼容环境」这条路径，不再只丢一句连不上。
- 在模拟器上运行时，海报缓存、背景图和字体都存不下来，已修正数据目录的定位。

## [0.5.1] - 2026-12-13

### 新增
- 安卓端的第三方环境插件页补齐了磁力、Node 运行时和 PHP 三个入口；Node 运行时可以下载安装、看到进度、中途取消，也能从本地文件安装或卸载。

### 调整
- 首页和资源页的空状态统一了文案、图标和字号，没有添加任何源时居中提示，不再同时摆一个添加入口；加载中的圆圈移到页面正中并放大。
- 从设置进入影视订阅的配置入口时，不再先弹一层中间页，直接打开选择器；手机上这一行隐藏，避免和手机本身的添加方式重复。
- 原有的 Node 运行时入口从设置首页挪到第三方环境插件页，和磁力、PHP 放在一起。

### 修复
- 网盘类站点如果配置里把参数写成了一组键值而不是一行文字，会被读坏导致整条源加载失败；现在能正确识别并正常连上。
- 首页不再把「加载失败」说成「这里空空如也」，失败时直接给出原因，站点确实没有内容时才显示空状态。
- 安卓手机弹出键盘时，「编辑资源」弹框内容溢出、保存和导出按钮被挤出界面，已修复。
- 部分安卓设备把 64 位运行时装成了不匹配的版本，装完一打开就报错；现在会按设备实际支持的版本安装，不支持时直接说明原因。
- 竖屏播放时，底部控制条被系统导航栏挡住、按钮点不到；现在整条控制条与它上方的字幕、倍速等按钮一起避开导航栏，横屏和电脑上不受影响。

## [0.5.0] - 2026-12-11

### 新增
- 从本地文件添加的影视脚本会自动在应用里留一份副本，之后删掉电脑或手机上的原文件也不会让这个源失效；检测、搜索和详情页显示的站点数量也和实际一致了。
- 播放时如果某条线路没有给出地址，会自动接着试下一条，不用手动一条条点，所有线路都不通时才会给出一句提示。

### 调整
- 影视角标和封面会缓存到本机，反复进出不再每次都重新下载，列表加载更快也更稳。
- 首页推荐的第一排和轮播对齐了原版的排布，较长的标题会省略中间，把「查看全部」留在屏幕里。
- 从订阅拆分出来的直播频道按来源分组显示，重新检测后仍留在同一组，删除来源时会一起清掉。
- 播放时的加载圈改到画面正中显示，不再挤掉窄屏上的字幕按钮。

### 修复
- 修复正式安装的安卓版里所有脚本源都提示「没有应答」、完全用不了的问题；之前只在开发版里正常，现在正式版也能正常加载。
- 修复首页轮播在片源数量变少时偶尔报错、页面空白的问题。

## [0.4.9] - 2026-12-11

### 新增
- 添加影视订阅时，订阅里自带的直播频道会自动拆成一个个独立的直播源，和影视资源并列显示。
- 同一个频道的多个播放地址不再重复出现，会合并成一张卡片并标出共有几条线路；卡片显示频道台标，点一下直接开始播放。
- 详情页获取剧集时会显示加载进度，平台没有回应时可以点「重试」，确实没有剧集的会如实说明，不再一片空白。

### 调整
- 应用不再内置任何片源，首次打开是干净的空状态，资源都由自己添加；升级不会动你自己加过的源。
- 首页会记住上次成功加载的内容，下次打开直接显示，不用每次都从空白等起。
- 详情页看过的内容会保留一段时间，重复进入同一部作品明显更快。
- 电影的版本名不再被错当成「第几集」；连续剧和直播的选集按钮保持整齐，名字太长时省略中间、首尾仍看得清。
- 播放失败时不再把一串地址和参数直接摆出来，改成一句看得懂的提示；直播和影视分开提示，分别说明是线路失效还是这一集打不开。

### 修复
- 修复部分资源演员名和分类显示成一串网页符号的问题，现在能正确拆成一个个演员和分类。
- 修复选集挤成一片「第几集」或直接显示文件名的问题，现在显示清楚的集号，完整名字可以长按查看。
- 修复手机竖屏详情页标题贴边、按钮文字被撑破、首屏留白过大的问题；单片电影明确显示「正片」，切到原集名能看到真实文件名。
- 修复选直播源后顶部一直提示「这个平台没有答上来」的问题：直播源不再显示用不上的分类筛选，频道改由分组浏览。
- 修复播放页底部按钮在时长加载后来回挪动的问题，去掉了用不上的弹幕开关。

## [0.4.8] - 2026-12-10

### 新增
- 详情页标题旁边现在会显示豆瓣评分，有评分的作品才显示，没有评分时保持原来的样子。

### 修复
- 修复手机竖屏播放时控制条右侧「选集」按钮被挤到屏幕外、只剩一小截的问题：竖屏下不再显示音量滑杆，音量可以用侧边手势或手机音量键调，选集按钮完整可见。
- 修复部分安卓设备安装后一直提示「找不到猫源运行环境」的问题：现在会如实显示启动失败的原因，不再让你反复下载已经装好的运行组件；同时修复本地服务访问被系统拦住导致猫源起不来的问题。
- 修复手机端详情页标题太长时把 TMDB 按钮挤出屏幕的问题，长标题会自动收窄，按钮始终留在屏幕内。

## [0.4.7] - 2026-12-09

### 新增
- 设置「关于」里的「联系我们」现在可以点了：轻点打开 QQ 群加群页面，长按复制群号。群号是 1135140690，加群页面打不开时会自动复制群号并提示，不会没反应。

### 调整
- 按钮、开关、选中项以及资源页「当前使用 N 个平台」的提示，现在都会跟着你选的强调色一起变，换主题色时整页保持一致。
- 鼠标移到能点的按钮、选项、列表行上时会出现手型光标，哪些地方可以点一目了然。
- 收藏页开启搜索后，搜索框和分组栏之间保持和关闭搜索时一样的间距，不会挤在一起。
- 详情页选集工具栏的「原集名」和「正序」现在直接切换文字（变成「整理后」和「倒序」），倒序时分页数也从 1-20 变成 40-21；工具栏文字加粗，选集高亮和演员头像图标的颜色更清晰。

### 修复
- 修复深色模式下弹框、更新提示、底部消息和鼠标悬浮区域仍是浅色的问题，现在暗色下文字和底色都能看清。
- 修复关闭播放页时偶尔弹出报错提示的问题。

## [0.4.6] - 2026-12-09

### 新增
- 搜索框空着时会列出最近搜过的词：点一下就能重新搜索，长按可以删掉单条，点「清空」一次清掉全部。
- 设置里的强调色现在会真的改变整个应用的按钮、开关和选中颜色，不止记住选择。
- 设置里的外观模式可以真正切换浅色、深色或跟随系统；深色下整页文字、卡片和图标都会换成适合暗光的一组颜色。
- 设置里的电视模式可以自己决定要不要显示方向键选中时的紫色框：跟随设备判断、始终显示或始终不显示。
- 设置里的自定义背景可以真的给主界面和侧边栏各自挑一张图片，随时更换或清除，还能分别调遮挡深浅和侧边栏的模糊程度；图片只存在本机，不会进备份。
- 设置里的「我的界面」可以拖动页签调整历史、收藏、追剧的先后，设置好会记住。
- 设置里的导航栏可以拖动调整媒体、我的、资源、设置的顺序，关掉开关的入口不再出现在侧栏和底栏里；设置入口固定在导航栏里，关不掉。

### 调整
- 收藏页的空分组现在也显示分组和筛选栏，每个分组的数量按全部收藏统计；收藏卡片的更多菜单改成统一的白色弹框，可以直接移动到别的分组或取消收藏。
- 首页布局弹框补齐浅灰分组和行间分隔线，和其余弹框的样式一致。
- 搜索页标题、设置分组标题和各弹框选项的字号、粗细按最新版收紧，追剧页左边距与历史、收藏两页对齐；搜索页切到列表视图和收藏页搜索时的紫色高亮也更明确。

### 修复
- 搜索页顶部的切换按钮只负责宫格与列表切换，不再误开资源选择弹窗，选资源仍由右下角圆形按钮负责。

## [0.4.5] - 2026-12-07

### 新增
- 应用现在可以在里面直接更新：检测到新版本后点「下载更新」，电脑端会自动下载、关闭旧版并重启完成更新，安卓端会自动下载并调起系统安装器，不用再去网站找安装包。
- 电脑端更新时，旧版退出到新版启动之间会显示一个「正在更新」的提示小窗，不会再出现一段没有任何反应的空白时间。
- 安卓端安装更新如果需要「允许安装未知来源应用」的权限，会自动打开系统设置页；授权后回到应用点「继续安装」就能接着装，不用重新下载。

### 调整
- 更新下载会自动挑选可用的线路并核对文件完整性；本地已经有校验过的安装包时会直接复用，不再每次都从头下载一遍。
- 更新弹框的提示文字按电脑和手机分别说明更新方式，底部留白也做了收紧，看起来更匀称。

## [0.4.4] - 2026-12-07

### 新增
- 内容较长的页面现在可以按 PageUp / PageDown 一次翻一屏，不用鼠标滚轮；搜索框等输入框里按翻页键仍是输入框自己的行为。
- 电脑端内容超出窗口时，滚动或把鼠标移到右侧边缘会出现一条较宽、浅色的滚动条，停手后自动隐去，也可以拖动定位；手机端仍不显示滚动条。

### 修复
- 修复搜索结果页平台列表里出现「某平台 0」的问题：没有搜到结果的平台不再显示，列表里只留下真正有内容的平台。
- 修复手机或电视接外接键盘按老板键时的异常：现在只暂停播放，不会再去调用电脑上才有的窗口操作。
- 首页打开站点分类后，如果平台没有回应，提示改成和首页其他提示一致的浅灰卡片，并可以直接点「重试」；平台没有分类时不再给无效的重试按钮。
- 修复搜索时误报「缺少猫源运行时」的问题：当前选中的是 IPTV 直播源时，会明确告诉你直播频道不支持按片名搜索、请切换到影视资源；只有确实缺少运行组件或资源没有可搜索的平台时，才给出对应提示。右下角「搜索哪些资源」里也不再列出直播频道；如果只加了直播源，会提示先添加影视资源。
- 修复进入搜索页再返回后快捷键失效的问题：现在按 Ctrl + K 仍能再次打开搜索，按 PageUp / PageDown 也能继续翻页。

### 调整
- 播放页双击画面现在全平台一致：小窗播放时双击还原，普通播放时双击切换全屏；此前手机上双击画面没有反应。音量仍然可以用画面滚动、底栏滑杆、方向键或手机上下滑动来调。
- 电视遥控器的确认键现在可以播放/暂停；播放页按 Esc 会先收起当前面板，再按一次退出播放。

## [0.4.3] - 2026-12-06

### 新增
- 详情页标题旁新增 TMDB 按钮，点开「手动刮削」可以按片名真实搜索影视资料，选好后海报、简介和年份会用到这部作品上，分集和播放线路保持不变；不想用时可以一键清除关联，恢复原来的资料。

### 修复
- 修复搜索结果页顶部平台列表默认折成两行的问题：现在始终只显示一行，根据窗口宽度自动决定放得下几个平台，其余收进「还有 N 个站点」，点右侧箭头再展开全部。
- 修复电脑播放窗口没最大化时拖不动的问题：现在按住画面或顶部标题就能移动窗口，不会再用拖动去误调快进、音量或亮度。手机上原来的滑动调音量/亮度、长按快进照旧。
- 修复看完一集返回详情页后，「继续」还停在旧集数的问题：现在直接显示刚看过的那一集，不用先回首页重新进入。从海报、搜索结果进详情页也会自动接着上次看的地方。

### 调整
- 手机端设置只保留手机上用得上的项目：侧边栏背景、电脑快捷键、系统代理、原生窗口直出等桌面专属项不再显示；平台列表布局在手机上固定为顶部横排。

## [0.4.2] - 2026-12-05

### 修复
- 修复在搜索框按回车会跳回首页、导致搜索没法正常使用的问题；现在回车只提交搜索。
- 修复搜索页顶部的田字按钮又打开「搜索哪些资源」的问题；它现在只在海报宫格和列表之间切换，选资源仍由右下角圆形按钮负责。

### 调整
- 平台筛选按窗口宽度自动换行：电脑上一行能放几个就放几个，手机上自动折成多行，不再横向滚动只露出一两个。

## [0.4.1] - 2026-12-05

### 新增
- 详情页的追更入口补齐：可以打开追更日历看本季更新，也能在播放资源旁切换追更平台；日历里的红点和登录状态都来自本机真实记录。
- 备份导出可以自己选择保存位置，完成后会显示完整文件路径，不用再去默认目录里找。

### 调整
- 全站弹框统一成同一套白色圆角样式：标题、右上角关闭位置、选项行、输入框和底部按钮都按最新版对齐，覆盖添加与编辑资源、收藏、评论、追更登录、字幕网站、翻译设置、组件仓库、备份、投屏和版本更新等入口。
- 所有主要按钮统一成同样的紫色整条按钮，高度、圆角和文字粗细一致；输入行统一为浅灰底圆角，带清除按钮时位置也一致。
- 编辑资源的「源图标」和新建页面的「页面图标」现在共用同一个选择器，图标包、从相册选择、从文件选择三条路径表现一致。
- 添加资源打开的各个表单（服务器、影视源、直播频道、批量导入分组）输入框高度、按钮样式和说明文字位置都按最新版统一。
- 资源菜单和分组菜单里重复的入口收起：换图标、分组、重命名分组和删除分组统一留在编辑资源里。
- 首页分类筛选改成横幅下方的内联筛选行，选中分类后直接在首页展开片单，不再跳到独立页面。
- 资源多选后的操作栏固定在窗口底部，列表长短变化时位置不变。
- 界面里统一用「平台」指代资源站点，不再混用「站点」。
- 收藏夹可以拖动排序，并显示每个夹子里真实的收藏数量。
- 资源删除确认改成统一的问句弹框，单个删除和批量删除都只移除本机配置，不影响服务器上的内容。
- 导出资源改成标准选择弹框，可保存资源包或复制地址。

### 修复
- 修复版本更新说明很长时从弹框底部溢出、出现彩色条纹的问题。
- 修复部分弹框右上角关闭钮位置不统一，以及工具栏按钮把关闭钮挤到中间的问题。
- 修复首页有分类但没有片单时显示多余提示块的问题，现在按最新版保持安静的空态。

## [0.4.0] - 2026-12-04

### 新增
- 界面语言现在可以切换，外观里的「语言」直接提供原版七种界面文字；资料语言单独放到账号管理，只影响片名、简介和分集名的语言。
- 短剧追更不用登录也能用：记录原资源里的剧集进度，启动时检查一次更新，有变化会亮红点并提示新季或新增集数；进入追剧页后自动标记已读。
- 短剧播放到接近结尾时会自动预载下一集，预载失败会按原版提示自动重试，不是短剧或文件过大时也会明确说明。
- 每次播放都会在本机留下一份日志，最多保留二十份；日志里的播放地址只留站点主干，不会保存访问密钥，设置里可以逐份导出或一次打包导出。
- 短剧追更现在会随备份一起保存和恢复，换设备或还原数据后不会丢掉追更记录；旧备份里没有这项数据时会保留现有的追更。
- 片名和集名可以自动整理：去掉遮挡符号和画质标记，认出「第一季第十二集」「第12集」这类写法；没有集数时按列表顺序编号，也能选用自己填写的智能整理服务。
- 可以用自己导入的字体，并在字体页实时预览字号；导入前会检查文件格式和大小，字体只在当前设备使用。
- 播放异常退出后，这部片子下次会自动改用兼容解码；可以在设置里查看和清除这些记录，重新尝试原来的解码方式。
- 组件仓库支持导入加密组件链接或本地文件，能解开的会自动加入仓库，失败时保留原来的提示且不留下半截数据。

### 调整
- 设置里的绝大多数页面按最新版重排：外观、字体、首页与导航、组件、搜索与输入、播放、弹幕来源、内核设置、账号管理、推送识别、第三方插件、数据与存储、徽章包和用户协议都已对齐，选项弹框也统一成同一套白色圆角样式。
- 详情页选集移除「切换为剧照卡片」入口，保持原版的文字卡片，不再因为配置了资料服务就改成图片卡片。
- 左侧菜单把「历史」「收藏」合并成「我的」，页头用历史、收藏、追剧三个标签切换；历史网格卡片改成固定窄卡，新建收藏夹也换成统一弹框。
- 播放设置按三组重排，广告过滤、解码方式、按钮样式、长按倍速、字幕优先级和预载时长都写进真实设置；去掉了两个没有实现的占位入口和重复的弹幕开关。
- 搜索与输入的三项改成原版单选弹框；聚合搜索按 Emby 和 TVBox 两类分别扩展站点，旧设置会自动迁移，不会改变已装资源。
- 外观页的模式、强调色和电视模式改成弹框；新增轮椅加载动画和自适应颜色两个真实开关，字号改成带实时预览的滑杆。
- 组件页改成三组结构，新建页面进入独立子页，图标和视图配置按原版分步选择；视图调整里的排序、标题、年份和卡片大小都会真正生效。
- 数据与存储的备份与恢复可以按分类和条目勾选，备份大小按真实内容统计；备份、下载和图标包都进入独立子页，危险操作统一用确认弹框。
- 账号管理改成两组八项，TMDB、服务代理、字幕网站走子页，其余账号走弹框；登录凭据只保存在本机，不会随备份导出。
- 推送识别改成链接输入页，可以读取剪贴板并用系统浏览器打开链接；解析来源和自动识别的选择只保存在本机，不会声称在后台监听。
- 关于页移除了两个没有实际服务的通知入口，用户协议补成完整页面，最后更新时间标为 2026 年 12 月 4 日。
- 4K、HDR、杜比等规格徽章改成原版图片样式，加载不到图片时回退成原来的文字徽章；内置徽章子页也同步显示，关闭的徽章不再出现在效果预览里。
- 内置图标包现在直接显示在「源图标包」首位，写明名称和图标数量，不会被误认为空列表。
- 安装文件不再打包只用于离线对照的示例海报，安装体积更小，界面只显示真实数据。

### 修复
- 修复视频画面跑到一个独立窗口里播放、不在应用画面内显示的问题。
- 修复「上次异常退出已改用兼容硬解」的提示每次进播放页都重复出现的问题，现在只在刚恢复那一次提示。
- 修复切换界面语言时会短暂闪一下中文的问题，现在整页一次性换成新语言。
- 修复开启插播广告过滤后，源站临时响应异常会导致这一集打不开的问题，现在会退回原始地址继续播放。
- 播放失败开关的文案改成「自动换线路」，不再承诺尚未实现的「自动到其它平台找同一部」。
- 修复播放缓冲时长设置没有真正写进播放器，导致换源后这一集打不开的问题。
- 修复进入播放页时偶尔一进来就报错、画面还没开始加载的问题。
- 修复进入任意设置子页后点侧栏「设置」只换标题、内容仍停在子页的问题。
- 修复外观语言弹框选项组两端出现灰色三角和圆角阴影的问题。
- 修复关闭插播广告过滤后仍然继续过滤、把原始地址交给播放器的问题。
- 修复自定义页面点「下一步」时可能红屏的问题，以及视图占位图不区分横版和竖版的问题。

## [0.3.0] - 2026-12-03

### 新增
- 新增追更：登录 Trakt 或 Bangumi 账号后，可以在追剧日历里看到关注作品的更新，也能把作品加入或移出追看列表；账号凭据只保存在本机，不会随备份导出。
- 编辑资源时新增「导出 / 分享这个源」，可以把资源保存成资源包发给别人，对方导入后就能直接添加；我们使用自己的格式，同时兼容原来的资源包文件。
- 本地脚本源出错时可以用 AI 修复：AI 会自己定位问题并给出修改，确认后才应用，应用前会自动备份，随时可以恢复。
- 播放页顶栏新增「AI 播放诊断」，会结合当前播放状态和遇到的问题给出结论与能马上尝试的建议；播放地址里的密钥不会发给 AI。
- 自定义页面可以开启顶部轮播图，数据源可选组件仓库、资源分类或影视片单；没有真实数据时不会显示假内容。
- 详情页选集可以切换成剧照卡片，只有取到真实剧照时才会启用，否则保留文字卡片并说明原因。
- 恢复内置组件库，设置里的组件仓库可以直接添加豆瓣、TMDB、Bangumi、蜜柑计划等内置组件，不需要再自己找组件脚本。

### 调整
- 影视简介里的加粗、代码和链接现在会按格式显示，不再是一整段纯文本。

### 修复
- 修复部分片源开头夹带跨目录广告、导致正片被误当成广告一起跳过的问题。

## [0.2.2] - 2026-12-03

### 新增
- 添加 uzVideo 等插件清单时会自动挑出其中能用的影视接口和直播列表，分别建成资源；不兼容的插件会跳过并提示数量。
- 支持添加 Base58 编码的订阅配置；解析出的站点会按 CMS 接口单独归类，首页、筛选、搜索、详情和播放都能正常使用。
- 支持直接添加 M3U / TXT 直播列表，频道会显示在首页并可以直接播放。
- 支持添加更多格式的资源清单：清单里的站点会显示在资源列表里，首页、筛选、搜索、详情和播放都能正常使用。
- 编辑资源时可以逐个检测站点，也可以一次检测全部；失效的站点会自动关闭，不用等到用的时候才发现。
- 首页直播分组标题右侧新增「查看全部」，点开可以看到该分组的全部频道，不用再来回左右滑动找频道。

### 调整
- 猫源在资源列表里单独归类；类型标签统一显示为英文（CatVod、IPTV、TVBox 等），不再中英文混排。

### 修复
- 修复直播频道点击后提示「找不到文件」、无法播放的问题。
- 直播播放时不再显示会飞快走完又归零的进度条，时间位置改为显示「直播中」。
- 修复部分订阅源添加后站点列表串成其他源、导致检测一直失败的问题；现在检测会以订阅里的真实站点为准。
- 修复部分影视接口添加后分类能显示、但点进去没有影片的问题。
- 换资源地址后不再残留旧地址解析出的站点；重新检测以线路当前内容为准，不会因为旧站点失效而一直提示下载失败。

## [0.2.1] - 2026-12-02

### 调整
- 关于页的「历史通知」「联系我们」和「用户协议」不再打开空页面，说明直接显示在标题下；未接入的功能不再在右侧重复标注。
- 「版本更新」入口移到底部版本号上，点击版本号即可检查新版本。
- 检测资源时的进度提示统一改为「正在检测站点，请稍候…」。

### 修复
- 修复重新添加订阅源后一直停留在「待联网拉取」、点检测也无法拉取站点的问题；现在检测会自动联网读取站点列表。
- 修复资源「重新检测」提示里仍显示「首页 N 部」的问题，现在和资源卡片一样显示可用站点数。

## [0.2.0] - 2026-11-30

### 新增
- 新增检查更新：启动时可自动检查新版本，也能在设置里手动检查；可以选择不再提示当前版本。
- 更新提示会按当前设备提供对应的安装包，并保留复制官方下载地址的入口。

### 调整
- 更新说明改为按标题、列表和重点样式展示，长内容可以在弹窗内滚动阅读。
- 更新弹窗在电脑和手机上分别排版：电脑端按钮靠左、关闭靠右；手机端下载与复制按钮排在同一行，关闭按钮单独放在下面。
- 更新弹窗宽度与浏览内容的弹窗保持一致。
- 安装包文件名带上版本号，下载后能直接分辨是哪个版本。
- 下载线路统一整理，遇到不可用时会自动改用其他线路。

### 修复
- 修复启动时弹出更新提示可能导致应用闪退的问题。
- 修复电脑上点击下载更新却拿到安卓安装包的问题。
- 修复手机上更新弹窗按钮挤在一起、说明过长时把按钮挤出屏幕的问题。

## [0.1.9] - 2026-11-30

### Added
- 猫源配置网页现在按 BieCuiLe 1.0.6 的流程在系统浏览器打开：设置 → 猫源配置与网盘登录 → 猫源配置网页 弹出选源框，选中后打开该源运行时的 `/website` 面板。Windows 走系统 shell 以绕开 url_launcher 的 Pigeon channel 错误，macOS/Linux 用 open/xdg-open，移动端仍用外部浏览器。播放失败页复用同一入口，只在当前源能启动猫源时出现。

### Changed
- Phone layouts were tightened across detail and player pages. Detail meta tags now keep a row gap, episode filters stay content-sized pills, page ranges split the card width, and episodes pin four per row. The player long title ellipsises instead of pushing the top actions off-screen, the bottom control bar keeps a gutter between next-episode and volume, and portrait hides desktop-only actions (kernel, decoder, intro/outro, comments, prev/cast/aspect/picture/info). Desktop layout is unchanged.
- 首页缺少 Node.js 运行环境时不再显示原始 PlatformException，改成友好提示和直达「设置 → 猫源配置与网盘登录」的安装入口。
- Release APKs now use a fixed shared keystore instead of the per-machine debug key, so CI and local builds upgrade each other cleanly. An optional `android/key.properties` (gitignored) supplies the store; CI restores it from Secrets and fails early when missing. Debug Android builds include x86_64 so the UI can be run on MuMu; release single-ABI builds are unchanged.

### Fixed
- Switching pages no longer leaves two highlights: the shell moves the real focus node with the selection. The TV focus ring is no longer painted on desktop, where it read as a stray box; keyboard focus and activation still work.
- 播放失败态不再画从标题文本识别出来的规格徽章：没有真正打开画面时，错误页上不会再挂一枚假的 HDR 标。卡片与详情页的徽章不受影响。

## [0.1.8] - 2026-11-29

### Added
- The settings magnifier now opens 搜索设置 instead of the global movie search.
  It expands inside the settings content area with the sidebar/bottom nav fixed,
  shows a live result count, and each result displays a
  `设置·子页·分组` breadcrumb that jumps straight to the owning sub-page. The
  index is generated from the very rows the settings page renders, so it cannot
  drift from the UI.

### Fixed
- History batch selection is now reachable on touch screens: long-pressing a row
  enters selection with that row pre-picked (same semantics as the desktop
  right-click), and a header multi-select action enters with an empty selection.
  Desktop right-click behaviour is unchanged.
- The favourites grid's poster more button is always visible on phone layouts,
  so 取消收藏 can be reached without hover. Desktop keeps the original
  hover-only behaviour, and other poster call sites are unaffected.

## [0.1.7] - 2026-11-29

### Changed
- Header action icons on the resources, favourites, history and settings pages
  now use the same filled 32px rounded tile as the home page, with matching
  spacing. Active resource filters tint the glyph instead of the tile. The
  history page's text-only clear action became a labelled delete icon; the
  confirmation flow is unchanged.
- The permanent movie-search entry is now limited to the home page. Resources
  and favourites keep their local search, and Ctrl+K still opens search from
  any page; only the repeated box/icon on the other roots was removed.

### Fixed
- Phone-width layouts no longer inherit desktop gutters and card sizes. Root
  pages use compact padding, the hero banner and detail header reflow instead
  of overflowing, the header's source/site/category shortcuts stay reachable,
  the site picker matches the browse dialog width, and history rows now match
  the resource cards' width. The status bar no longer covers the title, and
  fullscreen playback locks landscape on Android.

## [0.1.6] - 2026-11-29

> Re-release: this section replaces the one published with the first 0.1.6
> (build 7) APK, which could not run at all. Build 8 is the working definition
> of this version.

### Added
- Android Python sources run in-process through Chaquopy: a JNI bridge maps the
  same one-line JSON protocol the desktop host uses onto `SourceHost`, with the
  runner/spider/proxy sources bundled and their pip dependencies pinned to the
  versions the original APK ships. No subprocess, no bundled CPython.
- Android catvod sources run through an in-process Node runtime, mirroring the
  original APK's `libnodeshim.so`: the user installs a matching 18.20.4
  `libnode.so`, Kotlin verifies its SHA256 per ABI and a small JNI shim calls
  `node::Start`. `cat_host.js` serves the same `/ping /load /unload` control
  protocol as the desktop host. Single-file TVBox `.js` sites remain unavailable
  on Android and say so rather than faking support.
- One-click Node runtime install: the Node.js settings row downloads the official
  v18.20.4 release zip through `gh-proxy.org` / `ghfast.top` proxies with a direct
  GitHub fallback, streams it to disk and hands it to the existing native SHA256
  verifier. A verify failure is surfaced as-is and never retried on another proxy.
  Manual `.so` / zip selection stays as a fallback.
- Remote (TV / D-pad) navigation now covers the whole shell: arrow keys move
  focus across the sidebar, header buttons and content cards, dialogs take and
  restore focus, and the system Back key routes through in-app overlays instead
  of quitting the app.

### Changed
- Phone-width viewports switch from the desktop sidebar to a bottom navigation
  bar, and the status-bar inset is reserved so it no longer covers the header.
  The `hideStatusBar` preference now drives `SystemChrome` on Android.
- Android releases now ship two APKs matching the original's x64 / x32 builds:
  `arm64-v8a` and `armeabi-v7a`. Both ABIs are covered by Chaquopy's Python 3.11,
  media_kit's libmpv and the JNI node shim.
- CI's Android job installs CPython 3.11 by minor version (not an exact patch)
  and exports `LAI_CUI_BA_BUILD_PYTHON`, so a runner image without 3.11.9 no
  longer fails before the build starts.
- On Android the 猫源配置网页 and Node.js rows share one settings card, with
  local-file install as the fallback row.

### Fixed
- Disable Kotlin incremental compilation: cross-drive builds (Flutter pub cache
  on `C:`, this checkout on `E:`) threw "different roots" and left stale caches.
- Desktop-only `window_manager` calls in the player are gated so the Android
  build no longer hits a missing MethodChannel.
- Add-source dialogs are constrained to the viewport so they stay usable on
  short TV screens.
- The release manifest now grants `android.permission.INTERNET`. Only the debug
  and profile manifests had it (Flutter adds those for hot reload), so a release
  APK had no network permission and every source failed with a misleading
  "No address associated with hostname".
- Bundle the NDK `libc++_shared.so` for both ARM ABIs. `libnode.so` needs it at
  load time and the system copy under `/system_ext` is not visible to the app's
  linker namespace, which made every cat source fail with "没有答上来".
- An installed Node.js row is no longer tappable for another 55 MB download, and
  unsupported architectures get no download entry at all. Reinstall is explicit
  through local-file install, which overwrites the current version.

## [0.1.5] - 2026-11-29

### Added
- 下载管理 hands real playback links to the viewer's own download tool instead
  of faking a download engine. The detail dialog lists each episode's real URL
  without rendering it, with a per-episode copy button and a 复制全部 button;
  sources that need a `play` round-trip are resolved before copying and a failed
  resolution copies nothing. Batch copy writes `名称<TAB>URL` per line so common
  download tools can split it for named files, keeping the original episode
  index even when an episode fails to resolve.
- 内置徽章 is now a real sub-page listing all 20 built-in badges grouped by
  分辨率 / HDR / 音频规格 / 来源, with one switch each writing back to the
  badge preferences. Cards, detail and the player all follow the enabled set.
- 清理 TMDB 缓存 now reads and clears a real on-disk cache; hits skip the
  network, and failed responses (401 / HTTP errors / malformed JSON) are never
  cached. The settings row shows the real file count and size.

### Changed
- 账号管理 opens the real TMDB API Key entry and reports whether a key is set;
  AI 大模型 opens the real subtitle-translation config dialog. Both used to be
  explanatory placeholders. The badge-pack note now matches the actual state:
  only built-in badges exist, no third-party pack import.
- Settings rows with no implementation are now honest read-only rows labelled
  `本版未接入` instead of switches that wrote preferences nothing ever read
  (startup stats/notifications, theme, language, adaptive colour, TV keyboard,
  auto kernel switch, live switch style, Korean layout, background playback,
  second home screen). Old preferences still load; the fields are untouched.
- README documents the release build and the runtime packaging step; the
  playback-error and subtitle/danmaku settings entries are back from a previous
  regression.

### Fixed
- Toggling danmaku off in the player bar now persists to settings, and installs
  that had the old on-by-default value stored are migrated off once.
- 隐藏状态栏 now really hides the Android system bar via
  `SystemChrome.setEnabledSystemUIMode` (immersive when on, edge-to-edge when
  off) at startup and on change; Windows has no system bar and is skipped.
- 字幕 / 弹幕 / 字幕网站 / 弹幕源 are reachable from settings again after an
  earlier rewrite dropped the two navigation rows.
- A release build now bundles Node / Python: `sync_runtime.sh --release` copies
  the assembled runtimes next to the exe after the build, so the packaged app
  has working sources (previously it started with every source unavailable).

## [0.1.4] - 2026-11-29

### Added
- Settings that used to be persisted but never read now drive real behaviour:
  - 首页轮播海报 off hides the home hero carousel (and keeps the rails intact).
  - 长按倍速 holds the picture at 2x / 3x while pressed and restores mpv's
    previous rate on release; a tap stays a tap.
  - 播放失败自动切换线路/来源 steps to the next line not already tried for that
    episode, then stops instead of bouncing between two dead lines.
  - 在播放器中显示 / 随播放控件显示或隐藏 / 在资源卡片中显示 now filter badges
    in the player and on resource cards; the detail page follows only the
    master switch.
  - 聚合搜索 fans a search out to every source of the selected source's type
    (the resource page's own counts are unaffected).
  - 优先字幕 prefers an external subtitle track when no per-episode choice or
    explicit 关闭字幕 preference already decided it.
  - 平台列表布局 switches result chips between the folded top row and a full
    single column.
  - 字体与字号 scales the whole text theme live from a settings dialog.
  - 浏览器 UA now has an editor; the entered value replaces the hardcoded UA
    on config/bundle/script downloads and on playback requests, and clearing it
    restores the platform default again.
  - 继承显示系统代理 now explicitly opts the config, bundle, script and widget
    HTTP clients into the environment proxy (and opts them out when off). Dart
    uses the environment proxy by default, so the off state previously changed
    nothing.
  - 短剧预载 / 预载时长上限 cache the next episode's direct video file once the
    current episode's real duration is short enough, and reuse that local file
    when the viewer steps forward. m3u8 playlists and sources that need a
    `play` round-trip are skipped rather than cached as useless bytes.
  - 清理短剧预载缓存 now counts the real files on disk, asks for confirmation
    and deletes them.
  - 默认显示弹幕 now actually sets the player's initial danmaku state instead of
    being ignored, while the shipped default stays off.
  - 默认倍速 opens a 0.25x–10x slider that writes the chosen rate to settings;
    the next playback starts at that rate instead of always 1x.
  - 首页布局 exposes the original 左上角资源按钮 / 顶部平台按钮 / 右下角分类按钮
    switches. Turning one off hides only that home header entry; the resource
    and platform pickers remain reachable from other pages.
  - 操作按钮 is back in 设置 > 播放: switching between text and icon labels now
    works from settings again instead of only through stored preferences.
  - 清除图片缓存 reads the real Flutter image cache size, asks for confirmation
    and clears both cached and live images instead of claiming a permanent 0 KB.
  - 液态玻璃 now makes the playback control bar and floating panels use a
    translucent blurred surface; turning it off restores the solid colours.
  - 首页平台字数限制 now edits a real setting; the home header truncates the
    platform name to that many runes (0 shows the full name).

### Fixed
- Catvod `type_name` / `vod_actor` fields that arrive comma-joined (ASCII or
  full-width) are now split into separate entries, like the usual slash-joined
  ones. The 分类 row shows one chip per genre instead of a single
  「剧情,喜剧,爱情,同性」 chip.
- Page content now uses a consistent 17px top inset: the home rails' 「查看全部」
  grid no longer places the first row flush against the header, and settings
  sub-pages no longer sit 35px down (their first card used to float well below
  the header compared with every other page).
- Editing a source and saving no longer undoes site switches made in the same
  dialog. Emby / Alist toggles write straight to the store; saving used to
  replace the source from the dialog's opening snapshot, re-enabling them.
- Resource cards for 猫源 / py / js sources now show the number of enabled
  sites instead of a measured title count. That count was a first-screen
  sample that changed with the feed and said nothing stable about the source;
  sites the user switched off are not counted either. Live channels and
  WebDAV/Emby library counts are unchanged.

## [0.1.3] - 2026-11-28

### Added
- `Space` toggles play/pause in the player, matching the original.
- Home rails now show every category a site declares. A source like 大师兄
  (电影/剧集/综艺/动漫/短剧/AI漫剧/少儿) used to lose its last two sections to
  a hard cap of five.

### Fixed
- Episode chips now size to their label (92px minimum, 180px maximum) instead
  of a hard 92px, so long movie version names such as 模范家庭47号：AK47 stay on
  one line instead of wrapping into a squashed two-line block. Overlong names
  ellipsize and show the full text in a tooltip.
- Player keyboard shortcuts now actually fire. The player and shell live in the
  same `FocusScope`, and Flutter grants `autofocus` only once per scope — the
  shell mounted first and consumed it, so the player's `autofocus: true` was
  ignored and focus stayed on the shell, where no arrow key reached the player's
  bindings. The player now owns a `FocusNode` and calls `requestFocus()` in a
  post-frame callback. `CallbackShortcuts` also has to wrap the `Focus` (it binds
  to descendant focus nodes only). Arrow up/down change volume by 10% (mouse
  wheel stays at 5%), left/right seek ±10 seconds, `P` toggles the mini window.
- `Ctrl+Alt+H` (boss key) now works while the player is open. The shell's
  shortcut scope cannot see the key once the player holds focus, so the player
  rebinds the same activator to the shell's own pause-and-minimize callback.
- Volume can now be raised to the original's 150% (default stays 100%); it was
  clamped to 100% in the stepper, slider and tests.
- Detail pages no longer overflow when the window is narrow. The hero used a
  fixed 386px band with an `OverflowBox` clip, and the six action pills sat in
  a `Row`, so shrinking the window produced a `RenderFlex` overflow (the
  yellow/black stripe). The hero now sizes to its content — still 386px at wide
  widths — and the pills keep their natural width and wrap like the episode
  chips. The 选集 chips keep a 92px minimum instead of stretching to the
  available width (which made a two-version film render each chip half a screen
  wide), and grow up to 180px for long names so they stay on one line.
- 演员阵容 wraps onto multiple rows like 选集 instead of a horizontal rail that
  cut off a long cast.
- Poster-card captions no longer overflow the home rail by ~0.2px at fractional
  card widths (14 × 1.43 = 20.02 against a 20px allowance); the caption line box
  is pinned to 20px.
- Dragging the window narrower no longer flashes yellow/black overflow stripes
  under poster captions. The card art animated its height over 160ms while
  `LcbRail` resized its tight-height slot immediately, so mid-drag frames left
  the art taller than the slot; the art height now tracks the window and only
  the hover shadow/lift animates.
- Paged home rails no longer bleed past the section header's band. The card
  list previously had only a left gutter and ran to the window edge, so a rail
  with a 查看全部 button looked ragged; its scroll viewport is now inset by the
  page gutter on both sides, matching the title .. 查看全部 span. The paging
  discs stay on the rail edge.
- Sidebar navigation highlights instantly on hover again. Its background used
  a 140ms `AnimatedContainer` — unlike every other hover surface in the shell —
  so a pointer crossing the rail only caught a half-faded grey that read as a
  flicker; it is a plain `Container` now, matching the original.
- 「浏览内容」 filter chips wrap onto multiple rows instead of a single
  non-scrollable line that hid and disabled every option past the panel's edge
  (a source like 大师兄 ships 17 years). The panel itself scrolls vertically
  now so a tall, wrapped filter list never overflows a short window.
- Detail-page dialogs (换平台 / 下载 / 收藏 / 追更 / 评论) follow the app's light
  theme again. They hard-coded a near-black background while their body text
  used the light theme's dark grey, leaving the panels unreadable; the dialogs
  now inherit the theme surface and the 评论 panel's white-on-black tokens were
  replaced with the matching light ones. Its title uses the same theme
  `titleLarge` style as the other dialogs instead of a smaller hard-coded size.
- Resource cards no longer carry Flutter's desktop drag handle (two bars on
  the trailing edge). The cards were already long-press draggable; the default
  handle is now disabled and the whole card is wrapped in a delayed drag
  listener on every platform, matching the original's clean card layout.
- The resource card's `⋯` menu now matches the original's grouped layout: the
  actions sit in a #F6F6F8 rounded card with inset 1px dividers on 50px rows,
  the title is 16/600, and the close control is a 28px grey disc instead of a
  bare xmark; 删除 stays red. Values were sampled from the original screenshot.
  The two extra actions (更换图标 / 放进分组) remain — they are real features in
  this build, not styling. Actionable rows now show the click cursor and an
  instant grey hover background; the disabled 设为当前资源 row stays flat.
- The 资源 page's first header tool icon now uses the original's slider glyph
  (three lines with knobs) instead of a plain hamburger.
- Source check notifications no longer stay on screen for minutes. The 重新检测
  and 测速进度 bars used a 2/10-minute `SnackBar.duration` as a stand-in for a
  manual close; an exception or an early `!context.mounted` return skipped the
  `hideCurrentSnackBar()`, and a notification raised mid-check pushed the bar
  down the queue where hiding the head left it to surface for its full length.
  A shared `runProgressSnackBar()` now catches errors, clears the whole queue
  before showing the result, and gives the progress bar a finite fallback
  duration so a hung probe cannot pin a message to the screen.
- The 资源 header's tool icons now match the 收藏 page's: transparent 28px
  tiles with a quiet glyph that darkens on hover, instead of permanently
  filled #F6F6F8 squares. Active modes (分组 / 搜索 / 多选) tint the glyph
  instead of the tile.

## [0.1.2] - 2026-11-27

### Added
- Player keyboard shortcuts: arrow up/down change volume, left/right seek
  ±10 seconds, and `P` toggles the mini window. The original's boss key
  (`Ctrl+Alt+H`) pauses and minimizes the window, with an in-app fallback
  instead of a system-wide hotkey.

### Fixed
- Detail pages render the source's `vod_pic` as a network image, so a cover
  visible on a continue-watching card also appears after opening it.
- The player no longer shows two buffering spinners at once; only the small
  one in the control bar remains.
- HLS ad removal now also covers the unmarked pods on 尚公主 高清线路1. That CDN
  splices ads with no marker and hash-named segments in the same directory, so
  the 0.1.1 marker/prefix rule missed it entirely. The cleaner now also detects
  the tight runs of discontinuities (2-3 segments apart, versus the show's
  normal 5+) that frame those pods, and removes the whole pod so the timeline
  stays continuous instead of jumping back to 00:00 at 04:58.
- HLS ad removal also covers the FF line's third splice shape: a single short
  ad pod (4-5 segments) isolated between much longer show stretches, again with
  no marker and hash-named segments. The cleaner now drops a short 2-8 segment
  discontinuity gap only when both neighbours are long (≥20 segments), so the
  regular 6-segment gaps on the RY line and the LZ line's 7/7/420 pattern are
  left untouched. Verified 699 → 690 segments with both 澳门新葡京 pods gone.

## [0.1.1] - 2026-11-27

### Fixed
- HLS mid-roll ad pods are removed before mpv sees the playlist, so an injected
  ad no longer changes the timeline and sends the progress bar back to 00:00.
  Playlists are fetched through a loopback cleaner that drops the ad marker,
  its TS segments and both discontinuities; the remaining segments keep their
  original URLs and headers.
- The player header's episode-count label is rendered as `共N集` instead of the
  source's `第N集` / `全N集`, matching the original app.

## [0.1.0] - 2026-11-27

### Fixed
- Playback now remembers the working line by name instead of falling back to
  the default line after reopening a title; history rows without a line flag
  are handled with a settings-based fallback.
- Opening a title from history keeps the usable poster when the fresh detail
  response has no image.

### Added
- Favorites page: 追剧 empty state with Trakt login information, inline search,
  new/manage folder dialogs, poster `...` menu with 取消收藏, and the
  original header glyphs.
- History page: right-click batch selection (已选 / 全选 / 删除 / 完成), a
  two-column 347px card grid with progress bars, and detail-page resume from
  the row's action button.
- Settings page: root rows and all first-level sub-pages aligned with the
  original, including per-page header icons, lower-half rows in 播放 and
  媒体徽章, and persisted toggles for every exposed switch.
- GitHub Actions release flow: a `vX.Y.Z` tag builds Windows and Android
  artifacts, reads this changelog, and publishes a GitHub Release.

### Changed
- Settings sub-pages no longer show the global search box; the header follows
  the original's per-page tool icons.
- Removed settings rows that did not exist in the original; their behaviour is
  still covered by direct store tests.
