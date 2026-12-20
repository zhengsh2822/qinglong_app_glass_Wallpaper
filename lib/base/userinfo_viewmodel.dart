import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/http/url.dart';
import 'package:qinglong_app/base/multi_account_userinfo_viewmodel.dart';
import 'package:qinglong_app/module/home/system_bean.dart';
import 'package:qinglong_app/utils/icloud_utils.dart';

import '../main.dart';

class UserInfoViewModel {
  String? _token;
  String? _alias;
  String? _host = "";
  String? _userName;
  String? _passWord;
  bool _useSecertLogined = false;

  /// 本账号是否信任面板的自签证书（默认不信任，证书校验失败时请求直接失败）。
  bool _allowSelfSigned = false;

  UserInfoViewModel({
    String? token,
    String? alias,
    String? host,
    String? password,
    String? name,
    bool? useSecret,
    bool? allowSelfSigned,
  }) {
    _token = token;
    _alias = alias;
    _host = host;
    _passWord = password;
    _userName = name;
    _useSecertLogined = useSecret ?? false;
    _allowSelfSigned = allowSelfSigned ?? false;
  }

  void clearCurrentInfo(int index) {
    getIt<MultiAccountUserInfoViewModel>().removeTokenBean(index);
    _host = null;
    _token = null;
    _userName = null;
    _passWord = null;
    _alias = null;
    _useSecertLogined = false;
    _allowSelfSigned = false;
    // 释放该账号的 Http 缓存/连接池后，把槽位重置为"全新空账号"状态。
    // 关键：不能只 unregister 不重建 —— MultiAccountPage 的 IndexedStack 会保活
    // 各账号页，而 SingleAccountPage.findLoginInfo 只在 initState 注册一次；
    // 删除账号后若槽位单例缺失，任何 getIt(instanceName: index) 查询都会抛异常，
    // 表现为账号列表页红屏、且只能重启 App 恢复（历史 bug）。
    _resetAccountSlot(index);
  }

  void exitLoginFocus(int index) {
    _token = null;
    updateToken(index, _host, _token, _useSecertLogined, _alias);
  }

  /// 把指定账号槽位重置为全新空账号
  ///
  /// 先释放旧单例（清理内存/连接池），再按 SingleAccountPage.findLoginInfo
  /// 的"空账号"分支重新注册，保证槽位随时可被查询与复用：
  /// [UserInfoViewModel]（空）/ [Url] / [SystemBean]（默认版本）。
  /// Http 不预注册 —— 与首次使用一致，登录时由 registerHttp(host) 创建。
  /// GlobalKey 不 unregister（框架会随 widget 卸载自动处理）。
  static void _resetAccountSlot(int index) {
    final name = index.toString();
    if (getIt.isRegistered<Http>(instanceName: name)) {
      getIt<Http>(instanceName: name).clear();
      getIt.unregister<Http>(instanceName: name);
    }
    if (getIt.isRegistered<UserInfoViewModel>(instanceName: name)) {
      getIt.unregister<UserInfoViewModel>(instanceName: name);
    }
    if (getIt.isRegistered<SystemBean>(instanceName: name)) {
      getIt.unregister<SystemBean>(instanceName: name);
    }
    if (getIt.isRegistered<Url>(instanceName: name)) {
      getIt.unregister<Url>(instanceName: name);
    }
    if (getIt.isRegistered<ICloudUtils>(instanceName: name)) {
      getIt.unregister<ICloudUtils>(instanceName: name);
    }
    getIt.registerSingleton(UserInfoViewModel(), instanceName: name);
    getIt.registerSingleton(Url(index), instanceName: name);
    getIt.registerSingleton(
      SystemBean(version: "2.13.0", fromAutoGet: false),
      instanceName: name,
    );
  }

  /// 更新登录态并持久化。
  ///
  /// [allowSelfSigned] 传 null 表示沿用当前设置；但换了面板（host 变化）时
  /// 重置为 false——对自签证书的信任只属于原来那个面板，不跟着账号槽位走。
  void updateToken(
    int index,
    String? host,
    String? token,
    bool useSecret,
    String? alias, {
    bool? allowSelfSigned,
  }) {
    final bool hostChanged = host != null && host != _host;
    if (host != null) {
      _host = host;
    }
    _token = token;
    _alias = alias;
    _useSecertLogined = useSecret;
    if (allowSelfSigned != null) {
      _allowSelfSigned = allowSelfSigned;
    } else if (hostChanged) {
      _allowSelfSigned = false;
    }
    getIt<MultiAccountUserInfoViewModel>().updateToken(
      index,
      _host,
      _token,
      _useSecertLogined,
      alias,
      allowSelfSigned: _allowSelfSigned,
    );
  }

  /// 开启/关闭本账号对自签证书的信任，并持久化到会话列表。
  void updateAllowSelfSigned(bool allowed, int index) {
    updateToken(index, null, _token, _useSecertLogined, _alias,
        allowSelfSigned: allowed);
  }

  /// 登录页取消勾选「允许自签证书」：立即收回本账号对该面板已保存的信任。
  ///
  /// 自签面板不信任就登录不了，若等「登录成功再保存」，之前允许过的信任就
  /// 关不掉。登录历史也要同步收回，否则从「历史账号」重新选中时又会勾上。
  void revokeSelfSignedTrust(int index, String? host) {
    updateAllowSelfSigned(false, index);
    getIt<MultiAccountUserInfoViewModel>().revokeSelfSignedTrustInHistory(host);
  }

  void updateUserName(
    String? host,
    String? userName,
    String? password,
    bool secretLogin,
    String? alias, {
    bool? allowSelfSigned,
  }) {
    _host = host;
    _useSecertLogined = secretLogin;
    _userName = userName;
    _passWord = password;
    _alias = alias;

    getIt<MultiAccountUserInfoViewModel>().save2HistoryAccount(
      UserInfoBean(
        userName: _userName,
        host: _host,
        useSecretLogined: _useSecertLogined,
        password: _passWord,
        alias: _alias,
        allowSelfSigned: allowSelfSigned ?? (host == _host ? _allowSelfSigned : false),
      ),
    );
  }

  String? get token => _token;

  String? get host => _host;

  String? get userName => _userName;

  String? get passWord => _passWord;

  bool get useSecretLogined => _useSecertLogined;

  bool get allowSelfSigned => _allowSelfSigned;

  String? get alias => _alias ?? _host;

  /// 直接访问 alias 字段（不回退到 host），用于编辑场景展示真实别名
  String? get rawAlias => _alias;

  bool isLogined() {
    return token != null && token!.isNotEmpty;
  }

  void updateHost(String host) {
    _host = host;
  }
}

class UserInfoBean {
  String? userName;
  String? password;
  bool useSecretLogined = false;
  String? host;
  String? alias;
  bool allowSelfSigned = false;

  UserInfoBean({
    this.userName,
    this.password,
    this.useSecretLogined = false,
    this.host,
    this.alias,
    this.allowSelfSigned = false,
  });

  UserInfoBean.fromJson(Map<String, dynamic> json) {
    userName = json['userName'];
    password = json['password'];
    useSecretLogined = json['useSecretLogined'] ?? false;
    host = json['host'];
    alias = json['alias'];
    allowSelfSigned = json['allowSelfSigned'] ?? false;
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['userName'] = userName;
    data['password'] = password;
    data['useSecretLogined'] = useSecretLogined;
    data['host'] = host;
    data['alias'] = alias;
    data['allowSelfSigned'] = allowSelfSigned;
    return data;
  }
}

class TokenBean {
  String? token;
  bool useSecretLogined = false;
  String? host;
  String? alias;
  bool allowSelfSigned = false;

  TokenBean({
    this.token,
    this.useSecretLogined = false,
    this.host,
    this.alias,
    this.allowSelfSigned = false,
  });

  TokenBean.fromJson(Map<String, dynamic> json) {
    token = json['token'];
    useSecretLogined = json['useSecretLogined'] ?? false;
    host = json['host'];
    alias = json['alias'];
    allowSelfSigned = json['allowSelfSigned'] ?? false;
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['token'] = token;
    data['useSecretLogined'] = useSecretLogined;
    data['host'] = host;
    data['alias'] = alias;
    data['allowSelfSigned'] = allowSelfSigned;
    return data;
  }
}
