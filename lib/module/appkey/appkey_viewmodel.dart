import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:qinglong_app/base/base_viewmodel.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/utils/extension.dart';

class AppKeyViewModel extends BaseViewModel {
  List<Map<String, dynamic>> list = [];

  @override
  void retry(BuildContext context, {bool showLoading = true}) {
    loadData(context, showLoading);
  }

  Future<void> loadData(BuildContext context, [isLoading = true]) async {
    if (isLoading && list.isEmpty) {
      loading(notify: true);
    }

    HttpResponse<String> result =
        await SingleAccountPageState.ofApi(context).appKeys();

    if (result.success && result.bean != null) {
      list.clear();

      List<dynamic> tempList = jsonDecode(result.bean ?? "[]");

      if (tempList.isNotEmpty) {
        for (int i = 0; i < tempList.length; i++) {
          list.add(tempList[i] as Map<String, dynamic>);
        }
        success();
      } else {
        empty(notify: true);
      }
    } else {
      list.clear();
      if (result.code == 404) {
        failed(result.message, notify: true);
      } else {
        failed(result.message, notify: true);
      }
    }
  }

  Future<void> delAppKey(BuildContext context, dynamic id) async {
    HttpResponse<NullResponse> result = await SingleAccountPageState.ofApi(
      context,
    ).deleteAppKey([id]);
    if (!context.mounted) return;
    if (result.success) {
      "删除成功".toast();
      loadData(context, false);
    } else {
      failToast(result.message, notify: true);
    }
  }

  Future<void> resetAppKey(BuildContext context, dynamic id) async {
    HttpResponse<NullResponse> result = await SingleAccountPageState.ofApi(
      context,
    ).resetAppKey(id);
    if (!context.mounted) return;
    if (result.success) {
      "重置成功".toast();
      loadData(context, false);
    } else {
      failToast(result.message, notify: true);
    }
  }

  static List<String> getScopeNames(List<dynamic>? scopeKeys) {
    //"crons","envs","configs","scripts","logs","dependencies","subscriptions","system","dashboard"
    //配置文件脚本管理环境变量任务日志订阅管理
    Map<String, String> keyMaps = {
      "crons": "定时任务",
      "envs": "环境变量",
      "configs": "配置文件",
      "scripts": "脚本管理",
      "logs": "任务日志",
      "dependencies": "依赖管理",
      "subscriptions": "订阅管理",
      "system": "系统信息",
      // 青龙 2.22 新增 scope
      "dashboard": "仪表盘",
      // 青龙 2.25 新增只读 scope（:read 仅允许 GET 读取）
      "crons:read": "定时任务（只读）",
      "envs:read": "环境变量（只读）",
      "configs:read": "配置文件（只读）",
      "scripts:read": "脚本管理（只读）",
      "logs:read": "任务日志（只读）",
      "dependencies:read": "依赖管理（只读）",
      "subscriptions:read": "订阅管理（只读）",
      "dashboard:read": "仪表盘（只读）",
    };

    List<String> result = [];

    if (scopeKeys == null) return [];
    // 未识别的自定义 scope key 原样返回（青龙新增权限时无需等 App 更新，
    // 手动输入的自定义 key 也能正常展示）
    result.addAll(
      scopeKeys.map((e) => keyMaps[e.toString()] ?? e.toString()).toList(),
    );

    return result;
  }

  static List<String> getScopeKeys(List<String> scopeNames) {
    //"crons","envs","configs","scripts","logs","dependencies","subscriptions","system","dashboard"
    //配置文件脚本管理环境变量任务日志订阅管理
    Map<String, String> keyMaps = {
      "定时任务": "crons",
      "环境变量": "envs",
      "配置文件": "configs",
      "脚本管理": "scripts",
      "任务日志": "logs",
      "依赖管理": "dependencies",
      "订阅管理": "subscriptions",
      "系统信息": "system",
      // 青龙 2.22 新增 scope
      "仪表盘": "dashboard",
      // 青龙 2.25 新增只读 scope
      "定时任务（只读）": "crons:read",
      "环境变量（只读）": "envs:read",
      "配置文件（只读）": "configs:read",
      "脚本管理（只读）": "scripts:read",
      "任务日志（只读）": "logs:read",
      "依赖管理（只读）": "dependencies:read",
      "订阅管理（只读）": "subscriptions:read",
      "仪表盘（只读）": "dashboard:read",
    };

    List<String> result = [];

    result.addAll(scopeNames.map((e) => keyMaps[e.toString()] ?? "").toList());

    return result;
  }
}
