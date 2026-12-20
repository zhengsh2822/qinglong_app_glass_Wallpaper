import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/base/sp_const.dart';
import 'package:qinglong_app/module/home/panel_version_history.dart';
import 'package:qinglong_app/utils/sp_utils.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String hostA = 'https://a.example.com';
  const String hostB = 'http://192.168.1.2:5700';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SpUtil.getInstance();
    // SpUtil 是单例，第二次起 getInstance 不会重建：显式清空本用例用到的 key
    await SpUtil.putString(spVersioCodeHistory, '[]');
  });

  group('PanelVersionHistory', () {
    test('没有记录时返回 null', () {
      expect(PanelVersionHistory.lookup(hostA), isNull);
      expect(PanelVersionHistory.lookup(null), isNull);
      expect(PanelVersionHistory.lookup(''), isNull);
    });

    test('记录后可以查到（前后空白会被去掉）', () {
      PanelVersionHistory.record(hostA, ' 2.17.12 ');
      expect(PanelVersionHistory.lookup(hostA), '2.17.12');
    });

    test('同一面板再次记录会覆盖旧的，只留一条且是最新值', () {
      PanelVersionHistory.record(hostA, '2.10.13');
      PanelVersionHistory.record(hostA, '2.17.12');

      expect(PanelVersionHistory.lookup(hostA), '2.17.12');
      final List<dynamic> stored = _stored();
      expect(stored, hasLength(1));
      expect(stored.single, {'host': hostA, 'version': '2.17.12'});
    });

    test('不同面板互不影响', () {
      PanelVersionHistory.record(hostA, '2.17.12');
      PanelVersionHistory.record(hostB, '2.11.1');

      expect(PanelVersionHistory.lookup(hostA), '2.17.12');
      expect(PanelVersionHistory.lookup(hostB), '2.11.1');
      expect(_stored(), hasLength(2));
    });

    test('兼容旧版追加的多条记录：取最后一条', () {
      // 旧版本每次都追加：前一条是取失败时写进去的兜底值，后一条才是真实版本
      SpUtil.putString(spVersioCodeHistory, jsonEncode([
        {'host': hostA, 'version': '2.10.13'},
        {'host': hostB, 'version': '2.11.1'},
        {'host': hostA, 'version': '2.17.12'},
      ]));

      expect(PanelVersionHistory.lookup(hostA), '2.17.12');
      expect(PanelVersionHistory.lookup(hostB), '2.11.1');
    });

    test('旧版多条记录之后再记录：该地址的旧条目全部清掉，别的地址保留', () {
      SpUtil.putString(spVersioCodeHistory, jsonEncode([
        {'host': hostA, 'version': '2.10.13'},
        {'host': hostB, 'version': '2.11.1'},
        {'host': hostA, 'version': '2.17.12'},
      ]));

      PanelVersionHistory.record(hostA, '2.18.0');

      expect(PanelVersionHistory.lookup(hostA), '2.18.0');
      expect(PanelVersionHistory.lookup(hostB), '2.11.1');
      expect(_stored(), hasLength(2));
    });

    test('旧记录里的空版本号不算数，继续往后找', () {
      SpUtil.putString(spVersioCodeHistory, jsonEncode([
        {'host': hostA, 'version': ''},
        {'host': hostA, 'version': '  '},
        {'host': hostA, 'version': '2.16.0'},
      ]));

      expect(PanelVersionHistory.lookup(hostA), '2.16.0');
    });

    test('空地址或空版本号不会被记录', () {
      PanelVersionHistory.record('', '2.17.12');
      PanelVersionHistory.record(null, '2.17.12');
      PanelVersionHistory.record(hostA, '   ');

      expect(_stored(), isEmpty);
      expect(PanelVersionHistory.lookup(hostA), isNull);
    });

    test('存储内容损坏时当作没有记录，不抛异常，且下一次记录会覆盖修复', () {
      SpUtil.putString(spVersioCodeHistory, '{不是数组');

      expect(PanelVersionHistory.lookup(hostA), isNull);

      PanelVersionHistory.record(hostA, '2.17.12');
      expect(PanelVersionHistory.lookup(hostA), '2.17.12');
    });

    test('数组里的非对象项被忽略', () {
      SpUtil.putString(spVersioCodeHistory, jsonEncode([
        'junk',
        42,
        {'host': hostA, 'version': '2.15.3'},
      ]));

      expect(PanelVersionHistory.lookup(hostA), '2.15.3');
    });
  });
}

List<dynamic> _stored() {
  final String json = SpUtil.getString(spVersioCodeHistory, defValue: '[]');
  return jsonDecode(json) as List<dynamic>;
}
