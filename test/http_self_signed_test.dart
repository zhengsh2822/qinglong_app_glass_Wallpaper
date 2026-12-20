import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/http/http_cache.dart';
import 'package:qinglong_app/base/multi_account_userinfo_viewmodel.dart';
import 'package:qinglong_app/base/userinfo_viewmodel.dart';
import 'package:qinglong_app/main.dart';
import 'package:qinglong_app/utils/login_helper.dart';
import 'package:qinglong_app/utils/sp_utils.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 面板证书校验：默认不再接受任意证书，信任自签证书按账号显式开启。
///
/// 用假适配器模拟 dart:io 的证书校验失败，不发起真实 TLS 连接；
/// 真实握手的回归用例见 http_self_signed_real_tls_test.dart。
///
/// ⚠️ 异常必须按 dart:io 的真实结构构造：HandshakeException.message 固定是
/// 「Handshake error in client」，校验失败的原因在 osError 里；Dio 原样放进
/// error 字段、不设 message。曾经用例把整段文字塞进 message，与真实结构对不上，
/// 单测全绿但真机认不出证书错误。
final HandshakeException certFailure = HandshakeException(
  'Handshake error in client',
  OSError(
    'CERTIFICATE_VERIFY_FAILED: self signed certificate(handshake.cc:359)',
  ),
);

/// Dio 的包装方式：异常原样放进 error，类型 unknown，message 为空。
DioException certError(RequestOptions options) =>
    DioException(requestOptions: options, error: certFailure);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const account = '0';
  const certReason =
      'HandshakeException: Handshake error in client (OS Error: '
      'CERTIFICATE_VERIFY_FAILED: self signed certificate(handshake.cc:359))';

  group('isCertificateError', () {
    final options = RequestOptions(path: '/api/crons');

    test('证书校验失败的握手异常（dart:io 真实形态）', () {
      expect(Http.isCertificateError(certError(options)), isTrue);
    });

    test('被包成 connectionError 时同样识别', () {
      final e = DioException.connectionError(
        requestOptions: options,
        reason: 'Handshake error in client',
        error: certFailure,
      );
      expect(Http.isCertificateError(e), isTrue);
    });

    test('error 丢失时凭 message 文本识别', () {
      final e = DioException(
        requestOptions: options,
        message: certReason,
        type: DioExceptionType.unknown,
      );
      expect(Http.isCertificateError(e), isTrue);
    });

    test('其它握手错误不算证书问题', () {
      final handshake = DioException(
        requestOptions: options,
        error: HandshakeException('Connection terminated during handshake'),
      );
      expect(Http.isCertificateError(handshake), isFalse);

      final tls = DioException(
        requestOptions: options,
        error: TlsException('Connection terminated during handshake'),
      );
      expect(Http.isCertificateError(tls), isFalse);
    });

    test('普通连接错误与 HTTP 错误不算证书问题', () {
      final conn = DioException.connectionError(
        requestOptions: options,
        reason: 'refused',
        error: const SocketException('Connection refused'),
      );
      expect(Http.isCertificateError(conn), isFalse);

      final http401 = DioException.badResponse(
        statusCode: 401,
        requestOptions: options,
        response: Response<dynamic>(requestOptions: options, statusCode: 401),
      );
      expect(Http.isCertificateError(http401), isFalse);
    });
  });

  group('底层客户端的证书放行', () {
    test('默认不装放行回调，保持系统证书校验', () {
      final spy = _SpyClient();
      Http('https://panel.test', 0).configureCertificateCheck(spy);
      expect(spy.acceptsInvalidCertificate, isFalse);
    });

    test('账号开启信任后放行校验失败的证书', () {
      final spy = _SpyClient();
      Http('https://panel.test', 0, allowSelfSigned: true)
          .configureCertificateCheck(spy);
      expect(spy.acceptsInvalidCertificate, isTrue);
    });
  });

  group('登录成功后保存的证书信任', () {
    test('登录页勾选：保存信任', () {
      expect(LoginHelper.trustToPersist(fromSwitch: true, http: null), isTrue);
    });

    test('未勾选且未经弹窗放行：保持不信任', () {
      expect(
        LoginHelper.trustToPersist(
          fromSwitch: false,
          http: Http('https://panel.test', 0),
        ),
        isFalse,
      );
    });

    test('未勾选但本次登录经确认弹窗放行：保存信任，下次冷启动不再弹窗', () {
      expect(
        LoginHelper.trustToPersist(
          fromSwitch: false,
          http: Http('https://panel.test', 0, allowSelfSigned: true),
        ),
        isTrue,
      );
    });
  });

  group('证书校验失败时的处理', () {
    setUp(() {
      MultiAccountPageState.currentAccountIndex = 0;
      // 成功响应会进按账号的内存缓存（任务列表 1 分钟），用例之间要隔离
      HttpCache.clearAll();
      if (!getIt.isRegistered<UserInfoViewModel>(instanceName: account)) {
        getIt.registerSingleton<UserInfoViewModel>(
          UserInfoViewModel(),
          instanceName: account,
        );
      }
    });

    tearDown(() {
      MultiAccountPageState.currentAccountIndex = 0;
    });

    test('用户同意：为该账号开启信任并重发本次请求', () async {
      final http = _TestHttp();
      http.onPrompt = (h) async {
        h.grant();
        return true;
      };

      final result = await http.get<String>('/api/crons', const <String, String?>{});

      expect(result.success, isTrue);
      expect(result.bean, 'ok');
      expect(http.allowSelfSigned, isTrue);
      expect(http.prompts, 1);
    });

    test('用户拒绝：返回证书校验失败，且不再重复询问', () async {
      final http = _TestHttp();
      http.onPrompt = (_) async => false;

      final first = await http.get<String>('/api/crons', const <String, String?>{});
      expect(first.success, isFalse);
      expect(first.code, Http.codeCertificateRejected);
      expect(first.message, Http.certificateRejectedMessage);
      expect(first.needRelogin, isFalse);
      expect(http.allowSelfSigned, isFalse);

      // 拒绝结果在 clear() 之前一直有效，避免每个请求都弹一次
      final second = await http.get<String>('/api/envs', const <String, String?>{});
      expect(second.success, isFalse);
      expect(http.prompts, 1);

      http.clear();
      await http.get<String>('/api/envs', const <String, String?>{});
      expect(http.prompts, 2);
    });

    test('用户同意：通知页面重新加载一次', () async {
      final http = _TestHttp();
      int notified = 0;
      http.onSelfSignedTrustGranted = () async => notified++;
      http.onPrompt = (h) async {
        h.grant();
        return true;
      };

      final result = await http.get<String>('/api/crons', const <String, String?>{});

      expect(result.success, isTrue);
      expect(notified, 1);
      expect(http.pendingCertificatePrompt, isFalse);
    });

    test('后台账号：记为待询问，不弹窗也不通知页面', () async {
      MultiAccountPageState.currentAccountIndex = 1;
      final http = _TestHttp();
      int notified = 0;
      http.onSelfSignedTrustGranted = () async => notified++;
      http.onPrompt = (h) async {
        h.grant();
        return true;
      };

      final result = await http.get<String>('/api/crons', const <String, String?>{});

      expect(result.code, Http.codeCertificateRejected);
      expect(http.prompts, 0);
      expect(notified, 0);
      expect(http.pendingCertificatePrompt, isTrue);
      expect(http.allowSelfSigned, isFalse);
    });

    test('切到该账号时补问：同意后开启信任并通知页面', () async {
      MultiAccountPageState.currentAccountIndex = 1;
      final http = _TestHttp();
      int notified = 0;
      http.onSelfSignedTrustGranted = () async => notified++;
      await http.get<String>('/api/crons', const <String, String?>{});

      MultiAccountPageState.currentAccountIndex = 0;
      http.onPrompt = (h) async {
        h.grant();
        return true;
      };
      await http.resolvePendingCertificatePrompt();

      expect(http.prompts, 1);
      expect(http.allowSelfSigned, isTrue);
      expect(http.pendingCertificatePrompt, isFalse);
      expect(notified, 1);

      // 信任后不再弹窗
      await http.get<String>('/api/envs', const <String, String?>{});
      expect(http.prompts, 1);
    });

    test('切到该账号时补问被拒绝：保持不信任，页面不重载', () async {
      MultiAccountPageState.currentAccountIndex = 1;
      final http = _TestHttp();
      int notified = 0;
      http.onSelfSignedTrustGranted = () async => notified++;
      await http.get<String>('/api/crons', const <String, String?>{});

      MultiAccountPageState.currentAccountIndex = 0;
      http.onPrompt = (_) async => false;
      await http.resolvePendingCertificatePrompt();

      expect(http.prompts, 1);
      expect(http.allowSelfSigned, isFalse);
      expect(http.pendingCertificatePrompt, isFalse);
      expect(notified, 0);
    });

    test('没有待询问时什么都不做；clear() 会清掉待询问', () async {
      final http = _TestHttp();
      http.onPrompt = (_) async => false;

      await http.resolvePendingCertificatePrompt();
      expect(http.prompts, 0);

      MultiAccountPageState.currentAccountIndex = 1;
      await http.get<String>('/api/crons', const <String, String?>{});
      expect(http.pendingCertificatePrompt, isTrue);

      http.clear();
      MultiAccountPageState.currentAccountIndex = 0;
      await http.resolvePendingCertificatePrompt();
      expect(http.prompts, 0);
    });

    test('用户主动重试后可再次询问', () async {
      final http = _TestHttp();
      http.onPrompt = (_) async => false;
      await http.get<String>('/api/crons', const <String, String?>{});
      expect(http.prompts, 1);

      // 失败页「重试」按钮会先调用它：不能把用户主动的重试也一并挡掉
      http.resetCertificatePrompt();
      await http.get<String>('/api/envs', const <String, String?>{});
      expect(http.prompts, 2);
      expect(http.allowSelfSigned, isFalse);
    });

    test('并发失败共用同一次询问', () async {
      final http = _TestHttp();
      final decision = Completer<bool>();
      http.onPrompt = (h) {
        h.grant();
        return decision.future;
      };

      final a = http.get<String>('/api/a', const <String, String?>{});
      final b = http.get<String>('/api/b', const <String, String?>{});
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(http.prompts, 1);

      decision.complete(true);
      expect((await a).success, isTrue);
      expect((await b).success, isTrue);
      expect(http.prompts, 1);
    });

    test('后台账号不打扰用户', () async {
      MultiAccountPageState.currentAccountIndex = 1;
      final http = _TestHttp();

      final result = await http.get<String>('/api/crons', const <String, String?>{});

      expect(result.success, isFalse);
      expect(result.code, Http.codeCertificateRejected);
      expect(http.prompts, 0);
    });

    test('已信任自签证书的账号直接请求，不询问', () async {
      final http = _TestHttp(allowSelfSigned: true)..grant();

      final result = await http.get<String>('/api/crons', const <String, String?>{});

      expect(result.success, isTrue);
      expect(http.prompts, 0);
    });

    test('已信任但仍握手失败时不循环询问', () async {
      final http = _TestHttp(allowSelfSigned: true);

      final result = await http.get<String>('/api/crons', const <String, String?>{});

      expect(result.success, isFalse);
      expect(http.prompts, 0);
    });
  });

  group('信任设置按账号持久化', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await SpUtil.getInstance();
      getIt.registerSingleton<MultiAccountUserInfoViewModel>(
        MultiAccountUserInfoViewModel(),
      );
    });

    tearDownAll(() {
      getIt.unregister<MultiAccountUserInfoViewModel>();
    });

    // group 体在声明时就会执行，仓库要等 setUpAll 注册后再取，所以写成函数
    MultiAccountUserInfoViewModel accounts() =>
        getIt<MultiAccountUserInfoViewModel>();

    test('开启与关闭都写入会话列表', () {
      final vm = UserInfoViewModel(host: 'https://a.test');
      vm.updateToken(0, 'https://a.test', 'tok', false, null,
          allowSelfSigned: true);
      expect(vm.allowSelfSigned, isTrue);
      expect(accounts().tokenBeans.single.allowSelfSigned, isTrue);

      vm.updateAllowSelfSigned(false, 0);
      expect(vm.allowSelfSigned, isFalse);
      expect(accounts().tokenBeans.single.allowSelfSigned, isFalse);
    });

    test('未显式传入时沿用当前设置', () {
      final vm = UserInfoViewModel(host: 'https://a.test');
      vm.updateToken(0, 'https://a.test', 'tok', false, null,
          allowSelfSigned: true);

      // 静默刷新 token 的调用方式：不传该参数
      vm.updateToken(0, 'https://a.test', 'tok2', false, null);
      expect(vm.allowSelfSigned, isTrue);
      expect(accounts().tokenBeans.single.allowSelfSigned, isTrue);
    });

    test('换面板后不继承信任', () {
      final vm = UserInfoViewModel(host: 'https://a.test');
      vm.updateToken(0, 'https://a.test', 'tok', false, null,
          allowSelfSigned: true);

      vm.updateToken(0, 'https://b.test', 'tok', false, null);
      expect(vm.allowSelfSigned, isFalse);
      expect(accounts().tokenBeans.single.allowSelfSigned, isFalse);
    });

    test('退出登录保留设置，删除账号后清空', () {
      final vm = UserInfoViewModel(host: 'https://a.test');
      vm.updateToken(0, 'https://a.test', 'tok', false, null,
          allowSelfSigned: true);

      vm.exitLoginFocus(0);
      expect(vm.allowSelfSigned, isTrue);
      expect(accounts().tokenBeans.single.allowSelfSigned, isTrue);

      vm.clearCurrentInfo(0);
      expect(vm.allowSelfSigned, isFalse);
      expect(accounts().tokenBeans.single.allowSelfSigned, isFalse);
    });

    test('登录历史随账号保存该设置', () {
      final vm = UserInfoViewModel(host: 'https://a.test');
      vm.updateUserName('https://a.test', 'u', 'p', false, null,
          allowSelfSigned: true);
      expect(accounts().historyAccounts.single.allowSelfSigned, isTrue);
    });

    test('登录页取消勾选：立即收回会话与登录历史里的信任', () {
      final vm = UserInfoViewModel(host: 'https://a.test');
      vm.updateToken(0, 'https://a.test', 'tok', false, null,
          allowSelfSigned: true);
      // 另一个面板的信任不能被连带收回
      accounts().save2HistoryAccount(
          UserInfoBean(host: 'https://b.test', allowSelfSigned: true));

      vm.revokeSelfSignedTrust(0, 'https://a.test');

      expect(vm.allowSelfSigned, isFalse);
      expect(accounts().tokenBeans.single.allowSelfSigned, isFalse);
      final history = accounts().historyAccounts;
      expect(
        history.firstWhere((b) => b.host == 'https://a.test').allowSelfSigned,
        isFalse,
      );
      expect(
        history.firstWhere((b) => b.host == 'https://b.test').allowSelfSigned,
        isTrue,
      );

      accounts().removeHistoryAccount('https://b.test');
    });

    test('JSON 往返保留设置，旧数据默认关闭', () {
      final bean = TokenBean(host: 'h', token: 't', allowSelfSigned: true);
      expect(TokenBean.fromJson(bean.toJson()).allowSelfSigned, isTrue);
      expect(
        TokenBean.fromJson(<String, dynamic>{'host': 'h', 'token': 't'})
            .allowSelfSigned,
        isFalse,
      );

      final history = UserInfoBean(host: 'h', allowSelfSigned: true);
      expect(UserInfoBean.fromJson(history.toJson()).allowSelfSigned, isTrue);
      expect(
        UserInfoBean.fromJson(<String, dynamic>{'host': 'h'}).allowSelfSigned,
        isFalse,
      );
    });
  });
}

/// 可控的 Http：假适配器模拟证书校验失败，询问结果由测试决定。
class _TestHttp extends Http {
  _TestHttp({super.allowSelfSigned}) : super('https://panel.test', 0);

  /// 面板证书是否已被接受（对应真实场景里 badCertificateCallback 放行）。
  bool _trusted = false;

  int prompts = 0;
  Future<bool> Function(_TestHttp http)? onPrompt;

  void grant() => _trusted = true;

  @override
  HttpClientAdapter createAdapter(String host) =>
      _FakeAdapter(() => _trusted);

  @override
  Future<bool> confirmSelfSignedTrust() {
    prompts++;
    return onPrompt?.call(this) ?? Future<bool>.value(true);
  }
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._accepted);

  final bool Function() _accepted;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (!_accepted()) {
      throw certError(options);
    }
    return ResponseBody.fromString(
      '{"code":200,"data":"ok"}',
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 只记录「是否被装上证书放行回调」的假 HttpClient。
class _SpyClient implements HttpClient {
  bool acceptsInvalidCertificate = false;

  @override
  set badCertificateCallback(
    bool Function(X509Certificate cert, String host, int port)? callback,
  ) {
    acceptsInvalidCertificate = callback != null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
