import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/source_probe.dart';
import 'package:lai_cui_ba/ui/widgets/source_dialogs.dart';

/// 「重新检测」的消息提示必须和资源卡片说同一套话：猫源/py/js 报站点数，
/// 不报首屏抽样的「首页 N 部」。那个数字随 feed 变化，卡片 4188363 已经
/// 改掉了，提示这条路径不能继续露出旧话术。
void main() {
  group('probeSummary', () {
    test('猫源报站点数，不再说「首页 N 部」', () {
      final line = probeSummary(
        const ProbeReport(
          latencyMs: 1234,
          movieCount: 60,
          showCount: 4,
          siteCount: 57,
        ),
      );

      expect(line, '4 个分类，57 个站点，用时 1234 ms');
      expect(line, isNot(contains('首页')));
      expect(line, isNot(contains('60 部')));
    });

    test('站点被关到 0 时不输出「0 个站点」', () {
      final line = probeSummary(
        const ProbeReport(latencyMs: 800, movieCount: 12, showCount: 2),
      );

      expect(line, '2 个分类，用时 800 ms');
    });

    test('挂载源仍报真实影片库的剧集数与电影数', () {
      final line = probeSummary(
        const ProbeReport(latencyMs: 900, movieCount: 12, showCount: 3),
        mount: true,
      );

      expect(line, '3 部剧集，12 部电影，用时 900 ms');
    });

    test('失败时只报原因和已经等掉的时间', () {
      final line = probeSummary(
        const ProbeReport.failure('源没起来', latencyMs: 410),
      );

      expect(line, '源没起来（用时 410 ms）');
    });

    test('成功但首屏没有片单时保留空态说明', () {
      final line = probeSummary(
        const ProbeReport(
          latencyMs: 700,
          showCount: 4,
          siteCount: 9,
          note: '首页给了 4 个分类，但分类下暂时没有片单',
        ),
      );

      expect(
        line,
        '4 个分类，9 个站点，用时 700 ms'
        '（首页给了 4 个分类，但分类下暂时没有片单）',
      );
    });
  });
}
