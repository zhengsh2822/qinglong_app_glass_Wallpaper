import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/base/sp_const.dart';
import 'package:qinglong_app/utils/sp_utils.dart';
import 'package:qinglong_app/utils/webdav_backup_utils.dart';
import 'package:qinglong_app/utils/webdav_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WebDAV 客户端的证书校验：本机起一个自签证书的 HTTPS 服务，走真实 TLS，
/// 与线上行为一致（不用假适配器）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // 测试绑定会把 HttpClient 换成固定返回 400 的 mock；这里要真实握手，撤掉它
  HttpOverrides.global = null;

  final context = SecurityContext()
    ..useCertificateChainBytes(
      File('test/fixtures/self_signed_test_cert.pem').readAsBytesSync(),
    )
    ..usePrivateKeyBytes(
      File('test/fixtures/self_signed_test_key.pem').readAsBytesSync(),
    );

  late SecureServerSocket server;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SpUtil.getInstance();
  });

  setUp(() async {
    server = await SecureServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    final body = ascii.encode(
      '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:"><d:response>'
      '<d:href>/dav/</d:href><d:propstat><d:prop><d:resourcetype>'
      '<d:collection/></d:resourcetype></d:prop>'
      '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
      '</d:multistatus>',
    );
    final head = ascii.encode(
      'HTTP/1.1 207 Multi-Status\r\n'
      'Content-Type: application/xml\r\n'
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
          // 客户端拒绝证书时，服务端这一侧的握手同样会报错，属于预期
          onError: (_) => socket.destroy(),
          onDone: () => socket.destroy(),
        );
      },
      onError: (_) {},
    );
  });

  tearDown(() async {
    await server.close();
    SpUtil.putBool(spWebDavAllowSelfSigned, false);
  });

  String baseUrl() => 'https://127.0.0.1:${server.port}/dav';

  group('真实握手', () {
    test('默认校验证书：自签证书被拒，抛出带指引的证书异常', () async {
      final client = WebDavClient(baseUrl(), user: 'u', password: 'p');
      addTearDown(client.dispose);

      await expectLater(
        client.ping(),
        throwsA(
          isA<WebDavCertificateException>()
              .having((e) => e.host, '主机', startsWith('127.0.0.1'))
              .having(
                (e) => e.toString(),
                '提示',
                '证书校验失败：请在服务器配置中开启「允许自签证书」后重试',
              ),
        ),
      );
    });

    test('允许自签证书后握手成功', () async {
      final client = WebDavClient(
        baseUrl(),
        user: 'u',
        password: 'p',
        allowSelfSigned: true,
      );
      addTearDown(client.dispose);

      await client.ping();
      expect(await client.list('qinglong_app_backup'), isEmpty);
    });
  });

  group('按设置决定是否信任', () {
    setUp(() {
      SpUtil.putString(spWebDavUrl, baseUrl());
      SpUtil.putString(spWebDavUser, 'u');
      SpUtil.putString(spWebDavPassword, 'p');
    });

    test('开关关闭（默认）：测试连接报证书异常', () async {
      expect(WebDavBackupUtils.allowSelfSigned, isFalse);
      await expectLater(
        WebDavBackupUtils.testConnection(),
        throwsA(isA<WebDavCertificateException>()),
      );
    });

    test('开关打开：测试连接成功', () async {
      SpUtil.putBool(spWebDavAllowSelfSigned, true);

      expect(WebDavBackupUtils.allowSelfSigned, isTrue);
      await WebDavBackupUtils.testConnection();
    });
  });

  group('地址处理', () {
    WebDavClient client(String url) =>
        WebDavClient(url, user: 'u', password: 'p');

    test('全角协议头、句号、大小写都能识别', () {
      expect(client('ｈｔｔｐｓ：／／example。com/dav/').baseDir,
          'https://example.com/dav/');
      expect(client('HTTPS://example.com/dav//').baseDir,
          'https://example.com/dav/');
      expect(client('http://nas.local').baseDir, 'http://nas.local/');
    });

    test('没写协议头默认 https', () {
      expect(client('dav.jianguoyun.com/dav').baseDir,
          'https://dav.jianguoyun.com/dav/');
      expect(WebDavClient.isHttps('dav.jianguoyun.com/dav'), isTrue);
      expect(WebDavClient.isHttps('http://nas.local'), isFalse);
    });

    test('提示用的主机：非默认端口带端口，其余只留主机', () {
      expect(WebDavClient.hostOf('https://dav.jianguoyun.com/dav/'),
          'dav.jianguoyun.com');
      expect(WebDavClient.hostOf('http://nas.local:5006/'), 'nas.local:5006');
      expect(WebDavClient.hostOf(''), '');
    });
  });
}
