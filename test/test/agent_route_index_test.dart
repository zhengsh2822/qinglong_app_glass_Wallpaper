import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/agent/agent_route_index.dart';

/// 离线路由索引（find_api）检索逻辑测试。
///
/// 数据文件：assets/agent/openapi_routes.json（官方 146 条路由）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await AgentRouteIndex.instance.ensureLoaded();
  });

  test('按模块列出订阅路由', () {
    final String text = AgentRouteIndex.instance.search(
      '',
      module: 'subscriptions',
    );
    expect(text, contains('/open/subscriptions'));
    // 单次返回上限 8 条
    expect(RegExp(r'^\d+\. ', multiLine: true).allMatches(text).length,
        lessThanOrEqualTo(8));
  });

  test('中文模块别名生效', () {
    final String text = AgentRouteIndex.instance.search('', module: '订阅');
    expect(text, contains('/open/subscriptions'));
  });

  test('关键词命中运行订阅接口', () {
    final String text = AgentRouteIndex.instance.search('运行订阅');
    expect(text, contains('/open/subscriptions/run'));
  });

  test('空查询返回模块概览', () {
    final String text = AgentRouteIndex.instance.search('');
    expect(text, contains('定时任务'));
    expect(text, contains('订阅管理'));
  });

  test('未匹配时给出降级提示', () {
    final String text = AgentRouteIndex.instance.search('zzzz_not_exist');
    expect(text, contains('未匹配'));
  });
}
