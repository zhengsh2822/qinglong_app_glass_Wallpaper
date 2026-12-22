import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/agent/agent_tools.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/http/url.dart';
import 'package:qinglong_app/base/userinfo_viewmodel.dart';
import 'package:qinglong_app/main.dart';
import 'package:qinglong_app/module/home/system_bean.dart';

/// AI 工具执行器（QingLongToolExecutor）。
///
/// 面板接口一律经 Api 调用：这里用假面板把 JSON 信封喂给真实的解码管线
/// （Http.decodeResponse → bean → 执行器格式化），不发起任何网络连接。
/// 断言两件事：各工具打到哪个端点（随面板版本正确分支），以及给模型的文本。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const slot = 7;
  const slotName = '$slot';
  late _FakePanel panel;
  late QingLongToolExecutor executor;
  // 运行/停止任务是写工具，需要资源级 scope「crons」
  late QingLongToolExecutor writer;

  setUp(() {
    QingLongToolExecutor.runLogWaits = const <Duration>[Duration.zero];
    panel = _FakePanel();
    getIt.registerSingleton<Http>(panel, instanceName: slotName);
    getIt.registerSingleton<UserInfoViewModel>(
      UserInfoViewModel(),
      instanceName: slotName,
    );
    getIt.registerSingleton<Url>(Url(slot), instanceName: slotName);
    executor = const QingLongToolExecutor(slot);
    writer = const QingLongToolExecutor(
      slot,
      scopes: <String>{'crons:read', 'crons'},
    );
  });

  tearDown(() {
    QingLongToolExecutor.runLogWaits = const <Duration>[
      Duration(seconds: 4),
      Duration(seconds: 3),
    ];
    getIt
      ..unregister<Http>(instanceName: slotName)
      ..unregister<UserInfoViewModel>(instanceName: slotName)
      ..unregister<Url>(instanceName: slotName);
    if (getIt.isRegistered<SystemBean>(instanceName: slotName)) {
      getIt.unregister<SystemBean>(instanceName: slotName);
    }
  });

  void panelVersion(String version) {
    if (getIt.isRegistered<SystemBean>(instanceName: slotName)) {
      getIt.unregister<SystemBean>(instanceName: slotName);
    }
    getIt.registerSingleton<SystemBean>(
      SystemBean(version: version),
      instanceName: slotName,
    );
  }

  List<Map<String, dynamic>> tasks() => <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 1,
          'name': 'jd_bean.js',
          'command': 'node jd_bean.js',
          'schedule': '0 9 * * *',
          'status': 1,
          'isDisabled': 0,
        },
        <String, dynamic>{
          'id': 2,
          'name': 'jd_fruit.js',
          'command': 'node jd_fruit.js',
          'schedule': '30 */2 * * *',
          'status': 0,
          'isDisabled': 0,
        },
        <String, dynamic>{
          'id': 3,
          'name': 'mt_mission.js',
          'command': 'node mt_mission.js',
          'schedule': '0 8 * * *',
          'status': 2,
          'isDisabled': 1,
          'extra_schedules': <String>['0 20 * * *'],
        },
      ];

  List<Map<String, dynamic>> logTree() => <Map<String, dynamic>>[
        <String, dynamic>{
          'title': '2026-12-19',
          'key': '2026-12-19',
          'type': 'directory',
          'children': <Map<String, dynamic>>[
            <String, dynamic>{
              'title': 'a.log',
              'value': '2026-12-19 10:00:01',
              'key': '2026-12-19/a.log',
              'type': 'file',
            },
          ],
        },
        <String, dynamic>{
          'title': '2026-12-20',
          'key': '2026-12-20',
          'type': 'directory',
          'children': <Map<String, dynamic>>[
            <String, dynamic>{
              'title': 'b.log',
              'value': '2026-12-20 09:00:01',
              'key': '2026-12-20/b.log',
              'type': 'file',
            },
          ],
        },
      ];

  group('list_tasks', () {
    test('2.13.9+ 面板走新任务接口（searchText + 分页参数），本地模糊匹配', () async {
      panelVersion('2.17.11');
      panel.routes['GET /api/crons'] = (_, __) => tasks();

      final out = await executor.execute('list_tasks', <String, dynamic>{
        'search': 'JD',
        'limit': 10,
      });

      expect(panel.requests.single, contains('searchText'));
      expect(panel.requests.single, isNot(contains('searchValue')));
      expect(panel.requests.single, contains('size: 10000'));
      expect(out, contains('共 2 个任务'));
      expect(out, contains('id=1｜jd_bean.js'));
      expect(out, contains('id=2｜jd_fruit.js'));
      expect(out, contains('空闲中'));
      expect(out, contains('运行中'));
      expect(out, isNot(contains('mt_mission')));
    });

    test('旧面板走旧任务接口（searchValue）', () async {
      panelVersion('2.10.13');
      panel.routes['GET /api/crons'] = (_, __) => tasks();

      final out = await executor.execute('list_tasks', <String, dynamic>{});

      expect(panel.requests.single, contains('searchValue'));
      expect(out, contains('共 3 个任务'));
    });

    test('分页与状态文案', () async {
      panelVersion('2.17.11');
      panel.routes['GET /api/crons'] = (_, __) => tasks();

      final page2 = await executor.execute('list_tasks', <String, dynamic>{
        'limit': 2,
        'page': 2,
      });
      expect(page2, contains('第 2 页，本页 1 条'));
      expect(page2, contains('id=3｜mt_mission.js'));
      expect(page2, contains('已禁用'));
      expect(page2, contains('附加定时：0 20 * * *'));

      final beyond = await executor.execute('list_tasks', <String, dynamic>{
        'page': 5,
      });
      expect(beyond, contains('本页 0 条'));
    });

    test('没有匹配任务与面板无任务', () async {
      panelVersion('2.17.11');
      panel.routes['GET /api/crons'] = (_, __) => tasks();
      expect(
        await executor.execute('list_tasks', <String, dynamic>{'search': 'zzz'}),
        '没有名称包含「zzz」的任务。',
      );

      panel.routes['GET /api/crons'] = (_, __) => <Object>[];
      expect(
        await executor.execute('list_tasks', <String, dynamic>{}),
        '当前面板没有任务。',
      );
    });

    test('应用授权登录的账号走 /open 路由', () async {
      panelVersion('2.17.11');
      panel.routes['GET /open/crons'] = (_, __) => tasks();
      getIt.unregister<UserInfoViewModel>(instanceName: slotName);
      getIt.registerSingleton<UserInfoViewModel>(
        UserInfoViewModel(useSecret: true),
        instanceName: slotName,
      );

      final out = await executor.execute('list_tasks', <String, dynamic>{});

      expect(panel.requests.single, startsWith('GET /open/crons'));
      expect(out, contains('共 3 个任务'));
    });
  });

  group('task_log / run_task', () {
    test('task_log 读日志正文端点 /crons/:id/log，不是日志文件清单', () async {
      panelVersion('2.17.11');
      panel.routes['GET /api/crons/5/log'] = (_, __) =>
          'line 1\nline 2\n任务结束\n';

      final out = await executor.execute('task_log', <String, dynamic>{'id': 5});

      expect(panel.requests.single, startsWith('GET /api/crons/5/log'));
      expect(out, contains('任务结束'));
      expect(
        panel.requests.where((r) => r.contains('/logs')),
        isEmpty,
        reason: '日志文件清单接口 /crons/:id/logs 不应被调用',
      );
    });

    test('task_log 空日志给出明确说明', () async {
      panel.routes['GET /api/crons/5/log'] = (_, __) => '  ';
      final out = await executor.execute('task_log', <String, dynamic>{'id': 5});
      expect(out, '日志为空。');
    });

    test('run_task 以字符串 id 提交，并补读任务日志', () async {
      panel.routes['PUT /api/crons/run'] = (_, __) => <String, dynamic>{};
      panel.routes['GET /api/crons/5/log'] = (_, __) => 'started\n done';

      final out = await writer.execute('run_task', <String, dynamic>{
        'id': 5,
        'name': 'demo',
      });

      expect(panel.requests.first, startsWith('PUT /api/crons/run'));
      expect(panel.requests.first, contains('["5"]'));
      expect(panel.requests.last, startsWith('GET /api/crons/5/log'));
      expect(out, contains('任务已提交运行'));
      expect(out, contains('done'));
    });

    test('run_task 读不到日志时如实说明', () async {
      panel.routes['PUT /api/crons/run'] = (_, __) => <String, dynamic>{};
      panel.routes['GET /api/crons/5/log'] = (_, __) => '';

      final out = await writer.execute('run_task', <String, dynamic>{'id': 5});

      expect(out, contains('暂时读不到日志'));
    });
  });

  group('版本门控', () {
    test('旧面板不支持运行实例：不发请求，直接说明版本要求', () async {
      panelVersion('2.17.11');

      final out = await executor
          .execute('task_instances', <String, dynamic>{'id': 5});

      expect(out, contains('不支持任务运行实例'));
      expect(out, contains('2.22.0'));
      expect(panel.requests, isEmpty);
    });

    test('2.22+ 面板读取运行实例', () async {
      panelVersion('2.22.0');
      panel.routes['GET /api/crons/5/instances'] = (_, __) =>
          <String, dynamic>{'instances': <Object>[]};

      final out = await executor
          .execute('task_instances', <String, dynamic>{'id': 5});

      expect(panel.requests.single, startsWith('GET /api/crons/5/instances'));
      expect(out, contains('"instances"'));
    });

    test('预发布版本号 2.25.0-rc.8 按新版本处理', () async {
      panelVersion('2.25.0-rc.8');
      panel.routes['GET /api/crons/5/instances'] = (_, __) =>
          <String, dynamic>{};

      final out = await executor
          .execute('task_instances', <String, dynamic>{'id': 5});

      expect(panel.requests.single, startsWith('GET /api/crons/5/instances'));
      expect(out, isNot(contains('不支持')));
    });

    test('槽位未登记面板版本时按最低版本处理', () async {
      final out = await executor
          .execute('task_instances', <String, dynamic>{'id': 5});
      expect(out, contains('不支持任务运行实例'));
      expect(panel.requests, isEmpty);
    });

    test('read_log 按面板版本选择日志详情接口', () async {
      panel.routes['GET /api/logs'] = (_, __) => logTree();

      panelVersion('2.17.11');
      panel.routes['GET /api/logs/a.log?path=2026-12-19'] = (_, __) => 'old api';
      expect(
        await executor.execute('read_log', <String, dynamic>{
          'keyword': 'a.log',
          'date': '2026-12-19',
        }),
        contains('old api'),
      );
      expect(
        panel.requests.last,
        startsWith('GET /api/logs/a.log?path=2026-12-19'),
      );

      panel.requests.clear();
      panelVersion('2.24.0');
      panel.routes['GET /api/logs/detail'] = (query, __) =>
          'new api ${query['file']} ${query['path']}';
      expect(
        await executor.execute('read_log', <String, dynamic>{
          'keyword': 'a.log',
          'date': '2026-12-19',
        }),
        contains('new api a.log 2026-12-19'),
      );
    });

    test('read_log 给了 file 时不再拉日志清单', () async {
      panelVersion('2.24.0');
      panel.routes['GET /api/logs/detail'] = (query, __) => 'body ${query['file']}';

      final out = await executor.execute('read_log', <String, dynamic>{
        'file': '2026-12-19/a.log',
      });

      expect(panel.requests.single, startsWith('GET /api/logs/detail'));
      expect(out, contains('body a.log'));
    });

    test('read_log 找不到匹配文件', () async {
      panelVersion('2.17.11');
      panel.routes['GET /api/logs'] = (_, __) => logTree();
      final out = await executor.execute('read_log', <String, dynamic>{
        'keyword': 'nothing',
      });
      expect(out, contains('没有找到匹配的日志文件'));
    });
  });

  group('list_logs / list_envs / list_scripts', () {
    test('list_logs 把目录树拍平并按时间倒序', () async {
      panelVersion('2.17.11');
      panel.routes['GET /api/logs'] = (_, __) => logTree();

      final out = await executor.execute('list_logs', <String, dynamic>{});

      expect(out, contains('共 2 个日志文件'));
      final a = out.indexOf('2026-12-19/a.log');
      final b = out.indexOf('2026-12-20/b.log');
      expect(a, greaterThanOrEqualTo(0));
      expect(b, lessThan(a));
      expect(out, contains('2026-12-19 10:00:01'));

      final filtered = await executor
          .execute('list_logs', <String, dynamic>{'keyword': 'b.log'});
      expect(filtered, contains('共 1 个日志文件'));
      expect(filtered, isNot(contains('a.log')));
    });

    test('list_envs 只输出元数据，绝不携带 value', () async {
      panel.routes['GET /api/envs'] = (_, __) => <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 11,
              'name': 'JD_COOKIE',
              'value': 'pt_key=SECRET_VALUE_123;pt_pin=x;',
              'remarks': '账号1',
              'status': 0,
            },
            <String, dynamic>{
              'id': 12,
              'name': 'JD_UA',
              'value': 'ua',
              'remarks': '',
              'status': 1,
            },
          ];

      final out = await executor.execute('list_envs', <String, dynamic>{});

      expect(panel.requests.single, startsWith('GET /api/envs'));
      expect(out, contains('共 2 个环境变量'));
      expect(out, contains('id=11｜JD_COOKIE｜已启用'));
      expect(out, contains('备注：账号1'));
      expect(out, contains('id=12｜JD_UA｜已禁用'));
      expect(out, isNot(contains('SECRET_VALUE_123')));
      expect(out, isNot(contains('pt_key')));
    });

    test('list_envs 支持按名称与备注搜索', () async {
      panel.routes['GET /api/envs'] = (_, __) => <Map<String, dynamic>>[
            <String, dynamic>{'id': 1, 'name': 'A', 'remarks': '第一个'},
            <String, dynamic>{'id': 2, 'name': 'B', 'remarks': '第二个'},
          ];
      final out = await executor
          .execute('list_envs', <String, dynamic>{'search': '第二'});
      expect(out, contains('id=2｜B'));
      expect(out, isNot(contains('id=1')));
    });

    test('list_scripts 拍平目录树，目录以 / 结尾，不读正文', () async {
      panelVersion('2.17.11');
      panel.routes['GET /api/scripts'] = (_, __) => <Map<String, dynamic>>[
            <String, dynamic>{
              'key': 'scripts',
              'title': 'scripts',
              'type': 'directory',
              'children': <Map<String, dynamic>>[
                <String, dynamic>{'key': 'scripts/a.js', 'title': 'a.js'},
                <String, dynamic>{
                  'key': 'scripts/sub',
                  'title': 'sub',
                  'type': 'directory',
                  'children': <Map<String, dynamic>>[
                    <String, dynamic>{'key': 'scripts/sub/b.py', 'title': 'b.py'},
                  ],
                },
              ],
            },
          ];

      final out = await executor.execute('list_scripts', <String, dynamic>{});

      expect(panel.requests.single, startsWith('GET /api/scripts'));
      expect(out, contains('scripts/  (目录)'));
      expect(out, contains('scripts/a.js  (脚本)'));
      expect(out, contains('scripts/sub/  (目录)'));
      expect(out, contains('scripts/sub/b.py  (脚本)'));
      expect(panel.requests.single, isNot(contains('detail')));
    });
  });

  group('dashboard 与其它', () {
    final cases = <String, String>{
      'today_runs': '/api/dashboard/top-count',
      'today_successes': '/api/dashboard/successes',
      'today_failures': '/api/dashboard/failures',
      'runtime_status': '/api/dashboard/runtime',
      'label_stats': '/api/dashboard/labels',
    };

    cases.forEach((tool, path) {
      test('$tool → $path', () async {
        panel.routes['GET $path'] = (_, __) => <String, dynamic>{'ok': 1};
        final out = await executor.execute(tool, <String, dynamic>{});
        expect(panel.requests.single, startsWith('GET $path'));
        expect(out, contains('"ok"'));
      });
    });

    test('task_trend 透传天数', () async {
      panel.routes['GET /api/dashboard/trend'] = (query, __) => query['days'] ?? '';
      final out = await executor
          .execute('task_trend', <String, dynamic>{'days': '30'});
      expect(panel.requests.single, contains('days: 30'));
      expect(out, contains('30'));
    });

    test('server_status 读取系统信息', () async {
      panel.routes['GET /api/system'] = (_, __) =>
          <String, dynamic>{'version': '2.17.11'};
      final out = await executor.execute('server_status', <String, dynamic>{});
      expect(panel.requests.single, startsWith('GET /api/system'));
      expect(out, contains('2.17.11'));
    });

    test('stop_task', () async {
      panel.routes['PUT /api/crons/stop'] = (_, __) => <String, dynamic>{};
      final out = await writer
          .execute('stop_task', <String, dynamic>{'id': 9, 'name': 'x'});
      expect(panel.requests.single, contains('PUT /api/crons/stop'));
      expect(panel.requests.single, contains('["9"]'));
      expect(out, '已提交停止请求。');
    });

    test('业务码失败时透传 code 与 message', () async {
      panel.routes['PUT /api/crons/stop'] = (_, __) => _Fail(400, '任务不存在');
      final out = await writer.execute('stop_task', <String, dynamic>{'id': 9});
      expect(out, '调用失败(code=400)：任务不存在');
    });

    test('未知工具与未授权 scope', () async {
      expect(await executor.execute('no_such_tool', <String, dynamic>{}),
          '未知工具：no_such_tool');
      const readOnly = QingLongToolExecutor(slot, scopes: <String>{'crons:read'});
      final out = await readOnly
          .execute('list_envs', <String, dynamic>{});
      expect(out, contains('scope'));
      expect(panel.requests, isEmpty);
    });
  });
}

class _Fail {
  const _Fail(this.code, this.message);
  final int code;
  final String message;
}

typedef _Handler = Object? Function(Map<String, String?> query, dynamic body);

/// 假面板：记录请求，并把手写的 data 包成标准信封后走真实解码。
class _FakePanel extends Http {
  _FakePanel() : super('http://panel.test', 7);

  final List<String> requests = <String>[];
  final Map<String, _Handler> routes = <String, _Handler>{};

  @override
  Future<HttpResponse<T>> get<T>(
    String uri,
    Map<String, String?>? json, {
    bool compute = true,
    String serializationName = "data",
    bool useCache = true,
    Duration? ttl,
    bool reloginRetry = false,
    bool wholeResponse = false,
  }) =>
      _respond<T>('GET', uri, json, null, serializationName);

  @override
  Future<HttpResponse<T>> put<T>(
    String uri,
    dynamic json, {
    bool compute = true,
    String serializationName = "data",
    bool reloginRetry = false,
    bool rawResponse = false,
    Duration? receiveTimeout,
  }) =>
      _respond<T>('PUT', uri, null, json, serializationName);

  Future<HttpResponse<T>> _respond<T>(
    String method,
    String uri,
    Map<String, String?>? query,
    dynamic body,
    String serializationName,
  ) {
    requests.add(
      '$method $uri ${query ?? ''}${body != null ? ' body=${jsonEncode(body)}' : ''}',
    );
    final handler = routes['$method $uri'];
    final Object? data = handler == null ? const _Fail(404, '接口不存在') : handler(query ?? const {}, body);
    final envelope = data is _Fail
        ? <String, dynamic>{'code': data.code, 'message': data.message}
        : <String, dynamic>{'code': 200, 'data': data};
    return Future<HttpResponse<T>>.value(
      Http.decodeResponse<T>(
        Response<dynamic>(
          requestOptions: RequestOptions(path: uri),
          statusCode: 200,
          data: jsonEncode(envelope),
        ),
        serializationName,
        true,
      ),
    );
  }
}
