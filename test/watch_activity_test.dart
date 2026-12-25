import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/services/watch_activity_store.dart';

void main() {
  test('同一天：真实秒数按小时累计，电影/剧集按天去重', () {
    final data = WatchActivityData();
    final day = DateTime(2026, 12, 24, 9, 15);
    data.record(
      now: day,
      seconds: 60,
      title: '测试电影',
      isSeries: false,
    );
    data.record(
      now: day,
      seconds: 30,
      title: '测试电影',
      isSeries: false,
    );
    data.record(
      now: DateTime(2026, 12, 24, 21, 5),
      seconds: 120,
      title: '测试剧',
      isSeries: true,
      episodeKey: '0',
    );
    data.record(
      now: DateTime(2026, 12, 24, 21, 6),
      seconds: 20,
      title: '测试剧',
      isSeries: true,
      episodeKey: '0',
    );
    data.record(
      now: DateTime(2026, 12, 24, 21, 7),
      seconds: 10,
      title: '测试剧',
      isSeries: true,
      episodeKey: '1',
    );
    final today = data.summarize(day, day);
    expect(today.seconds, 240);
    expect(today.hours, closeTo(0.0667, 0.001));
    expect(today.hourly[9], 90);
    expect(today.hourly[21], 150);
    expect(today.movies, 1);
    expect(today.episodes, 2);
    expect(today.maxHourly, 150);
  });

  test('最近7天/本月聚合跨天去重并忽略更早数据', () {
    final data = WatchActivityData();
    final now = DateTime(2026, 12, 24, 12);
    data.record(now: DateTime(2026, 12, 23), seconds: 3600, title: '电影甲');
    data.record(now: DateTime(2026, 12, 24), seconds: 30, title: '电影甲');
    data.record(
      now: DateTime(2026, 12, 20),
      seconds: 10,
      title: '剧甲',
      isSeries: true,
      episodeKey: '0',
    );
    data.record(now: DateTime(2026, 11, 30), seconds: 500, title: '上月电影');
    final week = data.summarize(DateTime(2026, 12, 18), now);
    expect(week.seconds, 3640);
    expect(week.movies, 1);
    expect(week.episodes, 1);
    final month = data.summarize(DateTime(2026, 12, 1), now);
    expect(month.seconds, 3640);
    final all = data.summarize(DateTime(2026, 11, 1), now);
    expect(all.seconds, 4140);
    expect(all.movies, 2);
  });

  test('超过180天的旧记录会被清理', () {
    final data = WatchActivityData();
    data.record(now: DateTime(2026, 1, 1), seconds: 10, title: '很旧的电影');
    data.record(now: DateTime(2026, 12, 24), seconds: 5, title: '新电影');
    expect(data.days.containsKey('2026-01-01'), isFalse);
    expect(data.days.containsKey('2026-12-24'), isTrue);
  });

  test('序列化往返保留全部字段', () {
    final data = WatchActivityData();
    final now = DateTime(2026, 12, 24, 8);
    data.record(now: now, seconds: 42, title: '电影乙');
    data.record(
      now: now,
      seconds: 7,
      title: '剧乙',
      isSeries: true,
      episodeKey: '2',
    );
    final restored = WatchActivityData.fromJson(data.toJson());
    final day = restored.summarize(now, now);
    expect(day.seconds, 49);
    expect(day.hourly[8], 49);
    expect(day.movies, 1);
    expect(day.episodes, 1);
  });

  test('观看活动存储：记录后落盘，读取需要的数据键', () async {
    SharedPreferences.setMockInitialValues({});
    final store = WatchActivityStore.instance;
    await store.resetForTests();
    await store.record(
      seconds: 15,
      title: '落盘电影',
      now: DateTime(2026, 12, 24, 10),
    );
    await store.flush();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('flutter.arcaneWatchActivity');
    expect(raw, isNotNull);
    expect(raw!, contains('落盘电影'));
    expect(raw, contains('15'));
    await store.resetForTests();
  });

  test('按作品累计观看时长：电影按片名、剧集按剧名汇总，排行稳定并可序列化', () {
    final data = WatchActivityData();
    final day = DateTime(2026, 12, 24, 9);
    data.record(now: day, seconds: 3600, title: '热播电影');
    data.record(now: day, seconds: 1800, title: '热播电影');
    data.record(now: day, seconds: 2400, title: '追更长剧', isSeries: true, episodeKey: '0');
    data.record(now: day, seconds: 600, title: '追更长剧', isSeries: true, episodeKey: '1');
    data.record(now: day, seconds: 900, title: '配角电影');
    final top = data.topTitles();
    expect(top.map((s) => s.title).toList(), ['热播电影', '追更长剧', '配角电影']);
    expect(top.first.seconds, 5400);
    expect(top.first.hours, 1.5);
    expect(data.titles.values.where((s) => s.isSeries).length, 1);
    // 电影与剧集同名时分别统计。
    data.record(now: day, seconds: 120, title: '热播电影', isSeries: true, episodeKey: '0');
    expect(data.titles.length, 4);
    final restored = WatchActivityData.fromJson(data.toJson());
    expect(restored.topTitles(1).single.title, '热播电影');
    expect(restored.topTitles(1).single.seconds, 5400);
    expect(restored.titles.values.where((s) => s.isSeries).length, 2);
    // 旧版本只存 days：载入后 titles 为空但不影响原有按天统计。
    final legacy = WatchActivityData.fromJson({
      'v': 1,
      'days': {
        '2026-12-24': {
          's': 30,
          'h': [30, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
          'm': ['旧电影'],
          'e': <String>[],
        },
      },
    });
    expect(legacy.titles, isEmpty);
    expect(legacy.summarize(day, day).seconds, 30);
  });

  test('题材聚合：多题材各计一份，无题材归到未分类且排最后', () {
    final data = WatchActivityData();
    final day = DateTime(2026, 12, 24, 20);
    data.record(
      now: day,
      seconds: 3600,
      title: '悬疑电影',
      categories: const ['悬疑', '犯罪'],
    );
    data.record(
      now: day,
      seconds: 1800,
      title: '纯爱剧',
      isSeries: true,
      episodeKey: '0',
      categories: const ['爱情'],
    );
    data.record(now: day, seconds: 600, title: '没题材的片子');
    final rows = data.categoryTotals();
    expect(rows.first.label, '悬疑');
    expect(rows.first.seconds, 3600);
    final labels = rows.map((r) => r.label).toList();
    expect(labels, containsAll(['悬疑', '犯罪', '爱情', '未分类']));
    expect(labels.last, '未分类', reason: '未分类永远排最后');
    final totals = {for (final r in rows) r.label: r.seconds};
    expect(totals['犯罪'], 3600);
    expect(totals['爱情'], 1800);
    expect(totals['未分类'], 600);
    // 题材写进 JSON 并能读回。
    final restored = WatchActivityData.fromJson(data.toJson());
    expect(restored.titles.values.any((s) => s.categories.contains('悬疑')), isTrue);
    expect(restored.categoryTotals().first.label, '悬疑');
  });

  test('同一作品后续换了题材：合并而不是覆盖', () {
    final data = WatchActivityData();
    final day = DateTime(2026, 12, 24, 21);
    data.record(now: day, seconds: 100, title: '续集电影', categories: const ['动作']);
    data.record(now: day, seconds: 200, title: '续集电影', categories: const ['科幻']);
    final stat = data.titles.values.first;
    expect(stat.categories, containsAll(['动作', '科幻']));
    expect(stat.seconds, 300);
    final rows = {for (final r in data.categoryTotals()) r.label: r.seconds};
    expect(rows['动作'], 300);
    expect(rows['科幻'], 300);
  });
}
