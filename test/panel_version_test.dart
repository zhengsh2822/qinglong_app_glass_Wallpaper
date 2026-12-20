import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/base/panel_version.dart';
import 'package:qinglong_app/module/home/system_bean.dart';

/// 面板版本门控：SystemBean 的九个 isUpperVersion* 全部委托 PanelVersion。
///
/// 重点验证两件事：
/// 1. 稳定版本号上的判断结果与旧实现逐一对齐（差分测试，保证是纯重构）；
/// 2. 带后缀的版本号（如 2.25.0-rc.8）不再被误判成最低版本。
void main() {
  const gates = <String, int>{
    'isUpperVersion': 21013,
    'isUpperVersion2_12_2': 21202,
    'isUpperVersion2_13_0': 21300,
    'isUpperVersion2_13_9': 21309,
    'isUpperVersion2_14_0': 21400,
    'isUpperVersion2_14_5': 21405,
    'isUpperVersion2_22_0': 22200,
    'isUpperVersion2_23_0': 22300,
    'isUpperVersion2_24_0': 22400,
  };

  bool call(SystemBean bean, String gate) => switch (gate) {
    'isUpperVersion' => bean.isUpperVersion(),
    'isUpperVersion2_12_2' => bean.isUpperVersion2_12_2(),
    'isUpperVersion2_13_0' => bean.isUpperVersion2_13_0(),
    'isUpperVersion2_13_9' => bean.isUpperVersion2_13_9(),
    'isUpperVersion2_14_0' => bean.isUpperVersion2_14_0(),
    'isUpperVersion2_14_5' => bean.isUpperVersion2_14_5(),
    'isUpperVersion2_22_0' => bean.isUpperVersion2_22_0(),
    'isUpperVersion2_23_0' => bean.isUpperVersion2_23_0(),
    _ => bean.isUpperVersion2_24_0(),
  };

  /// 旧实现的等价复刻：拆段、补零、拼成一个数字，解析失败兜底为 1。
  /// 不足三段时下标越界，同样被旧实现的 catch 兜成全 false。
  bool legacyCall(String? version, String gate) {
    int code;
    try {
      final parts = version?.split('.');
      var f = parts?[0] ?? '2';
      var s = parts?[1] ?? '10';
      var t = parts?[2] ?? '0';
      if (f.length == 1) f = '0$f';
      if (s.length == 1) s = '0$s';
      if (t.length == 1) t = '0$t';
      code = int.tryParse('$f$s$t') ?? 1;
    } catch (_) {
      code = 1;
    }
    final threshold = gates[gate]!;
    return gate == 'isUpperVersion' ? code > threshold : code >= threshold;
  }

  group('PanelVersion.parse', () {
    test('标准三段', () {
      expect(PanelVersion.parse('2.13.9').toString(), '2.13.9');
    });

    test('不足三段视为无法识别，与旧实现的全 false 一致', () {
      expect(PanelVersion.parse('2'), PanelVersion.unknown);
      expect(PanelVersion.parse('2.13'), PanelVersion.unknown);
    });

    test('null 等价于尚未取到版本（2.10.0）', () {
      expect(PanelVersion.parse(null), PanelVersion.notFetched);
      expect(PanelVersion.parse(null).valid, isTrue);
    });

    test('第四段及以后被忽略', () {
      expect(PanelVersion.parse('2.13.9.1').toString(), '2.13.9');
    });

    test('每段只取前导数字，预发布后缀不影响大小', () {
      expect(PanelVersion.parse('2.25.0-rc.8').toString(), '2.25.0');
      expect(PanelVersion.parse('2.17.11-beta').toString(), '2.17.11');
      expect(PanelVersion.parse(' 2.24.0 ').toString(), '2.24.0');
    });

    test('首段无数字时视为无法识别', () {
      for (final raw in ['', 'abc', 'v2.13.0', '.13.1']) {
        expect(PanelVersion.parse(raw), PanelVersion.unknown, reason: raw);
      }
    });

    test('任一段无法识别时整体视为无法识别', () {
      expect(PanelVersion.parse('2.x.1'), PanelVersion.unknown);
      expect(PanelVersion.parse('2.13.'), PanelVersion.unknown);
    });

    test('无法识别的版本所有比较均为 false', () {
      final v = PanelVersion.parse('abc');
      expect(v.isAtLeast(0, 0), isFalse);
      expect(v.isGreaterThan(0, 0), isFalse);
    });

    test('补丁号超过两位时按数值比较', () {
      expect(PanelVersion.parse('2.11.100').isAtLeast(2, 12, 2), isFalse);
      expect(PanelVersion.parse('2.11.100').isAtLeast(2, 11, 100), isTrue);
    });
  });

  group('PanelVersion 比较', () {
    test('isAtLeast 含边界', () {
      final v = PanelVersion.parse('2.13.9');
      expect(v.isAtLeast(2, 13, 9), isTrue);
      expect(v.isAtLeast(2, 13, 10), isFalse);
      expect(v.isAtLeast(2, 12), isTrue);
      expect(v.isAtLeast(3, 0), isFalse);
    });

    test('isGreaterThan 不含边界', () {
      final v = PanelVersion.parse('2.10.13');
      expect(v.isGreaterThan(2, 10, 13), isFalse);
      expect(v.isGreaterThan(2, 10, 12), isTrue);
    });

    test('后缀不影响相等判断', () {
      expect(PanelVersion.parse('2.13.9'), PanelVersion.parse('2.13.9-rc.1'));
    });
  });

  group('SystemBean 各门控的边界', () {
    test('到达阈值即为 true，差一个补丁号为 false', () {
      final cases = <String, (String, String)>{
        'isUpperVersion2_12_2': ('2.12.2', '2.12.1'),
        'isUpperVersion2_13_0': ('2.13.0', '2.12.9'),
        'isUpperVersion2_13_9': ('2.13.9', '2.13.8'),
        'isUpperVersion2_14_0': ('2.14.0', '2.13.9'),
        'isUpperVersion2_14_5': ('2.14.5', '2.14.4'),
        'isUpperVersion2_22_0': ('2.22.0', '2.21.9'),
        'isUpperVersion2_23_0': ('2.23.0', '2.22.9'),
        'isUpperVersion2_24_0': ('2.24.0', '2.23.9'),
      };
      cases.forEach((gate, versions) {
        expect(call(SystemBean(version: versions.$1), gate), isTrue,
            reason: '$gate @ ${versions.$1}');
        expect(call(SystemBean(version: versions.$2), gate), isFalse,
            reason: '$gate @ ${versions.$2}');
      });
    });

    test('isUpperVersion 是严格大于 2.10.13', () {
      expect(SystemBean(version: '2.10.13').isUpperVersion(), isFalse);
      expect(SystemBean(version: '2.10.14').isUpperVersion(), isTrue);
    });
  });

  group('带后缀的版本号', () {
    test('2.25.0-rc.8 不再被当成最低版本，九个门控全部为 true', () {
      final bean = SystemBean.fromJson({'version': '2.25.0-rc.8'});
      for (final gate in gates.keys) {
        expect(call(bean, gate), isTrue, reason: gate);
      }
    });

    test('后缀只被忽略，不会抬高版本', () {
      final beta = SystemBean(version: '2.13.0-beta');
      expect(beta.isUpperVersion2_13_0(), isTrue);
      expect(beta.isUpperVersion2_13_9(), isFalse);
    });
  });

  group('与旧实现的差分', () {
    test('稳定版本号上九个门控的结果逐一对齐', () {
      final versions = <String?>[
        null,
        '2',
        '2.13',
        'v2.13.0',
        '2.x.1',
        '2.13.',
        for (var minor = 8; minor <= 25; minor++)
          for (final patch in [0, 1, 9, 10, 11, 13, 14, 99])
            '2.$minor.$patch',
      ];
      for (final version in versions) {
        final bean = SystemBean(version: version);
        gates.forEach((gate, _) {
          expect(call(bean, gate), legacyCall(version, gate),
              reason: '$gate @ $version');
        });
      }
    });
  });

  group('其它', () {
    test('version 字段被改写后重新解析', () {
      final bean = SystemBean(version: '2.10.0');
      expect(bean.isUpperVersion2_24_0(), isFalse);
      bean.version = '2.24.0';
      expect(bean.isUpperVersion2_24_0(), isTrue);
      expect(bean.isUpperVersion2_23_0(), isTrue);
    });

    test('isAtLeast 可直接用于新增门控', () {
      expect(SystemBean(version: '2.25.0').isAtLeast(2, 25), isTrue);
      expect(SystemBean(version: '2.24.9').isAtLeast(2, 25), isFalse);
    });

    test('JSON 往返保留版本号', () {
      final bean = SystemBean.fromJson(SystemBean(version: '2.24.0').toJson());
      expect(bean.version, '2.24.0');
    });
  });
}
