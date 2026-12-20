import 'package:qinglong_app/base/panel_version.dart';

class SystemBean {
  String? version;
  bool? fromAutoGet = true;

  SystemBean({this.version, this.fromAutoGet});

  SystemBean.fromJson(Map<String, dynamic> json) {
    version = json['version'];
  }

  String? _parsedSource;
  PanelVersion? _parsed;

  /// 解析后的面板版本；version 字段被改写后自动重新解析。
  PanelVersion get panelVersion {
    if (_parsed == null || _parsedSource != version) {
      _parsedSource = version;
      _parsed = PanelVersion.parse(version);
    }
    return _parsed!;
  }

  /// 版本门控的唯一实现：当前面板版本是否不低于 major.minor.patch。
  /// 下面的 isUpperVersion* 都只是它的具名别名，新增门控时在这里加一行。
  bool isAtLeast(int major, int minor, [int patch = 0]) =>
      panelVersion.isAtLeast(major, minor, patch);

  //2.13.9 以及以上版本,任务列表 api 变化
  bool isUpperVersion2_13_9() => isAtLeast(2, 13, 9);

  //2.12.2 以及以上版本,日志从dirs换成了data
  bool isUpperVersion2_12_2() => isAtLeast(2, 12, 2);

  //2.14.5 以及以上版本日志可以删除
  bool isUpperVersion2_14_5() => isAtLeast(2, 14, 5);

  //2.13.0 以及以上版本日志详情接口参数有变化
  bool isUpperVersion2_13_0() => isAtLeast(2, 13, 0);

  //2.14.0 以及列表不用排序
  bool isUpperVersion2_14_0() => isAtLeast(2, 14, 0);

  // 2.10.13以上版本,针对任务,环境变量编辑做了修改
  bool isUpperVersion() => panelVersion.isGreaterThan(2, 10, 13);

  // 2.22.0 及以上：文件读取路由 /configs/:file、/logs/:file 已下线（业务码 410），
  // 必须改用 /configs/detail?path= 与 /logs/detail?file=；
  // 日志接口（/logs/detail、/crons/:id/log、/subscriptions/:id/log）改为分块读取，
  // 默认只返回尾部 256KB，并返回 offset/nextOffset/total/truncated 供分页续读
  bool isUpperVersion2_22_0() => isAtLeast(2, 22, 0);

  // 2.23.0：脚本编辑历史（GET /scripts/history、/scripts/history/detail、
  // PUT /scripts/history/restore）；保存脚本超 1 MiB 时返回 413 + historyUnavailable
  // + currentHash，需 skipHistory+expectedHash 重试
  bool isUpperVersion2_23_0() => isAtLeast(2, 23, 0);

  // 2.24.0：面板安全升级任务化（PUT /system/update 下载暂存 → GET /system/update-status
  // 轮询 → PUT /system/reload {type:'system'} 应用），旧版 ql update 流程易因依赖
  // 未装完导致面板无法启动，客户端只对 2.24.0+ 开放应用内升级
  bool isUpperVersion2_24_0() => isAtLeast(2, 24, 0);

  // 2.25.0：调度内核重写（全局并发预算/排队 queued）。新增接口与字段：
  // /crons/preview、/crons/:id/triggers、/crons/:id/daily-results、
  // /dashboard/schedule-anomalies、/logs/entries、/scripts/entries、
  // /dependencies/refresh*；/crons 每条带 nextRunTime；任务新增
  // skip_if_pending / max_queue_wait / catchup_seconds；通知新增 opush；
  // /crons/run 返回 [{taskId,triggerId,state,reason}]；新建任务可能 503
  // （PendingCronInstall：已入库未注册调度）；环境变量列表带 securityBlocked；
  // 远程应用 scopes 禁止传 apps、system 应用禁编辑删除
  bool isUpperVersion2_25_0() => isAtLeast(2, 25, 0);

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['version'] = version;
    return data;
  }

  static SystemBean jsonConversion(Map<String, dynamic> json) {
    return SystemBean.fromJson(json);
  }
}
