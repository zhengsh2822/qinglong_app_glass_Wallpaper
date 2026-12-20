import 'dart:convert';

import 'package:qinglong_app/base/sp_const.dart';
import 'package:qinglong_app/module/home/version_history_bean.dart';
import 'package:qinglong_app/utils/sp_utils.dart';

/// 面板版本号记录（按面板地址存在本地，`/api/system` 取不到版本号时用）。
///
/// 每个地址只保留最新一条：同一面板先手动改过、后来又自动取到，以最后一次
/// 为准。旧版本是「每次追加」，同一地址会攒下多条，读取时按最后一条算。
class PanelVersionHistory {
  PanelVersionHistory._();

  /// 没有任何记录时使用的兜底版本（与旧版行为一致）。
  static const String fallbackVersion = "2.10.13";

  /// 记录某面板的版本号，覆盖该地址之前的记录。
  static void record(String? host, String version) {
    final String value = version.trim();
    if (host == null || host.isEmpty || value.isEmpty) return;
    final List<VersionHistoryBean> list = _read();
    list.removeWhere((e) => e.host == host);
    list.add(VersionHistoryBean(host: host, version: value));
    SpUtil.putString(spVersioCodeHistory, jsonEncode(list));
  }

  /// 某面板最近一次记录的版本号；没有记录返回 null。
  static String? lookup(String? host) {
    if (host == null || host.isEmpty) return null;
    String? version;
    for (final VersionHistoryBean bean in _read()) {
      final String? value = bean.version?.trim();
      if (bean.host == host && value != null && value.isNotEmpty) {
        version = value;
      }
    }
    return version;
  }

  static List<VersionHistoryBean> _read() {
    try {
      final String json = SpUtil.getString(spVersioCodeHistory, defValue: "[]");
      final List<VersionHistoryBean> list = <VersionHistoryBean>[];
      for (final dynamic item in jsonDecode(json) as List<dynamic>) {
        if (item is Map<String, dynamic>) {
          list.add(VersionHistoryBean.fromJson(item));
        }
      }
      return list;
    } catch (_) {
      // 存储内容损坏时当作没有记录（会走兜底版本），不影响启动
      return <VersionHistoryBean>[];
    }
  }
}
