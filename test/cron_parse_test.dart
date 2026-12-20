import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/base/cron_parse.dart';
import 'package:timezone/timezone.dart';

/// 定时规则解析（任务详情页「下次运行时间」）。
///
/// 约定：next() 返回严格晚于起始时间的下一个触发点，起始时间本身不算。
void main() {
  late Cron cron;

  setUpAll(() {
    // Cron() 工厂会初始化时区数据库，必须先于 getLocation 调用
    cron = Cron();
  });

  TZDateTime at(int month, int day, int hour, int minute) =>
      TZDateTime(getLocation('Asia/Shanghai'), 2026, month, day, hour, minute);

  String ymd(TZDateTime t) => t.toIso8601String().substring(0, 16);

  group('next', () {
    test('每天固定时刻', () {
      final next = cron.parse('0 9 * * *', 'Asia/Shanghai', at(12, 20, 8, 0)).next();
      expect(ymd(next), '2026-12-20T09:00');
    });

    test('起始时间正好是触发点时取下一次', () {
      final next = cron.parse('0 9 * * *', 'Asia/Shanghai', at(12, 20, 9, 0)).next();
      expect(ymd(next), '2026-12-21T09:00');
    });

    test('步长表达式 */15', () {
      final next =
          cron.parse('*/15 * * * *', 'Asia/Shanghai', at(12, 20, 8, 7)).next();
      expect(ymd(next), '2026-12-20T08:15');
    });

    test('小时步长 */2 跨小时取值', () {
      final next =
          cron.parse('30 */2 * * *', 'Asia/Shanghai', at(12, 20, 10, 31)).next();
      expect(ymd(next), '2026-12-20T12:30');
    });

    test('小时步长在当前小时命中时不再后移', () {
      final next =
          cron.parse('30 */2 * * *', 'Asia/Shanghai', at(12, 20, 10, 0)).next();
      expect(ymd(next), '2026-12-20T10:30');
    });

    test('范围表达式超出后顺延到次日', () {
      final next =
          cron.parse('0 9-17 * * *', 'Asia/Shanghai', at(12, 20, 17, 30)).next();
      expect(ymd(next), '2026-12-21T09:00');
    });

    test('星期限制：周日到周一', () {
      // 2026-12-20 是周日
      final next =
          cron.parse('0 9 * * 1', 'Asia/Shanghai', at(12, 20, 10, 0)).next();
      expect(ymd(next), '2026-12-21T09:00');
    });

    test('跨月：每月 1 日', () {
      final next =
          cron.parse('0 0 1 * *', 'Asia/Shanghai', at(12, 20, 10, 0)).next();
      expect(ymd(next), '2027-01-01T00:00');
    });

    test('多个空格分隔也能解析', () {
      final next = cron.parse('0  9  *  *  *', 'Asia/Shanghai', at(12, 20, 8, 0)).next();
      expect(ymd(next), '2026-12-20T09:00');
    });

    test('连续两次 next 依次推进', () {
      final it = cron.parse('0 9,18 * * *', 'Asia/Shanghai', at(12, 20, 8, 0));
      expect(ymd(it.next()), '2026-12-20T09:00');
      expect(ymd(it.next()), '2026-12-20T18:00');
    });
  });

  group('previous / current', () {
    test('previous 返回严格早于起始时间的上一次触发', () {
      final prev =
          cron.parse('0 9 * * *', 'Asia/Shanghai', at(12, 20, 10, 0)).previous();
      expect(ymd(prev), '2026-12-20T09:00');
    });

    test('current 与最近一次 next 相同', () {
      final it = cron.parse('0 9 * * *', 'Asia/Shanghai', at(12, 20, 8, 0));
      final next = it.next();
      expect(it.current(), next);
    });
  });

  group('非法输入', () {
    test('空表达式触发断言', () {
      expect(
        () => cron.parse('', 'Asia/Shanghai', at(12, 20, 8, 0)),
        throwsA(isA<AssertionError>()),
      );
    });

    test('无法识别的字段抛出解析错误', () {
      expect(
        () => cron.parse('xx * * * *', 'Asia/Shanghai', at(12, 20, 8, 0)),
        throwsA('Unable to parse: xx'),
      );
    });
  });
}
