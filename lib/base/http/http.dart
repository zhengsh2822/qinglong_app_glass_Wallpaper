import 'dart:async';
import 'dart:convert';
import 'dart:core';
import 'dart:io';

import 'package:dio/io.dart';
import 'package:dio/dio.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' as foundation;

import 'package:qinglong_app/base/http/certificate_error.dart';
import 'package:qinglong_app/base/http/http_cache.dart';
import 'package:qinglong_app/base/http/token_interceptor.dart';
import 'package:qinglong_app/base/http/url.dart';
import 'package:qinglong_app/base/ui/confirm_dialog.dart';
import 'package:qinglong_app/base/userinfo_viewmodel.dart';

import '../../json.jc.dart';
import '../../main.dart';
import '../routes.dart';

class Http {
  Dio? _dio;
  bool pushedLoginPage = false;

  /// 标记该账号有待处理的「登录已失效」弹窗（后台账号延迟弹窗）
  /// IndexedStack 会同时构建所有账号，非激活账号登录态失效不应立即弹窗
  /// 切换到该账号时由 MultiAccountPageState.updateIndex 触发
  bool pendingExitLogin = false;

  String host;
  int index;

  /// 本账号是否信任面板的自签证书。默认关闭：证书校验失败时请求直接失败，
  /// 由用户在登录页显式开启，或在失败时的确认弹窗里为本账号开启。
  bool allowSelfSigned;

  /// 证书校验失败时「是否信任自签证书」的询问；并发失败共用同一结果，只弹一次。
  Future<bool>? _selfSignedTrust;

  /// 后台账号的请求因证书校验失败而失败过，还没问过用户。
  ///
  /// 后台账号不打扰（同 [pendingExitLogin]），切换到该账号时由
  /// MultiAccountPageState.updateIndex 调用 [resolvePendingCertificatePrompt] 补问。
  bool pendingCertificatePrompt = false;

  /// 用户允许本账号信任面板的自签证书后回调（HomePage 用它重取版本号、
  /// 重新拉起失败的页面）。
  Future<void> Function()? onSelfSignedTrustGranted;

  /// 证书校验失败的错误码，调用方可据此给出针对性引导。
  static const int codeCertificateRejected = -1002;

  /// 证书校验失败时给用户的统一提示。
  ///
  /// 要能在系统 Toast 的两行内显示完整（实测约 15 字/行），超出会把关键的
  /// 「允许自签证书」截掉。
  static const String certificateRejectedMessage =
      "证书校验失败：请在登录页勾选「允许自签证书」后重试";

  Http(this.host, this.index, {this.allowSelfSigned = false}) {
    _init();
  }

  void initDioConfig(String host) {
    _dio = Dio(
      BaseOptions(
        baseUrl: host,
        connectTimeout: Duration(milliseconds: 15000),
        receiveTimeout: Duration(milliseconds: 30000),
        sendTimeout: Duration(milliseconds: 15000),
        contentType: "application/json",
        responseType: ResponseType.plain,
      ),
    );
    _dio?.interceptors.add(TokenInterceptor(host, index));
    _dio?.interceptors.add(InterceptorsWrapper(onError: _onCertificateError));
    _dio!.httpClientAdapter = createAdapter(host);
  }

  /// 创建网络适配器。
  @foundation.protected
  HttpClientAdapter createAdapter(String host) {
    final IOHttpClientAdapter adapter = IOHttpClientAdapter();
    adapter.createHttpClient = () => configureCertificateCheck(HttpClient());
    return adapter;
  }

  /// 给底层客户端装证书放行回调：只有本账号信任自签证书时才放行，
  /// 否则保持系统校验（校验失败的请求直接失败）。
  HttpClient configureCertificateCheck(HttpClient client) {
    if (allowSelfSigned) {
      client.badCertificateCallback =
          (X509Certificate cert, String host, int port) => true;
    }
    return client;
  }

  void _init() {
    if (_dio == null) {
      initDioConfig(host);
    }
  }

  void clear() {
    _dio = null;
    _selfSignedTrust = null;
    pendingCertificatePrompt = false;
    HttpCache.clearAccount(index);
  }

  /// 用户主动重试（失败页「重试」按钮）时重新允许证书询问。
  ///
  /// 弹窗点过「取消」后，同一批请求不再连环弹窗；但用户主动点「重试」是新的
  /// 意图，必须再问一次，否则重试既不弹窗也没有任何反馈。
  void resetCertificatePrompt() {
    _selfSignedTrust = null;
  }

  Future<HttpResponse<T>> get<T>(
    String uri,
    Map<String, String?>? json, {
    bool compute = true,
    String serializationName = "data",
    bool useCache = true,
    Duration? ttl,
    bool reloginRetry = false,
    bool wholeResponse = false,
  }) async {
    try {
      _init();

      final cacheKey = _buildCacheKey(uri, json);
      if (useCache) {
        final cached = HttpCache(index).get<HttpResponse<T>>(cacheKey);
        if (cached != null) {
          return cached;
        }
      }

      var response = await _dio!.get(uri, queryParameters: json);
      // 大响应(>= 256KB)在 Isolate 中预解析 JSON,避免主线程卡顿
      // 主要场景:大脚本内容、大日志详情
      if (response.data is String) {
        final raw = response.data as String;
        if (raw.length >= _isolateDecodeThreshold) {
          response.data = await foundation.compute(_decodeJsonInIsolate, raw);
        }
      }
      var result = decodeResponse<T>(
        response,
        serializationName,
        compute,
        wholeResponse: wholeResponse,
      );

      // token 失效（HTML 登录页）/ 解析异常 / Dio 死连接：
      // 重建 Dio + 静默刷新 token，然后无论如何都重试一次
      // 即使 silentReLogin 失败（如未记住密码），Dio 已重建，重试可能直接成功
      if (result.needRelogin && !reloginRetry) {
        await _handleTokenExpired();
        return await get<T>(
          uri,
          json,
          compute: compute,
          serializationName: serializationName,
          useCache: false,
          reloginRetry: true,
          wholeResponse: wholeResponse,
        );
      }

      // 重试仍失败且 authFailed=true（服务端仍返回 401）：登录态确实失效，
      // 才弹窗询问是否重新登录。网络错误/格式异常不在此列，避免误判。
      if (result.authFailed && reloginRetry) {
        exitLogin();
      }

      if (useCache && result.success) {
        // 优先使用调用方显式传入的 ttl,否则按 URI 推断分级 TTL
        final effectiveTtl = ttl ?? CacheTtl.forUri(uri);
        HttpCache(
          index,
        ).set<HttpResponse<T>>(cacheKey, result, ttl: effectiveTtl);
      }

      return result;
    } on DioException catch (e) {
      final result = exceptionHandler<T>(e, uri);
      // 401 也走静默刷新重试
      if (result.needRelogin && !reloginRetry) {
        await _handleTokenExpired();
        return await get<T>(
          uri,
          json,
          compute: compute,
          serializationName: serializationName,
          useCache: false,
          reloginRetry: true,
          wholeResponse: wholeResponse,
        );
      }
      if (result.authFailed && reloginRetry) {
        exitLogin();
      }
      return result;
    } catch (e) {
      logger.e(e);
      return HttpResponse<T>(success: false, code: -1000, message: "请求失败");
    }
  }

  String _buildCacheKey(String uri, Map<String, String?>? json) {
    if (json == null || json.isEmpty) return uri;
    final sortedParams = Map.fromEntries(
      json.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
    return '$uri?${Uri(queryParameters: sortedParams.map((k, v) => MapEntry(k, v ?? ''))).query}';
  }

  /// 重建 Dio 实例，清空可能失效的 TCP 连接池
  /// 长时间不活动后，底层 keep-alive 连接可能已被运营商/路由器/服务器静默断开
  /// Dio 复用死连接会导致响应乱码/截断，重建 Dio 是最彻底的修复
  void _rebuildDio() {
    try {
      _dio?.close(force: true);
    } catch (_) {}
    initDioConfig(host);
  }

  /// 并发安全：多个请求同时失败时，只重建一次 Dio + 刷新一次 token
  /// 其他请求等待结果，避免重复重建 Dio 导致竞态
  Completer<void>? _reloginCompleter;

  /// 处理 token 失效 / 解析异常：重建 Dio + 静默刷新 token
  /// 并发安全：多个请求同时触发时，只执行一次，其他请求等待结果
  /// 不再负责跳转登录页，由调用方在重试失败后决定
  Future<void> _handleTokenExpired() async {
    if (_reloginCompleter != null) {
      return _reloginCompleter!.future;
    }
    _reloginCompleter = Completer<void>();
    try {
      // 先重建 Dio，清空可能失效的连接池（解决长时间不活动后死连接问题）
      _rebuildDio();
      // 静默刷新 token（失败也无所谓，重试可能仍会成功，因为 Dio 已重建）
      await silentReLogin();
      _reloginCompleter!.complete();
    } catch (e) {
      _reloginCompleter!.completeError(e);
    } finally {
      _reloginCompleter = null;
    }
  }

  Future<HttpResponse<T>> post<T>(
    String uri,
    dynamic json, {
    bool compute = true,
    String serializationName = "data",
    bool reloginRetry = false,
    Duration? receiveTimeout,
  }) async {
    try {
      _init();
      var response = await _dio!.post(
        uri,
        data: json,
        options: Options(receiveTimeout: receiveTimeout),
      );

      _invalidateRelatedCache(uri);

      var result = decodeResponse<T>(response, serializationName, compute);

      // token 失效 / 解析异常 / Dio 死连接：重建 Dio + 静默刷新 + 重试一次
      if (result.needRelogin && !reloginRetry) {
        await _handleTokenExpired();
        return await post<T>(
          uri,
          json,
          compute: compute,
          serializationName: serializationName,
          reloginRetry: true,
        );
      }
      if (result.authFailed && reloginRetry) {
        exitLogin();
      }

      return result;
    } on DioException catch (e) {
      final result = exceptionHandler<T>(e, uri);
      if (result.needRelogin && !reloginRetry) {
        await _handleTokenExpired();
        return await post<T>(
          uri,
          json,
          compute: compute,
          serializationName: serializationName,
          reloginRetry: true,
        );
      }
      if (result.authFailed && reloginRetry) {
        exitLogin();
      }
      return result;
    }
  }

  Future<HttpResponse<T>> delete<T>(
    String uri,
    dynamic json, {
    bool compute = true,
    String serializationName = "data",
    bool reloginRetry = false,
    Duration? receiveTimeout,
  }) async {
    try {
      _init();
      var response = await _dio!.delete(
        uri,
        data: json,
        options: Options(receiveTimeout: receiveTimeout),
      );

      _invalidateRelatedCache(uri);

      var result = decodeResponse<T>(response, serializationName, compute);

      // token 失效 / 解析异常 / Dio 死连接：重建 Dio + 静默刷新 + 重试一次
      if (result.needRelogin && !reloginRetry) {
        await _handleTokenExpired();
        return await delete<T>(
          uri,
          json,
          compute: compute,
          serializationName: serializationName,
          reloginRetry: true,
        );
      }
      if (result.authFailed && reloginRetry) {
        exitLogin();
      }

      return result;
    } on DioException catch (e) {
      final result = exceptionHandler<T>(e, uri);
      if (result.needRelogin && !reloginRetry) {
        await _handleTokenExpired();
        return await delete<T>(
          uri,
          json,
          compute: compute,
          serializationName: serializationName,
          reloginRetry: true,
        );
      }
      if (result.authFailed && reloginRetry) {
        exitLogin();
      }
      return result;
    }
  }

  Future<HttpResponse<T>> put<T>(
    String uri,
    dynamic json, {
    bool compute = true,
    String serializationName = "data",
    bool reloginRetry = false,
    bool rawResponse = false,
    Duration? receiveTimeout,
  }) async {
    try {
      _init();

      // 流式响应（Node/Linux 镜像源更新触发重装依赖）需要更长超时
      Options? options;
      if (rawResponse || receiveTimeout != null) {
        options = Options(
          receiveTimeout: receiveTimeout ?? const Duration(minutes: 5),
        );
      }

      var response = await _dio!.put(uri, data: json, options: options);

      _invalidateRelatedCache(uri);

      // 流式响应（octet-stream）不解析 JSON，直接根据 HTTP 状态码判断
      if (rawResponse) {
        if (response.statusCode == 200) {
          return HttpResponse<T>(success: true, code: 200);
        } else {
          return HttpResponse<T>(
            success: false,
            code: response.statusCode ?? 0,
            message: response.statusMessage ?? '请求失败',
          );
        }
      }

      var result = decodeResponse<T>(response, serializationName, compute);

      // token 失效 / 解析异常 / Dio 死连接：重建 Dio + 静默刷新 + 重试一次
      if (result.needRelogin && !reloginRetry) {
        await _handleTokenExpired();
        return await put<T>(
          uri,
          json,
          compute: compute,
          serializationName: serializationName,
          reloginRetry: true,
          rawResponse: rawResponse,
          receiveTimeout: receiveTimeout,
        );
      }
      if (result.authFailed && reloginRetry) {
        exitLogin();
      }

      return result;
    } on DioException catch (e) {
      // 流式响应超时：服务器已接收请求并开始处理，设置已保存
      if (rawResponse && e.type == DioExceptionType.receiveTimeout) {
        return HttpResponse<T>(success: true, code: 200);
      }
      final result = exceptionHandler<T>(e, uri);
      if (result.needRelogin && !reloginRetry) {
        await _handleTokenExpired();
        return await put<T>(
          uri,
          json,
          compute: compute,
          serializationName: serializationName,
          reloginRetry: true,
          rawResponse: rawResponse,
          receiveTimeout: receiveTimeout,
        );
      }
      if (result.authFailed && reloginRetry) {
        exitLogin();
      }
      return result;
    }
  }

  /// 下载二进制流文件（用于数据导出 .tgz 压缩包备份）
  /// [uri] 请求路径，[body] JSON 请求体，[savePath] 本地保存路径
  /// 成功返回 null，失败返回错误信息
  Future<String?> downloadFile(
    String uri,
    Map<String, dynamic> body,
    String savePath, {
    void Function(int received, int total)? onReceiveProgress,
    Duration receiveTimeout = const Duration(minutes: 30),
  }) async {
    try {
      _init();
      final response = await _dio!.put(
        uri,
        data: body,
        options: Options(
          responseType: ResponseType.bytes,
          // 全选备份的 .tgz 打包+传输可达 GB 级/数分钟以上，
          // 全局 30s receiveTimeout 会掐断正常传输
          receiveTimeout: receiveTimeout,
        ),
        onReceiveProgress: onReceiveProgress,
      );

      // 检查响应是否为二进制流（导出成功）还是 JSON（导出失败）
      final data = response.data;
      if (data is List<int>) {
        final file = await File(savePath).create(recursive: true);
        await file.writeAsBytes(data);
        return null;
      }

      // 非 bytes 响应，可能是错误 JSON
      final raw = data is String ? data : data.toString();
      if (_isHtmlResponse(raw)) {
        await _handleTokenExpired();
        return "登录已过期，请重试";
      }
      return "服务器返回异常格式";
    } on DioException catch (e) {
      if (isCertificateError(e)) return certificateRejectedMessage;
      if (e.response?.statusCode == 401) {
        await _handleTokenExpired();
        return "登录已过期，请重试";
      }
      return e.message ?? "网络请求失败";
    } catch (e) {
      return e.toString();
    }
  }

  /// GET 拉取二进制文件（用于脚本运行时保存的图片、二维码等）
  /// [uri] 请求路径，[query] 查询参数
  /// 成功返回 GetBytesResult.success(bytes)
  /// 失败：返回对应 .http404/.http500/.http401/.network 携带状态码和响应体前 200 字符
  ///       便于 UI 直接把真实原因展示给用户
  ///
  /// 关键：青龙 v2.x 的 `/open/scripts/file` 实际是**统一 JSON 响应** `{code,data,message}`，
  /// data 字段才是真正的文件内容（可能为空字符串=文件不存在/未授权）。
  /// 我们会先按 JSON 解析；若 data 是空字符串则按"找不到"返回失败。
  Future<GetBytesResult> getBytes(
    String uri,
    Map<String, String?>? query,
  ) async {
    try {
      _init();
      final response = await _dio!.get(
        uri,
        queryParameters: query,
        options: Options(responseType: ResponseType.bytes),
      );
      final data = response.data;
      if (data is List<int>) {
        // 尝试按 UTF-8 解析 + JSON 解码（青龙统一 API 格式）
        try {
          final text = utf8.decode(data);
          final json = jsonDecode(text);
          if (json is Map && json.containsKey('code')) {
            // 青龙统一响应
            final code = json['code'];
            final payload = json['data'];
            final msg = json['message']?.toString() ?? '';
            if (code == 200) {
              if (payload is String && payload.isNotEmpty) {
                return GetBytesResult.success(utf8.encode(payload));
              }
              if (payload is List<int>) {
                return GetBytesResult.success(payload);
              }
              // data 为空字符串或 null = 文件不存在
              return GetBytesResult.fail(
                code: 200,
                message: '文件不存在或为空',
                bodyPreview:
                    jsonEncode({'code': code, 'data': payload, 'message': msg}),
              );
            }
            return GetBytesResult.fail(
              code: code is int ? code : 0,
              message: msg.isNotEmpty ? msg : '业务错误',
              bodyPreview:
                  jsonEncode({'code': code, 'data': payload, 'message': msg}),
            );
          }
        } catch (_) {
          // 不是 JSON 当成纯二进制（图片/文件流）
        }
        // 走纯二进制路径
        return GetBytesResult.success(data);
      }
      return GetBytesResult.fail(
        code: 0,
        message: '响应格式异常',
        bodyPreview: data?.toString() ?? '',
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode ?? 0;
      String bodyPreview = '';
      final respData = e.response?.data;
      if (respData is List<int>) {
        try {
          bodyPreview = utf8.decode(respData.take(200).toList());
        } catch (_) {}
      } else if (respData != null) {
        bodyPreview = respData.toString();
        if (bodyPreview.length > 200) {
          bodyPreview = bodyPreview.substring(0, 200);
        }
      }
      if (isCertificateError(e)) {
        return GetBytesResult.fail(
          code: codeCertificateRejected,
          message: certificateRejectedMessage,
          bodyPreview: bodyPreview,
        );
      }
      if (status == 401) {
        await _handleTokenExpired();
        return GetBytesResult.fail(
          code: 401,
          message: '登录已过期',
          bodyPreview: bodyPreview,
        );
      }
      if (status == 404) {
        return GetBytesResult.fail(
          code: 404,
          message: '接口不存在（404）',
          bodyPreview: bodyPreview,
        );
      }
      if (status == 500) {
        return GetBytesResult.fail(
          code: 500,
          message: '服务器错误（500）',
          bodyPreview: bodyPreview,
        );
      }
      return GetBytesResult.fail(
        code: status,
        message: e.message ?? '网络请求失败',
        bodyPreview: bodyPreview,
      );
    } catch (e) {
      return GetBytesResult.fail(
        code: -1,
        message: e.toString(),
        bodyPreview: '',
      );
    }
  }

  /// POST 二进制：青龙 `POST /scripts/download`（filename+path JSON body）
  /// 以 res.download() 回**原始文件流**（非 JSON 信封），是脚本二进制文件
  /// （PNG 等）唯一可靠取数通道——/open/scripts/file 是 UTF-8 字符串信封
  /// （二进制必损），/scripts/:file 已下线（410）。
  /// 错误时响应仍是 JSON（403 暂无权限等），需先按 JSON 识别。
  Future<GetBytesResult> postBytes(
    String uri,
    Map<String, dynamic>? body,
  ) async {
    try {
      _init();
      final response = await _dio!.post(
        uri,
        data: body,
        options: Options(responseType: ResponseType.bytes),
      );
      final data = response.data;
      if (data is List<int>) {
        try {
          final text = utf8.decode(data);
          final json = jsonDecode(text);
          if (json is Map && json.containsKey('code')) {
            final code = json['code'];
            final msg = json['message']?.toString() ?? '';
            return GetBytesResult.fail(
              code: code is int ? code : 0,
              message: msg.isNotEmpty ? msg : '业务错误',
              bodyPreview: jsonEncode({'code': code, 'message': msg}),
            );
          }
        } catch (_) {
          // 不是 JSON 当成纯二进制（图片/文件流）
        }
        return GetBytesResult.success(data);
      }
      return GetBytesResult.fail(
        code: 0,
        message: '响应格式异常',
        bodyPreview: data?.toString() ?? '',
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode ?? 0;
      String bodyPreview = '';
      final respData = e.response?.data;
      if (respData is List<int>) {
        try {
          bodyPreview = utf8.decode(respData.take(200).toList());
        } catch (_) {}
      } else if (respData != null) {
        bodyPreview = respData.toString();
        if (bodyPreview.length > 200) {
          bodyPreview = bodyPreview.substring(0, 200);
        }
      }
      if (isCertificateError(e)) {
        return GetBytesResult.fail(
          code: codeCertificateRejected,
          message: certificateRejectedMessage,
          bodyPreview: bodyPreview,
        );
      }
      if (status == 401) {
        await _handleTokenExpired();
        return GetBytesResult.fail(
          code: 401,
          message: '登录已过期',
          bodyPreview: bodyPreview,
        );
      }
      if (status == 404) {
        return GetBytesResult.fail(
          code: 404,
          message: '接口不存在（404）',
          bodyPreview: bodyPreview,
        );
      }
      return GetBytesResult.fail(
        code: status,
        message: e.message ?? '网络请求失败',
        bodyPreview: bodyPreview,
      );
    } catch (e) {
      return GetBytesResult.fail(
        code: -1,
        message: e.toString(),
        bodyPreview: '',
      );
    }
  }

  /// 上传文件（用于数据导入 .tgz 压缩包恢复）
  /// [uri] 请求路径，[filePath] 本地文件路径，[fieldName] 上传字段名
  /// 返回标准 HttpResponse，包含服务器解压输出信息
  Future<HttpResponse<T>> uploadFile<T>(
    String uri,
    String filePath,
    String fieldName, {
    bool reloginRetry = false,
    void Function(int sent, int total)? onSendProgress,
    Duration sendTimeout = const Duration(minutes: 30),
  }) async {
    try {
      _init();
      final formdata = FormData.fromMap({
        fieldName: await MultipartFile.fromFile(filePath),
      });

      final response = await _dio!.put(
        uri,
        data: formdata,
        options: Options(
          // 全选备份的 .tgz 上传可达 GB 级，全局 15s sendTimeout 会掐断
          sendTimeout: sendTimeout,
          receiveTimeout: sendTimeout,
        ),
        onSendProgress: onSendProgress,
      );

      _invalidateRelatedCache(uri);

      var result = decodeResponse<T>(response, "data", false);

      if (result.needRelogin && !reloginRetry) {
        await _handleTokenExpired();
        return await uploadFile<T>(uri, filePath, fieldName, reloginRetry: true);
      }
      if (result.authFailed && reloginRetry) {
        exitLogin();
      }

      return result;
    } on DioException catch (e) {
      final result = exceptionHandler<T>(e, uri);
      if (result.needRelogin && !reloginRetry) {
        await _handleTokenExpired();
        return await uploadFile<T>(uri, filePath, fieldName, reloginRetry: true);
      }
      if (result.authFailed && reloginRetry) {
        exitLogin();
      }
      return result;
    }
  }

  void _invalidateRelatedCache(String uri) {
    final cache = HttpCache(index);
    final path = uri.split('?').first;
    if (path.startsWith('/api/system') || path.startsWith('/open/system')) {
      cache.invalidatePrefix('/api/system');
      cache.invalidatePrefix('/open/system');
    } else if (path.startsWith('/api/user') || path.startsWith('/open/user')) {
      cache.invalidatePrefix('/api/user');
      cache.invalidatePrefix('/open/user');
    } else if (path.startsWith('/api/configs') ||
        path.startsWith('/open/configs')) {
      cache.invalidatePrefix('/api/configs');
      cache.invalidatePrefix('/open/configs');
    } else if (path.startsWith('/api/scripts') ||
        path.startsWith('/open/scripts')) {
      cache.invalidatePrefix('/api/scripts');
      cache.invalidatePrefix('/open/scripts');
    } else if (path.startsWith('/api/envs') || path.startsWith('/open/envs')) {
      cache.invalidatePrefix('/api/envs');
      cache.invalidatePrefix('/open/envs');
    } else if (path.startsWith('/api/crons') ||
        path.startsWith('/open/crons')) {
      cache.invalidatePrefix('/api/crons');
      cache.invalidatePrefix('/open/crons');
    } else if (path.startsWith('/api/logs') || path.startsWith('/open/logs')) {
      cache.invalidatePrefix('/api/logs');
      cache.invalidatePrefix('/open/logs');
    } else if (path.startsWith('/api/apps') || path.startsWith('/open/apps')) {
      cache.invalidatePrefix('/api/apps');
      cache.invalidatePrefix('/open/apps');
    } else if (path.startsWith('/api/dependencies') ||
        path.startsWith('/open/dependencies')) {
      cache.invalidatePrefix('/api/dependencies');
      cache.invalidatePrefix('/open/dependencies');
    } else if (path.startsWith('/api/subscriptions') ||
        path.startsWith('/open/subscriptions')) {
      cache.invalidatePrefix('/api/subscriptions');
      cache.invalidatePrefix('/open/subscriptions');
    } else {
      cache.invalidateAll();
    }
  }

  /// 登录态确实失效时弹窗让用户选择是否重新登录（不直接跳转）
  /// 仅由 authFailed（服务端明确 401）触发，网络错误不会走到这里
  /// 用 pushedLoginPage 防止并发请求触发多个弹窗
  /// 非当前激活账号延迟弹窗：IndexedStack 后台账号登录态失效时不打扰用户，
  /// 切换到该账号时由 MultiAccountPageState.updateIndex 触发
  Future<void> exitLogin() async {
    if (pushedLoginPage) return;

    // 非当前激活账号：标记待处理，不立即弹窗
    // 场景：多账号中有一个断网，启动时不应弹窗打扰用户
    if (MultiAccountPageState.currentAccountIndex != index) {
      pendingExitLogin = true;
      return;
    }

    pushedLoginPage = true;

    final navigatorKey = getIt<GlobalKey<NavigatorState>>(
      instanceName: index.toString(),
    );
    final context = navigatorKey.currentContext;
    if (context == null || !context.mounted) {
      // 无可用 context，复位标志，放弃跳转
      pushedLoginPage = false;
      return;
    }

    // 弹窗让用户选择：重新登录 或 取消（留在当前页面）
    final shouldLogin = await showConfirmDialog(
      context,
      title: '登录已失效',
      content: '当前账号登录状态已失效，是否重新登录？',
      cancelLabel: '取消',
      confirmLabel: '重新登录',
      danger: false,
    );

    if (shouldLogin == true) {
      getIt<UserInfoViewModel>(
        instanceName: index.toString(),
      ).exitLoginFocus(index);
      navigatorKey.currentState?.pushNamedAndRemoveUntil(
        Routes.routeLogin,
        (route) => false,
      );
    } else {
      // 用户取消，复位标志允许下次再问
      pushedLoginPage = false;
    }
  }

  /// 复位登录页跳转标志，允许下次再次触发跳转
  /// 同时清空待处理弹窗标记
  void resetExitLoginFlag() {
    pushedLoginPage = false;
    pendingExitLogin = false;
  }

  // ============ 静默重新登录（token 过期自动刷新） ============

  /// 静默刷新锁：并发请求只触发一次刷新，其他请求等待结果
  bool _isReLoggingIn = false;

  /// 检测响应内容是否为 HTML 登录页（token 失效的典型特征）
  /// 青龙面板 token 过期后返回 302 → 登录页 HTML（状态码 200），非 JSON
  static bool _isHtmlResponse(dynamic data) {
    if (data is! String) return false;
    final lower = data.toLowerCase();
    // 登录页 HTML 特征：含 <html / <!DOCTYPE / <script 标签
    return lower.contains('<html') ||
        lower.contains('<!doctype') ||
        lower.contains('<script');
  }

  /// API 接口在面板上不存在时的统一提示。
  ///
  /// 青龙 Express 对未匹配的路径会落到 `app.get('*')` 的前端 SPA 兜底，
  /// 返回 HTTP 200 + index.html。若面板的版本号（/ql/version.yaml）与实际
  /// 运行代码不一致（更新未生效/部分更新），新接口就会这样"假装成功"。
  static const String _apiNotExistMessage = "接口不存在：面板返回网页而非数据，请确认面板已真正更新到对应版本";

  /// 判断该响应是否属于 API 命名空间（/api 或 /open）。
  ///
  /// 青龙对 API 路径从不返回 HTML：正常走接口、异常返回 401/4xx JSON。
  /// 因此 API 路径出现 200 + HTML 只能是"路由不存在"的 SPA 兜底，
  /// 与 token 过期无关，重登再多次也不会成功。
  static bool _isApiRequest(Response<dynamic> response) {
    try {
      final path = response.requestOptions.uri.path;
      return path.startsWith('/api/') || path.startsWith('/open/');
    } catch (_) {
      return false;
    }
  }

  /// 判断本地是否有足够凭证进行静默刷新
  bool _canSilentRelogin() {
    final userInfo = getIt<UserInfoViewModel>(instanceName: index.toString());
    return userInfo.userName != null &&
        userInfo.userName!.isNotEmpty &&
        userInfo.passWord != null &&
        userInfo.passWord!.isNotEmpty;
  }

  /// 用本地保存的凭证静默重新登录，换取新 token
  /// 并发安全：多个请求同时失败时，只发起一次登录请求，其他请求等待结果
  /// 返回 true 表示刷新成功，可重试原请求；false 表示失败，需跳登录页
  Future<bool> silentReLogin() async {
    // 防递归：登录接口本身也会走 Http 层，若正在刷新则直接返回 false
    if (_isReLoggingIn) return false;
    _isReLoggingIn = true;

    try {
      // 无凭证（未记住密码），无法静默刷新
      if (!_canSilentRelogin()) return false;

      final userInfo = getIt<UserInfoViewModel>(instanceName: index.toString());

      // 直接用 Dio 发请求，绕过 decodeResponse 的 HTML 检测，避免递归
      // secret 登录用户用 client_id 方式，密码登录用户用账号密码方式
      final isSecretLogin = userInfo.useSecretLogined;

      final rawResponse =
          isSecretLogin
              ? await _dio!.get(
                Url.loginByClientId,
                queryParameters: {
                  'client_id': userInfo.userName,
                  'client_secret': userInfo.passWord,
                },
              )
              : await _dio!.post(
                Url.login,
                data: {
                  'username': userInfo.userName,
                  'password': userInfo.passWord,
                },
              );

      final data =
          rawResponse.data is String
              ? jsonDecode(rawResponse.data)
              : rawResponse.data;

      if (data is Map &&
          data['code'] == 200 &&
          data['data'] != null &&
          data['data']['token'] != null) {
        // 刷新成功，更新 token
        userInfo.updateToken(
          index,
          userInfo.host,
          data['data']['token'].toString(),
          userInfo.useSecretLogined,
          userInfo.rawAlias,
        );
        // 清除缓存（旧缓存可能是失败结果）
        HttpCache.clearAccount(index);
        return true;
      }

      return false;
    } catch (e) {
      logger.e('silentReLogin failed: $e');
      return false;
    } finally {
      _isReLoggingIn = false;
    }
  }

  /// 判断 401 是否为 OpenAPI 权限不足（而非 token 过期）。
  ///
  /// 青龙对 `/open/*` 的应用 scope 校验失败时，返回的是 UnauthorizedError →
  /// HTTP 401 + `{code:401, message:'暂无权限'}`，与 token 过期同为 401。
  /// 权限不足重登多少次都没用，必须与过期区分，否则会误弹"是否重新登录"。
  static bool _isScopeDenied(dynamic data) {
    dynamic decoded = data;
    if (decoded is String) {
      try {
        decoded = jsonDecode(decoded);
      } catch (_) {
        return false;
      }
    }
    if (decoded is! Map) return false;
    final message = decoded["message"]?.toString() ?? "";
    return message.contains("暂无权限");
  }

  /// TLS 证书校验失败（自签 / 过期 / 域名不匹配），见 [isCertificateVerifyFailure]。
  static bool isCertificateError(DioException e) =>
      isCertificateVerifyFailure(e);

  /// 证书校验失败的统一处理。
  ///
  /// 已信任自签证书、或非证书类握手错误时原样放行。不是当前激活账号时也不
  /// 打扰：记下待询问（见 [pendingCertificatePrompt]）后原样放行。否则只询问
  /// 一次：用户同意则为该账号持久化开启信任、重建 Dio，并把这次请求重发一次。
  Future<void> _onCertificateError(
    DioException e,
    ErrorInterceptorHandler handler,
  ) async {
    if (allowSelfSigned || !isCertificateError(e)) {
      handler.next(e);
      return;
    }
    if (MultiAccountPageState.currentAccountIndex != index) {
      pendingCertificatePrompt = true;
      handler.next(e);
      return;
    }
    try {
      final bool allowed = await (_selfSignedTrust ??=
          confirmSelfSignedTrust());
      if (!allowed) {
        handler.next(e);
        return;
      }
      // 并发失败共用同一结果：只由第一个续体重建连接，避免掐断其它重发中的请求
      if (!allowSelfSigned) {
        _grantSelfSignedTrust();
      }
      handler.resolve(await _dio!.fetch(e.requestOptions));
    } on DioException catch (retryError) {
      handler.next(retryError);
    } catch (err) {
      logger.e(err);
      handler.next(e);
    }
  }

  /// 切换到本账号时补问后台期间积压的证书询问。
  ///
  /// 没有积压时不做任何事。用户同意则开启信任、重建连接并通知页面重新加载；
  /// 拒绝则保持不信任，由失败页的「重试」再次询问。
  Future<void> resolvePendingCertificatePrompt() async {
    if (!pendingCertificatePrompt) return;
    pendingCertificatePrompt = false;
    if (allowSelfSigned) return;

    final bool allowed = await (_selfSignedTrust ??= confirmSelfSignedTrust());
    if (!allowed || allowSelfSigned) return;
    _grantSelfSignedTrust();
  }

  /// 为本账号开启自签证书信任：重建连接，并通知页面重新加载。
  /// 信任本身已由 [confirmSelfSignedTrust] 在用户同意时持久化。
  void _grantSelfSignedTrust() {
    allowSelfSigned = true;
    _rebuildDio();
    unawaited(onSelfSignedTrustGranted?.call());
  }

  /// 询问用户是否为当前账号信任面板的自签证书；同意后持久化并返回 true。
  Future<bool> confirmSelfSignedTrust() async {
    final navigatorKey = getIt<GlobalKey<NavigatorState>>(
      instanceName: index.toString(),
    );
    final context = navigatorKey.currentContext;
    if (context == null || !context.mounted) return false;

    final allowed = await showConfirmDialog(
      context,
      title: '证书校验失败',
      content:
          '无法验证面板 $host 的证书（自签、过期或与域名不匹配）。\n\n'
          '仅当这是你自己的面板、且确实使用自签证书时才选择允许。'
          '允许后本账号将不再校验该面板的证书，可在登录页关闭「允许自签证书」。',
      cancelLabel: '取消',
      confirmLabel: '允许自签证书',
      danger: false,
    );
    if (allowed != true) return false;

    if (getIt.isRegistered<UserInfoViewModel>(instanceName: index.toString())) {
      getIt<UserInfoViewModel>(instanceName: index.toString())
          .updateAllowSelfSigned(true, index);
    }
    return true;
  }

  HttpResponse<T> exceptionHandler<T>(DioException e, String path) {
    try {
      logger.e(e);
      // 证书校验失败：重建连接、静默重登都无济于事，不触发重试，直接给出可操作的提示
      if (isCertificateError(e)) {
        return HttpResponse<T>(
          success: false,
          message: certificateRejectedMessage,
          code: codeCertificateRejected,
        );
      }
      if (e.response?.statusCode == 401 && !Url.inWhiteList(path)) {
        // OpenAPI 应用 scope 不足：不触发静默刷新（重登也无法获得权限），
        // 直接返回明确提示引导用户去「应用设置」勾选对应权限
        if (_isScopeDenied(e.response?.data)) {
          return HttpResponse<T>(
            success: false,
            message: "暂无权限：请在「应用设置」中为该应用勾选对应权限",
            code: 401,
          );
        }
        // 401：服务端明确拒绝鉴权。标记 authFailed（登录态失效）触发弹窗询问，
        // needRelogin 只负责"重建连接 + 静默刷新 + 重试一次"
        return HttpResponse<T>(
          success: false,
          message: "登录已过期，请重新登录",
          code: 401,
          needRelogin: true,
          authFailed: true,
        );
      }

      // 网络错误（死连接 / 超时 / 连接失败）：只标记 needRelogin 触发重建 Dio + 重试
      // 长时间不活动后 Dio keep-alive 连接失效，表现为 connectionTimeout / receiveTimeout / connectionError
      // 重建 Dio 清空连接池后重试即可恢复，无需用户重启 app
      // ⚠️ 网络错误 ≠ 登录失效：绝不能标记 authFailed，否则慢接口超时会误弹"重新登录"
      final isNetworkError =
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.unknown;
      if (isNetworkError) {
        return HttpResponse<T>(
          success: false,
          message: "网络连接失败，请检查网络或面板状态",
          code: -1000,
          needRelogin: true,
        );
      }

      if (e.response != null && e.response!.data != null) {
        final responseData = e.response!.data;
        // responseData 可能是 String（如 HTML 错误页面），需先判断类型
        if (responseData is Map) {
          return HttpResponse(
            success: false,
            message: responseData["message"] ?? e.message,
            code: responseData["code"] ?? 0,
          );
        } else {
          // 非 JSON 响应体（空串 / HTML 兜底页）：服务端没给可读 message，
          // 按状态码兜底，避免把 Dio 原始异常文本抛给用户
          return HttpResponse(
            success: false,
            message: _readableMessageByStatus(
              e.response?.statusCode,
              e.message,
            ),
            code: e.response?.statusCode ?? 0,
          );
        }
      } else {
        return HttpResponse(
          success: false,
          message: _readableMessageByStatus(e.response?.statusCode, e.message),
          code: e.response?.statusCode ?? 0,
        );
      }
    } catch (e) {
      return HttpResponse(success: false, message: e.toString(), code: 400);
    }
  }

  /// 响应体不是 JSON（拿不到服务端 message）时，按 HTTP 状态码给出可读提示。
  ///
  /// 典型场景：新接口在面板上不存在时 Express 返回 404，响应体为 HTML/空串，
  /// 若直接透传 `e.message` 用户会看到
  /// "This exception was thrown because the response has a status code of 404..."。
  static String _readableMessageByStatus(int? status, String? fallback) {
    switch (status) {
      case 404:
        return _apiNotExistMessage;
      case 403:
        return "暂无权限（403）";
      case 500:
        return "服务器错误（500）";
      case 502:
      case 503:
      case 504:
        return "面板服务不可用（$status），请确认面板进程已启动";
      default:
        return fallback ?? "网络请求失败";
    }
  }

  static HttpResponse<T> decodeResponse<T>(
    Response<dynamic> response,
    String serializationName,
    bool compute, {
    bool wholeResponse = false,
  }) {
    int code = 0;
    if (response.statusCode == 200) {
      try {
        // responseType 为 plain 时，response.data 是 String，需先 jsonDecode
        dynamic data = response.data;
        if (data is String) {
          // 纯空白同样视为空响应（部分反代/网关会返回 "\n"）
          if (data.trim().isEmpty) {
            // 注意：这里不能标 needRelogin。空响应在正常业务里大量出现
            // （空日志、空脚本列表等），原实现会触发重建 Dio + 静默刷新 +
            // 重试，最坏还弹「是否重新登录」，用户看到的就是「日志拉不到」。
            // 只作为空数据返回，由调用方按空态处理。
            return HttpResponse<T>(
              success: true,
              code: 200,
              message: "服务器返回空响应",
            );
          }
          // 先尝试 JSON 解析：脚本/日志等读取接口的 data 字段可能是源码文本，
          // 其中若含 <script/<html 等字符串，不能误判为"token 失效的 HTML 登录页"。
          // 只有 JSON 解析失败且确实是 HTML 特征时才判定为登录失效。
          try {
            data = jsonDecode(data);
          } catch (_) {
            if (_isHtmlResponse(data)) {
              // API 路径返回 HTML = 前端 SPA 兜底（接口不存在），不是登录过期
              if (_isApiRequest(response)) {
                return HttpResponse<T>(
                  success: false,
                  code: 404,
                  message: _apiNotExistMessage,
                );
              }
              return HttpResponse<T>(
                success: false,
                code: -1000,
                message: "登录已过期，请重新登录",
                needRelogin: true,
              );
            }
            // 非 JSON 非 HTML 的异常格式：触发重建 Dio + 静默刷新 + 重试
            return HttpResponse<T>(
              success: false,
              code: -1000,
              message: "服务器响应格式异常",
              needRelogin: true,
            );
          }
        }
        if (data is! Map) {
          // 非 Map 非 HTML 的异常格式（如纯数组、纯字符串）
          // 青龙 API 标准格式为 {code, data, message}，非 Map 属于异常，触发重试
          return HttpResponse<T>(
            success: false,
            code: -1000,
            message: "服务器响应格式异常",
            needRelogin: true,
          );
        }
        if (data["code"] == 200) {
          // 部分分页接口（/logs/entries、/scripts/entries）把游标 next、versions
          // 与 data 平铺在响应顶层；开启后返回完整响应体，避免只取 data 丢游标。
          if (wholeResponse && T == String) {
            return HttpResponse<T>(
              success: true,
              code: 200,
              bean: jsonEncode(data) as T,
            );
          }
          if (data[serializationName] != null) {
            if (T == NullResponse) {
              return HttpResponse<T>(success: true, code: 200);
            }

            dynamic serialData = data[serializationName];
            T t;
            if (T == String) {
              if (serialData is String) {
                t = serialData as T;
              } else {
                t = jsonEncode(serialData) as T;
              }
              return HttpResponse<T>(success: true, code: 200, bean: t);
            } else {
              T bean = JsonConversion$Json.fromJson<T>(serialData);
              return HttpResponse<T>(success: true, code: 200, bean: bean);
            }
          } else {
            return HttpResponse<T>(success: true, code: 200);
          }
        } else {
          String message = data["message"]?.toString() ?? "请求失败";
          // 过滤底层库（GSON/Moshi等）错误信息，给用户友好提示
          if (message.contains("JsonReader") ||
              message.contains("malformed JSON") ||
              message.contains("com.google.gson") ||
              message.contains("com.squareup.moshi")) {
            message = "服务器响应异常，请检查面板服务状态";
          }
          return HttpResponse<T>(
            success: false,
            code: data["code"],
            message: message,
            extra: Map<String, dynamic>.from(data),
          );
        }
      } catch (e) {
        logger.e(e);
        // catch 分支也检测 HTML：jsonDecode 抛异常时，原始数据可能是 HTML 登录页
        final rawData = response.data;
        if (_isHtmlResponse(rawData)) {
          // API 路径返回 HTML = 前端 SPA 兜底（接口不存在），不是登录过期
          if (_isApiRequest(response)) {
            return HttpResponse<T>(
              success: false,
              code: 404,
              message: _apiNotExistMessage,
            );
          }
          return HttpResponse<T>(
            success: false,
            code: -1000,
            message: "登录已过期，请重新登录",
            needRelogin: true,
          );
        }
        // 格式异常也可能是 token 过期（服务器返回非 HTML 的非 JSON 内容）
        // 或 Dio 连接池失效导致响应乱码/截断
        // 标记 needRelogin 触发重建 Dio + 静默刷新 + 重试
        final preview =
            rawData is String
                ? (rawData.length > 200 ? rawData.substring(0, 200) : rawData)
                : rawData.toString();
        logger.e('decodeResponse 格式异常，响应内容预览: $preview');
        return HttpResponse<T>(
          success: false,
          code: -1000,
          message: "服务器响应格式异常",
          needRelogin: true,
        );
      }
    } else {
      code = response.statusCode ?? 0;
      // 非 200 也尽量保留响应体附加字段（如 413 historyUnavailable/currentHash）
      Map<String, dynamic>? extra;
      try {
        dynamic body = response.data;
        if (body is String) body = jsonDecode(body);
        if (body is Map) extra = Map<String, dynamic>.from(body);
      } catch (_) {}
      return HttpResponse(
        success: false,
        code: code,
        message: (extra?["message"]?.toString()) ?? response.statusMessage,
        extra: extra,
      );
    }
  }
}

class HttpResponse<T> {
  late bool success;
  String? message;
  late int code;
  T? bean;

  /// 标记响应被识别为需要「重建连接 + 静默刷新 + 重试一次」
  /// 来源：401 / 网络错误 / 响应格式异常 / 空响应。
  /// ⚠️ 不代表登录态失效，**不能**据此弹重新登录弹窗（见 [authFailed]）。
  bool needRelogin;

  /// 标记「登录态确实失效」：服务端明确返回 401 且非权限不足。
  /// 只有它在重试后仍为 true 才弹「是否重新登录」，避免网络抖动/慢接口超时
  /// 被误判成登录失败。
  bool authFailed;

  /// 服务端原始响应体（仅错误时保留）。
  /// 用于读取附加字段，如 2.23.0 保存脚本超限返回的
  /// `historyUnavailable` / `currentHash`。
  Map<String, dynamic>? extra;

  HttpResponse({
    required this.success,
    this.message,
    required this.code,
    this.bean,
    this.needRelogin = false,
    this.authFailed = false,
    this.extra,
  });
}

/// 二进制文件拉取结果（含错误详情）
/// 比简单返回 `List<int>?` 更能帮助定位青龙接口问题
class GetBytesResult {
  final bool success;
  final int code; // HTTP 状态码（0/-1 表示非 HTTP 错误）
  final String? message;
  final List<int> bytes;
  final String bodyPreview; // 错误响应体前 200 字符

  GetBytesResult._({
    required this.success,
    required this.code,
    this.message,
    required this.bytes,
    this.bodyPreview = '',
  });

  factory GetBytesResult.success(List<int> bytes) =>
      GetBytesResult._(success: true, code: 200, bytes: bytes);

  factory GetBytesResult.fail({
    required int code,
    String? message,
    String bodyPreview = '',
  }) => GetBytesResult._(
    success: false,
    code: code,
    message: message,
    bytes: const [],
    bodyPreview: bodyPreview,
  );
}

class DeserializeAction<T> {
  final dynamic json;

  DeserializeAction(this.json);

  T invoke() {
    return json as T;
  }

  static dynamic invokeJson(DeserializeAction a) => a.invoke();
}

mixin BaseBean<T> {
  T fromJson(Map<String, dynamic> json);
}

class CronBean with BaseBean<CronBean> {
  @override
  CronBean fromJson(Map<String, dynamic> json) {
    return CronBean();
  }
}

void decode<T>() async {
  foundation.compute(DeserializeAction.invokeJson, DeserializeAction<T>({}));
}

class NullResponse {}

class NotLoginException implements Exception {}

/// 大响应 Isolate 解码阈值:256KB
/// 超过此长度的响应字符串会在 Isolate 中预先 jsonDecode
/// 避免主线程卡顿(主要场景:大脚本、大日志详情)
const int _isolateDecodeThreshold = 256 * 1024;

/// 在 Isolate 中执行 jsonDecode
/// 顶层函数,compute 要求被调用函数必须是静态/顶层
dynamic _decodeJsonInIsolate(String raw) {
  return jsonDecode(raw);
}
