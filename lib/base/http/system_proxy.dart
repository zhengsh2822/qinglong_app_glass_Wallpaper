import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/services.dart';

/// 系统代理读取（Android）
///
/// Dart 的 HttpClient 默认**不会**读取系统 HTTP 代理（与浏览器/系统组件不同），
/// 因此开启 Clash 等"系统代理"模式后，GitHub 版本检测等外网请求仍会直连并失败。
/// 这里通过原生通道读取系统代理，显式套用到 Dio 上。
/// （VPN/TUN 全局模式本身接管全部流量，读取不到代理时直连即可。）
class SystemProxy {
  static const MethodChannel _channel = MethodChannel(
    'com.qlapp.qinglong_app/system_proxy',
  );

  /// 返回 "host:port"，无系统代理或非 Android 时返回 null
  static Future<String?> address() async {
    if (!Platform.isAndroid) return null;
    try {
      final Map<dynamic, dynamic>? res = await _channel.invokeMethod<Map>(
        'getProxy',
      );
      final String? host = res?['host']?.toString();
      final dynamic port = res?['port'];
      if (host != null && host.isNotEmpty && port is int && port > 0) {
        return '$host:$port';
      }
    } catch (_) {
      // 读取失败按无代理处理
    }
    return null;
  }

  /// 创建自动套用系统代理的 Dio（GitHub 等外网请求专用）
  static Future<Dio> createDio() async {
    final String? proxy = await address();
    final Dio dio = Dio();
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final HttpClient client = HttpClient();
        if (proxy != null) {
          client.findProxy = (Uri uri) => 'PROXY $proxy';
        }
        return client;
      },
    );
    return dio;
  }
}
