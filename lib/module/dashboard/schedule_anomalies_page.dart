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
import 'package:qinglong_app/base/ui/loading_widget.dart';
import 'package:qinglong_app/module/task/intime_log/intime_log_page.dart';
import 'package:qinglong_app/utils/utils.dart';

/// 仪表盘「今日定时调度」异常明细页（青龙 2.25 新增）
///
/// 对应网页版点击「未收到触发记录 / 触发后跳过 / 启动未确认」数字打开的
/// 明细列表：GET /dashboard/schedule-anomalies?source=&kind=&at=&page=&revision=&live=true
/// - source：panel（内置调度）/ system（系统调度 crond）
/// - kind：missing（未收到触发记录）/ skipped（触发后跳过）/ unconfirmed（启动未确认）
/// - at：统计截至时间（毫秒，仪表盘 audit.through + 5000）
/// 服务端特殊返回：`{status:'expired'}`（统计已过期）、`{status:'unavailable'}`
/// （当前不可用）、HTTP 409（revision 已变化，需重取第一页）。
class ScheduleAnomaliesPage extends ConsumerStatefulWidget {
  final String source;
  final String kind;
  final int count;
  final int at;

  const ScheduleAnomaliesPage({
    super.key,
    required this.source,
    required this.kind,
    required this.count,
    required this.at,
  });

  @override
  ScheduleAnomaliesPageState createState() => ScheduleAnomaliesPageState();
}

class ScheduleAnomaliesPageState extends ConsumerState<ScheduleAnomaliesPage> {
  static const Map<String, String> _kindTitles = {
    'missing': '未收到触发记录',
    'skipped': '触发后跳过',
    'unconfirmed': '启动未确认',
  };

  static const Map<String, String> _reasons = {
    'pending': '上一次定时触发仍在排队或运行',
    'overlap': '上一次执行仍在运行',
    'changed': '任务已变更或取消',
    'queue_timeout': '超过排队时限',
    'capacity': '该任务的待执行次数已达上限',
    'restart': '服务重启',
    'spawn': '启动或执行失败',
    'cancelled': '已取消',
  };

  FontWeight _globalFw = FontWeight.w400;
  bool _loading = true;
  String? _error;
  String? _status; // expired / unavailable
  List<Map<String, dynamic>> _rows = [];
  int _total = 0;
  int _page = 1;
  int _pageSize = 25;
  String? _revision;
  bool _changed = false;
  bool _initialCountMismatch = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(page: 1));
  }

  String get _sourceName =>
      widget.source == 'system' ? '系统调度（crond）' : '内置调度';

  String get _kindTitle => _kindTitles[widget.kind] ?? widget.kind;

  Future<void> _load({int page = 1, String? revision}) async {
    setState(() {
      _loading = true;
      _error = null;
      _status = null;
    });
    final res = await SingleAccountPageState.ofApi(
      context,
    ).dashboardScheduleAnomalies(
      source: widget.source,
      kind: widget.kind,
      at: widget.at,
      page: page,
      revision: revision,
      live: true,
    );
    if (!mounted) return;
    // HTTP 409：revision 已变化，服务端要求重取第一页
    if (!res.success && res.code == 409) {
      if (revision != null) {
        await _load(page: 1);
        return;
      }
      setState(() {
        _loading = false;
        _error = '统计已更新，请重试';
      });
      return;
    }
    if (!res.success) {
      setState(() {
        _loading = false;
        _error = res.message ?? '加载失败';
      });
      return;
    }
    try {
      final dynamic decoded = jsonDecode(res.bean ?? '');
      if (decoded is! Map) {
        setState(() {
          _loading = false;
          _error = '数据格式异常';
        });
        return;
      }
      final Map<String, dynamic> data = Map<String, dynamic>.from(decoded);
      final String? status = data['status']?.toString();
      if (status == 'expired' || status == 'unavailable') {
        setState(() {
          _loading = false;
          _status = status;
        });
        return;
      }
      final List<Map<String, dynamic>> rows = ((data['rows'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);
      setState(() {
        _loading = false;
        _rows = rows;
        _total = (data['total'] as num?)?.toInt() ?? rows.length;
        _page = (data['page'] as num?)?.toInt() ?? page;
        _pageSize = (data['pageSize'] as num?)?.toInt() ?? 25;
        _revision = data['revision']?.toString();
        _changed = data['changed'] == true;
        if (page == 1 && _total != widget.count) {
          _initialCountMismatch = true;
        }
      });
    } catch (_) {
      setState(() {
        _loading = false;
        _error = '数据解析失败';
      });
    }
  }

  String _explanation(Map<String, dynamic> row) {
    if (widget.kind == 'missing') {
      return widget.source == 'system'
          ? '规则已生效，计划过了一分钟仍无匹配的系统触发记录。'
          : '规则已生效，统计时未找到本轮计划的触发记录。';
    }
    final String? raw = row['reason']?.toString();
    final String? reason =
        (raw != null && raw.isNotEmpty) ? (_reasons[raw] ?? raw) : null;
    if (widget.kind == 'skipped') {
      return reason ?? '已记录跳过，未提供具体原因。';
    }
    return [
      '已收到触发，缺少可核实命令已启动的记录。',
      if (reason != null) reason,
    ].join(' ');
  }

  String _sourceLabel(String source) {
    switch (source) {
      case 'system':
        return '系统调度（crond）';
      case 'recovery':
        return '重启补跑';
      default:
        return '内置调度';
    }
  }

  void _openLog(Map<String, dynamic> row) {
    final String task = row['task']?.toString() ?? '';
    final String trigger = row['trigger']?.toString() ?? '';
    if (task.isEmpty || trigger.isEmpty) return;
    final String name = row['name']?.toString() ?? '任务 #$task';
    Navigator.of(context).push(
      WallpaperPageRoute(
        blurSigma: 6,
        blurTintColor: CyberColors.bg.withValues(alpha: 0.50),
        builder:
            (_) => InTimeLogPage(
              task,
              false,
              name,
              triggerId: trigger,
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final _ = ref.watch(themeProvider);
    _globalFw = FontWeight(ref.watch(textWeightProvider));
    final bool isCyber = ref.watch(themeProvider).themeMode == modeCyber;

    Widget body = _buildBody(isCyber);
    if (isCyber) {
      body = CyberBackground(child: body);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: QlAppBar(
        title: '$_kindTitle · $_sourceName',
        canBack: true,
        actions: [
          CupertinoButton(
            color: Colors.transparent,
            padding: const EdgeInsets.symmetric(horizontal: 15),
            onPressed: () => _load(page: 1),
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

  Widget _buildBody(bool isCyber) {
    if (_loading) {
      return Center(
        child: LoadingWidget(
          color: ref.watch(themeProvider).primaryColor,
          size: 30,
        ),
      );
    }
    if (_status != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 30),
          child: Text(
            _status == 'expired'
                ? '统计已过期，请返回仪表盘刷新后再试'
                : '当前统计暂不可用，请稍后再试',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: ref.watch(themeProvider).themeColor.descColor(),
              fontSize: 14,
            ),
          ),
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error!,
              style: TextStyle(
                color: ref.watch(themeProvider).themeColor.descColor(),
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 12),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              color: ref.watch(themeProvider).primaryColor.withValues(alpha: 0.15),
              onPressed: () => _load(page: _page, revision: _revision),
              child: Text(
                '重试',
                style: TextStyle(
                  fontSize: 13,
                  color: ref.watch(themeProvider).primaryColor,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final int totalPages = (_total <= 0) ? 1 : ((_total - 1) ~/ _pageSize + 1);
    final Color descColor = ref.watch(themeProvider).themeColor.descColor();

    return RefreshIndicator(
      onRefresh: () => _load(page: 1),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          left: AppleColors.spaceMd,
          right: AppleColors.spaceMd,
          top: AppleColors.spaceMd,
          bottom: MediaQuery.of(context).viewPadding.bottom + 30,
        ),
        children: [
          Text(
            '截至 ${Utils.formatTimestampMs(widget.at - 5000)} 的计划，明细随回报更新。',
            style: TextStyle(fontSize: 12, color: descColor),
          ),
          if (_changed || _initialCountMismatch) ...[
            const SizedBox(height: 6),
            Text(
              _changed
                  ? '记录已更新，已返回第一页，当前共 $_total 条。'
                  : '触发记录已有更新，当前共 $_total 条。',
              style: TextStyle(
                fontSize: 12,
                color: ref.watch(themeProvider).primaryColor,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (_rows.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: Center(
                child: Text(
                  '暂无明细',
                  style: TextStyle(fontSize: 14, color: descColor),
                ),
              ),
            )
          else
            ..._rows.asMap().entries.map((entry) {
              final int i = entry.key;
              return Padding(
                padding: EdgeInsets.only(bottom: i == _rows.length - 1 ? 0 : 12),
                child: _buildRowCard(isCyber, entry.value),
              );
            }),
          if (_total > _pageSize) ...[
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  color: ref
                      .watch(themeProvider)
                      .primaryColor
                      .withValues(alpha: _page > 1 ? 0.15 : 0.05),
                  onPressed: _page > 1 ? () => _load(page: _page - 1, revision: _revision) : null,
                  child: Text(
                    '上一页',
                    style: TextStyle(
                      fontSize: 13,
                      color: ref.watch(themeProvider).primaryColor,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  '第 $_page / $totalPages 页（共 $_total 条）',
                  style: TextStyle(fontSize: 12, color: descColor),
                ),
                const SizedBox(width: 12),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  color: ref
                      .watch(themeProvider)
                      .primaryColor
                      .withValues(alpha: _page < totalPages ? 0.15 : 0.05),
                  onPressed:
                      _page < totalPages
                          ? () => _load(page: _page + 1, revision: _revision)
                          : null,
                  child: Text(
                    '下一页',
                    style: TextStyle(
                      fontSize: 13,
                      color: ref.watch(themeProvider).primaryColor,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRowCard(bool isCyber, Map<String, dynamic> row) {
    final Color titleColor = ref.watch(themeProvider).themeColor.titleColor();
    final Color descColor = ref.watch(themeProvider).themeColor.descColor();
    final String taskId = row['task']?.toString() ?? '-';
    final String name = (row['name']?.toString() ?? '').isNotEmpty
        ? row['name'].toString()
        : '任务 #$taskId';
    final String? rule = row['rule']?.toString();
    final dynamic time = row['time'];
    final dynamic observed = row['observed'];
    final bool hasLog = row['hasLog'] == true;
    final String trigger = row['trigger']?.toString() ?? '';
    final bool canViewLog = hasLog && trigger.isNotEmpty;

    return GlassCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isCyber ? 14 : 15,
                    fontWeight: _globalFw,
                    color: titleColor,
                  ),
                ),
              ),
              if (canViewLog)
                GestureDetector(
                  onTap: () => _openLog(row),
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
          if (rule != null && rule.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              rule,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: descColor,
                fontFamily: 'monospace',
              ),
            ),
          ],
          const SizedBox(height: 8),
          _buildInfoLine(
            '计划时间',
            time != null
                ? Utils.formatTimestampMs(time)
                : '无法确定${observed != null ? '（收到于 ${Utils.formatTimestampMs(observed)}）' : ''}',
          ),
          const SizedBox(height: 4),
          _buildInfoLine('调度来源', _sourceLabel(row['source']?.toString() ?? '')),
          const SizedBox(height: 4),
          _buildInfoLine('判断原因', _explanation(row)),
        ],
      ),
    );
  }

  Widget _buildInfoLine(String label, String value) {
    final Color desc = ref.watch(themeProvider).themeColor.descColor();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 64,
          child: Text(label, style: TextStyle(fontSize: 12, color: desc)),
        ),
        Expanded(
          child: Text(
            value,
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
