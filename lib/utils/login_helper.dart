import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/module/login/login_bean.dart';
import 'package:qinglong_app/utils/extension.dart';


class LoginHelper {
  static int success = 0;
  static int failed = 1;
  static int twiceLogin = 2;

  final String host;
  final String userName;
  final String password;
  final String? alias;
  final bool rememberPassword;

  /// 本次登录是否信任面板的自签证书（登录页开关）。
  final bool allowSelfSigned;

  LoginHelper(
    this.host,
    this.userName,
    this.password,
    this.rememberPassword,
    this.alias, {
    this.allowSelfSigned = false,
  });

  Future<int> login(BuildContext context) async {
    final http = SingleAccountPageState.ofHttp(context);
    http?.clear();
    http?.allowSelfSigned = allowSelfSigned;
    SingleAccountPageState.ofHttp(context)?.host = host;

    SingleAccountPageState.ofUserInfo(context).updateHost(host);
    HttpResponse<LoginBean> response;

    if (loginByUserName()) {
      response = await SingleAccountPageState.ofApi(
        context,
      ).login(userName, password);
    } else {
      response = await SingleAccountPageState.ofApi(
        context,
      ).loginByClientId(userName, password);
    }
    if (!context.mounted) return failed;
    if (response.success) {
      loginSuccess(context, response, userName, password);
      return success;
    } else if (loginByUserName() && response.code == 401) {
      //可能用户使用的是老版本qinglong
      HttpResponse<LoginBean> oldResponse = await SingleAccountPageState.ofApi(
        context,
      ).loginOld(userName, password);
      if (!context.mounted) return failed;
      if (oldResponse.success) {
        loginSuccess(context, oldResponse, userName, password);
        return success;
      } else {
        (oldResponse.message ?? "请检查网络情况").toast();
        if (oldResponse.code == 420) {
          return twiceLogin;
        } else {
          return failed;
        }
      }
    } else {
      (response.message ?? "请检查网络情况").toast();
      //420代表需要二次验证
      if (response.code == 420) {
        return twiceLogin;
      } else {
        return failed;
      }
    }
  }

  Future<int> loginTwice(BuildContext context, String code) async {
    HttpResponse<LoginBean> response = await SingleAccountPageState.ofApi(
      context,
    ).loginTwo(userName, password, code);
    if (!context.mounted) return failed;
    if (response.success) {
      loginSuccess(context, response, userName, password);
      return success;
    } else {
      (response.message ?? "请检查网络情况").toast();
      return failed;
    }
  }

  void loginSuccess(
    BuildContext context,
    HttpResponse<LoginBean> response,
    String userName,
    String password,
  ) {
    // 复位登录页跳转标志，允许下次 token 过期时再次触发静默刷新 / 跳转
    SingleAccountPageState.ofHttp(context)?.resetExitLoginFlag();
    // 弹窗点过的允许不能被登录页开关覆盖，否则下次冷启动又要再弹一次
    final bool trustSelfSigned = trustToPersist(
      fromSwitch: allowSelfSigned,
      http: SingleAccountPageState.ofHttp(context),
    );
    SingleAccountPageState.ofUserInfo(context).updateToken(
      SingleAccountPageState.ofIndex(context),
      host,
      response.bean?.token ?? "",
      false,
      alias,
      allowSelfSigned: trustSelfSigned,
    );
    if (rememberPassword) {
      SingleAccountPageState.ofUserInfo(
        context,
      ).updateUserName(
        host,
        userName,
        password,
        !loginByUserName(),
        alias,
        allowSelfSigned: trustSelfSigned,
      );
    } else {
      SingleAccountPageState.ofUserInfo(
        context,
      ).updateUserName(
        host,
        "",
        "",
        !loginByUserName(),
        alias,
        allowSelfSigned: trustSelfSigned,
      );
    }
  }

  /// 登录成功后要为该账号保存的证书信任。
  ///
  /// 除了登录页的开关，还包括本次登录过程中经「证书校验失败」确认弹窗放行的
  /// 情况——那时 Http 实例已经是信任状态。
  static bool trustToPersist({
    required bool fromSwitch,
    required Http? http,
  }) =>
      fromSwitch || (http?.allowSelfSigned ?? false);

  bool loginByUserName() {
    return true;
  }
}
