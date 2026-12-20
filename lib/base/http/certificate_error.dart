import 'dart:io';

import 'package:dio/dio.dart';

/// TLS 证书校验失败（自签 / 过期 / 域名不匹配）的识别，面板请求与 WebDAV 共用。
///
/// dart:io 抛 HandshakeException：message 固定是「Handshake error in client」，
/// 具体原因在 osError 里（CERTIFICATE_VERIFY_FAILED: ...）。Dio 把它原样放进
/// error 字段，message 可能为空。
/// 握手中的其它错误（连接被重置、协议不匹配）不属于这一类，仍按网络错误处理。
bool isCertificateVerifyFailure(DioException e) {
  final Object? error = e.error;
  final String message = e.message ?? '';
  if (error is HandshakeException) {
    return '$message ${error.message} ${error.osError?.message ?? ''}'
        .contains('CERTIFICATE_VERIFY_FAILED');
  }
  return message.contains('HandshakeException') &&
      message.contains('CERTIFICATE_VERIFY_FAILED');
}
