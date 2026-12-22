import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/base/http/entries_loader.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/module/env/env_bean.dart';
import 'package:qinglong_app/module/home/system_bean.dart';
import 'package:qinglong_app/module/task/task_bean.dart';
import 'package:qinglong_app/module/task/task_viewmodel.dart';

/// 青龙 2.25.0 正式版适配的纯逻辑测试：
/// - 2.25 版本门控
/// - TaskBean 新增字段（nextRunTime / skip_if_pending / max_queue_wait / catchup_seconds）
/// - 手动运行返回的 overlap 跳过解析
/// - 环境变量保留名规则（对齐后端 back/shared/taskEnvName.ts）
/// - /logs/entries、/scripts/entries 分页拉取
void main() {
  group('2.25 版本门控', () {
    test('2.25.0 正式版 / rc / 更高版本判定为 2.25+', () {
      expect(SystemBean(version: '2.25.0').isUpperVersion2_25_0(), isTrue);
      expect(SystemBean(version: '2.25.0-rc.8').isUpperVersion2_25_0(), isTrue);
      expect(SystemBean(version: '2.25.1').isUpperVersion2_25_0(), isTrue);
      expect(SystemBean(version: '2.26.0').isUpperVersion2_25_0(), isTrue);
    });

    test('2.24.x 与无法识别的版本为 false', () {
      expect(SystemBean(version: '2.24.0').isUpperVersion2_25_0(), isFalse);
      expect(SystemBean(version: '2.24.9').isUpperVersion2_25_0(), isFalse);
      expect(SystemBean(version: 'abc').isUpperVersion2_25_0(), isFalse);
      expect(SystemBean(version: null).isUpperVersion2_25_0(), isFalse);
    });
  });

  group('TaskBean 2.25 字段', () {
    test('解析 nextRunTime 与三个调度选项', () {
      final bean = TaskBean.fromJson({
        'name': 't',
        'command': 'task a.js',
        'schedule': '0 8 * * *',
        'nextRunTime': 1797758400000,
        'skip_if_pending': true,
        'max_queue_wait': 60,
        'catchup_seconds': 300,
      });
      expect(bean.nextRunTime, 1797758400000);
      expect(bean.skipIfPending, isTrue);
      expect(bean.maxQueueWait, 60);
      expect(bean.catchupSeconds, 300);
    });

    test('老面板缺字段时为 null，toJson 不输出空字段', () {
      final bean = TaskBean.fromJson({
        'name': 't',
        'command': 'task a.js',
        'schedule': '0 8 * * *',
      });
      expect(bean.nextRunTime, isNull);
      expect(bean.skipIfPending, isNull);
      expect(bean.maxQueueWait, isNull);
      expect(bean.catchupSeconds, isNull);
      final json = bean.toJson();
      expect(json.containsKey('nextRunTime'), isFalse);
      expect(json.containsKey('skip_if_pending'), isFalse);
      expect(json.containsKey('max_queue_wait'), isFalse);
      expect(json.containsKey('catchup_seconds'), isFalse);
    });
  });

  group('手动运行返回解析（PUT /crons/run）', () {
    test('统计 state=skipped 的条数', () {
      final String json = jsonEncode([
        {'taskId': 1, 'triggerId': 'a-1', 'state': 'queued', 'reason': null},
        {
          'taskId': 2,
          'triggerId': 'a-2',
          'state': 'skipped',
          'reason': 'overlap',
        },
        {'taskId': 3, 'triggerId': 'a-3', 'state': 'skipped', 'reason': 'overlap'},
      ]);
      expect(TaskViewModel.parseRunSkippedCount(json), 2);
    });

    test('全部受理 / 老面板空响应 / 非数组均为 0', () {
      expect(
        TaskViewModel.parseRunSkippedCount(
          jsonEncode([
            {
              'taskId': 1,
              'triggerId': 'a-1',
              'state': 'queued',
              'reason': null,
            },
          ]),
        ),
        0,
      );
      expect(TaskViewModel.parseRunSkippedCount(null), 0);
      expect(TaskViewModel.parseRunSkippedCount(''), 0);
      expect(TaskViewModel.parseRunSkippedCount('{}'), 0);
      expect(TaskViewModel.parseRunSkippedCount('not json'), 0);
    });
  });

  group('环境变量名称校验（2.25 后端保留名规则）', () {
    test('普通名称与允许的 QL 客户端变量', () {
      expect(EnvBean.isAllowedTaskEnvName('JD_COOKIE'), isTrue);
      expect(EnvBean.isAllowedTaskEnvName('_PRIVATE'), isTrue);
      expect(EnvBean.isAllowedTaskEnvName('my_var_2'), isTrue);
      expect(EnvBean.isAllowedTaskEnvName('QL_URL'), isTrue);
      expect(EnvBean.isAllowedTaskEnvName('QL_ACCESS_TOKEN'), isTrue);
      expect(EnvBean.isAllowedTaskEnvName('QL_CLIENT_ID'), isTrue);
      expect(EnvBean.isAllowedTaskEnvName('QL_CLIENT_SECRET'), isTrue);
    });

    test('保留名（大小写不敏感）、保留前缀与非法字符被拒绝', () {
      expect(EnvBean.isAllowedTaskEnvName('PATH'), isFalse);
      expect(EnvBean.isAllowedTaskEnvName('home'), isFalse);
      expect(EnvBean.isAllowedTaskEnvName('TASK_BEFORE'), isFalse);
      expect(EnvBean.isAllowedTaskEnvName('NODE_OPTIONS'), isFalse);
      expect(EnvBean.isAllowedTaskEnvName('QL_FOO'), isFalse);
      expect(EnvBean.isAllowedTaskEnvName('BASH_X'), isFalse);
      expect(EnvBean.isAllowedTaskEnvName('PYTHONPATH'), isFalse);
      expect(EnvBean.isAllowedTaskEnvName('LD_PRELOAD'), isFalse);
      expect(EnvBean.isAllowedTaskEnvName('GIT_CONFIG_X'), isFalse);
      expect(EnvBean.isAllowedTaskEnvName('FILE_X'), isFalse);
      expect(EnvBean.isAllowedTaskEnvName('1ABC'), isFalse);
      expect(EnvBean.isAllowedTaskEnvName('A-B'), isFalse);
      expect(EnvBean.isAllowedTaskEnvName(''), isFalse);
      expect(EnvBean.isAllowedTaskEnvName(null), isFalse);
    });

    test('列表 securityBlocked 字段解析', () {
      final blocked = EnvBean.fromJson({
        'name': 'PATH',
        'value': '/bin',
        'securityBlocked': true,
      });
      expect(blocked.securityBlocked, isTrue);
      final ok = EnvBean.fromJson({'name': 'A', 'value': '1'});
      expect(ok.securityBlocked, isNull);
    });
  });

  group('目录分页 entries 拉取', () {
    test('沿 next 游标翻页并合并全部条目', () async {
      int calls = 0;
      final result = await fetchAllDirectoryEntries(({
        String path = '',
        String? after,
        String search = '',
        bool? folders,
      }) async {
        calls++;
        if (after == null) {
          return HttpResponse<String>(
            success: true,
            code: 200,
            bean: jsonEncode({
              'data': [
                {'title': '2026-12-20', 'key': '2026-12-20', 'type': 'directory'},
                {'title': 'a.log', 'key': 'a.log', 'type': 'file'},
              ],
              'next': '1a.log',
              'versions': <List<dynamic>>[],
            }),
          );
        }
        return HttpResponse<String>(
          success: true,
          code: 200,
          bean: jsonEncode({
            'data': [
              {'title': 'b.log', 'key': 'b.log', 'type': 'file'},
            ],
            'next': null,
            'versions': <List<dynamic>>[],
          }),
        );
      });
      expect(calls, 2);
      expect(result.error, isNull);
      expect(result.rows.map((e) => e['title']).toList(), [
        '2026-12-20',
        'a.log',
        'b.log',
      ]);
    });

    test('真实服务端响应（data/next/versions 平铺）开启 wholeResponse 后保留游标', () async {
      int calls = 0;
      final result = await fetchAllDirectoryEntries(({
        String path = '',
        String? after,
        String search = '',
        bool? folders,
      }) async {
        calls++;
        final body = calls == 1
            ? '{"code":200,"data":[{"title":"a.js","key":"a.js","type":"file"}],"next":"1a.js","versions":[["","1:2"]]}'
            : '{"code":200,"data":[{"title":"b.js","key":"b.js","type":"file"}],"next":null,"versions":[["","1:2"]]}';
        return Http.decodeResponse<String>(
          Response<dynamic>(
            requestOptions: RequestOptions(path: '/api/scripts/entries'),
            statusCode: 200,
            data: body,
          ),
          'data',
          true,
          wholeResponse: true,
        );
      });
      expect(calls, 2);
      expect(result.error, isNull);
      expect(result.rows.map((e) => e['title']).toList(), ['a.js', 'b.js']);
    });

    test('兼容已解包为纯数组的 data（无游标）', () async {
      final result = await fetchAllDirectoryEntries(({
        String path = '',
        String? after,
        String search = '',
        bool? folders,
      }) async {
        return HttpResponse<String>(
          success: true,
          code: 200,
          bean: jsonEncode([
            {'title': 'x.js', 'key': 'x.js', 'type': 'file'},
          ]),
        );
      });
      expect(result.error, isNull);
      expect(result.rows.single['title'], 'x.js');
    });

    test('请求失败返回错误与已拿到的条目', () async {
      final result = await fetchAllDirectoryEntries(({
        String path = '',
        String? after,
        String search = '',
        bool? folders,
      }) async {
        return HttpResponse<String>(
          success: false,
          code: 500,
          message: 'boom',
        );
      });
      expect(result.rows, isEmpty);
      expect(result.error, 'boom');
    });
  });
}
