import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/http/http_cache.dart';
import 'package:qinglong_app/base/userinfo_viewmodel.dart';
import 'package:qinglong_app/main.dart';

/// 真实 TLS 握手的回归用例：本机起一个自签证书的 HTTPS 服务，
/// 走 dart:io → Dio 的完整链路。假适配器只能验证「假定异常长这样时」的处理，
/// 这里保证假定的异常和 dart:io 真实抛出的一致。
///
/// 不能调用 TestWidgetsFlutterBinding.ensureInitialized()：它会装上 HttpOverrides，
/// 把 HttpClient 换成固定返回 400 的 mock，握手就不会真的发生。
void main() {
  final context = SecurityContext()
    ..useCertificateChainBytes(
      File('test/fixtures/self_signed_test_cert.pem').readAsBytesSync(),
    )
    ..usePrivateKeyBytes(
      File('test/fixtures/self_signed_test_key.pem').readAsBytesSync(),
    );

  /// 最小 HTTPS 服务：收到请求头后回一段面板风格的 JSON。
  late SecureServerSocket server;

  setUp(() async {
    server = await SecureServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    final body = ascii.encode('{"code":200,"data":"ok"}');
    final head = ascii.encode(
      'HTTP/1.1 200 OK\r\n'
      'Content-Type: application/json\r\n'
      'Content-Length: ${body.length}\r\n'
      'Connection: close\r\n\r\n',
    );
    server.listen(
      (socket) {
        socket.listen(
          (_) {
            socket.add(head);
            socket.add(body);
            socket.close();
          },
          onError: (_) => socket.destroy(),
          onDone: () => socket.destroy(),
        );
      },
      // 客户端拒绝证书时，服务端这一侧的握手同样会报错，属于预期
      onError: (_) {},
    );

    if (!getIt.isRegistered<UserInfoViewModel>(instanceName: '0')) {
      getIt.registerSingleton<UserInfoViewModel>(
        UserInfoViewModel(),
        instanceName: '0',
      );
    }
  });

  tearDown(() async {
    await server.close();
    HttpCache.clearAll();
    MultiAccountPageState.currentAccountIndex = 0;
  });

  String baseUrl() => 'https://127.0.0.1:${server.port}';

  test('真实握手失败能被识别为证书校验失败', () async {
    final dio = Dio(BaseOptions(baseUrl: baseUrl()));
    final adapter = IOHttpClientAdapter();
    adapter.createHttpClient = () => HttpClient();
    dio.httpClientAdapter = adapter;

    await expectLater(
      dio.get('/api/system'),
      throwsA(
        isA<DioException>().having(
          (e) => Http.isCertificateError(e),
          '证书校验失败',
          isTrue,
        ),
      ),
    );
  });

  test('未信任自签证书：返回证书提示，且不重试', () async {
    // 后台账号不弹确认窗，直接拿到最终结果
    MultiAccountPageState.currentAccountIndex = 1;

    final http = _CountingHttp(baseUrl(), 0);
    final result = await http.get<String>(
      '/api/crons',
      const <String, String?>{},
    );

    expect(result.success, isFalse);
    expect(result.code, Http.codeCertificateRejected);
    expect(result.message, Http.certificateRejectedMessage);
    // 被当成网络错误时会「重建连接 + 重试一次」，这里必须只发一次
    expect(http.fetches, 1);
  });

  test('信任自签证书后真实握手成功', () async {
    final http = _CountingHttp(baseUrl(), 0, allowSelfSigned: true);
    final result = await http.get<String>(
      '/api/crons',
      const <String, String?>{},
    );

    expect(result.success, isTrue);
    expect(result.bean, 'ok');
    expect(http.fetches, 1);
  });
}

/// 真实适配器外包一层计数：重试会让 fetch 多调用一次。
class _CountingAdapter implements HttpClientAdapter {
  _CountingAdapter(this._inner);

  final HttpClientAdapter _inner;
  int fetches = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    fetches++;
    return _inner.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

class _CountingHttp extends Http {
  _CountingHttp(super.host, super.index, {super.allowSelfSigned});

  _CountingAdapter? _adapter;

  @override
  HttpClientAdapter createAdapter(String host) =>
      _adapter ??= _CountingAdapter(super.createAdapter(host));

  int get fetches => _adapter?.fetches ?? 0;
}
