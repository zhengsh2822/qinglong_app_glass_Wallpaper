import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show PathMetric, PointerDeviceKind;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/app_colors.dart';
import 'package:qinglong_app/base/http/api.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/routes.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/sp_const.dart';
import 'package:qinglong_app/base/ui/app_corner.dart';
import 'package:qinglong_app/base/ui/optimized_frosted_glass.dart';
import 'package:qinglong_app/base/ui/wallpaper_page_route.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_background.dart';
import 'package:qinglong_app/base/ui/glass_segmented_tab.dart';
import 'package:qinglong_app/base/ui/loading_widget.dart';
import 'package:qinglong_app/base/ui/log_entry_button.dart';
import 'package:qinglong_app/base/ui/pauseable_timer_mixin.dart';
import 'package:qinglong_app/base/ui/spring_sheet.dart';
import 'package:qinglong_app/module/home/system_bean.dart';
import 'package:qinglong_app/module/task/intime_log/intime_log_page.dart';
import 'package:qinglong_app/utils/utils.dart';
import 'package:qinglong_app/utils/sp_utils.dart';

import '../../main.dart';
import 'schedule_anomalies_page.dart';

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  DashboardPageState createState() => DashboardPageState();
}

class DashboardPageState extends ConsumerState<DashboardPage>
    with SingleTickerProviderStateMixin, PauseableTimerMixin<DashboardPage> {
  /// 全局字重（build 顶部统一 watch，供 helper 方法使用）
  FontWeight _globalFw = FontWeight.w400;
  bool _loading = true;
  String? _errorMsg;

  /// 「今日定时调度」卡片：内置调度 / 系统调度 分段与两个折叠区
  late TabController _scheduleTabController;
  bool _schedTimingsExpanded = false;
  bool _schedRecentExpanded = false;

  /// 实时运行态自动刷新：最后一次刷新时间与同源轮询去重（金标联盟：
  /// 后台由 PauseableTimerMixin 自动暂停，回前台恢复）
  DateTime _lastRuntimeRefreshAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _runtimePollingStarted = false;
  bool _runtimePollInFlight = false;

  /// 青龙 2.25+：/system/config 返回的有效调度并发与容器可用 CPU
  int? _effectiveCronConcurrency;
  int? _availableCpus;

  // 概览数据
  Map<String, dynamic>? _overview;
  // 系统资源数据
  Map<String, dynamic>? _system;
  // 运行时数据
  Map<String, dynamic>? _runtime;
  // 近 7 日趋势
  List<Map<String, dynamic>> _trend = [];
  // 今日耗时 Top 5
  List<Map<String, dynamic>> _topTime = [];
  // 今日执行次数 Top 5
  List<Map<String, dynamic>> _topCount = [];
  // 标签统计
  List<Map<String, dynamic>> _labels = [];
  // 版本号
  String _version = '';

  @override
  void initState() {
    super.initState();
    _scheduleTabController = TabController(length: 2, vsync: this);
    _scheduleTabController.addListener(_onScheduleTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
  }

  void _onScheduleTabChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    cancelPauseableTimer();
    _scheduleTabController.removeListener(_onScheduleTabChanged);
    _scheduleTabController.dispose();
    super.dispose();
  }

  // 记录当前在新数据返回前是否已有可展示的旧数据，避免二次进入闪烁全屏转圈
  bool _hasData = false;

  Future<void> _loadData() async {
    final bool firstLoad = !_hasData;
    setState(() {
      // 仅首次无数据时全屏转圈；已有数据时保留旧数据显示、后台刷新
      _loading = firstLoad;
      _errorMsg = null;
    });

    final systemBean = getIt<SystemBean>(
      instanceName: (SingleAccountPageState.of(context)?.index ?? 0).toString(),
    );
    _version = systemBean.version ?? '未知';

    final api = SingleAccountPageState.ofApi(context);

    // 主体 6 个快接口并行加载，返回后立即显示，不等待 system
    final results = await Future.wait([
      api.dashboardOverview(),
      api.dashboardRuntime(),
      api.dashboardTrend(days: 7),
      api.dashboardTopTime(),
      api.dashboardTopCount(),
      api.dashboardLabels(),
    ]);

    final overviewRes = results[0];
    final runtimeRes = results[1];
    final trendRes = results[2];
    final topTimeRes = results[3];
    final topCountRes = results[4];
    final labelsRes = results[5];

    setState(() {
      _loading = false;
      _overview = _parseObject(overviewRes.bean);
      _runtime = _parseObject(runtimeRes.bean);
      _trend = _parseList(trendRes.bean);
      _topTime = _parseList(topTimeRes.bean);
      _topCount = _parseList(topCountRes.bean);
      _labels = _parseList(labelsRes.bean);
      if (_overview != null ||
          _runtime != null ||
          _trend.isNotEmpty ||
          _topTime.isNotEmpty ||
          _topCount.isNotEmpty ||
          _labels.isNotEmpty) {
        _hasData = true;
      }

      // 仅当所有主体接口都失败时才显示整页错误（容忍老版本部分接口不存在）
      if (!overviewRes.success &&
          !runtimeRes.success &&
          !trendRes.success &&
          !topTimeRes.success &&
          !topCountRes.success &&
          !labelsRes.success) {
        _errorMsg =
            (overviewRes.message ?? '').isNotEmpty
                ? overviewRes.message
                : '当前版本不支持仪表盘，请将青龙更新到最新版';
      }
    });

    // 含 CPU/磁盘的 system 接口独立加载，返回后原位更新资源卡片
    await _loadSystem(api);
    if (!mounted) return;
    _lastRuntimeRefreshAt = DateTime.now();
    _ensureRuntimePolling();
  }

  /// 启动实时运行态轮询（只启动一次）：5s 周期静默刷新运行态与概览，
  /// 修复「任务已结束但运行态卡片仍显示运行中，要退出重进才更新」
  void _ensureRuntimePolling() {
    if (_runtimePollingStarted || !mounted) return;
    _runtimePollingStarted = true;
    startPauseableTimer(const Duration(seconds: 5), _pollRuntime);
  }

  /// 静默刷新「实时运行态」与「任务概览」（含今日定时调度）：
  /// 成功才 setState，失败保持旧数据、不弹任何提示
  Future<void> _pollRuntime() async {
    if (!mounted || _loading || _runtimePollInFlight) return;
    // startPauseableTimer 会立即回调一次：与刚完成的整页加载去重
    if (DateTime.now().difference(_lastRuntimeRefreshAt) <
        const Duration(seconds: 3)) {
      return;
    }
    _runtimePollInFlight = true;
    try {
      final api = SingleAccountPageState.ofApi(context);
      final results = await Future.wait([
        api.dashboardRuntime(),
        api.dashboardOverview(),
      ]);
      if (!mounted) return;
      _lastRuntimeRefreshAt = DateTime.now();
      final Map<String, dynamic>? runtime = _parseObject(results[0].bean);
      final Map<String, dynamic>? overview = _parseObject(results[1].bean);
      if (runtime == null && overview == null) return;
      setState(() {
        _hasData = true;
        if (runtime != null) _runtime = runtime;
        if (overview != null) _overview = overview;
      });
    } finally {
      _runtimePollInFlight = false;
    }
  }

  Future<void> _loadSystem(Api api) async {
    try {
      final results = await Future.wait([
        api.dashboardSystem(),
        // 青龙 2.25+ 的 effectiveCronConcurrency / availableCpus 在
        // /system/config 响应里（不是 /api/system），老面板无此字段为 null
        api.systemConfig(),
      ]);
      if (!mounted) return;
      final Map<String, dynamic>? sys = _parseObject(results[0].bean);
      final Map<String, dynamic>? cfg = _parseObject(results[1].bean);
      setState(() {
        if (sys != null) _system = sys;
        if (cfg != null) {
          _effectiveCronConcurrency =
              (cfg['effectiveCronConcurrency'] as num?)?.toInt();
          _availableCpus = (cfg['availableCpus'] as num?)?.toInt();
        }
      });
    } catch (_) {
      // 网络波动或老版本无此接口时忽略，保留旧值（或隐藏资源卡片）
    }
  }

  Map<String, dynamic>? _parseObject(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final data = decoded['data'];
        if (data is Map<String, dynamic>) return data;
        return decoded;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  List<Map<String, dynamic>> _parseList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final data = decoded['data'];
        if (data is List) {
          return data.whereType<Map<String, dynamic>>().toList(growable: false);
        }
        return const [];
      }
      if (decoded is List) {
        return decoded.whereType<Map<String, dynamic>>().toList(
          growable: false,
        );
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final _ = ref.watch(themeProvider);
    _globalFw = FontWeight(ref.watch(textWeightProvider));
    final bool isCyber = ref.watch(themeProvider).themeMode == modeCyber;

    Widget body =
        _loading
            ? _buildLoading(isCyber)
            : (_errorMsg != null &&
                    _overview == null &&
                    _system == null &&
                    _runtime == null &&
                    _trend.isEmpty &&
                    _topTime.isEmpty &&
                    _topCount.isEmpty &&
                    _labels.isEmpty
                ? _buildError(isCyber)
                : _buildContent(isCyber));

    if (isCyber) {
      body = CyberBackground(child: body);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: QlAppBar(
        title: '仪表盘',
        canBack: true,
        actions: [
          CupertinoButton(
            color: Colors.transparent,
            padding: const EdgeInsets.symmetric(horizontal: 15),
            onPressed: _loadData,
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

  Widget _buildLoading(bool isCyber) {
    return Center(
      child: LoadingWidget(
        color: ref.watch(themeProvider).primaryColor,
        size: 30,
      ),
    );
  }

  Widget _buildError(bool isCyber) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 30),
        child: Text(
          _errorMsg ?? '加载失败',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: ref.watch(themeProvider).themeColor.descColor(),
            fontSize: 14,
          ),
        ),
      ),
    );
  }

  Widget _buildContent(bool isCyber) {
    final double gap = AppleColors.spaceMd;
    // 性能：用 ListView 替代 Column + SingleChildScrollView。
    // ListView 会为每个子项自动加 RepaintBoundary，滚动时只重绘新进入视口的项；
    // 原先整页每帧重绘（7 张卡片的 BoxShadow + 趋势图每帧 TextPainter 文本布局）
    // 是仪表盘滑动掉帧的主因。
    final List<Widget> cards = [
      _buildVersionCard(isCyber),
      if (_overview != null) _buildOverviewCard(isCyber),
      if (_scheduleTriggers != null) _buildScheduleCard(isCyber),
      if (_trend.isNotEmpty) _buildTrendCard(isCyber),
      if (_topTime.isNotEmpty) _buildTopTimeCard(isCyber),
      if (_topCount.isNotEmpty) _buildTopCountCard(isCyber),
      if (_labels.isNotEmpty) _buildLabelsCard(isCyber),
      if (_runtime != null) _buildRuntimeCard(isCyber),
      if (_system != null) _buildSystemCard(isCyber),
    ];

    return RefreshIndicator(
      onRefresh: _loadData,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          left: AppleColors.spaceMd,
          right: AppleColors.spaceMd,
          top: AppleColors.spaceMd,
          bottom: MediaQuery.of(context).viewPadding.bottom + 30,
        ),
        itemCount: cards.length,
        separatorBuilder: (_, _) => SizedBox(height: gap),
        itemBuilder: (context, index) => cards[index],
      ),
    );
  }

  // 版本信息卡片
  Widget _buildVersionCard(bool isCyber) {
    return _buildCard(
      isCyber: isCyber,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: ref.watch(themeProvider).primaryColor
                  .withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              CupertinoIcons.info,
              color: ref.watch(themeProvider).primaryColor,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '青龙版本',
                  style: TextStyle(
                    fontSize: 13,
                    color: ref
                            .watch(themeProvider)
                            .themeColor
                            .descColor(),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _version,
                  style: TextStyle(
                    fontSize: isCyber ? 20 : 17,
                    fontWeight: _globalFw,
                    color:
                        ref.watch(themeProvider).themeColor.titleColor(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 任务概览卡片
  Widget _buildOverviewCard(bool isCyber) {
    final total = (_overview!['total'] as num?)?.toInt() ?? 0;
    final enabled = (_overview!['enabled'] as num?)?.toInt() ?? 0;
    final disabled = (_overview!['disabled'] as num?)?.toInt() ?? 0;
    final todayRuns = (_overview!['todayRuns'] as num?)?.toInt() ?? 0;
    final todaySuccess = (_overview!['todaySuccess'] as num?)?.toInt() ?? 0;
    final todayFail = (_overview!['todayFail'] as num?)?.toInt() ?? 0;
    final successRate = _overview!['successRate']?.toString() ?? '0';
    final avgTime = (_overview!['avgTime'] as num?)?.toInt() ?? 0;

    return _buildSectionCard(
      isCyber: isCyber,
      title: '任务概览',
      icon: CupertinoIcons.chart_bar,
      children: [
        Row(
          children: [
            Expanded(
              child: _buildStatCell(isCyber, '总任务', '$total', CyberColors.cyan),
            ),
            Expanded(
              child: _buildStatCell(
                isCyber,
                '已启用',
                '$enabled',
                CyberColors.neonGreen,
              ),
            ),
            Expanded(
              child: _buildStatCell(
                isCyber,
                '已禁用',
                '$disabled',
                ref.watch(themeProvider).themeColor.descColor(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildStatCell(
                isCyber,
                '今日执行',
                '$todayRuns',
                CyberColors.cyan,
              ),
            ),
            Expanded(
              child: _buildStatCell(
                isCyber,
                '今日成功',
                '$todaySuccess',
                CyberColors.neonGreen,
                // 与网页版一致：点击查看今日成功任务明细
                onTap: () => Navigator.of(context).pushNamed(
                  Routes.routeDashboardTaskResult,
                  arguments: true,
                ),
              ),
            ),
            Expanded(
              child: _buildStatCell(
                isCyber,
                '今日失败',
                '$todayFail',
                CyberColors.neonRed,
                // 与网页版一致：点击查看今日失败任务明细
                onTap: () => Navigator.of(context).pushNamed(
                  Routes.routeDashboardTaskResult,
                  arguments: false,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildStatCell(
                isCyber,
                '成功率',
                '$successRate%',
                CyberColors.neonGreen,
              ),
            ),
            Expanded(
              child: _buildStatCell(
                isCyber,
                '平均耗时',
                _formatTime(avgTime),
                CyberColors.cyan,
              ),
            ),
            const Expanded(child: SizedBox()),
          ],
        ),
      ],
    );
  }

  // ==== 青龙 2.25+：今日定时调度卡片（内置调度 / 系统调度 crond） ====

  Map<String, dynamic>? get _scheduleTriggers {
    final dynamic t = _overview?['triggers'];
    return t is Map ? Map<String, dynamic>.from(t) : null;
  }

  int _intOf(Map<String, dynamic>? m, String key) =>
      (m?[key] as num?)?.toInt() ?? 0;

  String _fmtP95(dynamic ms) {
    if (ms == null) return '—';
    final int v = (ms as num).toInt();
    if (v < 1000) return '$v ms';
    return '${(v / 1000).toStringAsFixed(2)} s';
  }

  void _openAnomalies(String source, String kind, int count, int through) {
    if (count <= 0) return;
    Navigator.of(context).push(
      WallpaperPageRoute(
        blurSigma: 6,
        blurTintColor: CyberColors.bg.withValues(alpha: 0.50),
        builder:
            (_) => ScheduleAnomaliesPage(
              source: source,
              kind: kind,
              count: count,
              at: through + 5000,
            ),
      ),
    );
  }

  Widget _buildScheduleCard(bool isCyber) {
    final Map<String, dynamic> triggers = _scheduleTriggers!;
    final Map<String, dynamic>? audit =
        triggers['audit'] is Map
            ? Map<String, dynamic>.from(triggers['audit'])
            : null;
    final Map<String, dynamic>? systemAudit =
        triggers['systemAudit'] is Map
            ? Map<String, dynamic>.from(triggers['systemAudit'])
            : null;
    final bool hasBoth = audit != null && systemAudit != null;
    final bool showPanel =
        audit != null && (!hasBoth || _scheduleTabController.index == 0);
    final String activeKey =
        audit == null ? 'system' : (showPanel ? 'panel' : 'system');
    final Color descColor = ref.watch(themeProvider).themeColor.descColor();

    return _buildCard(
      isCyber: isCyber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                CupertinoIcons.time,
                size: 18,
                color: ref.watch(themeProvider).primaryColor,
              ),
              const SizedBox(width: 8),
              Text(
                '今日定时调度',
                style: TextStyle(
                  fontSize: isCyber ? 15 : 17,
                  fontWeight: _globalFw,
                  color: ref.watch(themeProvider).themeColor.titleColor(),
                ),
              ),
              const SizedBox(width: 2),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _showScheduleHelp(audit, systemAudit, activeKey),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    CupertinoIcons.info_circle,
                    size: 16,
                    color: descColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (hasBoth) ...[
            GlassSegmentedTab(
              tabs: const ['内置调度', '系统调度（crond）'],
              tabController: _scheduleTabController,
            ),
            const SizedBox(height: 12),
          ],
          if (audit == null && systemAudit == null)
            Text(
              '暂时无法确认应触发的计划，未收到触发的次数和准时率未知。',
              style: TextStyle(fontSize: 12, color: descColor),
            )
          else if (showPanel)
            ..._buildAuditPanel(isCyber, audit)
          else
            ..._buildSystemAuditPanel(isCyber, systemAudit!),
          if (audit != null && systemAudit == null) ...[
            const SizedBox(height: 8),
            Text(
              '当前面板服务未提供系统定时任务统计。',
              style: TextStyle(fontSize: 12, color: descColor),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildAuditPanel(bool isCyber, Map<String, dynamic> a) {
    final int expected = _intOf(a, 'expected');
    final int observed = _intOf(a, 'observed');
    final int missing = _intOf(a, 'missing');
    final int onTime = _intOf(a, 'onTime');
    final int dispatched = _intOf(a, 'dispatched');
    final int skipped = _intOf(a, 'skipped');
    final int queued = _intOf(a, 'queued');
    final int unconfirmed = _intOf(a, 'unconfirmed');
    final bool partial = a['partial'] == true;
    final int through = _intOf(a, 'through');
    final String rate =
        partial || expected <= 0
            ? '—'
            : '${(onTime / expected * 100).toStringAsFixed(1)}%';

    return [
      _buildStatGrid(isCyber, [
        (
          label: '计划触发次数',
          value: '$expected',
          onTap: null,
          color: null,
        ),
        (
          label: '未收到触发记录',
          value: '$missing',
          onTap:
              missing > 0
                  ? () => _openAnomalies('panel', 'missing', missing, through)
                  : null,
          color: AppColors.warning,
        ),
        (
          label: '有触发记录的计划',
          value: '$observed',
          onTap: null,
          color: null,
        ),
        (
          label: '准时触发率',
          value: rate,
          onTap: null,
          color: CyberColors.neonGreen,
        ),
        (
          label: '命令已启动',
          value: '$dispatched',
          onTap: null,
          color: CyberColors.cyan,
        ),
        (
          label: '触发后跳过',
          value: '$skipped',
          onTap:
              skipped > 0
                  ? () => _openAnomalies('panel', 'skipped', skipped, through)
                  : null,
          color: AppColors.warning,
        ),
        (
          label: '仍在排队',
          value: '$queued',
          onTap: null,
          color: AppColors.warning,
        ),
        (
          label: '启动未确认',
          value: '$unconfirmed',
          onTap:
              unconfirmed > 0
                  ? () => _openAnomalies(
                    'panel',
                    'unconfirmed',
                    unconfirmed,
                    through,
                  )
                  : null,
          color: CyberColors.neonRed,
        ),
      ]),
      const SizedBox(height: 8),
      _buildFoldRow(
        isCyber,
        '查看启动耗时',
        _schedTimingsExpanded,
        () => setState(() => _schedTimingsExpanded = !_schedTimingsExpanded),
      ),
      if (_schedTimingsExpanded) ...[
        const SizedBox(height: 10),
        _buildStatGrid(isCyber, [
          (
            label: '触发时间偏差 P95',
            value: _fmtP95(a['triggerDeviationP95']),
            onTap: null,
            color: null,
          ),
          (
            label: '排队等待 P95',
            value: _fmtP95(a['waitP95']),
            onTap: null,
            color: null,
          ),
          (
            label: '计划到命令启动 P95',
            value: _fmtP95(a['commandStartP95']),
            onTap: null,
            color: null,
          ),
          (
            label: '计划到脚本开始 P95',
            value: _fmtP95(a['scriptStartP95']),
            onTap: null,
            color: null,
          ),
        ]),
      ],
    ];
  }

  List<Widget> _buildSystemAuditPanel(bool isCyber, Map<String, dynamic> s) {
    final int expected = _intOf(s, 'expected');
    final int observed = _intOf(s, 'observed');
    final int missing = _intOf(s, 'missing');
    final int actualStarts = _intOf(s, 'actualStarts');
    final int actualSkips = _intOf(s, 'actualSkips');
    final int actualUnconfirmed = _intOf(s, 'actualUnconfirmed');
    final int duplicates = _intOf(s, 'duplicates');
    final int unmatched = _intOf(s, 'unmatched');
    final int through = _intOf(s, 'through');
    final int totalRecords = observed + duplicates + unmatched;
    final bool partial = s['partial'] == true;
    final bool pending = s['pending'] == true;
    final int uncertain = _intOf(s, 'uncertain');
    final int awaiting = _intOf(s, 'awaiting');
    final int switchSlots = _intOf(s, 'switchSlots');
    final List<dynamic> recent = (s['recent'] as List?) ?? const [];
    final Color descColor = ref.watch(themeProvider).themeColor.descColor();

    return [
      _buildSubTitle(isCyber, '按计划统计'),
      const SizedBox(height: 10),
      _buildStatGrid(isCyber, [
        (
          label: '计划触发次数',
          value: '$expected',
          onTap: null,
          color: null,
        ),
        (
          label: '有触发记录的计划',
          value: '$observed',
          onTap: null,
          color: null,
        ),
        (
          label: '未收到触发记录',
          value: '$missing',
          onTap:
              missing > 0
                  ? () => _openAnomalies('system', 'missing', missing, through)
                  : null,
          color: AppColors.warning,
        ),
      ]),
      const SizedBox(height: 14),
      _buildSubTitle(isCyber, '按触发记录统计（共 $totalRecords 条）'),
      const SizedBox(height: 10),
      _buildStatGrid(isCyber, [
        (
          label: '命令启动次数',
          value: '$actualStarts',
          onTap: null,
          color: CyberColors.neonGreen,
        ),
        (
          label: '触发后跳过',
          value: '$actualSkips',
          onTap:
              actualSkips > 0
                  ? () => _openAnomalies(
                    'system',
                    'skipped',
                    actualSkips,
                    through,
                  )
                  : null,
          color: AppColors.warning,
        ),
        (
          label: '启动未确认',
          value: '$actualUnconfirmed',
          onTap:
              actualUnconfirmed > 0
                  ? () => _openAnomalies(
                    'system',
                    'unconfirmed',
                    actualUnconfirmed,
                    through,
                  )
                  : null,
          color: CyberColors.neonRed,
        ),
        (
          label: '重复触发次数',
          value: '$duplicates',
          onTap: null,
          color: null,
        ),
        (
          label: '找不到对应计划的触发记录',
          value: '$unmatched',
          onTap: null,
          color: null,
        ),
      ]),
      if (partial || pending) ...[
        const SizedBox(height: 8),
        Text(
          '部分时段的计划还无法确定，只统计能确认的计划。',
          style: TextStyle(fontSize: 12, color: descColor),
        ),
      ],
      if (uncertain > 0 || awaiting > 0 || switchSlots > 0) ...[
        const SizedBox(height: 6),
        Text(
          '等待触发记录 $awaiting 次，无法确定触发分钟 $uncertain 次，无法确定生效规则 $switchSlots 次。',
          style: TextStyle(fontSize: 12, color: descColor),
        ),
      ],
      const SizedBox(height: 8),
      _buildFoldRow(
        isCyber,
        '查看最近 25 次计划触发',
        _schedRecentExpanded,
        () => setState(() => _schedRecentExpanded = !_schedRecentExpanded),
      ),
      if (_schedRecentExpanded && recent.isNotEmpty) ...[
        const SizedBox(height: 8),
        ...recent.map(
          (e) => _buildRecentScheduleRow(
            isCyber,
            Map<String, dynamic>.from(e as Map),
          ),
        ),
      ],
    ];
  }

  Widget _buildSubTitle(bool isCyber, String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: isCyber ? 12 : 13,
        fontWeight: _globalFw,
        color: ref.watch(themeProvider).themeColor.titleColor(),
      ),
    );
  }

  Widget _buildFoldRow(
    bool isCyber,
    String label,
    bool expanded,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(
              expanded
                  ? CupertinoIcons.chevron_down
                  : CupertinoIcons.chevron_right,
              size: 14,
              color: ref.watch(themeProvider).themeColor.descColor(),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: ref.watch(themeProvider).themeColor.descColor(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatGrid(
    bool isCyber,
    List<
      ({
        String label,
        String value,
        VoidCallback? onTap,
        Color? color,
      })
    >
    cells,
  ) {
    final List<Widget> rows = [];
    for (int i = 0; i < cells.length; i += 2) {
      final c1 = cells[i];
      final c2 = i + 1 < cells.length ? cells[i + 1] : null;
      rows.add(
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _buildStatCell(
                  isCyber,
                  c1.label,
                  c1.value,
                  c1.color ?? CyberColors.cyan,
                  onTap: c1.onTap,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child:
                    c2 == null
                        ? const SizedBox()
                        : _buildStatCell(
                          isCyber,
                          c2.label,
                          c2.value,
                          c2.color ?? CyberColors.cyan,
                          onTap: c2.onTap,
                        ),
              ),
            ],
          ),
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _buildRecentScheduleRow(bool isCyber, Map<String, dynamic> row) {
    final String taskId = row['task']?.toString() ?? '-';
    final String name =
        (row['name']?.toString() ?? '').isNotEmpty
            ? row['name'].toString()
            : '#$taskId';
    final int triggerCount = _intOf(row, 'triggerCount');
    final int startCount = _intOf(row, 'startCount');
    final int skipCount = _intOf(row, 'skipCount');
    final int unknownExitCount = _intOf(row, 'unknownExitCount');
    String status;
    if (triggerCount > 1) {
      final List<String> parts = [];
      if (startCount > 0) parts.add('启动 $startCount 次');
      if (skipCount > 0) parts.add('跳过 $skipCount 次');
      final int unconfirmed = triggerCount - startCount - skipCount;
      if (unconfirmed > 0) parts.add('启动未确认 $unconfirmed 次');
      status = parts.join(' · ');
    } else {
      const Map<String, String> names = {
        'started': '命令已启动',
        'skipped': '已跳过',
        'unconfirmed': '启动未确认',
        'missing': '未收到触发记录',
        'switch': '生效规则不确定',
        'uncertain': '触发分钟不确定',
        'awaiting': '等待触发记录',
      };
      final String key = row['status']?.toString() ?? '';
      status = names[key] ?? key;
    }
    if (unknownExitCount > 0) {
      status =
          '$status · ${triggerCount == 1 ? '结果未知' : '其中 $unknownExitCount 次执行结果未知'}';
    }
    final Color descColor = ref.watch(themeProvider).themeColor.descColor();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 58,
            child: Text(
              Utils.formatClockMs(row['time']),
              style: TextStyle(fontSize: 12, color: descColor),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: ref.watch(themeProvider).themeColor.titleColor(),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 4,
            child: Text(
              status,
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 12, color: descColor),
            ),
          ),
        ],
      ),
    );
  }

  void _showScheduleHelp(
    Map<String, dynamic>? audit,
    Map<String, dynamic>? systemAudit,
    String activeKey,
  ) {
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    final List<String> paragraphs = [];
    if (activeKey == 'panel' && audit != null) {
      if (audit['partial'] == true) {
        paragraphs.add('规则切换期间有些计划无法确认。这里只统计能确认的计划，暂不显示准时率。');
      }
      paragraphs.add(
        '从 ${Utils.formatClockMs(audit['since'])} 起统计，最近 5 秒暂不计入。'
        '触发时间与计划相差不超过 5 秒算准时。准时率 = 准时触发次数 ÷ 计划触发次数。',
      );
      paragraphs.add('样本与计算方式');
      paragraphs.add(
        '触发时间偏差 P95：${audit['observed'] ?? '—'} 个样本\n'
        '排队等待 P95：${audit['waitSamples'] ?? '—'} 个样本\n'
        '计划到命令启动 P95：${audit['commandSamples'] ?? '—'} 个样本\n'
        '计划到脚本开始 P95：${audit['scriptSamples'] ?? '—'} 个样本',
      );
      paragraphs.add(
        'P95 取各项样本从小到大排列的第 95 百分位。触发偏差比较计划时间与收到触发的时间，'
        '包含迟到后跳过的记录。排队等待只统计从入队到取得执行资格的耗时，旧记录用开始派发时间估算。'
        '直接执行命令时可能没有脚本开始样本。',
      );
    } else if (systemAudit != null) {
      paragraphs.add('同一计划多出的记录计为重复。只有明确记录的跳过才计入跳过次数。记录写入前中断的派发无法核实。');
      paragraphs.add(
        '上次成功安装规则：${systemAudit['confirmedAt'] != null ? Utils.formatTimestampMs(systemAudit['confirmedAt'], fallback: '—') : '—'} · '
        '按任务、规则和系统发出命令的分钟匹配。超过计划时间一分钟仍无记录，显示“未收到触发记录”。',
      );
      final int uncertain = _intOf(systemAudit, 'uncertain');
      final int awaiting = _intOf(systemAudit, 'awaiting');
      final int switchSlots = _intOf(systemAudit, 'switchSlots');
      if (uncertain > 0 || awaiting > 0 || switchSlots > 0) {
        paragraphs.add(
          '等待触发记录 $awaiting 次，无法确定触发分钟 $uncertain 次，无法确定生效规则 $switchSlots 次。',
        );
      }
      if (systemAudit['partial'] == true || systemAudit['pending'] == true) {
        paragraphs.add('部分时段的计划还无法确定，只统计能确认的计划。');
      }
    } else {
      paragraphs.add('暂无可显示的调度说明。');
    }

    final Color descColor = ref.read(themeProvider).themeColor.descColor();
    final Color titleColor = ref.read(themeProvider).themeColor.titleColor();
    showSpringSheet<void>(
      context: context,
      builder:
          (ctx) => SpringSheetBody(
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
              decoration: BoxDecoration(
                color:
                    isCyber ? CyberColors.surfaceRaised : Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '调度统计说明',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: _globalFw,
                      color: titleColor,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...paragraphs.map(
                    (p) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        p,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: descColor,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerRight,
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      color: ref
                          .read(themeProvider)
                          .primaryColor
                          .withValues(alpha: 0.15),
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: Text(
                        '知道了',
                        style: TextStyle(
                          fontSize: 13,
                          color: ref.read(themeProvider).primaryColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
    );
  }

  // 近 7 日趋势卡片（折线图，支持点按/横向拖动查看某日明细）
  Widget _buildTrendCard(bool isCyber) {
    return _buildSectionCard(
      isCyber: isCyber,
      title: '近 7 日趋势',
      icon: CupertinoIcons.graph_circle,
      children: [
        _TrendChart(
          data: _trend,
          isCyber: isCyber,
          primaryColor: ref.watch(themeProvider).primaryColor,
          descColor: ref.watch(themeProvider).themeColor.descColor(),
        ),
      ],
    );
  }

  // 今日耗时 Top 5 卡片
  Widget _buildTopTimeCard(bool isCyber) {
    return _buildSectionCard(
      isCyber: isCyber,
      title: '今日耗时 Top 5',
      icon: CupertinoIcons.timer,
      children: [
        _buildTableHeader(
          isCyber,
          ['#', '定时任务', '平均耗时', '最长单次'],
          flex: [1, 3, 2, 2],
        ),
        const SizedBox(height: 6),
        ..._topTime.asMap().entries.map((entry) {
          final i = entry.key;
          final row = entry.value;
          return _buildTableRow(
            isCyber,
            [
              '${row['rank'] ?? (i + 1)}',
              row['name']?.toString() ?? '-',
              _formatTime((row['avgTime'] as num?)?.toInt() ?? 0),
              _formatTime((row['maxTime'] as num?)?.toInt() ?? 0),
            ],
            flex: [1, 3, 2, 2],
            highlight: i == 0,
          );
        }),
      ],
    );
  }

  // 今日执行次数 Top 5 卡片
  Widget _buildTopCountCard(bool isCyber) {
    return _buildSectionCard(
      isCyber: isCyber,
      title: '今日执行次数 Top 5',
      icon: CupertinoIcons.flame,
      children: [
        _buildTableHeader(
          isCyber,
          ['#', '定时任务', '次数', '平均耗时', '成功率'],
          flex: [1, 3, 1, 2, 2],
        ),
        const SizedBox(height: 6),
        ..._topCount.asMap().entries.map((entry) {
          final i = entry.key;
          final row = entry.value;
          final rate = row['successRate']?.toString() ?? '0';
          return _buildTableRow(
            isCyber,
            [
              '${row['rank'] ?? (i + 1)}',
              row['name']?.toString() ?? '-',
              '${row['runCount'] ?? 0}',
              _formatTime((row['avgTime'] as num?)?.toInt() ?? 0),
              '$rate%',
            ],
            flex: [1, 3, 1, 2, 2],
            highlight: i == 0,
          );
        }),
      ],
    );
  }

  // 标签统计卡片
  Widget _buildLabelsCard(bool isCyber) {
    return _buildSectionCard(
      isCyber: isCyber,
      title: '标签统计',
      icon: CupertinoIcons.tag,
      children: [
        _buildTableHeader(
          isCyber,
          ['标签', '任务数', '今日执行', '成功率', '平均耗时'],
          flex: [3, 1, 2, 2, 2],
        ),
        const SizedBox(height: 6),
        ..._labels.map((row) {
          return _buildTableRow(
            isCyber,
            [
              row['label']?.toString() ?? '-',
              '${row['count'] ?? 0}',
              '${row['todayRuns'] ?? 0}',
              '${row['successRate'] ?? 0}%',
              _formatTime((row['avgTime'] as num?)?.toInt() ?? 0),
            ],
            flex: [3, 1, 2, 2, 2],
          );
        }),
      ],
    );
  }

  // 实时运行态卡片
  Widget _buildRuntimeCard(bool isCyber) {
    final runningCount = (_runtime!['runningCount'] as num?)?.toInt() ?? 0;
    final queuedCount = (_runtime!['queuedCount'] as num?)?.toInt() ?? 0;
    final running = (_runtime!['running'] as List?) ?? const [];
    final idleTasks = (_runtime!['idleTasks'] as List?) ?? const [];
    // 青龙 2.25+：有效调度并发与可用 CPU（来自 /system/config，取不到时隐藏）
    final int? effectiveCronConcurrency = _effectiveCronConcurrency;
    final int? availableCpus = _availableCpus;

    return _buildSectionCard(
      isCyber: isCyber,
      title: '实时运行态',
      icon: CupertinoIcons.bolt,
      children: [
        Row(
          children: [
            Expanded(
              child: _buildStatCell(
                isCyber,
                '运行中',
                '$runningCount',
                CyberColors.neonGreen,
              ),
            ),
            Expanded(
              child: _buildStatCell(
                isCyber,
                '排队中',
                '$queuedCount',
                AppColors.warning,
              ),
            ),
            const Expanded(child: SizedBox()),
          ],
        ),
        if (effectiveCronConcurrency != null || availableCpus != null) ...[
          const SizedBox(height: 8),
          Text(
            [
              if (effectiveCronConcurrency != null)
                '有效调度并发 $effectiveCronConcurrency',
              if (availableCpus != null) '可用 CPU $availableCpus',
            ].join(' · '),
            style: TextStyle(
              fontSize: 12,
              color: ref.watch(themeProvider).themeColor.descColor(),
            ),
          ),
        ],
        if (running.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            '正在运行的任务',
            style: TextStyle(
              fontSize: isCyber ? 12 : 13,
              color:
                  ref.watch(themeProvider).themeColor.descColor(),
            ),
          ),
          const SizedBox(height: 8),
          ...running.take(5).map((item) {
            final m = item as Map<String, dynamic>;
            final id = (m['id'] as num?)?.toInt() ?? 0;
            final name = m['name']?.toString() ?? '-';
            final pid = m['pid']?.toString() ?? '-';
            final elapsed = (m['elapsed'] as num?)?.toInt() ?? 0;
            return _buildRunningTask(isCyber, id, name, pid, elapsed);
          }),
        ],
        if (idleTasks.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            '24 小时未运行（最多 5 个）',
            style: TextStyle(
              fontSize: isCyber ? 12 : 13,
              color:
                  ref.watch(themeProvider).themeColor.descColor(),
            ),
          ),
          const SizedBox(height: 8),
          ...idleTasks.take(5).map((item) {
            final m = item as Map<String, dynamic>;
            final name = m['name']?.toString() ?? '-';
            final lastRun = m['lastRun']?.toString() ?? '-';
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: AppColors.warning,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color:
                            ref.watch(themeProvider).themeColor.titleColor(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    lastRun,
                    style: TextStyle(
                      fontSize: isCyber ? 12 : 13,
                      color: ref
                              .watch(themeProvider)
                              .themeColor
                              .descColor(),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildRunningTask(
    bool isCyber,
    int id,
    String name,
    String pid,
    int elapsed,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
              color: CyberColors.neonGreen,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color:
                    ref.watch(themeProvider).themeColor.titleColor(),
              ),
            ),
          ),
          if (pid != '-' && pid.isNotEmpty) ...[
            Text(
              'PID $pid',
              style: TextStyle(
                fontSize: 11,
                color:
                    ref.watch(themeProvider).themeColor.descColor(),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Text(
            _formatTime(elapsed * 1000),
            style: TextStyle(
              fontSize: isCyber ? 12 : 13,
              color:
                  ref.watch(themeProvider).themeColor.descColor(),
            ),
          ),
          const SizedBox(width: 10),
          // 与网页版一致：运行中任务可直接查看最新日志
          LogEntryButton(
            label: '日志',
            fontSize: 11,
            onTap: () => _openLog(id, name),
          ),
        ],
      ),
    );
  }

  /// 打开该任务的最新日志（复用实时日志页）
  void _openLog(int id, String name) {
    if (id <= 0) return;
    Navigator.of(context).push(
      WallpaperPageRoute(
        blurSigma: 6,
        blurTintColor: CyberColors.bg.withValues(alpha: 0.50),
        builder: (context) => InTimeLogPage('$id', true, name),
      ),
    );
  }

  // 系统资源卡片
  Widget _buildSystemCard(bool isCyber) {
    final platform = _system!['platform']?.toString() ?? '-';
    final uptime = (_system!['uptime'] as num?)?.toInt() ?? 0;
    final memTotal = (_system!['memTotal'] as num?)?.toDouble() ?? 0;
    final memFree = (_system!['memFree'] as num?)?.toDouble() ?? 0;
    final memPercent = _system!['memUsagePercent']?.toString() ?? '0';
    final heapUsed = (_system!['heapUsed'] as num?)?.toDouble() ?? 0;
    final heapTotal = (_system!['heapTotal'] as num?)?.toDouble() ?? 0;
    final cpus = (_system!['cpus'] as num?)?.toInt() ?? 0;
    final loadAvg = _system!['loadAvg'] as List?;
    final memUsed = memTotal - memFree;
    final memPercentVal = double.tryParse(memPercent.replaceAll('%', '')) ?? 0;

    // CPU 使用率（青龙开源后端 /api/dashboard/system 未返回此字段）
    // 预留解析位置：后端扩展 cpuUsage 字段后可直接展示
    final cpuUsageRaw = _system!['cpuUsage'];
    final cpuUsagePercent = cpuUsageRaw != null
        ? (double.tryParse(cpuUsageRaw.toString().replaceAll('%', '')) ?? 0)
        : null;

    return _buildSectionCard(
      isCyber: isCyber,
      title: '系统资源',
      icon: CupertinoIcons.gauge,
      children: [
        _buildInfoRow(isCyber, '系统平台', platform),
        _buildInfoRow(isCyber, 'CPU 核心', '$cpus'),
        if (cpuUsagePercent != null) ...[
          const SizedBox(height: 8),
          _buildProgress(
            isCyber,
            'CPU 使用率',
            '${cpuUsagePercent.toStringAsFixed(1)}%',
            cpuUsagePercent / 100,
          ),
        ],
        if (loadAvg != null && loadAvg.length >= 3) ...[
          const SizedBox(height: 8),
          _buildLoadAvgChart(isCyber, cpus, loadAvg),
        ],
        _buildInfoRow(isCyber, '运行时长', _formatUptime(uptime)),
        const SizedBox(height: 10),
        _buildProgress(
          isCyber,
          '内存使用',
          '${_formatBytes(memUsed)} / ${_formatBytes(memTotal)}',
          memPercentVal / 100,
        ),
        const SizedBox(height: 8),
        _buildProgress(
          isCyber,
          '堆内存',
          '${heapUsed.toStringAsFixed(1)} MB / ${heapTotal.toStringAsFixed(1)} MB',
          heapTotal > 0 ? heapUsed / heapTotal : 0,
        ),
        // 磁盘容量（青龙 dashboard/system 扩展字段，未返回时隐藏）
        if (_system!['diskTotal'] != null) ...[
          const SizedBox(height: 8),
          _buildProgress(
            isCyber,
            '磁盘容量',
            '${_formatBytes((_system!['diskUsed'] as num?)?.toDouble() ?? 0)} / '
            '${_formatBytes((_system!['diskTotal'] as num?)?.toDouble() ?? 0)}',
            (double.tryParse(
                  (_system!['diskUsagePercent']?.toString() ?? '0').replaceAll(
                    '%',
                    '',
                  ),
                ) ??
                0) /
                100,
          ),
        ],
      ],
    );
  }

  // 系统平均负载可视化图表
  // loadAvg 为 1/5/15 分钟平均负载，以 CPU 核心数为基准计算负载比率
  // 比率 < 70% 绿色（轻松），70-100% 橙色（较忙），> 100% 红色（过载）
  Widget _buildLoadAvgChart(bool isCyber, int cpus, List<dynamic> loadAvg) {
    final labels = ['1分钟', '5分钟', '15分钟'];
    final values = loadAvg
        .map((e) => (e as num?)?.toDouble() ?? 0)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '系统负载',
              style: TextStyle(
                fontSize: isCyber ? 12 : 13,
                color: ref
                    .watch(themeProvider)
                    .themeColor
                    .descColor(),
              ),
            ),
            Text(
              '基准: $cpus核',
              style: TextStyle(
                fontSize: isCyber ? 11 : 11,
                color: ref.watch(themeProvider).themeColor.descColor(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ...List.generate(3, (i) {
          final ratio = cpus > 0 ? values[i] / cpus : 0.0;
          final percentDisplay = (ratio * 100).clamp(0, 999);
          // 颜色分级：绿色 <70%，橙色 70-100%，红色 >100%
          final Color color;
          if (ratio < 0.7) {
            color = isCyber ? CyberColors.neonGreen : const Color(0xFF34C759);
          } else if (ratio <= 1.0) {
            color = isCyber ? CyberColors.neonYellow : AppColors.warning;
          } else {
            color = isCyber ? CyberColors.neonRed : AppColors.danger;
          }

          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      labels[i],
                      style: TextStyle(
                        fontSize: isCyber ? 12 : 12,
                        color: ref
                            .watch(themeProvider)
                            .themeColor
                            .descColor(),
                      ),
                    ),
                    Text(
                      '${values[i].toStringAsFixed(2)}  ${percentDisplay.toStringAsFixed(0)}%',
                      style: TextStyle(
                        fontSize: isCyber ? 12 : 12,
                        color: ref.watch(themeProvider).themeColor.titleColor(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    // 进度条最大到 100%，过载时显示满格
                    value: ratio.clamp(0.0, 1.0),
                    backgroundColor: color.withValues(alpha: 0.15),
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                    minHeight: 6,
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // 表格行
  Widget _buildTableHeader(
    bool isCyber,
    List<String> cells, {
    required List<int> flex,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: List.generate(cells.length, (i) {
          return Expanded(
            flex: flex[i],
            child: Text(
              cells[i],
              style: TextStyle(
                fontSize: isCyber ? 11 : 12,
                color:
                    ref.watch(themeProvider).themeColor.descColor(),
                fontWeight: _globalFw,
              ),
              textAlign: i == 0 ? TextAlign.start : TextAlign.center,
              overflow: TextOverflow.ellipsis,
            ),
          );
        }),
      ),
    );
  }

  Widget _buildTableRow(
    bool isCyber,
    List<String> cells, {
    required List<int> flex,
    bool highlight = false,
  }) {
    final textColor =
        highlight
            ? ref.watch(themeProvider).primaryColor
            : ref.watch(themeProvider).themeColor.titleColor();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: List.generate(cells.length, (i) {
          return Expanded(
            flex: flex[i],
            child: Text(
              cells[i],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: isCyber ? 12 : 13,
                // 高亮行靠颜色区分，字重统一跟随全局设置
                fontWeight: _globalFw,
                color: textColor,
              ),
              textAlign: i == 0 ? TextAlign.start : TextAlign.center,
            ),
          );
        }),
      ),
    );
  }

  // 统计单元格（onTap 非空时可点击，标签右侧显示小箭头提示）
  Widget _buildStatCell(
    bool isCyber,
    String label,
    String value,
    Color color, {
    VoidCallback? onTap,
  }) {
    final Color descColor = ref.watch(themeProvider).themeColor.descColor();
    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: isCyber ? 12 : 13,
                color: descColor,
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 2),
              Icon(CupertinoIcons.chevron_right, size: 10, color: descColor),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: isCyber ? 18 : 17,
            fontWeight: _globalFw,
            color: isCyber ? color : AppleColors.textPrimary,
          ),
        ),
      ],
    );

    if (onTap == null) return content;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: content,
    );
  }

  // 进度条
  Widget _buildProgress(
    bool isCyber,
    String label,
    String value,
    double percent,
  ) {
    final color = ref.watch(themeProvider).primaryColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: isCyber ? 12 : 13,
                color:
                    ref.watch(themeProvider).themeColor.descColor(),
              ),
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: isCyber ? 12 : 13,
                color:
                    ref.watch(themeProvider).themeColor.titleColor(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: percent.clamp(0.0, 1.0),
            backgroundColor: color.withValues(alpha: 0.15),
            valueColor: AlwaysStoppedAnimation<Color>(color),
            minHeight: 6,
          ),
        ),
      ],
    );
  }

  // 信息行
  Widget _buildInfoRow(bool isCyber, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color:
                  ref.watch(themeProvider).themeColor.descColor(),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              color: ref.watch(themeProvider).themeColor.titleColor(),
            ),
          ),
        ],
      ),
    );
  }

  // 区块卡片
  Widget _buildSectionCard({
    required bool isCyber,
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    return _buildCard(
      isCyber: isCyber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: ref.watch(themeProvider).primaryColor,
              ),
              const SizedBox(width: 8),
              Text(
                title,
                style: TextStyle(
                  fontSize: isCyber ? 15 : 17,
                  fontWeight: _globalFw,
                  color:
                      ref.watch(themeProvider).themeColor.titleColor(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  // 基础卡片容器
  Widget _buildCard({required bool isCyber, required Widget child}) {
    // 统一毛玻璃封装：sigma<=0 时自动退化为纯色（无 BackdropFilter）
    return OptimizedFrostedGlass(
      sigma: SpUtil.getDouble(spCardBlurSigma, defValue: 4),
      // 与 GlassCard/GlassListItemCard 一致：全透明仅模糊，
      // 不叠加默认 15% 白膜
      tintColor: Colors.transparent,
      borderRadius: BorderRadius.circular(AppleColors.radiusCard),
      child: Container(
        width: double.infinity,
        clipBehavior: isCyber ? Clip.antiAlias : Clip.none,
        decoration: ShapeDecoration(
          color: Colors.transparent,
          shape: appCornerBorder(
            radius: AppleColors.radiusCard,
            side: BorderSide(color: CyberColors.cardStroke, width: 1),
          ),
        ),
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    );
  }

  String _formatBytes(double bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    int unitIndex = 0;
    double size = bytes;
    while (size >= 1024 && unitIndex < units.length - 1) {
      size /= 1024;
      unitIndex++;
    }
    return '${size.toStringAsFixed(1)} ${units[unitIndex]}';
  }

  String _formatTime(int ms) {
    if (ms <= 0) return '0ms';
    if (ms < 1000) return '${ms}ms';
    final seconds = ms ~/ 1000;
    if (seconds < 60) return '${seconds}s';
    final minutes = seconds ~/ 60;
    final remainSeconds = seconds % 60;
    if (minutes < 60) return '${minutes}m${remainSeconds}s';
    final hours = minutes ~/ 60;
    final remainMinutes = minutes % 60;
    return '${hours}h${remainMinutes}m';
  }

  String _formatUptime(int seconds) {
    if (seconds <= 0) return '-';
    final days = seconds ~/ 86400;
    final hours = (seconds % 86400) ~/ 3600;
    final mins = (seconds % 3600) ~/ 60;
    if (days > 0) return '$days天$hours小时';
    if (hours > 0) return '$hours小时$mins分';
    return '$mins分';
  }
}

/// 近 7 日趋势折线图（动画 + 弹簧跟手，与定稿 Demo 同款交互）
///
/// - 入场：曲线 900ms 从左到右生长 + 数据点依次弹入 + 网格/坐标淡入；
/// - 跟手：按下即定位（不从 0 飞入），横向拖动时指示线/浮层用弹簧追手；
/// - 浮层：与指示线同弹簧横移，右侧放不下时翻到左侧，0.92→1 缩放淡入；
/// - 图例可点击显隐对应曲线；点按同一日期关闭浮层（保留原交互）。
class _TrendChart extends StatefulWidget {
  final List<Map<String, dynamic>> data;
  final bool isCyber;
  final Color primaryColor;
  final Color descColor;

  const _TrendChart({
    required this.data,
    required this.isCyber,
    required this.primaryColor,
    required this.descColor,
  });

  @override
  State<_TrendChart> createState() => _TrendChartState();
}

/// 一维弹簧（半隐式欧拉积分）
class _Spring {
  double x = 0;
  double v = 0;

  void step(double target, double dt, double k, double c) {
    final double a = -k * (x - target) - c * v;
    v += a * dt;
    x += v * dt;
  }

  void snap(double value) {
    x = value;
    v = 0;
  }
}

class _TrendChartState extends State<_TrendChart>
    with SingleTickerProviderStateMixin {
  /// 图表高度（与浮层定位、其下坐标轴留白配合）
  static const double _height = 160;

  /// 与 _TrendChartPainter 布局保持一致：左侧 36px 给 y 轴刻度，右侧留 4px
  static const double _chartLeft = 36.0;
  static const double _chartRightPad = 4.0;
  static const double _tipWidth = 118;

  late final Ticker _ticker;

  /// 入场时钟（毫秒，从组件出现开始累加）
  double _clockMs = 0;
  double _lastTickMs = 0;
  double _lastWidth = 0;

  /// 选中态（_active = 浮层/指示线是否显示）
  bool _active = false;
  int _index = -1;
  double _targetX = 0;
  final _Spring _line = _Spring(); // 指示线跟手
  final _Spring _sel = _Spring(); // 选中量 0..1（指示线/强调点/浮层）
  final _Spring _tip = _Spring(); // 浮层横移（同弹簧）

  bool _wasActive = false;
  int _downIndex = -1;
  int _prevIndex = -1; // 点击前已选中的列（判断「点同一日期才关闭」）
  PointerDeviceKind? _downKind; // 最近一次按下指针类型（鼠标由 hover/exit 管，不做点按切换）

  /// 图例显隐（0..1，过渡用）
  final Map<String, double> _vis = {'total': 1, 'ok': 1, 'bad': 1};
  final Map<String, double> _visTarget = {'total': 1, 'ok': 1, 'bad': 1};

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _startTicker();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _startTicker() {
    if (!_ticker.isActive) {
      _lastTickMs = 0;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final double nowMs = elapsed.inMicroseconds / 1000.0;
    double dtMs = nowMs - _lastTickMs;
    _lastTickMs = nowMs;
    if (dtMs <= 0) return;
    if (dtMs > 34) dtMs = 34;
    final double dt = dtMs / 1000.0;
    _clockMs += dtMs;

    // 弹簧推进
    if (_active) _line.step(_targetX, dt, 520, 32);
    _sel.step(_active ? 1 : 0, dt, 430, 26);
    if (!_active && _sel.x.abs() < 0.002) {
      _sel.x = 0;
      _sel.v = 0;
    }
    if (_active && (_sel.x - 1).abs() < 0.002) {
      _sel.x = 1;
      _sel.v = 0;
    }

    // 浮层横移（右侧优先，放不下翻到左侧）
    double tipTarget = _tip.x;
    if (_active && _lastWidth > 0) {
      tipTarget = _line.x + 12;
      if (tipTarget + _tipWidth > _lastWidth - _chartRightPad) {
        tipTarget = _line.x - 12 - _tipWidth;
      }
      tipTarget = tipTarget.clamp(0.0, math.max(0.0, _lastWidth - _tipWidth));
      if (_sel.x < 0.05) _tip.snap(tipTarget);
      _tip.step(tipTarget, dt, 520, 36);
    }

    // 图例显隐过渡
    bool visMoving = false;
    for (final String k in _vis.keys) {
      final double t = _visTarget[k] ?? 1;
      final double cur = _vis[k] ?? 1;
      if ((cur - t).abs() > 0.001) {
        _vis[k] = _moveToward(cur, t, 6.0 * dt);
        visMoving = true;
      }
    }

    if (mounted) setState(() {});

    // 全部收敛后停表省电；交互/重播时再启动
    final bool lineOk =
        !_active || ((_line.x - _targetX).abs() < 0.05 && _line.v.abs() < 0.8);
    final bool selOk =
        (_sel.x - (_active ? 1.0 : 0.0)).abs() < 0.002 && _sel.v.abs() < 0.01;
    final bool tipOk =
        !_active || ((_tip.x - tipTarget).abs() < 0.05 && _tip.v.abs() < 0.8);
    if (_clockMs >= 1200 && lineOk && selOk && tipOk && !visMoving) {
      _ticker.stop();
    }
  }

  int _indexAt(double dx, double width) {
    final int count = widget.data.length;
    final double chartWidth = width - _chartRightPad - _chartLeft;
    if (count <= 1 || chartWidth <= 0) return 0;
    final double stepX = chartWidth / (count - 1);
    return ((dx - _chartLeft) / stepX).round().clamp(0, count - 1);
  }

  /// 激活跟手：按下即定位（首次出现直接 snap，不从 0 飞入）
  void _activate(double dx, double width) {
    if (widget.data.isEmpty || width <= 0) return;
    final double tx =
        dx.clamp(_chartLeft, math.max(_chartLeft, width - _chartRightPad)).toDouble();
    final int idx = _indexAt(tx, width);
    final bool first = !_active || _sel.x < 0.05;
    _targetX = tx;
    _index = idx;
    _active = true;
    if (first) {
      _line.snap(tx);
      double tipTarget = tx + 12;
      if (tipTarget + _tipWidth > width - _chartRightPad) {
        tipTarget = tx - 12 - _tipWidth;
      }
      _tip.snap(tipTarget.clamp(0.0, math.max(0.0, width - _tipWidth)));
    }
    _startTicker();
  }

  void _onTapDown(TapDownDetails details, double width) {
    _downKind = details.kind;
    if (widget.data.isEmpty) return;
    // 鼠标：显示/隐藏由 MouseRegion hover/exit 负责，点击不参与开关切换
    if (details.kind == PointerDeviceKind.mouse) return;
    setState(() {
      _wasActive = _active;
      _prevIndex = _index;
      _activate(details.localPosition.dx, width);
      _downIndex = _index;
    });
  }

  /// 点按：已选中同一日期时再次点按才关闭；
  /// 点按其他日期在 tapDown 已直接切换显示目标日期卡片（修复原先需两步的问题）
  void _onTapUp() {
    if (_downKind == PointerDeviceKind.mouse) return;
    if (_wasActive && _active && _downIndex == _prevIndex && _downIndex == _index) {
      _dismiss();
    }
  }

  /// 拖动：只跟随，不做开关切换（保留原滑动交互）
  void _onDrag(double dx, double width) {
    if (widget.data.isEmpty) return;
    setState(() => _activate(dx, width));
  }

  /// 鼠标进入/移动：跟手显示日期卡片（对齐网页版 hover tooltip）
  void _onHover(double dx, double width) {
    if (widget.data.isEmpty) return;
    setState(() => _activate(dx, width));
  }

  /// 隐藏日期卡片：指针离开触发区域 / 点击触发区域外部时立即触发
  void _dismiss() {
    if (!_active) return;
    setState(() => _active = false);
    _startTicker();
  }

  void _toggleSeries(String key) {
    final double cur = _visTarget[key] ?? 1;
    _visTarget[key] = cur > 0.5 ? 0 : 1;
    setState(() {});
    _startTicker();
  }

  @override
  Widget build(BuildContext context) {
    final Color successColor =
        widget.isCyber ? CyberColors.neonGreen : AppColors.success;
    final Color failColor =
        widget.isCyber ? CyberColors.neonRed : AppColors.danger;
    final Color cardColor = widget.isCyber ? CyberColors.cardBg : Colors.white;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLegend(successColor, failColor),
        const SizedBox(height: 2),
        SizedBox(
          height: _height,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final double width = constraints.maxWidth;
              _lastWidth = width;
              final double selE = _sel.x.clamp(0.0, 1.0).toDouble();
              final int tipIndex =
                  (selE > 0.01 && _index >= 0 && _index < widget.data.length)
                      ? _index
                      : -1;
              final bool tipOnRight = _tip.x >= _line.x;
              // 触摸：点按/拖动；鼠标：hover 跟手显示、移出即隐藏；点击触发区外也隐藏
              return TapRegion(
                enabled: _active,
                onTapOutside: (_) => _dismiss(),
                child: MouseRegion(
                  onEnter: (e) => _onHover(e.localPosition.dx, width),
                  onHover: (e) => _onHover(e.localPosition.dx, width),
                  onExit: (_) => _dismiss(),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) => _onTapDown(details, width),
                    onTapUp: (_) => _onTapUp(),
                    onHorizontalDragStart: (details) =>
                        _onDrag(details.localPosition.dx, width),
                    onHorizontalDragUpdate: (details) =>
                        _onDrag(details.localPosition.dx, width),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _TrendChartPainter(
                          data: widget.data,
                          isCyber: widget.isCyber,
                          primaryColor: widget.primaryColor,
                          descColor: widget.descColor,
                          clockMs: _clockMs,
                          sel: _sel.x,
                          lineX: _line.x,
                          selectedIndex: _index,
                          visTotal: _vis['total'] ?? 1,
                          visOk: _vis['ok'] ?? 1,
                          visBad: _vis['bad'] ?? 1,
                        ),
                      ),
                    ),
                    if (tipIndex >= 0)
                      Positioned(
                        left: _tip.x,
                        top: 4,
                        child: IgnorePointer(
                          child: Opacity(
                            opacity: selE,
                            child: Transform.scale(
                              scale: 0.92 + 0.08 * selE,
                              alignment:
                                  tipOnRight
                                      ? Alignment.centerLeft
                                      : Alignment.centerRight,
                              child: _buildTooltip(
                                tipIndex,
                                successColor,
                                failColor,
                                cardColor,
                              ),
                            ),
                          ),
                        ),
                      ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// 图例（可点击显隐对应曲线；总执行实线、成功/失败虚线区分层次）
  Widget _buildLegend(Color successColor, Color failColor) {
    Widget item(String key, String label, Color color, {bool dashed = false}) {
      final bool on = (_visTarget[key] ?? 1) > 0.5;
      Widget seg() => Container(
        width: 4,
        height: 3,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(1.5),
        ),
      );
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _toggleSeries(key),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          opacity: on ? 1 : 0.35,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dashed)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [seg(), const SizedBox(width: 1.5), seg()],
                  )
                else
                  Container(
                    width: 10,
                    height: 3,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(fontSize: 11, color: widget.descColor),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        item('total', '总执行', widget.primaryColor),
        const SizedBox(width: 2),
        item('ok', '成功', successColor, dashed: true),
        const SizedBox(width: 2),
        item('bad', '失败', failColor, dashed: true),
      ],
    );
  }

  /// 浮层明细：日期 + 总执行/成功/失败（与网页版一致）
  Widget _buildTooltip(
    int index,
    Color successColor,
    Color failColor,
    Color cardColor,
  ) {
    final Map<String, dynamic> row = widget.data[index];
    return Container(
      width: _tipWidth,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color:
              widget.isCyber
                  ? widget.primaryColor.withValues(alpha: 0.45)
                  : const Color(0x1F000000),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: widget.isCyber ? 0.5 : 0.12,
            ),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            row['date']?.toString() ?? '',
            style: TextStyle(fontSize: 11, color: widget.descColor),
          ),
          const SizedBox(height: 2),
          _tooltipRow('总执行', row['total'], widget.primaryColor),
          _tooltipRow('成功', row['success'], successColor),
          _tooltipRow('失败', row['fail'], failColor),
        ],
      ),
    );
  }

  Widget _tooltipRow(String label, dynamic value, Color color) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 11, color: widget.descColor),
            ),
          ),
          Text(
            '${value ?? 0}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: widget.isCyber ? Colors.white : AppleColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// 近 7 日趋势折线图（纯 CustomPaint 绘制，避免引入 fl_chart 依赖）
///
/// 动画参数由 [_TrendChartState] 逐帧传入（入场时钟 / 选中弹簧量 / 指示线位置 / 图例显隐）。
class _TrendChartPainter extends CustomPainter {
  final List<Map<String, dynamic>> data;
  final bool isCyber;
  final Color primaryColor;
  final Color descColor;
  final double clockMs;
  final double sel;
  final double lineX;
  final int selectedIndex;
  final double visTotal;
  final double visOk;
  final double visBad;

  _TrendChartPainter({
    required this.data,
    required this.isCyber,
    required this.primaryColor,
    required this.descColor,
    required this.clockMs,
    required this.sel,
    required this.lineX,
    required this.selectedIndex,
    required this.visTotal,
    required this.visOk,
    required this.visBad,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;

    final Color color = primaryColor;
    final Color successColor = isCyber ? CyberColors.neonGreen : AppColors.success;
    final Color failColor = isCyber ? CyberColors.neonRed : AppColors.danger;
    final Color cardColor = isCyber ? CyberColors.cardBg : Colors.white;

    final List<double> values = [];
    final List<double> success = [];
    final List<double> fail = [];
    final List<String> labels = [];
    for (final Map<String, dynamic> row in data) {
      values.add((row['total'] as num?)?.toDouble() ?? 0);
      success.add((row['success'] as num?)?.toDouble() ?? 0);
      fail.add((row['fail'] as num?)?.toDouble() ?? 0);
      labels.add(row['date']?.toString() ?? '');
    }
    final int n = values.length;
    if (n == 0) return;

    final double maxV = values.reduce(math.max);
    final double yMax = maxV == 0 ? 1.0 : maxV * 1.1;

    // 布局：左侧 36px 给 y 轴刻度文字，底部 22px 给 x 轴日期
    const double chartLeft = 36.0;
    const double chartTop = 8.0;
    final double chartRight = size.width - 4.0;
    final double chartBottom = size.height - 22.0;
    final double chartWidth = chartRight - chartLeft;
    final double chartHeight = chartBottom - chartTop;

    double yOf(double v) => chartTop + chartHeight * (1 - v / yMax);
    double xOf(int i) =>
        n > 1 ? chartLeft + chartWidth / (n - 1) * i : chartLeft + chartWidth / 2;

    final double revealRaw = (clockMs / 900).clamp(0.0, 1.0).toDouble();
    final double reveal = _easeOutCubic(revealRaw);

    // 网格线 + y 轴刻度（淡入）
    final Paint gridPaint =
        Paint()
          ..color = descColor.withValues(alpha: 0.15 * reveal)
          ..strokeWidth = 1
          ..style = PaintingStyle.stroke;
    final TextStyle textStyle = TextStyle(
      fontSize: isCyber ? 9 : 10,
      color: descColor.withValues(alpha: reveal),
    );
    const int gridLines = 4;
    for (int i = 0; i <= gridLines; i++) {
      final double y = chartTop + chartHeight * i / gridLines;
      canvas.drawLine(Offset(chartLeft, y), Offset(chartRight, y), gridPaint);
      if (reveal > 0.01) {
        final double v = yMax * (1 - i / gridLines);
        final TextPainter tp = TextPainter(
          text: TextSpan(
            text:
                v >= 1000
                    ? '${(v / 1000).toStringAsFixed(1)}k'
                    : v.toInt().toString(),
            style: textStyle,
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: 30);
        tp.paint(canvas, Offset(chartLeft - tp.width - 4, y - tp.height / 2));
      }
    }

    final List<Offset> totalPts = [
      for (int i = 0; i < n; i++) Offset(xOf(i), yOf(values[i])),
    ];
    final List<Offset> okPts = [
      for (int i = 0; i < n; i++) Offset(xOf(i), yOf(success[i])),
    ];
    final List<Offset> badPts = [
      for (int i = 0; i < n; i++) Offset(xOf(i), yOf(fail[i])),
    ];

    final double seqAlpha = _smoothstep(0.35, 0.85, revealRaw);

    // 曲线生长裁剪（总执行 + 成功/失败 一起从左到右生长）
    canvas.save();
    final double clipW =
        reveal >= 1 ? size.width + 24 : chartLeft + chartWidth * reveal + 24;
    canvas.clipRect(Rect.fromLTRB(0, 0, clipW, size.height));

    void drawDashed(List<Offset> pts, Color c, double vis) {
      final double a = seqAlpha * vis;
      if (a <= 0.01) return;
      final Path dashed = _dashPath(_buildSmoothPath(pts), dash: 4, gap: 4);
      canvas.drawPath(
        dashed,
        Paint()
          ..color = c.withValues(alpha: a)
          ..strokeWidth = 1.6
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    }

    drawDashed(okPts, successColor, visOk);
    drawDashed(badPts, failColor, visBad);

    if (visTotal > 0.01) {
      final Path line =
          n == 1
              ? (Path()..moveTo(totalPts[0].dx, totalPts[0].dy))
              : _buildSmoothPath(totalPts);
      if (n > 1) {
        final Path area =
            Path.from(line)
              ..lineTo(totalPts[n - 1].dx, chartBottom)
              ..lineTo(totalPts[0].dx, chartBottom)
              ..close();
        final Paint fillPaint =
            Paint()
              ..shader =
                  LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      color.withValues(alpha: 0.34 * visTotal),
                      color.withValues(alpha: 0.0),
                    ],
                  ).createShader(
                    Rect.fromLTWH(chartLeft, chartTop, chartWidth, chartHeight),
                  );
        canvas.drawPath(area, fillPaint);
      }
      canvas.drawPath(
        line,
        Paint()
          ..color = color.withValues(alpha: visTotal)
          ..strokeWidth = 2.4
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.restore();

    // 数据点：依次弹入（easeOutBack）
    for (int i = 0; i < n; i++) {
      final double t =
          ((clockMs - 260 - i * 42) / 420).clamp(0.0, 1.0).toDouble();
      if (t <= 0) continue;
      final double sc = _easeOutBack(t);
      final Offset p = totalPts[i];
      if (visTotal > 0.01) {
        canvas.drawCircle(
          p,
          3.4 * sc,
          Paint()..color = color.withValues(alpha: visTotal),
        );
        canvas.drawCircle(p, 1.9 * sc, Paint()..color = cardColor);
      }
    }

    // 选中：指示线 + 顶端小圆点 + 当前日期三数据点强调（弹簧驱动）
    final double selE = sel.clamp(0.0, 1.0).toDouble();
    if (selE > 0.01 && selectedIndex >= 0 && selectedIndex < n) {
      final double x = lineX;
      final double midY = (chartTop + chartBottom) / 2;
      final double half = chartHeight / 2;
      final double grow = _easeOutCubic(selE);
      final double y0 = midY - half * grow;
      final double y1 = midY + half * grow;
      final Paint linePaint =
          Paint()
            ..shader =
                LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    color.withValues(alpha: 0.0),
                    color.withValues(alpha: 0.55 * selE),
                    color.withValues(alpha: 0.55 * selE),
                    color.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.18, 0.86, 1.0],
                ).createShader(Rect.fromLTRB(x, y0, x + 1.2, y1))
            ..strokeWidth = 1.2;
      canvas.drawLine(Offset(x + 0.5, y0), Offset(x + 0.5, y1), linePaint);
      canvas.drawCircle(
        Offset(x + 0.5, chartTop - 2),
        2.6 * selE,
        Paint()..color = color.withValues(alpha: selE),
      );

      final double pop = _easeOutCubic(selE);
      void emph(Offset pt, Color c, double vis) {
        if (vis <= 0.01) return;
        final double r = 4.2 + 2.4 * pop;
        canvas.drawCircle(
          pt,
          r + 1.5,
          Paint()
            ..color = c.withValues(alpha: 0.38 * selE * vis)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 * pop),
        );
        canvas.drawCircle(pt, r, Paint()..color = c.withValues(alpha: vis));
        canvas.drawCircle(
          pt,
          2.0 + 1.4 * pop,
          Paint()..color = cardColor,
        );
      }

      emph(totalPts[selectedIndex], color, visTotal);
      emph(okPts[selectedIndex], successColor, visOk);
      emph(badPts[selectedIndex], failColor, visBad);
    }

    // x 轴日期（淡入）
    if (reveal > 0.01) {
      final TextStyle dateStyle = TextStyle(
        fontSize: isCyber ? 9 : 10,
        color: descColor.withValues(alpha: reveal),
      );
      final int showEvery = n > 8 ? (n / 6).ceil() : 1;
      for (int i = 0; i < n; i++) {
        if (i % showEvery != 0 && i != n - 1) continue;
        final double x = xOf(i);
        final TextPainter tp = TextPainter(
          text: TextSpan(text: labels[i], style: dateStyle),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: 40);
        tp.paint(canvas, Offset(x - tp.width / 2, chartBottom + 6));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrendChartPainter old) => true;
}

double _easeOutCubic(double t) => 1 - math.pow(1 - t, 3).toDouble();

double _easeOutBack(double t) {
  const double c1 = 1.70158;
  const double c3 = c1 + 1;
  return 1 + c3 * math.pow(t - 1, 3) + c1 * math.pow(t - 1, 2);
}

double _smoothstep(double a, double b, double x) {
  final double t = ((x - a) / (b - a)).clamp(0.0, 1.0).toDouble();
  return t * t * (3 - 2 * t);
}

double _moveToward(double cur, double target, double maxDelta) {
  if ((target - cur).abs() <= maxDelta) return target;
  return cur + (target > cur ? maxDelta : -maxDelta);
}

/// 单调三次平滑曲线（Fritsch–Carlson，避免过冲），与网页版 Area 图风格一致
Path _buildSmoothPath(List<Offset> pts) {
  final Path p = Path();
  final int n = pts.length;
  if (n == 0) return p;
  p.moveTo(pts[0].dx, pts[0].dy);
  if (n == 1) return p;
  if (n == 2) {
    p.lineTo(pts[1].dx, pts[1].dy);
    return p;
  }
  final List<double> dx = [];
  final List<double> m = [];
  for (int i = 0; i < n - 1; i++) {
    dx.add(pts[i + 1].dx - pts[i].dx);
    final double dy = pts[i + 1].dy - pts[i].dy;
    m.add(dx[i] == 0 ? 0 : dy / dx[i]);
  }
  final List<double> t = [m[0]];
  for (int i = 1; i < n - 1; i++) {
    if (m[i - 1] * m[i] <= 0) {
      t.add(0);
    } else {
      final double w1 = 2 * dx[i] + dx[i - 1];
      final double w2 = dx[i] + 2 * dx[i - 1];
      t.add((w1 + w2) / (w1 / m[i - 1] + w2 / m[i]));
    }
  }
  t.add(m[n - 2]);
  for (int i = 0; i < n - 1; i++) {
    final double h = dx[i] / 3;
    p.cubicTo(
      pts[i].dx + h,
      pts[i].dy + t[i] * h,
      pts[i + 1].dx - h,
      pts[i + 1].dy - t[i + 1] * h,
      pts[i + 1].dx,
      pts[i + 1].dy,
    );
  }
  return p;
}

/// 把路径转为虚线路径（Flutter 无内建 dash）
Path _dashPath(Path source, {double dash = 4, double gap = 4}) {
  final Path dest = Path();
  for (final PathMetric metric in source.computeMetrics()) {
    double dist = 0;
    while (dist < metric.length) {
      final double end = math.min(dist + dash, metric.length);
      dest.addPath(metric.extractPath(dist, end), Offset.zero);
      dist = end + gap;
    }
  }
  return dest;
}
