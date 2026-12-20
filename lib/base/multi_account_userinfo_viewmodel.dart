import 'dart:convert';

import 'package:qinglong_app/utils/extension.dart';
import 'package:qinglong_app/utils/sp_utils.dart';

import 'sp_const.dart';
import 'userinfo_viewmodel.dart';

class MultiAccountUserInfoViewModel {
  static int maxAccount = 1; //1代表普通用户, 5代表付费用户

  List<TokenBean> tokenBeans = [];
  List<UserInfoBean> historyAccounts = [];

  static void payedVIP(int type) {
    if (SpUtil.getInt(spVIP, defValue: typeNormal) == typeSVIP) return;

    SpUtil.putInt(spVIP, type);

    int count = 1;
    if (type == typeNormal) {
      count = 1;
    } else if (type == typeVIP) {
      count = 3;
    } else if (type == typeSVIP) {
      count = 5;
    }
    SpUtil.putInt(spAccountCount, count);
  }

  static void updateMaxAccount(int count) {

    SpUtil.putInt(spAccountCount, count);
  }

  MultiAccountUserInfoViewModel() {
    reload();
  }

  /// 从本地存储重新读取账号列表（导入 App 配置备份后调用，
  /// 否则内存里的列表还是导入前的旧数据）。
  void reload() {
    tokenBeans.clear();
    historyAccounts.clear();
    try {
      List<dynamic>? tempTokenList = jsonDecode(SpUtil.getString(spTokenBeanList, defValue: '[]'));

      if (tempTokenList != null && tempTokenList.isNotEmpty) {
        for (Map<String, dynamic> value in tempTokenList) {
          //把token里的空数据拿出
          var bean = TokenBean.fromJson(value);
          if (bean.host == null && bean.token == null) continue;
          tokenBeans.add(TokenBean.fromJson(value));
        }
      }

      List<dynamic>? tempList = jsonDecode(SpUtil.getString(spLoginHistory, defValue: '[]'));

      if (tempList != null && tempList.isNotEmpty) {
        for (Map<String, dynamic> value in tempList) {
          historyAccounts.add(UserInfoBean.fromJson(value));
        }
      }
    } catch (e) {
      e.toString().toast2();
    }
  }

  void initVipState() {
    int vipType = SpUtil.getInt(spVIP, defValue: typeNormal);

    if (vipType == typeNormal) {
      maxAccount = 1;
    } else if (vipType == typeVIP) {
      maxAccount = 3;
    } else {
      maxAccount = SpUtil.getInt(spAccountCount, defValue: 5);
    }
  }

  void save2HistoryAccount(UserInfoBean userInfoBean) {
    //如果已经存在host，那就更�?

    historyAccounts.removeWhere((element) => element.host == userInfoBean.host);

    historyAccounts.insert(
      0,
      userInfoBean,
    );

    SpUtil.putString(spLoginHistory, jsonEncode(historyAccounts));
  }

  void removeHistoryAccount(String? host) {
    if (host == null || host.isEmpty) return;

    historyAccounts.removeWhere((element) => element.host == host);

    SpUtil.putString(spLoginHistory, jsonEncode(historyAccounts));
  }

  /// 更新某个槽位的会话并持久化。
  ///
  /// [allowSelfSigned] 传 null 表示保持该槽位已有的设置；新建槽位时默认不信任。
  void updateToken(
    int index,
    String? host,
    String? token,
    bool useSecretLogined,
    String? alias, {
    bool? allowSelfSigned,
  }) {
    if (host == null) return;

    if (MultiAccountUserInfoViewModel.maxAccount == 1) {
      tokenBeans.clear();
      tokenBeans.add(
        TokenBean(
          token: token,
          host: host,
          useSecretLogined: useSecretLogined,
          alias: alias,
          allowSelfSigned: allowSelfSigned ?? false,
        ),
      );
    } else {
      if (tokenBeans.length <= index) {
        tokenBeans.add(
          TokenBean(
            token: token,
            host: host,
            useSecretLogined: useSecretLogined,
            alias: alias,
            allowSelfSigned: allowSelfSigned ?? false,
          ),
        );
      } else {
        tokenBeans[index].token = token;
        tokenBeans[index].useSecretLogined = useSecretLogined;
        tokenBeans[index].alias = alias;
        tokenBeans[index].host = host;
        if (allowSelfSigned != null) {
          tokenBeans[index].allowSelfSigned = allowSelfSigned;
        }
      }
    }
    SpUtil.putString(spTokenBeanList, jsonEncode(tokenBeans));
  }

  void removeTokenBean(int index) {
    tokenBeans[index].token = null;
    tokenBeans[index].host = null;
    tokenBeans[index].alias = null;
    tokenBeans[index].useSecretLogined = false;
    tokenBeans[index].allowSelfSigned = false;
    SpUtil.putString(spTokenBeanList, jsonEncode(tokenBeans));
  }

  /// 更新指定账号的别名，同时持久化到 tokenBeans 和 historyAccounts。
  /// 仅按 host 匹配更新别名，不改变 historyAccounts 的顺序。
  /// 用于「修改名称」场景，确保两份存储同步，避免重启后丢失。
  void updateAliasForHost(String? host, String? alias) {
    _updateTokensForHost(host, (bean) => bean.alias = alias);
    _updateHistoryForHost(host, (bean) => bean.alias = alias);
  }

  /// 收回某个面板在登录历史里保存的自签证书信任（tokenBeans 按槽位收回，
  /// 见 [UserInfoViewModel.revokeSelfSignedTrust]）。
  void revokeSelfSignedTrustInHistory(String? host) {
    _updateHistoryForHost(host, (bean) => bean.allowSelfSigned = false);
  }

  /// 按 host 更新 tokenBeans 中匹配的会话并持久化。
  void _updateTokensForHost(String? host, void Function(TokenBean bean) update) {
    if (host == null || host.isEmpty) return;

    bool changed = false;
    for (var bean in tokenBeans) {
      if (bean.host == host) {
        update(bean);
        changed = true;
      }
    }
    if (changed) {
      SpUtil.putString(spTokenBeanList, jsonEncode(tokenBeans));
    }
  }

  /// 按 host 更新 historyAccounts 中匹配的记录并持久化，不改变顺序。
  void _updateHistoryForHost(
    String? host,
    void Function(UserInfoBean bean) update,
  ) {
    if (host == null || host.isEmpty) return;

    bool changed = false;
    for (var bean in historyAccounts) {
      if (bean.host == host) {
        update(bean);
        changed = true;
      }
    }
    if (changed) {
      SpUtil.putString(spLoginHistory, jsonEncode(historyAccounts));
    }
  }

  void resetTokenBeans(List<TokenBean> bean) {
    SpUtil.putString(spTokenBeanList, jsonEncode(bean));
    tokenBeans.clear();
    tokenBeans.addAll(bean);
  }
}
