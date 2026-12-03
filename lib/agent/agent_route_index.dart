import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// 青龙 OpenAPI 路由索引（内置 `assets/agent/openapi_routes.json`）。
///
/// 背景：内置档没有远程 Core 的 openapi.md 注入，模型调 open_api 时只能靠
/// 猜 path（命中率低、易 404）。这里把官方路由表做成离线索引，配合 [find_api]
/// 工具：先按关键词/模块检索（只回 top-N，约 300 token），再调 open_api。
///
/// 数据来源：qinglong.online/api/routes（CLI 0.1.3，146 条）。
/// 面板新增接口时只需更新 assets/agent/openapi_routes.json，不需要改代码。
class AgentRouteIndex {
  AgentRouteIndex._();

  static final AgentRouteIndex instance = AgentRouteIndex._();

  static const String _assetPath = 'assets/agent/openapi_routes.json';

  /// 单次返回上限：太多会稀释模型注意力，太少容易漏。
  static const int _maxResults = 8;

  bool _loaded = false;
  Future<void>? _loading;
  List<_Route> _routes = const <_Route>[];
  Map<String, String> _moduleLabels = const <String, String>{};

  /// 用户口语 → 模块 id。中文按子串命中，英文按词命中。
  static const Map<String, String> _moduleAliases = <String, String>{
    '任务': 'crons',
    '定时': 'crons',
    'cron': 'crons',
    '订阅': 'subscriptions',
    'sub': 'subscriptions',
    '应用': 'apps',
    '授权': 'apps',
    'app': 'apps',
    '环境': 'envs',
    '变量': 'envs',
    'env': 'envs',
    '配置': 'configs',
    'config': 'configs',
    '脚本': 'scripts',
    'script': 'scripts',
    '日志': 'logs',
    'log': 'logs',
    '依赖': 'dependencies',
    'dependency': 'dependencies',
    '系统': 'system',
    '仪表': 'dashboard',
    '统计': 'dashboard',
    'dashboard': 'dashboard',
    '用户': 'user',
    '账号': 'user',
    '通知': 'user',
    '更新': 'update',
    '健康': 'health',
  };

  Future<void> ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _loading ??= _load();
  }

  Future<void> _load() async {
    try {
      final String raw = await rootBundle.loadString(_assetPath);
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final Map<dynamic, dynamic> modules = decoded['modules'] is Map
          ? decoded['modules'] as Map
          : const <dynamic, dynamic>{};
      _moduleLabels = <String, String>{
        for (final MapEntry<dynamic, dynamic> e in modules.entries)
          e.key.toString(): e.value.toString(),
      };
      final dynamic list = decoded['routes'];
      if (list is! List) return;
      _routes = <_Route>[
        for (final dynamic item in list)
          if (item is Map)
            _Route(
              module: item['module']?.toString() ?? '',
              method: item['method']?.toString().toUpperCase() ?? 'GET',
              path: item['path']?.toString() ?? '',
              summary: item['summary']?.toString() ?? '',
            ),
      ];
    } catch (_) {
      // 资源缺失/损坏时静默降级：find_api 返回"索引不可用"，不影响其它工具
      _routes = const <_Route>[];
    } finally {
      _loaded = true;
      _loading = null;
    }
  }

  /// 检索路由，返回给模型看的紧凑文本。
  ///
  /// [query] 关键词（中文/英文/路径片段均可）；[module] 指定模块时只在该模块内搜。
  String search(String query, {String? module}) {
    if (!_loaded) {
      // 首轮直接走 find_api 的极端情况：触发加载并让模型重试一次
      ensureLoaded();
      return '路由索引正在加载，请稍后重试。';
    }
    if (_routes.isEmpty) return '路由索引不可用（内置资源缺失）。';

    final String q = query.trim().toLowerCase();
    final String? moduleId = _resolveModule(module, q);

    // 纯模块查询（query 为空）→ 列出该模块全部路由（截断到上限）
    if (q.isEmpty && moduleId != null) {
      final List<_Route> list = _routes
          .where((_Route r) => r.module == moduleId)
          .take(_maxResults)
          .toList();
      return _format(list, '模块：${_moduleLabels[moduleId] ?? moduleId}');
    }

    // 完全空查询 → 列模块概览，引导模型带 module/关键词再查
    if (q.isEmpty && moduleId == null) {
      final Map<String, int> counts = <String, int>{};
      for (final _Route r in _routes) {
        counts[r.module] = (counts[r.module] ?? 0) + 1;
      }
      final String modules = _moduleLabels.entries
          .map((MapEntry<String, String> e) =>
              '${e.value}(${e.key}，${counts[e.key] ?? 0} 条)')
          .join('、');
      return '可用模块：$modules。请带 query 关键词或 module 再查。';
    }

    final List<String> tokens = q
        .split(RegExp(r'[\s,，、/]+'))
        .where((String t) => t.isNotEmpty)
        .toList();

    final List<_Route> matched = <_Route>[];
    final Map<_Route, double> scores = <_Route, double>{};
    for (final _Route r in _routes) {
      if (moduleId != null && r.module != moduleId) continue;
      double score = 0;
      final String path = r.path.toLowerCase();
      final String summary = r.summary.toLowerCase();
      final String label = (_moduleLabels[r.module] ?? '').toLowerCase();

      if (q.isNotEmpty && path.contains(q)) score += 6;
      if (q.isNotEmpty && summary.contains(q)) score += 5;
      if (q.isNotEmpty && label.contains(q)) score += 4;
      for (final String t in tokens) {
        if (path.contains(t)) score += 2;
        if (summary.contains(t)) score += 1.5;
        if (label.contains(t)) score += 1.5;
      }
      // 路径越短越可能是列表/入口接口，轻微加权（仅在已有匹配时生效，
      // 否则任意未命中查询都会因短路径加分而"匹配"全部路由）
      if (score > 0) {
        if (r.path.length <= 20) score += 0.4;
        matched.add(r);
        scores[r] = score;
      }
    }

    if (matched.isEmpty) {
      return '未匹配到路由：$query。可换关键词，或直接按已知 path 调 open_api。';
    }
    matched.sort((_Route a, _Route b) => scores[b]!.compareTo(scores[a]!));
    return _format(
      matched.take(_maxResults).toList(),
      '匹配 ${matched.length} 条（显示前 ${matched.length > _maxResults ? _maxResults : matched.length}）',
    );
  }

  String? _resolveModule(String? module, String q) {
    final String raw = (module ?? '').trim().toLowerCase();
    if (raw.isNotEmpty) {
      if (_moduleLabels.containsKey(raw)) return raw;
      if (_moduleAliases.containsKey(raw)) return _moduleAliases[raw];
      for (final MapEntry<String, String> e in _moduleAliases.entries) {
        if (raw.contains(e.key)) return e.value;
      }
    }
    // 没显式传 module 时，用 query 里的模块词兜底（"订阅有哪些接口"）
    for (final MapEntry<String, String> e in _moduleAliases.entries) {
      if (q.contains(e.key)) return e.value;
    }
    return null;
  }

  String _format(List<_Route> list, String header) {
    final StringBuffer sb = StringBuffer('$header（${list.length} 条）：\n');
    for (int i = 0; i < list.length; i++) {
      final _Route r = list[i];
      sb.writeln('${i + 1}. ${r.method} ${r.path} - ${r.summary}');
    }
    sb.write('调用方式：open_api(method, path 不带 /open 前缀, query, body)。');
    return sb.toString();
  }
}

class _Route {
  final String module;
  final String method;
  final String path;
  final String summary;

  const _Route({
    required this.module,
    required this.method,
    required this.path,
    required this.summary,
  });
}
