import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:qinglong_app/agent/agent_capability.dart';
import 'package:qinglong_app/agent/agent_protocol.dart';
import 'package:qinglong_app/agent/agent_route_index.dart';
import 'package:qinglong_app/base/http/api.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/http/url.dart';
import 'package:qinglong_app/base/ui/tree/models/script_data.dart';
import 'package:qinglong_app/base/userinfo_viewmodel.dart';
import 'package:qinglong_app/main.dart' show getIt;
import 'package:qinglong_app/module/env/env_bean.dart';
import 'package:qinglong_app/module/home/system_bean.dart';
import 'package:qinglong_app/module/others/task_log/task_log_bean.dart';
import 'package:qinglong_app/module/task/task_bean.dart';

const Map<String, dynamic> _emptySchema = <String, dynamic>{
  'type': 'object',
  'properties': <String, dynamic>{},
  'required': <String>[],
};

Map<String, dynamic> _schema(
  Map<String, dynamic> properties, [
  List<String> required = const <String>[],
]) =>
    <String, dynamic>{
      'type': 'object',
      'properties': properties,
      'required': required,
    };

const Map<String, dynamic> _stringProp = <String, dynamic>{'type': 'string'};
const Map<String, dynamic> _intProp = <String, dynamic>{
  'type': 'integer',
  'minimum': 1,
};

/// 工具注册表：资源级工具，不是脚本级命令。
/// 新上传的脚本只是 crons / scripts 资源里的一条数据，
/// list_tasks(search) + run_task(id) 的通用组合即可覆盖，零新增代码。
/// 「今天运行了哪些任务」这类问题由 dashboard 系列工具提供真实数据，
/// 不需要用户改写问法。
class AgentToolRegistry {
  AgentToolRegistry._();

  static final List<AgentTool> all = <AgentTool>[
    const AgentTool(
      name: 'server_status',
      description: '读取青龙面板系统信息与当前状态。',
      parameters: _emptySchema,
      requiresConfirmation: false,
      readOnly: true,
    ),
    AgentTool(
      name: 'list_tasks',
      description: '按任务名称模糊搜索「任务定义」列表。只在需要定位某个脚本/任务、或需要查看任务配置时使用；不要用它回答「今天运行了哪些任务」。',
      parameters: _schema(<String, dynamic>{
        'search': _stringProp,
        'page': _intProp,
        'limit': _intProp,
      }),
      requiresConfirmation: false,
      readOnly: true,
    ),
    const AgentTool(
      name: 'today_runs',
      description: '今日运行次数最多的任务 Top 列表。用户问「今天运行了哪些任务 / 今天跑了什么 / 今日执行概况」时必须优先用它。',
      parameters: _emptySchema,
      requiresConfirmation: false,
      readOnly: true,
    ),
    const AgentTool(
      name: 'today_successes',
      description: '今日成功执行的任务明细。回答「今天哪些任务成功了」时使用。',
      parameters: _emptySchema,
      requiresConfirmation: false,
      readOnly: true,
    ),
    const AgentTool(
      name: 'today_failures',
      description: '今日失败任务明细（按失败次数降序）。回答「今天有哪些任务失败 / 失败的原因」时使用。',
      parameters: _emptySchema,
      requiresConfirmation: false,
      readOnly: true,
    ),
    const AgentTool(
      name: 'runtime_status',
      description: '实时运行态：运行中/排队中的任务、正在运行的实例、24 小时未运行的任务。回答「现在有什么在跑」时使用。',
      parameters: _emptySchema,
      requiresConfirmation: false,
      readOnly: true,
    ),
    AgentTool(
      name: 'task_trend',
      description: '近 N 日任务执行趋势。回答「最近几天运行情况」时使用。',
      parameters: _schema(<String, dynamic>{'days': _intProp}),
      requiresConfirmation: false,
      readOnly: true,
    ),
    const AgentTool(
      name: 'label_stats',
      description: '按标签统计的任务执行情况。回答「各标签跑得怎么样」时使用。',
      parameters: _emptySchema,
      requiresConfirmation: false,
      readOnly: true,
    ),
    AgentTool(
      name: 'task_instances',
      description: '指定任务的运行实例列表。需要看某个任务今天的执行实例时用。',
      parameters: _schema(<String, dynamic>{'id': _stringProp},
          const <String>['id']),
      requiresConfirmation: false,
      readOnly: true,
    ),
    AgentTool(
      name: 'list_envs',
      description: '列出环境变量元数据（值会被脱敏）。',
      parameters: _schema(<String, dynamic>{
        'search': _stringProp,
        'limit': _intProp,
      }),
      requiresConfirmation: false,
      readOnly: true,
    ),
    AgentTool(
      name: 'list_scripts',
      description: '列出脚本与目录元数据，不读取正文。',
      parameters: _schema(<String, dynamic>{'limit': _intProp}),
      requiresConfirmation: false,
      readOnly: true,
    ),
    AgentTool(
      name: 'task_log',
      description: '读取指定任务的最新运行日志正文（不是日志文件清单，只保留尾部）。'
          '用户问「某任务跑了什么 / 成功还是失败 / 报了什么错」时用它。',
      parameters: _schema(<String, dynamic>{'id': _stringProp},
          const <String>['id']),
      requiresConfirmation: false,
      readOnly: true,
    ),
    AgentTool(
      name: 'list_logs',
      description: '列出青龙的日志文件（按时间倒序），用于查找历史某次运行的日志。keyword 可过滤任务名。',
      parameters: _schema(<String, dynamic>{
        'keyword': _stringProp,
        'limit': _intProp,
      }),
      requiresConfirmation: false,
      readOnly: true,
    ),
    AgentTool(
      name: 'read_log',
      description: '读取日志正文（保留尾部）。'
          'file 可留空，改传 keyword（任务名）与 date（如 2026-11-13）自动找最新匹配的日志。',
      parameters: _schema(<String, dynamic>{
        'file': _stringProp,
        'keyword': _stringProp,
        'date': _stringProp,
      }),
      requiresConfirmation: false,
      readOnly: true,
    ),
    AgentTool(
      name: 'find_api',
      description: '检索青龙 OpenAPI 路由表（离线内置，146 条）。'
          '现有工具覆盖不到的需求（订阅、应用、依赖、配置、通知、系统设置等），'
          '先用它按关键词或模块查可用接口，再按返回的 method/path 调 open_api；'
          '禁止凭记忆猜 path。',
      parameters: _schema(<String, dynamic>{
        'query': _stringProp,
        'module': _stringProp,
      }),
      requiresConfirmation: false,
      readOnly: true,
    ),
    AgentTool(
      name: 'open_api',
      description: '通用青龙 OpenAPI 请求，仅在现有工具覆盖不到时用'
          '（订阅、应用、依赖、配置、通知日志等）。path 如 crons/views、'
          'subscriptions、apps、envs、configs、scripts、dependencies、'
          'system、dashboard、logs、users，不要带 /open 前缀；写操作会先确认。',
      parameters: _schema(<String, dynamic>{
        'method': _stringProp,
        'path': _stringProp,
        'query': <String, dynamic>{'type': 'object'},
        'body': <String, dynamic>{'type': 'object'},
      }, const <String>['method', 'path']),
      // 实际是否确认由 backend 按 method 判断（GET 直接读）。
      requiresConfirmation: true,
      readOnly: false,
    ),
    AgentTool(
      name: 'run_task',
      description: '运行一个定时任务。调用时必须把任务名称放进 name，便于用户确认；需要用户确认后才会执行。',
      parameters: _schema(
          <String, dynamic>{'id': _intProp, 'name': _stringProp},
          const <String>['id']),
      requiresConfirmation: true,
      readOnly: false,
    ),
    AgentTool(
      name: 'stop_task',
      description: '停止一个定时任务。调用时必须把任务名称放进 name，便于用户确认；需要用户确认后才会执行。',
      parameters: _schema(
          <String, dynamic>{'id': _intProp, 'name': _stringProp},
          const <String>['id']),
      requiresConfirmation: true,
      readOnly: false,
    ),
  ];

  /// 按 scopes 过滤；[disabled] 用于老版本青龙自动隐藏不支持的 dashboard 工具。
  static List<AgentTool> available(
    Set<String> scopes, {
    Set<String> disabled = const <String>{},
  }) =>
      all
          .where((tool) =>
              !disabled.contains(tool.name) &&
              AgentCapabilityService.scopeAllows(tool.name, scopes))
          .toList(growable: false);

  static AgentTool? byName(String name) {
    for (final tool in all) {
      if (tool.name == name) return tool;
    }
    return null;
  }

  static bool isReadOnly(String name) => byName(name)?.readOnly ?? true;

  static bool requiresConfirmation(String name) =>
      byName(name)?.requiresConfirmation ?? true;
}

/// 参数化执行器：青龙接口一律经 Api 调用。
///
/// 按面板版本分支的接口知识只在数据层维护一份——任务列表的参数名、日志正文
/// 与日志文件清单分别走哪个端点、运行实例的版本要求等，这里不再自行拼端点
/// （曾经因此漂移：task_log 误用日志文件清单接口、新面板上搜索参数名不对）。
/// 不拼 shell；除 server_status 与白名单内的 open_api 外不直接发起 HTTP。
class QingLongToolExecutor {
  final int index;
  final Set<String> scopes;

  const QingLongToolExecutor(
    this.index, {
    this.scopes = const <String>{
      'crons:read',
      'envs:read',
      'scripts:read',
      'logs:read',
      'system:read',
      'dashboard:read',
    },
  });

  Future<String> execute(String name, Map<String, dynamic> args) async {
    final tool = AgentToolRegistry.byName(name);
    if (tool == null) return '未知工具：$name';
    if (!AgentCapabilityService.scopeAllows(name, scopes)) {
      return '当前应用未授权该操作所需的 scope，请在「AI 设置 → 应用授权 scopes」补充权限。';
    }
    // find_api 是纯本地路由检索：不依赖网络/账号，提前短路
    if (name == 'find_api') {
      return AgentRouteIndex.instance.search(
        args['query']?.toString() ?? '',
        module: args['module']?.toString(),
      );
    }

    try {
      final http = getIt<Http>(instanceName: index.toString());
      final api = Api(index);
      final system = _systemBean();
      late HttpResponse<String> result;

      switch (name) {
        case 'server_status':
          // Url.system 是静态 getter（/api/system）；应用授权登录需走 /open/system。
          final accountName = index.toString();
          final useOpen =
              getIt.isRegistered<UserInfoViewModel>(instanceName: accountName) &&
                  getIt<UserInfoViewModel>(instanceName: accountName)
                      .useSecretLogined;
          result = await http.get<String>(
            useOpen ? '/open/system' : Url.system,
            const <String, String?>{},
          );
          break;
        case 'list_tasks':
          return await _listTasks(api, system, args);
        case 'today_runs':
          result = await api.dashboardTopCount();
          break;
        case 'today_successes':
          result = await api.dashboardSuccesses();
          break;
        case 'today_failures':
          result = await api.dashboardFailures();
          break;
        case 'runtime_status':
          result = await api.dashboardRuntime();
          break;
        case 'task_trend':
          result = await api.dashboardTrend(
            days: _positiveInt(args['days'], 7),
          );
          break;
        case 'label_stats':
          result = await api.dashboardLabels();
          break;
        case 'task_instances':
          if (!system.isUpperVersion2_22_0()) {
            return _unsupported(system, '任务运行实例');
          }
          result = await api.cronInstances(args['id']);
          break;
        case 'list_envs':
          return await _listEnvs(api, args);
        case 'list_scripts':
          return await _listScripts(api, args);
        case 'task_log': {
          // 任务日志正文：/crons/:id/log（与实时日志页同源），不是日志文件清单。
          final resp = await api.inTimeLog('${args['id'] ?? ''}');
          if (!resp.success) {
            result = resp;
            break;
          }
          return _tail(resp.bean);
        }
        case 'list_logs': {
          final resp = await api.taskLog();
          if (!resp.success) return _failure(resp);
          return formatLogList(resp.bean ?? const <TaskLogBean>[], args);
        }
        case 'read_log': {
          var file = (args['file']?.toString() ?? '').trim();
          final keyword = (args['keyword']?.toString() ?? '').trim();
          final date = (args['date']?.toString() ?? '').trim();
          if (file.isEmpty) {
            if (keyword.isEmpty) return 'file 与 keyword 至少给一个';
            final listResp = await api.taskLog();
            if (!listResp.success) return _failure(listResp);
            file = findLogKey(listResp.bean ?? const <TaskLogBean>[], keyword, date);
            if (file.isEmpty) {
              return '没有找到匹配的日志文件，请换一个 keyword 或 date（如 2026-11-13）。';
            }
          }
          final slash = file.lastIndexOf('/');
          final dir = slash >= 0 ? file.substring(0, slash) : '';
          final logName = slash >= 0 ? file.substring(slash + 1) : file;
          final resp = await api.taskLogDetail(logName, dir);
          if (!resp.success) {
            result = resp;
            break;
          }
          return _tail(resp.bean);
        }
        case 'open_api': {
          final method = (args['method']?.toString() ?? '').toUpperCase();
          var path = (args['path']?.toString() ?? '').trim();
          path = path.replaceFirst(RegExp(r'^/+'), '');
          if (path.startsWith('open/')) path = path.substring(5);
          if (path.isEmpty) return 'path 不能为空';
          // 只允许字母数字/下划线/短横线/冒号路径，杜绝 ../ 与外部地址注入
          if (!RegExp(r'^[A-Za-z0-9_\-]+(/[A-Za-z0-9_\-:]+)*$')
              .hasMatch(path)) {
            return 'path 含非法字符：$path';
          }
          final root = path.split('/').first;
          const allowed = <String>{
            'crons',
            'subscriptions',
            'apps',
            'envs',
            'configs',
            'scripts',
            'dependencies',
            'system',
            'dashboard',
            'logs',
            'user',
            'auth',
            'health',
          };
          if (!allowed.contains(root)) return 'path 不在白名单：$root';
          // 高危/不可逆接口不开放给 AI（会锁死面板或可执行任意命令）
          const deniedPrefixes = <String>[
            'system/auth/reset',
            'system/command-run',
            'system/data/import',
            'system/data/export',
            'system/config/global-ssh-key',
            'user/init',
            'user/two-factor/deactivate',
          ];
          for (final String p in deniedPrefixes) {
            if (path == p || path.startsWith('$p/')) {
              return '该接口不允许 AI 调用：$path（请到面板手动操作）';
            }
          }
          final query = <String, String?>{};
          final rawQuery = args['query'];
          if (rawQuery is Map) {
            rawQuery.forEach((k, v) {
              if (v != null) query[k.toString()] = v.toString();
            });
          }
          final body = args['body'];
          final endpoint = '/open/$path';
          switch (method) {
            case 'GET':
              result = await http.get<String>(endpoint, query);
              break;
            case 'POST':
              result = await http.post<String>(endpoint, body);
              break;
            case 'PUT':
              result = await http.put<String>(endpoint, body);
              break;
            case 'DELETE':
              result = await http.delete<String>(endpoint, body);
              break;
            default:
              return '不支持的 method：$method（仅 GET/POST/PUT/DELETE）';
          }
          break;
        }
        case 'run_task':
          return await _runTask(api, args);
        case 'stop_task': {
          final resp = await api.stopTasks(<String>['${args['id'] ?? ''}']);
          if (!resp.success) return _failure(resp);
          return '已提交停止请求。';
        }
        default:
          return '工具尚未实现：$name';
      }

      if (!result.success) {
        return '调用失败(code=${result.code})：${result.message ?? ''}';
      }
      return sanitizeToolOutput(result.bean ?? '{}');
    } catch (e) {
      return formatAgentError(e, prefix: '工具调用');
    }
  }

  /// 槽位尚未登记面板版本（如刚添加账号）时按最低版本处理：所有门控为 false。
  SystemBean _systemBean() {
    final accountName = index.toString();
    if (getIt.isRegistered<SystemBean>(instanceName: accountName)) {
      return getIt<SystemBean>(instanceName: accountName);
    }
    return SystemBean();
  }

  static String _failure(HttpResponse<dynamic> resp) =>
      '调用失败(code=${resp.code})：${resp.message ?? ''}';

  static String _unsupported(SystemBean system, String feature) =>
      '当前面板版本（${system.version ?? '未知'}）不支持$feature，'
      '需要青龙 2.22.0 及以上。';

  /// 日志结论在末尾：空日志给出明确说明，否则只保留尾部。
  static String _tail(String? body) {
    final text = body ?? '';
    if (text.trim().isEmpty) return '日志为空。';
    return sanitizeToolOutput(text, maxChars: 6000, keepTail: true);
  }

  static int _positiveInt(dynamic value, int fallback) {
    final parsed =
        value is int ? value : int.tryParse('${value ?? ''}') ?? fallback;
    return parsed < 1 ? fallback : parsed;
  }

  static String _taskState(TaskBean task) {
    if (task.status == 0) return '运行中';
    if (task.status == 3) return '排队中';
    if (task.isDisabled == 1 || task.status == 2) return '已禁用';
    if (task.status == 1) return '空闲中';
    return '未知';
  }

  /// 任务定义列表。2.13.9 起任务列表接口的搜索参数改名且分页参数不同，
  /// 这里复用 App 任务页的取法（数据层按版本分支），再在本地匹配与分页。
  static Future<String> _listTasks(
    Api api,
    SystemBean system,
    Map<String, dynamic> args,
  ) async {
    final search = (args['search']?.toString() ?? '').trim().toLowerCase();
    final page = _positiveInt(args['page'], 1);
    final limit = _positiveInt(args['limit'], 20);

    final HttpResponse<dynamic> resp;
    final List<TaskBean> tasks;
    if (system.isUpperVersion2_13_9()) {
      final r = await api.crons2_13_09();
      resp = r;
      tasks = r.bean?.data ?? const <TaskBean>[];
    } else {
      final r = await api.crons();
      resp = r;
      tasks = r.bean ?? const <TaskBean>[];
    }
    if (!resp.success) return _failure(resp);

    var matched = tasks
        .where((t) =>
            search.isEmpty || (t.name ?? '').toLowerCase().contains(search))
        .toList();
    final total = matched.length;
    final start = (page - 1) * limit;
    matched = start >= total
        ? const <TaskBean>[]
        : matched.sublist(start, math.min(start + limit, total));

    final buffer = StringBuffer();
    if (total == 0) {
      return search.isEmpty
          ? '当前面板没有任务。'
          : '没有名称包含「$search」的任务。';
    }
    buffer.writeln(
      '共 $total 个任务${search.isEmpty ? '' : '（名称包含「$search」）'}，'
      '第 $page 页，本页 ${matched.length} 条：',
    );
    for (final task in matched) {
      buffer.writeln('id=${task.id ?? task.sId ?? ''}｜${task.name}');
      buffer.writeln(
          '  状态：${_taskState(task)}｜定时：${task.schedule}');
      final extra = task.extraSchedules;
      if (extra != null && extra.isNotEmpty) {
        buffer.writeln('  附加定时：${extra.join('，')}');
      }
      buffer.writeln('  命令：${task.command}');
    }
    return sanitizeToolOutput(buffer.toString());
  }

  /// 环境变量只输出元数据，不携带 value（值里常有密钥）。
  static Future<String> _listEnvs(
    Api api,
    Map<String, dynamic> args,
  ) async {
    final search = (args['search']?.toString() ?? '').trim().toLowerCase();
    final limit = _positiveInt(args['limit'], 20);
    final resp = await api.envs('');
    if (!resp.success) return _failure(resp);

    final all = resp.bean ?? const <EnvBean>[];
    var list = all
        .where((e) =>
            search.isEmpty ||
            (e.name ?? '').toLowerCase().contains(search) ||
            (e.remarks ?? '').toLowerCase().contains(search))
        .toList();
    final total = list.length;
    list = list.sublist(0, math.min(limit, list.length));

    final buffer = StringBuffer();
    buffer.writeln('共 $total 个环境变量，展示 ${list.length} 条（值已隐藏）：');
    for (final env in list) {
      buffer.writeln(
          'id=${env.id ?? env.sId ?? ''}｜${env.name}｜${env.status == 0 ? '已启用' : '已禁用'}');
      final remarks = (env.remarks ?? '').trim();
      if (remarks.isNotEmpty) buffer.writeln('  备注：$remarks');
    }
    return sanitizeToolOutput(buffer.toString());
  }

  /// 脚本树拍平成路径清单，不读取正文。
  static Future<String> _listScripts(
    Api api,
    Map<String, dynamic> args,
  ) async {
    final limit = _positiveInt(args['limit'], 20);
    final resp = await api.scripts();
    if (!resp.success) return _failure(resp);

    final lines = <String>[];
    void walk(List<ScriptData> nodes) {
      for (final node in nodes) {
        if (lines.length >= limit) return;
        lines.add(
            '${node.key}${node.type == 'directory' ? '/  (目录)' : '  (脚本)'}');
        walk(node.children);
      }
    }

    walk(resp.bean ?? const <ScriptData>[]);
    final buffer = StringBuffer()
      ..writeln('脚本与目录清单（按树顺序，最多展示 $limit 条，不含正文）：');
    lines.forEach(buffer.writeln);
    return buffer.toString();
  }

  /// 运行任务后读取日志前的等待（任务刚提交时日志往往还没写出来）。
  @visibleForTesting
  static List<Duration> runLogWaits = const <Duration>[
    Duration(seconds: 4),
    Duration(seconds: 3),
  ];

  /// 运行任务：青龙 run 接口只返回 accepted、响应体常为空；补读任务日志，
  /// 让模型能总结真实执行结果，而不是「返回体为空」。
  static Future<String> _runTask(Api api, Map<String, dynamic> args) async {
    final id = '${args['id'] ?? ''}';
    final runResp = await api.startTasks(<String>[id]);
    if (!runResp.success) return _failure(runResp);

    var logText = '';
    for (final delay in runLogWaits) {
      await Future<void>.delayed(delay);
      final logResp = await api.inTimeLog(id);
      final body = logResp.bean ?? '';
      if (logResp.success && body.trim().isNotEmpty) {
        logText = sanitizeToolOutput(body, maxChars: 2000);
        break;
      }
    }
    return logText.isEmpty
        ? '任务已提交运行（accepted），但暂时读不到日志；请稍后再查任务日志。'
        : '任务已提交运行（accepted）。最新日志：\n$logText';
  }

  /// 按任务名/日期找最新的日志文件 key。
  static String findLogKey(List<TaskLogBean> logs, String keyword, String date) {
    final keys = _logEntries(logs)
        .map((entry) => entry.key)
        .where((key) =>
            (keyword.isEmpty || key.contains(keyword)) &&
            (date.isEmpty || key.contains(date)))
        .toList();
    if (keys.isEmpty) return '';
    keys.sort((a, b) => b.compareTo(a));
    return keys.first;
  }

  /// 把日志目录树压成扁平文件列表（按时间倒序）。
  static String formatLogList(List<TaskLogBean> logs, Map<String, dynamic> args) {
    final keyword = args['keyword']?.toString() ?? '';
    var list = _logEntries(logs)
        .where((entry) => keyword.isEmpty || entry.key.contains(keyword))
        .toList()
      ..sort((a, b) => b.key.compareTo(a.key));
    final limit = _positiveInt(args['limit'], 40);
    final total = list.length;
    list = list.sublist(0, math.min(limit, list.length));

    final buffer = StringBuffer(
        '共 $total 个日志文件（按时间倒序，展示 ${list.length} 条）：\n');
    for (final entry in list) {
      buffer.writeln(entry.time.isEmpty
          ? entry.key
          : '${entry.key}  (${entry.time})');
    }
    return buffer.toString();
  }

  /// 目录树里每个文件的 key 与修改时间；目录本身不是日志文件，跳过。
  static List<_LogEntry> _logEntries(List<TaskLogBean> logs) {
    final entries = <_LogEntry>[];
    for (final dir in logs) {
      for (final child in dir.children ?? const <Children>[]) {
        final key = child.key ?? '';
        if (key.isEmpty) continue;
        entries.add(_LogEntry(key, (child.value ?? '').trim()));
      }
    }
    return entries;
  }
}

class _LogEntry {
  final String key;
  final String time;

  const _LogEntry(this.key, this.time);
}

/// 共享脱敏规则：所有后端与工具结果都经过它，日志/脚本内容按不可信数据处理。
/// 默认上限收紧到 3000 字符，避免全量任务列表淹没模型上下文导致反复调工具。
String sanitizeToolOutput(String raw,
    {int maxChars = 3000, bool keepTail = false}) {
  var text = raw;
  text = text.replaceAllMapped(
    RegExp(
      r'"(value|token|client_secret|password|secret|cookie|pt_key|pt_pin|authorization)"\s*:\s*"[^"]*"',
      caseSensitive: false,
    ),
    (match) => '"${match.group(1)}":"***"',
  );
  if (text.length > maxChars) {
    text = keepTail
        ? '…(前面内容已省略)\n${text.substring(text.length - maxChars)}'
        : '${text.substring(0, maxChars)}\n…(内容已截断，仅展示前 $maxChars 字符)';
  }
  return text;
}
