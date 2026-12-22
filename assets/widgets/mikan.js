// 蜜柑计划 Mikan Project — BieCuiLe 内置组件库（CapyPlayer 组件规范）。
// 每日放送、最近更新、季度新番；点开番剧直接列出各字幕组发布的磁力（字幕组 = 线路），
// 播放时交给应用里启用的磁力引擎（迅雷 / libtorrent），不用再去搜索。
// 也给 Bangumi 组件联动用：loadDetail 收到 `bgm:<条目编号>:<片名>` 时先在蜜柑上找到这部番。

var MIKAN_DEFAULT = 'https://mikanani.kas.pub';
var MIKAN_WEEKDAYS = ['星期日', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '剧场版', 'OVA'];

function mikanSeasonNow() {
  var d = new Date();
  var m = d.getMonth() + 1;
  return { year: String(d.getFullYear()), season: m <= 3 ? '冬' : m <= 6 ? '春' : m <= 9 ? '夏' : '秋' };
}

function mikanYears() {
  var now = new Date().getFullYear();
  var out = [];
  for (var y = now; y >= 2013; y--) out.push({ title: String(y), value: String(y) });
  return out;
}

var MIKAN_WEEKDAY_PARAM = {
  name: 'weekday', title: '放送', type: 'enumeration', value: 'all',
  enumOptions: [{ title: '全部', value: 'all' }].concat(MIKAN_WEEKDAYS.map(function (t, i) {
    return { title: t, value: String(i) };
  }))
};

var WidgetMetadata = {
  id: 'builtin.mikan',
  title: '蜜柑计划',
  description: '每日放送、最近更新、季度新番，各字幕组磁力直接播放',
  author: 'BieCuiLe',
  site: 'https://mikanani.kas.pub',
  version: '1.0.0',
  globalParams: [
    {
      name: 'site', title: '站点地址', type: 'enumeration', value: MIKAN_DEFAULT,
      description: '主站在国内常打不开，默认用镜像',
      enumOptions: [
        { title: 'mikanani.kas.pub（镜像）', value: MIKAN_DEFAULT },
        { title: 'mikanani.me（主站）', value: 'https://mikanani.me' }
      ]
    }
  ],
  search: { title: '搜索番剧', functionName: 'mikanSearch', params: [] },
  modules: [
    {
      title: '季度新番',
      description: '按年份、季度和放送星期查看',
      functionName: 'mikanSeason',
      cacheDuration: 3600,
      params: [
        { name: 'year', title: '年份', type: 'enumeration', value: mikanSeasonNow().year, enumOptions: mikanYears() },
        {
          name: 'season', title: '季度', type: 'enumeration', value: mikanSeasonNow().season,
          enumOptions: [
            { title: '冬季（1 月）', value: '冬' },
            { title: '春季（4 月）', value: '春' },
            { title: '夏季（7 月）', value: '夏' },
            { title: '秋季（10 月）', value: '秋' }
          ]
        },
        MIKAN_WEEKDAY_PARAM
      ]
    },
    {
      title: '每日放送',
      description: '今天（或指定星期）播出的番剧',
      functionName: 'mikanDaily',
      cacheDuration: 1800,
      params: [
        {
          name: 'weekday', title: '星期', type: 'enumeration', value: 'today',
          enumOptions: [{ title: '今天', value: 'today' }].concat(MIKAN_WEEKDAYS.slice(0, 7).map(function (t, i) {
            return { title: t, value: String(i) };
          }))
        }
      ]
    },
    {
      title: '最近更新',
      description: '本季番剧按最近一次发布排序',
      functionName: 'mikanRecent',
      cacheDuration: 900,
      params: [
        {
          name: 'days', title: '范围', type: 'enumeration', value: '3',
          enumOptions: [
            { title: '最近 1 天', value: '1' },
            { title: '最近 3 天', value: '3' },
            { title: '最近一周', value: '7' },
            { title: '全部', value: '0' }
          ]
        }
      ]
    },
    { title: '放送星期', type: 'category', functionName: 'mikanWeekdayCategories', cacheDuration: 86400, params: [] }
  ]
};

var MIKAN_SITE = null;

// 站点地址是组件的全局参数，只会随列表函数的 params 传进来；记下来给 loadDetail（只拿到 link）用
function mikanUse(params) {
  var site = params && params.site ? String(params.site).trim().replace(/\/+$/, '') : '';
  if (!site || site === MIKAN_SITE) return;
  MIKAN_SITE = site;
  try { Widget.storage.set('site', site); } catch (e) {}
}

function mikanBase() {
  if (!MIKAN_SITE) {
    try { MIKAN_SITE = Widget.storage.get('site') || null; } catch (e) {}
  }
  return MIKAN_SITE || MIKAN_DEFAULT;
}

function mikanUnescape(s) {
  return String(s || '')
    .replace(/&#x([0-9a-fA-F]+);/g, function (_, h) { return String.fromCodePoint(parseInt(h, 16)); })
    .replace(/&#(\d+);/g, function (_, d) { return String.fromCodePoint(parseInt(d, 10)); })
    .replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>')
    .replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&');
}

function mikanText(html) {
  return mikanUnescape(String(html || '').replace(/<br\s*\/?>/gi, '\n').replace(/<[^>]+>/g, '')).trim();
}

async function mikanGet(path, params) {
  var res = await Widget.http.get(mikanBase() + path, {
    params: params,
    timeout: 25,
    headers: { 'User-Agent': 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36' }
  });
  if (!res.ok) throw new Error('蜜柑计划请求失败（HTTP ' + res.status + '），可以在组件设置里换一个站点地址');
  return String(res.data || '');
}

function mikanImage(path) {
  if (!path) return '';
  path = mikanUnescape(path);
  if (/^https?:/.test(path)) return path;
  // 封面统一要竖版的尺寸
  return mikanBase() + path.split('?')[0] + '?width=400&height=560&format=webp';
}

function mikanItem(id, title, image, extra) {
  var item = {
    id: 'mikan_' + id,
    type: 'link',
    link: 'mikan:' + id,
    mikanId: String(id),
    title: title,
    mediaType: 'tv',
    posterUrl: mikanImage(image)
  };
  for (var k in (extra || {})) item[k] = extra[k];
  return item;
}

// 首页 / 季度页：每个 data-dayofweek 一块，里面是番剧卡片。返回 [{day, items}]
function mikanCoverFlow(html) {
  var blocks = [];
  var parts = html.split(/<div class="sk-bangumi" data-dayofweek="/);
  for (var i = 1; i < parts.length; i++) {
    var part = parts[i];
    var day = parseInt(part, 10);
    var items = [];
    var re = /data-src="([^"]*)"[^>]*data-bangumiid="(\d+)"[\s\S]*?(?:<div class="date-text">([^<]*)<\/div>[\s\S]*?)?class="an-text" title="([^"]*)"/g;
    var m;
    while ((m = re.exec(part))) {
      var date = (m[3] || '').replace('更新', '').trim();
      items.push(mikanItem(m[2], mikanUnescape(m[4]), m[1], {
        updated: date,
        remark: [MIKAN_WEEKDAYS[day] || '', date ? date.slice(5) + ' 更新' : ''].filter(Boolean).join(' · '),
        releaseDate: date.replace(/\//g, '-')
      }));
    }
    blocks.push({ day: day, items: items });
  }
  return blocks;
}

async function mikanSeason(params) {
  params = params || {};
  mikanUse(params);
  var now = mikanSeasonNow();
  var html = await mikanGet('/Home/BangumiCoverFlowByDayOfWeek', {
    year: params.year || now.year,
    seasonStr: params.season || now.season
  });
  var blocks = mikanCoverFlow(html);
  var wanted = params.weekday && params.weekday !== 'all' ? parseInt(params.weekday, 10) : null;
  var out = [];
  blocks.forEach(function (b) {
    if (wanted === null || b.day === wanted) out = out.concat(b.items);
  });
  return out;
}

async function mikanDaily(params) {
  params = params || {};
  mikanUse(params);
  var day = params.weekday && params.weekday !== 'today' ? parseInt(params.weekday, 10) : new Date().getDay();
  var blocks = mikanCoverFlow(await mikanGet('/', null));
  var out = [];
  blocks.forEach(function (b) { if (b.day === day) out = out.concat(b.items); });
  // 最近更新过的排前面
  return out.sort(function (a, b) { return String(b.updated).localeCompare(String(a.updated)); });
}

async function mikanRecent(params) {
  params = params || {};
  mikanUse(params);
  var days = parseInt(params.days, 10) || 0;
  var blocks = mikanCoverFlow(await mikanGet('/', null));
  var seen = {};
  var out = [];
  blocks.forEach(function (b) {
    b.items.forEach(function (it) {
      if (seen[it.id]) return;
      seen[it.id] = true;
      out.push(it);
    });
  });
  if (days > 0) {
    var since = Date.now() - days * 86400000;
    out = out.filter(function (it) {
      var t = Date.parse(String(it.updated).replace(/\//g, '-'));
      return isNaN(t) || t >= since - 86400000;
    });
  }
  return out.sort(function (a, b) { return String(b.updated).localeCompare(String(a.updated)); });
}

async function mikanWeekdayCategories() {
  return MIKAN_WEEKDAYS.map(function (name, i) {
    var now = mikanSeasonNow();
    return { id: 'day_' + i, name: name, params: { year: now.year, season: now.season, weekday: String(i) } };
  });
}

async function mikanSearch(params) {
  mikanUse(params);
  var keyword = String((params && params.keyword) || '').trim();
  if (!keyword) return [];
  return mikanSearchRaw(keyword);
}

async function mikanSearchRaw(keyword) {
  var html = await mikanGet('/Home/Search', { searchstr: keyword });
  var start = html.indexOf('an-ul');
  if (start < 0) return [];
  var end = html.indexOf('</ul>', start);
  var list = html.substring(start, end < 0 ? html.length : end);
  var out = [];
  var re = /href="\/Home\/Bangumi\/(\d+)"[\s\S]*?data-src="([^"]*)"[\s\S]*?class="an-text" title="([^"]*)"/g;
  var m;
  while ((m = re.exec(list))) out.push(mikanItem(m[1], mikanUnescape(m[3]), m[2]));
  return out;
}

// ───── 剧集名：从发布标题里认集号 ─────

function mikanEpisodeNumber(name) {
  var s = name.replace(/\d{3,4}[pP]|\d{3,4}[xX×]\d{3,4}|[xX]26[45]|[hH]\.?26[45]|1[02]bit|AAC|FLAC|\d+(\.\d+)?\s*[GMK]i?B/g, ' ');
  // 01-12、01~24 这类是合集
  if (/(?:^|[\[【\s第])\d{1,3}\s*[-~～]\s*\d{1,3}(?:\s*[\]】话話集]|\s|$)/.test(s) || /合集|全集|Fin\b|BDRip.*\d{1,3}-\d{1,3}/i.test(s)) return null;
  var patterns = [
    /S\d{1,2}\s*E(\d{1,4}(?:\.5)?)/i,
    /第\s*(\d{1,4}(?:\.5)?)\s*[话話集]/,
    /[\[【](\d{1,4}(?:\.5)?)(?:v\d)?(?:END|完)?[\]】]/i,
    /\s-\s(\d{1,4}(?:\.5)?)(?:v\d)?(?:\s|$|\[|【|\()/i,
    /\bEP?\s?(\d{1,4})\b/i
  ];
  for (var i = 0; i < patterns.length; i++) {
    var m = s.match(patterns[i]);
    if (m) {
      var n = parseFloat(m[1]);
      if (n >= 0 && n < 2000) return n;
    }
  }
  return null;
}

function mikanParseDetail(html, id) {
  var title = mikanText((html.match(/<p class="bangumi-title">([\s\S]*?)<a /) || [])[1] || '');
  var poster = (html.match(/class="bangumi-poster" style="background-image: url\('([^']+)'\)/) || [])[1] || '';
  var desc = mikanText((html.match(/<p class="header2-desc">([\s\S]*?)<\/p>/) || [])[1] || '');
  desc = desc.split('[简介原文]')[0].trim();
  var info = [];
  var reInfo = /<p class="bangumi-info">([\s\S]*?)<\/p>/g;
  var m;
  while ((m = reInfo.exec(html))) info.push(mikanText(m[1]).replace(/\s+/g, ' '));
  var bgm = (html.match(/bgm\.tv\/subject\/(\d+)/) || [])[1] || '';
  var start = (info.join(' ').match(/放送开始：\s*(\d+)\/(\d+)\/(\d{4})/) || []);
  var releaseDate = start.length ? start[3] + '-' + ('0' + start[1]).slice(-2) + '-' + ('0' + start[2]).slice(-2) : '';

  // 字幕组：每个 subgroup-text 后面跟着它的发布表
  var groups = [];
  var parts = html.split(/<div class="subgroup-text" id="/);
  for (var i = 1; i < parts.length; i++) {
    var part = parts[i];
    var groupId = parseInt(part, 10);
    // 字幕组名在 RSS 图标前面：可能是指向发布组页面的链接，也可能是纯文字（生肉/不明字幕）
    var head = part.substring(part.indexOf('>') + 1);
    var rss = head.indexOf('mikan-rss');
    head = rss >= 0 ? head.substring(0, head.lastIndexOf('<a', rss)) : head.substring(0, 200);
    // 联合字幕组后面带一个成员下拉列表，只取前面的名字
    if (head.indexOf('<ul') >= 0) head = head.substring(0, head.indexOf('<ul'));
    var groupName = mikanText(head).replace(/\s+/g, ' ') || ('字幕组 ' + groupId);
    var episodes = [];
    var rowRe = /<tr>([\s\S]*?)<\/tr>/g;
    var row;
    while ((row = rowRe.exec(part))) {
      var cells = row[1];
      var magnet = (cells.match(/data-clipboard-text="([^"]+)"/) || [])[1];
      if (!magnet) continue;
      magnet = mikanUnescape(magnet);
      // 站点直接提供种子文件：用磁力标准的 xs（精确来源）带上它，播放时先下种子，不用等 DHT 找元数据
      var torrent = (cells.match(/href="(\/Download\/[^"]+\.torrent)"/) || [])[1];
      if (torrent && magnet.indexOf('&xs=') < 0) magnet += '&xs=' + encodeURIComponent(mikanBase() + torrent);
      var name = mikanText((cells.match(/class="magnet-link-wrap"[^>]*>([\s\S]*?)<\/a>/) || [])[1] || '');
      var tds = cells.match(/<td>([^<]*)<\/td>/g) || [];
      var size = tds.length > 0 ? mikanText(tds[0]) : '';
      var date = tds.length > 1 ? mikanText(tds[1]) : '';
      var hash = (magnet.match(/btih:([0-9a-zA-Z]+)/) || [])[1] || String(episodes.length);
      var number = mikanEpisodeNumber(name);
      episodes.push({
        id: hash.toLowerCase(),
        title: name || ('第' + (number === null ? episodes.length + 1 : number) + '集'),
        episodeNumber: number === null ? undefined : number,
        videoUrl: magnet,
        description: [size, date].filter(Boolean).join(' · '),
        _date: date
      });
    }
    if (!episodes.length) continue;
    // 按集号从小到大；同一集的几个版本按发布时间；合集（认不出集号）放最后
    episodes.sort(function (a, b) {
      var na = a.episodeNumber === undefined ? 1e9 : a.episodeNumber;
      var nb = b.episodeNumber === undefined ? 1e9 : b.episodeNumber;
      if (na !== nb) return na - nb;
      return String(a._date).localeCompare(String(b._date));
    });
    episodes.forEach(function (e) { delete e._date; });
    groups.push({ seasonNumber: 1, title: groupName, episodes: episodes });
  }
  return {
    id: 'mikan_' + id,
    title: title,
    posterUrl: mikanImage(poster),
    description: desc,
    mediaType: 'tv',
    releaseDate: releaseDate,
    genreTitle: info.filter(function (s) { return /放送日期|总集数/.test(s); }).map(function (s) { return s.split('：')[1] || s; }).join(' '),
    bangumiId: bgm,
    // 应用据此把“季”显示成“字幕组”，并把磁力发布标题整理成短集名
    seasonLabel: '字幕组',
    torrentNames: true,
    seasons: groups
  };
}

// Bangumi 联动：按片名在蜜柑上搜，优先选 Bangumi 条目编号对得上的那部
async function mikanFromBangumi(subject, names) {
  var tried = {};
  var candidates = [];
  for (var i = 0; i < names.length; i++) {
    var name = String(names[i] || '').trim();
    if (!name || tried[name]) continue;
    tried[name] = true;
    var found = await mikanSearchRaw(name);
    found.forEach(function (it) {
      if (!candidates.some(function (c) { return c.mikanId === it.mikanId; })) candidates.push(it);
    });
    if (candidates.length) break;
  }
  if (!candidates.length) throw new Error('蜜柑计划上没有找到这部番');
  var pages = {};
  for (var j = 0; j < candidates.length && j < 5; j++) {
    var html = await mikanGet('/Home/Bangumi/' + candidates[j].mikanId, null);
    pages[candidates[j].mikanId] = html;
    if (subject && html.indexOf('bgm.tv/subject/' + subject + '"') >= 0) {
      return { id: candidates[j].mikanId, html: html };
    }
  }
  // 编号都没对上：片名完全一样的，否则第一个
  var exact = candidates.filter(function (c) { return names.indexOf(c.title) >= 0; })[0] || candidates[0];
  return { id: exact.mikanId, html: pages[exact.mikanId] || await mikanGet('/Home/Bangumi/' + exact.mikanId, null) };
}

async function loadDetail(link) {
  link = String(link || '');
  var id;
  var html;
  if (link.indexOf('bgm:') === 0) {
    // bgm:<条目编号>:<中文名>[:<原名>]（名字经过 encodeURIComponent）
    var parts = link.substring(4).split(':');
    var names = parts.slice(1).map(function (s) { try { return decodeURIComponent(s); } catch (e) { return s; } });
    var found = await mikanFromBangumi(parts[0], names);
    id = found.id;
    html = found.html;
  } else {
    id = (link.match(/(\d+)\s*$/) || [])[1];
    if (!id) throw new Error('无效的番剧地址');
    html = await mikanGet('/Home/Bangumi/' + id, null);
  }
  var detail = mikanParseDetail(html, id);
  if (!detail.seasons.length) throw new Error('这部番在蜜柑计划上还没有字幕组发布资源');
  // 蜜柑页面没有总集数：按 Bangumi 条目取正片集数（eps），取不到由应用按集号去重
  if (detail.bangumiId) {
    try {
      var res = await Widget.http.get('https://api.bgm.tv/v0/subjects/' + detail.bangumiId, {
        timeout: 10,
        headers: { 'User-Agent': 'BieCuiLe/1.0 (https://github.com/)' }
      });
      var subject = res && res.data;
      if (typeof subject === 'string') subject = JSON.parse(subject);
      var eps = subject && (subject.eps || subject.total_episodes);
      if (eps > 0) detail.episodeCount = eps;
    } catch (e) {}
  }
  return detail;
}
