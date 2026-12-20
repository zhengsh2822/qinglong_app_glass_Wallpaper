import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/app_colors.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/glass_card.dart';
import 'package:qinglong_app/base/ui/wallpaper_page_route.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_background.dart';
import 'package:qinglong_app/base/ui/glass_segmented_tab.dart';
import 'package:qinglong_app/base/ui/loading_widget.dart';
import 'package:qinglong_app/module/task/intime_log/intime_log_page.dart';
import 'package:qinglong_app/utils/utils.dart';

// 顶部悬浮分段 tab 布局参数（沉浸式：列表铺满、卡片滚动从 tab 下方穿过）
const double _kTriggersTabTop = 10;
const double _kTriggersTabHeight = 55; // GlassSegmentedTab 固定高度
const double _kTriggersTabGap = 10;
const double _kTriggersListTopInset =
    _kTriggersTabTop + _kTriggersTabHeight + _kTriggersTabGap;

/// 任务「触发记录 / 每日结果」页（青龙 2.25 新增）
///
/// 触发记录：GET /crons/:id/triggers?limit=&withQueueWait=true，
///   beforeTime+beforeId 游标翻页（每页 25 条，按 observed_at 倒序）。
/// 每日结果：GET /crons/:id/daily-results（近 7 天，day 倒序）。
/// 字段与网页版任务详情「触发记录」「每日结果」一致。
class CronTriggersPage extends ConsumerStatefulWidget {
  final String cronId;
  final String cronName;
  final String? command;

  const CronTriggersPage({
    super.key,
    required this.cronId,
    required this.cronName,
    this.command,
  });

  @override
  CronTriggersPageState createState() => CronTriggersPageState();
}

class CronTriggersPageState extends ConsumerState<CronTriggersPage>
    with SingleTickerProviderStateMixin {
  static const int _pageSize = 25;

  FontWeight _globalFw = FontWeight.w400;
  late TabController _tabController;
  int _lastTabIndex = 0;

  // 触发记录
  bool _triggerLoading = true;
  String? _triggerError;
  List<Map<String, dynamic>> _triggers = [];
  Map<String, dynamic>? _nextCursor;
  bool _loadingOlder = false;
  bool _olderFailed = false;

  // 每日结果
  bool _dailyLoading = true;
  String? _dailyError;
  List<Map<String, dynamic>> _daily = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _lastTabIndex = _tabController.index;
    _tabController.addListener(_onTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadTriggers();
      _loadDaily();
    });
  }

  void _onTabChanged() {
    if (_tabController.index != _lastTabIndex) {
      _lastTabIndex = _tabController.index;
      setState(() {});
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _parseList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(growable: false);
      }
      if (decoded is Map<String, dynamic>) {
        final dynamic data = decoded['data'];
        if (data is List) {
          return data
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList(growable: false);
        }
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  Future<void> _loadTriggers({bool older = false}) async {
    if (widget.cronId.isEmpty) {
      setState(() {
        _triggerLoading = false;
        _triggerError = '任务 ID 无效';
      });
      return;
    }
    final api = SingleAccountPageState.ofApi(context);
    if (!older) {
      final res = await api.cronTriggers(widget.cronId, limit: _pageSize + 1);
      if (!mounted) return;
      final List<Map<String, dynamic>> rows = _parseList(res.bean);
      final page = rows.take(_pageSize).toList();
      setState(() {
        _triggerLoading = false;
        _triggerError = res.success ? null : (res.message ?? '加载失败');
        _triggers = page;
        // 多取一条判断是否还有更早记录；游标取本页最后一条
        _nextCursor =
            rows.length > _pageSize && page.isNotEmpty ? page.last : null;
        _olderFailed = false;
      });
      return;
    }
    final cursor = _nextCursor;
    if (cursor == null || _loadingOlder) return;
    setState(() {
      _loadingOlder = true;
      _olderFailed = false;
    });
    final res = await api.cronTriggers(
      widget.cronId,
      limit: _pageSize + 1,
      beforeTime: cursor['observed_at']?.toString(),
      beforeId: cursor['id']?.toString(),
    );
    if (!mounted) return;
    final List<Map<String, dynamic>> rows = _parseList(res.bean);
    final page = rows.take(_pageSize).toList();
    setState(() {
      _loadingOlder = false;
      if (!res.success) {
        _olderFailed = true;
        return;
      }
      _triggers = [..._triggers, ...page];
      _nextCursor =
          rows.length > _pageSize && page.isNotEmpty ? page.last : null;
    });
  }

  Future<void> _loadDaily() async {
    if (widget.cronId.isEmpty) {
      setState(() {
        _dailyLoading = false;
        _dailyError = '任务 ID 无效';
      });
      return;
    }
    final res = await SingleAccountPageState.ofApi(
      context,
    ).cronDailyResults(widget.cronId);
    if (!mounted) return;
    setState(() {
      _dailyLoading = false;
      _daily = _parseList(res.bean);
      _dailyError = res.success ? null : (res.message ?? '加载失败');
    });
  }

  Future<void> _refreshCurrent() async {
    if (_tabController.index == 0) {
      await _loadTriggers();
    } else {
      await _loadDaily();
    }
  }

  // ── 标签映射（与网页版一致）──
  static const Map<String, String> _labels = {
    'client': '客户端执行',
    'legacy': '旧版客户端',
    'manual': '手动运行',
    'boot': '开机运行',
    'node': '定时触发',
    'system': '系统定时',
    'recovery': '重启补跑',
    'queued': '队列中',
    'running': '运行中',
    'finished': '已完成',
    'failed': '失败',
    'skipped': '已跳过',
    'pending': '上一次定时触发仍在排队或运行',
    'cancelled': '已取消',
    'unknown': '结果未知',
    'exit_pending': '等待确认执行结果',
    'exit_conflict': '收到的结束记录不一致',
    'stopped': '已停止',
    'overlap': '上一次执行仍在运行',
    'changed': '任务已变更或取消',
    'queue_timeout': '超过排队时限',
    'capacity': '该任务的待执行次数已达上限',
    'restart': '服务重启',
    'spawn': '启动或执行失败',
  };

  String _label(dynamic key) {
    if (key == null) return '';
    final String s = key.toString();
    return _labels[s] ?? s;
  }

  Color _stateColor(String state) {
    switch (state) {
      case 'finished':
        return CyberColors.neonGreen;
      case 'failed':
        return CyberColors.neonRed;
      case 'running':
        return CyberColors.cyan;
      case 'queued':
      case 'skipped':
      case 'stopped':
        return AppColors.warning;
      default:
        return CyberColors.hintGray;
    }
  }

  String _formatElapsed(dynamic start, dynamic end) {
    if (start == null || end == null) return '-';
    final int? s = start is num ? start.toInt() : int.tryParse('$start');
    final int? e = end is num ? end.toInt() : int.tryParse('$end');
    if (s == null || e == null || s <= 0 || e < s) return '-';
    final int ms = e - s;
    if (ms < 1000) return '$ms ms';
    final double sec = ms / 1000;
    if (sec < 60) return '${sec.toStringAsFixed(sec < 10 ? 2 : 1)} s';
    final int minutes = ms ~/ 60000;
    return '${minutes}m${((ms % 60000) ~/ 1000)}s';
  }

  @override
  Widget build(BuildContext context) {
    final _ = ref.watch(themeProvider);
    _globalFw = FontWeight(ref.watch(textWeightProvider));
    final bool isCyber = ref.watch(themeProvider).themeMode == modeCyber;

    Widget content =
        _tabController.index == 0
            ? _buildTriggersTab(isCyber)
            : _buildDailyTab(isCyber);

    // 沉浸式悬浮 tab：列表与滚动内容铺满整个 body，卡片从 tab 下方穿过
    Widget body = Stack(
      children: [
        Positioned.fill(child: content),
        Positioned(
          top: _kTriggersTabTop,
          left: AppleColors.spaceMd,
          right: AppleColors.spaceMd,
          child: GlassSegmentedTab(
            tabs: const ['触发记录', '每日结果'],
            tabController: _tabController,
          ),
        ),
      ],
    );

    if (isCyber) {
      body = CyberBackground(child: body);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: QlAppBar(
        title: widget.cronName.isEmpty ? '触发记录' : widget.cronName,
        canBack: true,
        actions: [
          CupertinoButton(
            color: Colors.transparent,
            padding: const EdgeInsets.symmetric(horizontal: 15),
            onPressed: _refreshCurrent,
            child: Icon(
              CupertinoIcons.refresh,
              color: ref.watch(themeProvider).primaryColor,
              size: 22,
            ),
          ),
        ],
      ),
      body: body,
    );
  }

  Widget _buildTriggersTab(bool isCyber) {
    if (_triggerLoading) {
      return Center(
        child: LoadingWidget(
          color: ref.watch(themeProvider).primaryColor,
          size: 30,
        ),
      );
    }
    if (_triggers.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 30),
          child: Text(
            _triggerError ?? '暂无触发记录',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: ref.watch(themeProvider).themeColor.descColor(),
              fontSize: 14,
            ),
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _loadTriggers(),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          left: AppleColors.spaceMd,
          right: AppleColors.spaceMd,
          top: _kTriggersListTopInset,
          bottom: MediaQuery.of(context).viewPadding.bottom + 30,
        ),
        itemCount: _triggers.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: AppleColors.spaceMd),
        itemBuilder: (context, index) {
          if (index == _triggers.length) {
            return _buildMoreFooter();
          }
          return _buildTriggerCard(isCyber, _triggers[index]);
        },
      ),
    );
  }

  Widget _buildMoreFooter() {
    if (_nextCursor == null && !_olderFailed) {
      return SizedBox(
        height: 30,
        child: Center(
          child: Text(
            '没有更早的记录了',
            style: TextStyle(
              fontSize: 12,
              color: ref.watch(themeProvider).themeColor.descColor(),
            ),
          ),
        ),
      );
    }
    return Center(
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        color: ref.watch(themeProvider).primaryColor.withValues(alpha: 0.12),
        onPressed: _loadingOlder ? null : () => _loadTriggers(older: true),
        child: Text(
          _loadingOlder ? '加载中…' : (_olderFailed ? '加载失败，点击重试' : '加载更早记录'),
          style: TextStyle(
            fontSize: 13,
            color: ref.watch(themeProvider).primaryColor,
          ),
        ),
      ),
    );
  }

  Widget _buildTriggerCard(bool isCyber, Map<String, dynamic> row) {
    final String state = row['state']?.toString() ?? '';
    final String source = row['source']?.toString() ?? '';
    final String? reason = row['reason']?.toString();
    final Color stateColor = _stateColor(state);
    final dynamic start =
        row['scheduled_at'] ??
        row['queued_at'] ??
        row['started_at'] ??
        row['observed_at'];
    final bool queued = state == 'queued';
    final bool skipped = state == 'skipped';
    final bool unknown = state == 'unknown';

    final String logPath = row['log_path']?.toString() ?? '';
    final bool canViewLog =
        logPath.isNotEmpty && logPath != '/dev/null' && row['id'] != null;

    // 摘要：排队等待 / 计划到命令启动 / 结束时间 / 退出码
    String? queueWait;
    if (queued && row['queue_wait_ms'] != null) {
      queueWait = _formatElapsed(0, row['queue_wait_ms']);
    } else if (row['queued_at'] != null) {
      final dynamic queueEnd =
          row['dequeued_at'] ??
          row['started_at'] ??
          (queued
              ? DateTime.now().millisecondsSinceEpoch
              : (skipped || state == 'stopped' ? row['finished_at'] : null));
      if (queueEnd != null) queueWait = _formatElapsed(row['queued_at'], queueEnd);
    }
    String? launch;
    if (!queued && !skipped && row['scheduled_at'] != null) {
      launch = _formatElapsed(row['scheduled_at'], row['command_started_at']);
    }
    final dynamic exitCode = row['exit_code'];

    return GlassCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: stateColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _label(state),
                style: TextStyle(
                  fontSize: isCyber ? 14 : 15,
                  fontWeight: _globalFw,
                  color:
                      isCyber
                          ? stateColor
                          : ref.watch(themeProvider).themeColor.titleColor(),
                ),
              ),
              if (source.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  _label(source),
                  style: TextStyle(
                    fontSize: 12,
                    color: ref.watch(themeProvider).themeColor.descColor(),
                  ),
                ),
              ],
              const Spacer(),
              if (canViewLog)
                GestureDetector(
                  onTap: () => _openTriggerLog(row),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: Text(
                      '查看日志',
                      style: TextStyle(
                        fontSize: 13,
                        color: ref.watch(themeProvider).primaryColor,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          _buildInfoLine('时间', Utils.formatTimestampMs(start)),
          if (reason != null && reason.isNotEmpty) ...[
            const SizedBox(height: 4),
            _buildInfoLine('原因', _label(reason)),
          ],
          if (queueWait != null) ...[
            const SizedBox(height: 4),
            _buildInfoLine('排队等待', queueWait),
          ],
          if (launch != null) ...[
            const SizedBox(height: 4),
            _buildInfoLine(
              '计划到命令启动',
              skipped || unknown ? '-' : launch,
            ),
          ],
          if (!queued &&
              !skipped &&
              !unknown &&
              row['finished_at'] != null) ...[
            const SizedBox(height: 4),
            _buildInfoLine('结束', Utils.formatTimestampMs(row['finished_at'])),
          ],
          if (exitCode != null && exitCode.toString() != '0') ...[
            const SizedBox(height: 4),
            _buildInfoLine('退出码', exitCode.toString()),
          ],
        ],
      ),
    );
  }

  void _openTriggerLog(Map<String, dynamic> row) {
    Navigator.of(context).push(
      WallpaperPageRoute(
        blurSigma: 6,
        blurTintColor: CyberColors.bg.withValues(alpha: 0.50),
        builder:
            (_) => InTimeLogPage(
              widget.cronId,
              false,
              widget.cronName.isEmpty ? '触发日志' : widget.cronName,
              command: widget.command,
              triggerId: row['id']?.toString(),
            ),
      ),
    );
  }

  Widget _buildDailyTab(bool isCyber) {
    if (_dailyLoading) {
      return Center(
        child: LoadingWidget(
          color: ref.watch(themeProvider).primaryColor,
          size: 30,
        ),
      );
    }
    if (_daily.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 30),
          child: Text(
            _dailyError ?? '暂无每日结果',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: ref.watch(themeProvider).themeColor.descColor(),
              fontSize: 14,
            ),
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadDaily,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          left: AppleColors.spaceMd,
          right: AppleColors.spaceMd,
          top: _kTriggersListTopInset,
          bottom: MediaQuery.of(context).viewPadding.bottom + 30,
        ),
        itemCount: _daily.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: AppleColors.spaceMd),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Text(
              '近 7 天按面板日期显示。执行明细按任务结束日期统计仍可核实的结果；'
              '每日汇总包含升级时补记的次数，清理明细或跨日报告时两组次数可能不同。',
              style: TextStyle(
                fontSize: 12,
                color: ref.watch(themeProvider).themeColor.descColor(),
              ),
            );
          }
          return _buildDailyCard(isCyber, _daily[index - 1]);
        },
      ),
    );
  }

  Widget _buildDailyCard(bool isCyber, Map<String, dynamic> row) {
    String n(dynamic v) => (v ?? 0).toString();
    final Color titleColor = ref.watch(themeProvider).themeColor.titleColor();
    final Color descColor = ref.watch(themeProvider).themeColor.descColor();
    return GlassCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                row['day']?.toString() ?? '-',
                style: TextStyle(
                  fontSize: isCyber ? 14 : 15,
                  fontWeight: _globalFw,
                  color: titleColor,
                ),
              ),
              const Spacer(),
              if ((row['supplement'] as num?) != null &&
                  (row['supplement'] as num?) != 0)
                Text(
                  '升级补记 ${n(row['supplement'])}',
                  style: TextStyle(fontSize: 12, color: descColor),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('按执行明细统计', style: TextStyle(fontSize: 12, color: descColor)),
                    const SizedBox(height: 4),
                    Text(
                      '成功 ${n(row['exitSuccess'])} · 失败 ${n(row['exitFail'])}',
                      style: TextStyle(fontSize: 13, color: titleColor),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('每日汇总', style: TextStyle(fontSize: 12, color: descColor)),
                    const SizedBox(height: 4),
                    Text(
                      '成功 ${n(row['bookedSuccess'])} · 失败 ${n(row['bookedFail'])}',
                      style: TextStyle(fontSize: 13, color: titleColor),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfoLine(String label, String value) {
    final Color desc = ref.watch(themeProvider).themeColor.descColor();
    return Row(
      children: [
        SizedBox(
          width: 104,
          child: Text(label, style: TextStyle(fontSize: 12, color: desc)),
        ),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: ref.watch(themeProvider).themeColor.titleColor(),
            ),
          ),
        ),
      ],
    );
  }
}
