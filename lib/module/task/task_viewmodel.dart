import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:qinglong_app/base/base_viewmodel.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/module/home/system_bean.dart';
import 'package:qinglong_app/module/task/task_bean.dart';
import 'package:qinglong_app/utils/extension.dart';

import '../../main.dart';

Map<int, int> sort = {0: 0, 5: 1, 3: 2, 1: 3, 4: 4};

class TaskViewModel extends BaseViewModel {
  static const String allStr = "全部";
  static const String runningStr = "运行中";

  /// 空闲中：与青龙网页端「状态」筛选一致（CrontabStatus.idle）
  static const String idleStr = "空闲中";
  static const String notScriptStr = "拉库";
  static const String disableStr = "已禁用";

  List<TaskBean> list = [];
  List<TaskBean> running = [];
  List<TaskBean> neverRunning = [];
  List<TaskBean> notScripts = [];
  List<TaskBean> disabled = [];

  @override
  void retry(BuildContext context, {bool showLoading = true}) {
    loadData(context, showLoading);
  }

  bool runAllTasked = false;

  /// 加载代次：加载途中可能被新一轮加载取代（如面板证书被允许后重新拉取），
  /// 旧一轮的结果直接丢弃，避免旧接口（兜底版本号）的数据覆盖新一轮。
  int _loadGeneration = 0;

  Future<void> loadData(BuildContext context, [isLoading = true]) async {
    final int generation = ++_loadGeneration;
    if (isLoading && list.isEmpty) {
      loading(notify: true);
    }

    final result = await _fetchTasks(context);
    if (!context.mounted) return;
    if (generation != _loadGeneration) return;
    if (result.tasks == null) {
      list.clear();
      failed(result.error, notify: true);
      return;
    }
    list.clear();
    list.addAll(result.tasks!);
    if (!context.mounted) return;
    sortList(context);
    success();
    // 同步"运行中"快照，确保加载后启动轮询首轮不会因快照为空而误判有变化
    _syncRunningSnapshot();
    if (MultiAccountPageState.actionRunAll ==
            MultiAccountPageState.useAction() &&
        !runAllTasked) {
      runAllTasked = true;
      runAllTasks(context);
    }
  }

  /// 按青龙版本分支拉取任务列表：成功返回列表，失败返回给用户看的失败原因。
  Future<({List<TaskBean>? tasks, String? error})> _fetchTasks(
    BuildContext context,
  ) async {
    if (getIt<SystemBean>(
      instanceName: (SingleAccountPageState.of(context)?.index ?? 0).toString(),
    ).isUpperVersion2_13_9()) {
      final temp = await SingleAccountPageState.ofApi(context).crons2_13_09();
      if (temp.success && temp.bean != null) {
        return (tasks: temp.bean!.data ?? [], error: null);
      }
      return (tasks: null, error: _loadErrorText(temp.message));
    } else {
      final result = await SingleAccountPageState.ofApi(context).crons();
      if (result.success && result.bean != null) {
        return (tasks: result.bean, error: null);
      }
      return (tasks: null, error: _loadErrorText(result.message));
    }
  }

  /// 失败态显示的原因；接口没给提示时兜底，别只剩一个光秃秃的「重试」。
  static String _loadErrorText(String? message) {
    final String text = (message ?? "").trim();
    return text.isEmpty ? "加载失败" : text;
  }

  // ------------------------------------------------------------------
  // 运行中状态实时同步（方案 B 的轻量轮询）
  // ------------------------------------------------------------------
  // 上一轮"运行中"任务 id 快照：轮询时只对比快照变化，没有变化就完全不
  // notify 列表（零重建），从而保证"只在有运行中任务、且状态真的变化时才刷新"。
  Set<String> _runningIdsSnapshot = {};

  /// 从当前 [list] 重建"运行中"快照。
  void _syncRunningSnapshot() {
    _runningIdsSnapshot =
        list
            .where((e) => (e.status ?? 1) == 0)
            .map((e) => e.sId ?? "")
            .where((id) => id.isNotEmpty)
            .toSet();
  }

  /// 对比最新任务列表里的"运行中"集合，若与上一轮一致则静默跳过（不刷新），
  /// 一旦有任务开始/结束就正常刷新一次。供 TaskPage 定时轮询调用。
  Future<bool> pollRunning(BuildContext context) async {
    final tasks = (await _fetchTasks(context)).tasks;
    if (tasks == null) return false;
    if (!context.mounted) return false;

    final newRunning =
        tasks
            .where((e) => (e.status ?? 1) == 0)
            .map((e) => e.sId ?? "")
            .where((id) => id.isNotEmpty)
            .toSet();

    final changed =
        newRunning.length != _runningIdsSnapshot.length ||
        !newRunning.containsAll(_runningIdsSnapshot);
    _runningIdsSnapshot = newRunning;

    if (changed) {
      list.clear();
      list.addAll(tasks);
      sortList(context);
      success();
    }
    return changed;
  }

  /// 清除运行中快照（初始化/重进时避免误判"有变化"）。
  void resetRunningSnapshot() => _runningIdsSnapshot = {};

  static int _compareCreatedDesc(TaskBean a, TaskBean b) {
    bool aBeforeB = DateTime.fromMillisecondsSinceEpoch(
      a.created ?? 0,
    ).isBefore(DateTime.fromMillisecondsSinceEpoch(b.created ?? 0));
    if (aBeforeB) return 1;
    bool bBeforeA = DateTime.fromMillisecondsSinceEpoch(
      b.created ?? 0,
    ).isBefore(DateTime.fromMillisecondsSinceEpoch(a.created ?? 0));
    if (bBeforeA) return -1;
    return 0;
  }

  void sortList(BuildContext context) {
    //2.14.0之后就不需要排序
    if (!getIt<SystemBean>(
      instanceName: (SingleAccountPageState.of(context)?.index ?? 0).toString(),
    ).isUpperVersion2_14_0()) {
      // 单次遍历分区，替代 O(n²) 的 removeAt 循环
      List<TaskBean> p = [];
      List<TaskBean> r = [];
      List<TaskBean> d = [];
      List<TaskBean> rest = [];
      for (final item in list) {
        if (item.isPinned == 1) {
          p.add(item);
        } else if (item.status == 0) {
          r.add(item);
        } else if (item.isDisabled == 1) {
          d.add(item);
        } else {
          rest.add(item);
        }
      }

      // 合并 p 的三次排序为单次复合排序
      p.sort((a, b) {
        int statusA = a.status ?? 1;
        int statusB = b.status ?? 1;
        if (statusA == 0 && statusB == 0) {
          int cmp = _compareCreatedDesc(a, b);
          if (cmp != 0) return cmp;
        } else if (statusA != statusB) {
          return statusA - statusB;
        }
        int disabledCmp = (a.isDisabled ?? 0) - (b.isDisabled ?? 0);
        if (disabledCmp != 0) return disabledCmp;
        return _compareCreatedDesc(a, b);
      });

      r.sort(_compareCreatedDesc);
      rest.sort(_compareCreatedDesc);
      d.sort(_compareCreatedDesc);

      list
        ..clear()
        ..addAll(p)
        ..addAll(r)
        ..addAll(rest)
        ..addAll(d);
    }

    // 单次遍历构建四个分类列表，替代四次 where 遍历
    running.clear();
    neverRunning.clear();
    notScripts.clear();
    disabled.clear();
    for (final item in list) {
      // 青龙 status 语义：0 运行中 / 1 空闲中 / 2 已禁用 / 3 队列中
      if (item.status == 0) running.add(item);
      // 「空闲中」= 青龙网页端的「空闲中」（status == 1）
      // 原实现按 lastRunningTime == null 判断，但青龙对未运行任务的 last_running_time
      // 返回 0（永不为 null），导致该 tab 历史上始终为空、看起来没有功能。
      // 已禁用任务由「已禁用」tab 单独承载，这里排除，避免两边重复出现。
      if (item.status == 1 && item.isDisabled != 1) neverRunning.add(item);
      if (item.command != null &&
          (item.command!.startsWith("ql repo") ||
              item.command!.startsWith("ql raw"))) {
        notScripts.add(item);
      }
      if (item.isDisabled == 1) disabled.add(item);
    }
  }

  Future<void> runCrons(BuildContext context, List<String> crons) async {
    HttpResponse<String> result = await SingleAccountPageState.ofApi(
      context,
    ).startTasks(crons);
    if (!context.mounted) return;
    if (result.success) {
      if (!context.mounted) return;
      // 青龙 2.25+：run 返回 [{taskId, triggerId, state, reason}]；
      // 单实例任务正在运行时手动触发会被跳过（state=skipped, reason=overlap）
      final int skipped = parseRunSkippedCount(result.bean);
      if (skipped > 0) {
        "任务正在运行，已跳过本次手动触发".toast();
      }
      loadData(context, false);
    } else {
      failToast(result.message, notify: true);
    }
  }

  /// 解析 PUT /crons/run 返回的 triggers 数组中被跳过的数量（老面板为空 → 0）
  static int parseRunSkippedCount(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 0;
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List) return 0;
      int skipped = 0;
      for (final dynamic item in decoded) {
        if (item is Map && item['state']?.toString() == 'skipped') {
          skipped++;
        }
      }
      return skipped;
    } catch (_) {
      return 0;
    }
  }

  Future<void> stopCrons(BuildContext context, List<String> crons) async {
    HttpResponse<NullResponse> result = await SingleAccountPageState.ofApi(
      context,
    ).stopTasks(crons);
    if (!context.mounted) return;
    if (result.success) {
      loadData(context, false);
    } else {
      failToast(result.message, notify: true);
    }
  }

  Future<void> delCron(BuildContext context, List<String> id) async {
    HttpResponse<NullResponse> result = await SingleAccountPageState.ofApi(
      context,
    ).delTask(id);
    if (!context.mounted) return;
    if (result.success) {
      "删除成功".toast();
      loadData(context, false);
    } else {
      failToast(result.message, notify: true);
    }
  }

  void updateBean(BuildContext context, TaskBean result) {
    loadData(context, false);
  }

  Future<void> pinTask(
    BuildContext context,
    List<String> sId,
    int isPinned,
  ) async {
    if (isPinned == 1) {
      HttpResponse<NullResponse> response = await SingleAccountPageState.ofApi(
        context,
      ).unpinTask(sId);

      if (!context.mounted) return;
      if (response.success) {
        "取消置顶成功".toast();
        loadData(context, false);
      } else {
        failToast(response.message, notify: true);
      }
    } else {
      HttpResponse<NullResponse> response = await SingleAccountPageState.ofApi(
        context,
      ).pinTask(sId);

      if (!context.mounted) return;
      if (response.success) {
        "置顶成功".toast();
        loadData(context, false);
      } else {
        failToast(response.message, notify: true);
      }
    }
  }

  Future<void> enableTask(
    BuildContext context,
    List<String> sId,
    int isDisabled,
  ) async {
    if (isDisabled == 0) {
      HttpResponse<NullResponse> response = await SingleAccountPageState.ofApi(
        context,
      ).disableTask(sId);

      if (!context.mounted) return;
      if (response.success) {
        "禁用成功".toast();
        loadData(context, false);
      } else {
        failToast(response.message, notify: true);
      }
    } else {
      HttpResponse<NullResponse> response = await SingleAccountPageState.ofApi(
        context,
      ).enableTask(sId);

      if (!context.mounted) return;
      if (response.success) {
        "启用成功".toast();
        loadData(context, false);
      } else {
        failToast(response.message, notify: true);
      }
    }
  }

  void runAllTasks(BuildContext context) {
    runAllTasked = true;
    List<String> ids =
        list
            .where((element) => element.isDisabled != 1)
            .map((e) => e.sId ?? "")
            .toList();
    "已运行${ids.length}个任务".toast();
    runCrons(context, ids);
  }
}
