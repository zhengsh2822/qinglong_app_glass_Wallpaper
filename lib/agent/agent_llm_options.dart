import 'package:dio/dio.dart';
import 'package:qinglong_app/utils/address_text.dart';

/// 模型服务返回的单个可选模型。
///
/// [id] 即调用 Chat / Responses / Messages 时 `model` 参数要填的值；
/// [owner] 是服务商附带的归属或展示名（如 Anthropic 的 display_name），
/// 只用于弹窗副标题，不参与请求。
class LlmModelOption {
  final String id;
  final String? owner;

  const LlmModelOption({required this.id, this.owner});
}

/// temperature 预设项。[value] 为空串表示「留空不传」。
class LlmTemperaturePreset {
  final String value;
  final String label;
  final String subtitle;

  const LlmTemperaturePreset({
    required this.value,
    required this.label,
    required this.subtitle,
  });
}

/// temperature 常用档位：只描述回答随机性，避免被误解成模型思考模式。
const List<LlmTemperaturePreset> llmTemperaturePresets = <LlmTemperaturePreset>[
  LlmTemperaturePreset(
    value: '',
    label: '留空（不传）',
    subtitle: '不确定就选它，不会向模型发送该参数',
  ),
  LlmTemperaturePreset(
    value: '0',
    label: '0',
    subtitle: '回答最固定，同一问题结果基本一致',
  ),
  LlmTemperaturePreset(
    value: '0.2',
    label: '0.2（推荐）',
    subtitle: '稳定，日常管理青龙够用',
  ),
  LlmTemperaturePreset(
    value: '0.5',
    label: '0.5',
    subtitle: '更灵活，复杂指令偶尔会跑偏',
  ),
  LlmTemperaturePreset(
    value: '0.7',
    label: '0.7',
    subtitle: '变化明显，执行指令容易不稳定',
  ),
  LlmTemperaturePreset(
    value: '1.0',
    label: '1.0',
    subtitle: '每次差异大，不建议用于自动化',
  ),
];

/// Base URL 快捷选择项：选中后回填地址，并按 [protocol] 联动协议下拉。
class LlmBaseUrlPreset {
  final String name;
  final String url;
  final String group;
  final String protocol;

  const LlmBaseUrlPreset({
    required this.name,
    required this.url,
    required this.group,
    required this.protocol,
  });

  String get subtitle {
    final String protocolLabel = switch (protocol) {
      'anthropic' => 'Anthropic',
      'openai_responses' => 'OpenAI Responses',
      _ => 'OpenAI 兼容',
    };
    return '$group · $protocolLabel';
  }
}

/// 常见模型服务商地址（官方 OpenAI / Anthropic 兼容入口）。
///
/// 地址里的版本段按各家官方写法保留（/v1、/v4、/v3、/v2 等），
/// 选中后仍可在输入框里手动修改。
const List<LlmBaseUrlPreset> llmBaseUrlPresets = <LlmBaseUrlPreset>[
  // 国内
  LlmBaseUrlPreset(
    name: 'DeepSeek',
    url: 'https://api.deepseek.com/v1',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '通义千问（阿里云百炼）',
    url: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '蚂蚁数科 MaaS',
    url: 'https://maas-api.antdigital.com/v1',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '智谱 GLM',
    url: 'https://open.bigmodel.cn/api/paas/v4',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: 'Kimi（月之暗面）',
    url: 'https://api.moonshot.cn/v1',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '豆包（火山方舟）',
    url: 'https://ark.cn-beijing.volces.com/api/v3',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '硅基流动',
    url: 'https://api.siliconflow.cn/v1',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '阶跃星辰',
    url: 'https://api.stepfun.com/v1',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: 'MiniMax',
    url: 'https://api.minimaxi.com/v1',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '腾讯混元',
    url: 'https://api.hunyuan.cloud.tencent.com/v1',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '百度千帆',
    url: 'https://qianfan.baidubce.com/v2',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '讯飞星火',
    url: 'https://spark-api-open.xf-yun.com/v1',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '零一万物',
    url: 'https://api.lingyiwanwu.com/v1',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '商汤日日新',
    url: 'https://api.sensenova.cn/compatible-mode/v1',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '百川智能',
    url: 'https://api.baichuan-ai.com/v1',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '小米 MiMo',
    url: 'https://api.xiaomimimo.com/v1',
    group: '国内',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: '小米 MiMo（Anthropic）',
    url: 'https://api.xiaomimimo.com/anthropic',
    group: '国内',
    protocol: 'anthropic',
  ),
  // 国际
  LlmBaseUrlPreset(
    name: 'OpenAI',
    url: 'https://api.openai.com/v1',
    group: '国际',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: 'OpenAI（Responses）',
    url: 'https://api.openai.com/v1',
    group: '国际',
    protocol: 'openai_responses',
  ),
  LlmBaseUrlPreset(
    name: 'Anthropic Claude',
    url: 'https://api.anthropic.com',
    group: '国际',
    protocol: 'anthropic',
  ),
  LlmBaseUrlPreset(
    name: 'Google Gemini',
    url: 'https://generativelanguage.googleapis.com/v1beta/openai',
    group: '国际',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: 'xAI Grok',
    url: 'https://api.x.ai/v1',
    group: '国际',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: 'OpenRouter',
    url: 'https://openrouter.ai/api/v1',
    group: '国际',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: 'Mistral',
    url: 'https://api.mistral.ai/v1',
    group: '国际',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: 'Groq',
    url: 'https://api.groq.com/openai/v1',
    group: '国际',
    protocol: 'openai_chat',
  ),
  // 本地 / 自建
  LlmBaseUrlPreset(
    name: 'Ollama（本机）',
    url: 'http://127.0.0.1:11434/v1',
    group: '本地/自建',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: 'LM Studio（本机）',
    url: 'http://127.0.0.1:1234/v1',
    group: '本地/自建',
    protocol: 'openai_chat',
  ),
  LlmBaseUrlPreset(
    name: 'one-api / new-api（改地址）',
    url: 'http://192.168.1.100:3000/v1',
    group: '本地/自建',
    protocol: 'openai_chat',
  ),
];

/// 按当前协议拉取服务端模型列表。
///
/// - OpenAI Chat / Responses 兼容端点：GET `{base}/models`
///   （Base URL 没带 /v1 时再兜底试一次 `{base}/v1/models`）
/// - Anthropic Messages：GET `{base}/v1/models`（limit=1000，按 after_id 翻页）
///
/// 只负责网络与解析，不碰配置存储；失败抛原始异常，由页面用
/// `formatAgentError` 统一转成中文提示。
Future<List<LlmModelOption>> fetchLlmModels({
  required String baseUrl,
  required String apiKey,
  required String protocol,
}) async {
  final String base = _normalizeBase(baseUrl);
  if (base.isEmpty) {
    throw ArgumentError('Base URL 不能为空');
  }
  final Dio dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  try {
    final List<LlmModelOption> models = protocol == 'anthropic'
        ? await _fetchAnthropic(dio, base, apiKey)
        : await _fetchOpenAi(dio, base, apiKey);
    return _dedupeSort(models);
  } finally {
    dio.close(force: true);
  }
}

/// 补全协议头并去掉结尾斜杠；云端服务默认 https。
String _normalizeBase(String raw) {
  // 先规范协议头：中文输入法可能打出「ｈｔｔｐｓ：//」或大写
  var base = normalizeUrlScheme(raw);
  if (base.isEmpty) return '';
  if (!base.startsWith('http://') && !base.startsWith('https://')) {
    base = 'https://$base';
  }
  return base.replaceAll(RegExp(r'/+$'), '');
}

Future<List<LlmModelOption>> _fetchOpenAi(
  Dio dio,
  String base,
  String apiKey,
) async {
  // 有的用户填 https://host（不带 /v1），有的填 https://host/v1，两种都试。
  final List<String> candidates = <String>['$base/models'];
  if (!base.endsWith('/v1')) {
    candidates.add('$base/v1/models');
  }
  DioException? lastError;
  for (final String url in candidates) {
    try {
      final Response<dynamic> response = await dio.get<dynamic>(
        url,
        options: Options(
          headers: <String, dynamic>{
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          },
        ),
      );
      return _parseModels(response.data);
    } on DioException catch (e) {
      lastError = e;
      final int? status = e.response?.statusCode;
      // 仅路径猜测失败时换下一个候选；鉴权/限流/服务端错误直接抛给用户。
      if (status == 400 || status == 404 || status == 405) continue;
      rethrow;
    }
  }
  if (lastError != null) throw lastError;
  return const <LlmModelOption>[];
}

Future<List<LlmModelOption>> _fetchAnthropic(
  Dio dio,
  String base,
  String apiKey,
) async {
  final String root = base.endsWith('/v1') ? base : '$base/v1';
  final List<LlmModelOption> models = <LlmModelOption>[];
  String? afterId;
  // 每页 1000 条，最多翻 5 页，足够覆盖任何服务商的模型量。
  for (var page = 0; page < 5; page++) {
    final Response<dynamic> response = await dio.get<dynamic>(
      '$root/models',
      queryParameters: <String, dynamic>{
        'limit': 1000,
        if (afterId != null) 'after_id': afterId,
      },
      options: Options(
        headers: <String, dynamic>{
          'x-api-key': apiKey,
          'anthropic-version': '2023-06-01',
          'Content-Type': 'application/json',
        },
      ),
    );
    final dynamic data = response.data;
    models.addAll(_parseModels(data));
    final bool hasMore = data is Map && data['has_more'] == true;
    final String lastId = data is Map
        ? (data['last_id']?.toString() ?? '')
        : '';
    if (!hasMore || lastId.isEmpty) break;
    afterId = lastId;
  }
  return models;
}

/// 兼容 OpenAI（data:[]）、Anthropic（data:[]）、Ollama（models:[]）
/// 以及少数中转站直接返回数组的形态。
List<LlmModelOption> _parseModels(dynamic data) {
  dynamic list = data;
  if (data is Map) {
    for (final String key in const <String>[
      'data',
      'models',
      'result',
      'items',
    ]) {
      final dynamic value = data[key];
      if (value is List) {
        list = value;
        break;
      }
      if (value is Map && value['models'] is List) {
        list = value['models'];
        break;
      }
    }
  }
  if (list is! List) return const <LlmModelOption>[];

  final List<LlmModelOption> out = <LlmModelOption>[];
  for (final dynamic raw in list) {
    String id = '';
    String owner = '';
    if (raw is String) {
      id = raw.trim();
    } else if (raw is Map) {
      id = (raw['id'] ?? raw['model'] ?? raw['name'] ?? raw['slug'] ?? '')
          .toString()
          .trim();
      owner =
          (raw['display_name'] ??
                  raw['owned_by'] ??
                  raw['owner'] ??
                  raw['publisher'] ??
                  '')
              .toString()
              .trim();
    }
    if (id.isEmpty) continue;
    out.add(LlmModelOption(id: id, owner: owner.isEmpty ? null : owner));
  }
  return out;
}

/// 去重 + 忽略大小写排序，弹窗列表顺序稳定。
List<LlmModelOption> _dedupeSort(List<LlmModelOption> models) {
  final Map<String, LlmModelOption> unique = <String, LlmModelOption>{};
  for (final LlmModelOption m in models) {
    unique.putIfAbsent(m.id, () => m);
  }
  final List<LlmModelOption> out = unique.values.toList();
  out.sort((a, b) => a.id.toLowerCase().compareTo(b.id.toLowerCase()));
  return out;
}
