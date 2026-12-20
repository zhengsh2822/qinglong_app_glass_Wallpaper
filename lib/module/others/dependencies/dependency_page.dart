import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:qinglong_app/base/app_colors.dart';
import 'package:qinglong_app/base/base_state_widget.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/confirm_dialog.dart';
import 'package:qinglong_app/base/ui/card_transition_source.dart';
import 'package:qinglong_app/base/ui/glass_segmented_tab.dart';
import 'package:qinglong_app/base/ui/animated_edit_mode_overlay.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_background.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_slidable.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_slide_action.dart';
import 'package:qinglong_app/base/ui/glass_card.dart';
import 'package:qinglong_app/base/ui/add_select_all_button.dart';
import 'package:qinglong_app/base/ui/content_entrance.dart';
import 'package:qinglong_app/base/ui/pauseable_timer_mixin.dart';
import 'package:qinglong_app/base/ui/slidable_close_notifier.dart';
import 'package:qinglong_app/base/ui/spring_depth_page_track.dart';
import 'package:qinglong_app/base/ui/enable_widget.dart';
import 'package:qinglong_app/base/ui/running_widget.dart';
import 'package:qinglong_app/base/ui/search_cell.dart';
import 'package:qinglong_app/module/others/dependencies/add_dependency_page.dart';
import 'package:qinglong_app/module/others/dependencies/dependency_bean.dart';
import 'package:qinglong_app/module/others/dependencies/dependency_viewmodel.dart';
import 'package:qinglong_app/module/task/intime_log/intime_dep_log_page.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'package:qinglong_app/utils/utils.dart';
import 'package:qinglong_app/base/ui/wallpaper_page_route.dart';

class DependencyPage extends ConsumerStatefulWidget {
  const DependencyPage({super.key});

  @override
  DependcyPageState createState() => DependcyPageState();
}

class DependcyPageState extends ConsumerState<DependencyPage>
    with TickerProviderStateMixin, PauseableTimerMixin<DependencyPage> {
  static List<DepedencyEnum> types = [
    DepedencyEnum.nodeJs,
    DepedencyEnum.python3,
    DepedencyEnum.linux,
  ];
  ScrollController? controller;

  bool buttonshow = false;
  bool editMode = false;
  Set<String> checkedIds = <String>{};
  TabController? _tabController;
  TextEditingController searchText = TextEditingController();
  Timer? _searchDebounce;

  /// 页面持有的依赖视图模型（dispose 时解除页面级 context 并停止轮询）
  DependencyViewModel? _depModel;

  // ==== 青龙 2.25+：依赖状态异步检查任务（POST /dependencies/refresh） ====
  bool _depRefreshing = false;
  String? _depRefreshingType;
  String? _activeRefreshJobId;

  bool _is25() => SingleAccountPageState.isPanel25(context);

  Map<String, dynamic>? _parseRefreshJob(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  /// 进入页面时恢复进行中的检查任务（刷新了页面/重进也能看到进度）
  Future<void> _recoverDependencyRefresh() async {
    if (!_is25()) return;
    final res = await SingleAccountPageState.ofApi(
      context,
    ).dependenciesRefreshActive();
    if (!mounted || !res.success) return;
    final job = _parseRefreshJob(res.bean);
    if (job != null && job['state'] == 'running') {
      _attachRefreshJob(job['id']?.toString(), job['type']?.toString());
    }
  }

  /// 点击「重新检查依赖」：启动异步刷新任务（nodejs/python3）
  Future<void> _startDependencyRefresh() async {
    if (!_is25() || _depRefreshing) return;
    final String type = types[_tabController!.index].name.toLowerCase();
    if (type == 'linux') {
      "Linux 依赖不支持检查状态".toast();
      return;
    }
    setState(() {
      _depRefreshing = true;
      _depRefreshingType = type;
    });
    final api = SingleAccountPageState.ofApi(context);
    final res = await api.dependenciesRefresh(type);
    if (!mounted) return;
    if (res.success) {
      final job = _parseRefreshJob(res.bean);
      if (job != null) {
        _attachRefreshJob(
          job['id']?.toString(),
          job['type']?.toString() ?? type,
        );
        return;
      }
    }
    // 已有任务在跑（409）/ 启动失败：查当前活动任务，存在则接上进度
    final active = await api.dependenciesRefreshActive();
    if (!mounted) return;
    final job = active.success ? _parseRefreshJob(active.bean) : null;
    if (job != null && job['state'] == 'running') {
      _attachRefreshJob(
        job['id']?.toString(),
        job['type']?.toString() ?? type,
      );
      return;
    }
    setState(() {
      _depRefreshing = false;
      _depRefreshingType = null;
      _activeRefreshJobId = null;
    });
    if (!res.success) {
      (res.message ?? '启动依赖检查失败').toast();
    }
  }

  void _attachRefreshJob(String? id, String? type) {
    if (!mounted) return;
    if (id == null || id.isEmpty) {
      setState(() {
        _depRefreshing = false;
        _depRefreshingType = null;
        _activeRefreshJobId = null;
      });
      return;
    }
    setState(() {
      _depRefreshing = true;
      _depRefreshingType = type;
      _activeRefreshJobId = id;
    });
    // 可暂停轮询：后台自动暂停，回前台恢复（金标联盟公平调度）
    startPauseableTimer(const Duration(seconds: 2), _pollRefreshJob);
  }

  Future<void> _pollRefreshJob() async {
    final String? id = _activeRefreshJobId;
    if (id == null || !mounted) {
      stopPauseableTimer();
      return;
    }
    final res = await SingleAccountPageState.ofApi(
      context,
    ).dependenciesRefreshJob(id);
    if (!mounted) return;
    if (!res.success) {
      // 404：任务已过期/服务端重启丢失，按中断收尾
      if (res.code == 404) {
        stopPauseableTimer();
        setState(() {
          _depRefreshing = false;
          _depRefreshingType = null;
          _activeRefreshJobId = null;
        });
        await _reloadAllDeps();
      }
      return;
    }
    final job = _parseRefreshJob(res.bean);
    final String state = job?['state']?.toString() ?? '';
    if (state == 'running') return;
    stopPauseableTimer();
    final String typeLabel =
        _depRefreshingType == 'nodejs'
            ? 'Node'
            : (_depRefreshingType == 'python3' ? 'Python' : '');
    setState(() {
      _depRefreshing = false;
      _depRefreshingType = null;
      _activeRefreshJobId = null;
    });
    if (state == 'completed') {
      "${typeLabel.isEmpty ? '' : '$typeLabel '}依赖检查完成".toast();
      await _reloadAllDeps();
    } else {
      "依赖检查失败".toast();
    }
  }

  Future<void> _reloadAllDeps() async {
    final model = _depModel;
    if (model == null || !mounted) return;
    await Future.wait([
      model.loadData(context, types[0].name.toLowerCase()),
      model.loadData(context, types[1].name.toLowerCase()),
      model.loadData(context, types[2].name.toLowerCase()),
    ]);
  }

  @override
  void initState() {
    super.initState();

    _tabController = TabController(length: types.length, vsync: this);
    _tabController!.addListener(_onInnerTabChanged);
    searchText.addListener(() {
      _searchDebounce?.cancel();
      _searchDebounce = Timer(const Duration(milliseconds: 300), () {
        setState(() {});
      });
    });
    SlidableCloseNotifier.listenable.addListener(_onSlidableClose);
  }

  int _lastInnerTabIndex = 0;

  /// 顶部分段滑块的连续位置（滑块弹簧是唯一物理源，页面景深轨道跟随）
  final ValueNotifier<double> _tabTravel = ValueNotifier<double>(0);

  void _onInnerTabChanged() {
    // 轨道切换需要立即拿到新目标页（景深豁免/层级/TickerMode），index 一变就 setState；
    // Slidable 关闭走 SlidableCloseNotifier 信号（原 TabBarView 动画中断问题已不存在，
    // 不再用 _slidableResetKey 重建子树的方式，页面滚动位置得以保留）
    if (_tabController!.index != _lastInnerTabIndex) {
      _lastInnerTabIndex = _tabController!.index;
      SlidableCloseNotifier.notify();
      setState(() {});
    }
  }

  void _onSlidableClose() {
    setState(() {});
  }

  void scrollToTop() {
    controller?.animateTo(
      0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.linear,
    );
  }

  @override
  Widget build(BuildContext context) {
    final _ = ref.watch(themeProvider);
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    controller ??= ScrollController();
    Widget scaffold = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanDown: (_) {
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: Visibility(
          visible: buttonshow,
          child: FloatingActionButton(
            mini: true,
            onPressed: () {
              scrollToTop();
            },
            elevation: 2,
            child: const Icon(CupertinoIcons.up_arrow),
          ),
        ),
        appBar: QlAppBar(
          canBack: true,
          backCall: () {
            Navigator.of(context).pop();
          },
          title:
              (editMode && checkedIds.isNotEmpty)
                  ? "当前选中 ${checkedIds.length} 个依赖"
                  : "依赖管理",
          canClick2Vip: !editMode,
          actions: [
            // 青龙 2.25+：重新检查依赖（异步刷新已安装依赖状态，Linux 不支持）
            if (!editMode &&
                _is25() &&
                types[_tabController!.index] != DepedencyEnum.linux)
              CupertinoButton(
                color: Colors.transparent,
                padding: EdgeInsets.zero,
                onPressed: _depRefreshing ? null : _startDependencyRefresh,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Center(
                    child:
                        _depRefreshing
                            ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CupertinoActivityIndicator(),
                            )
                            : Icon(
                              CupertinoIcons.arrow_2_circlepath,
                              size: 20,
                              color:
                                  Theme.of(
                                    context,
                                  ).appBarTheme.iconTheme?.color,
                            ),
                  ),
                ),
              ),
            CupertinoButton(
              color: Colors.transparent,
              padding: EdgeInsets.zero,
              onPressed: () {
                checkedIds.clear();
                WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
                  if (editMode) {
                    showOverlay(context);
                  } else {
                    removeOverlay();
                  }
                });
                editMode = !editMode;
                searchText.text = "";
                setState(() {});
              },
              child: Padding(
                padding: const EdgeInsets.only(right: 15, left: 15),
                child: Center(
                  child: Text(
                    editMode ? "完成" : "编辑",
                    style: TextStyle(
                      fontSize: 16,
                      color: Theme.of(context).appBarTheme.iconTheme?.color,
                    ),
                  ),
                ),
              ),
            ),
            AddSelectAllNavButton(
              editMode: editMode,
              allChecked:
                  checkedIds.length ==
                  ref
                      .read(
                        SingleAccountPageState.ofDependencyProvider(context)(
                          getProviderName(context),
                        ).notifier,
                      )
                      .getListByType(_tabController!.index)
                      .length,
              color:
                  Theme.of(context).appBarTheme.iconTheme?.color ??
                  Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 15),
              onPressed: () {
                if (editMode) {
                  if (checkedIds.length ==
                      ref
                          .read(
                            SingleAccountPageState.ofDependencyProvider(
                              context,
                            )(getProviderName(context)).notifier,
                          )
                          .getListByType(_tabController!.index)
                          .length) {
                    //全不选
                    checkedIds.clear();
                    setState(() {});
                  } else {
                    //全选
                    checkedIds.clear();
                    checkedIds.addAll(
                      ref
                          .read(
                            SingleAccountPageState.ofDependencyProvider(
                              context,
                            )(getProviderName(context)).notifier,
                          )
                          .getListByType(_tabController!.index)
                          .map((e) => e.mustId ?? "")
                          .toList(),
                    );
                    setState(() {});
                  }
                  return;
                }
                Navigator.of(context)
                    .push(
                      WallpaperPageRoute(
                        builder: (context) => const AddDependencyPage(),
                      ),
                    )
                    .then((value) async {
                      if (!context.mounted) return;
                      if (value == null || value is! Map<String, dynamic>) {
                        return;
                      }
                      final model = ref.read(
                        SingleAccountPageState.ofDependencyProvider(context)(
                          getProviderName(context),
                        ).notifier,
                      );
                      // 乐观插入：新依赖卡片（安装中）立即出现，不等网络刷新
                      // （多选新增返回空 Map，直接走下面的并行刷新）
                      if (value.isNotEmpty) {
                        model.insertOptimistic(value);
                      }
                      // 并行刷新三类列表校准真实状态，并联动安装状态轮询；
                      // 不自动跳转依赖日志页——日志想看就点卡片或滑「日志」
                      await Future.wait([
                        model.loadData(context, types[0].apiType),
                        model.loadData(context, types[1].apiType),
                        model.loadData(context, types[2].apiType),
                      ]);
                    });
              },
            ),
          ],
        ),
        body: BaseStateWidget<DependencyViewModel>(
          onReady: (model) {
            // 注入页面级 context：安装状态轮询不依赖卡片 context，
            // 避免单卡片重装后跳日志页导致卡片 context 失效、轮询永久停止
            _depModel = model;
            model.attachPageContext(context);
            model.loadData(context, types[0].apiType);
            model.loadData(context, types[1].apiType);
            model.loadData(context, types[2].apiType);
            // 2.25+：恢复可能仍在进行的依赖检查任务进度
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _recoverDependencyRefresh();
            });
          },
          lazyLoad: true,
          model: SingleAccountPageState.ofDependencyProvider(context)(
            getProviderName(context),
          ),
          builder: (context1, model, child) {
            // LOADING→CONTENT 切换时内容柔和进场（首次挂载播放一次）。
            // 纯淡入：同订阅管理，毛玻璃列表整体位移会导致 BackdropFilter
            // 逐帧重采样（生硬掉帧），位置不动只做透明度过渡。
            return ContentEntrance(
              offsetY: 0,
              child: NotificationListener<ScrollNotification>(
                onNotification: (detail) {
                  if (detail is ScrollUpdateNotification && detail.depth == 2) {
                    double y = detail.metrics.pixels;
                    if (y > MediaQuery.of(context).size.height / 2) {
                      if (buttonshow != true) {
                        setState(() {
                          buttonshow = true;
                        });
                      }
                    } else {
                      if (buttonshow != false) {
                        setState(() {
                          buttonshow = false;
                        });
                      }
                    }
                  }
                  return true;
                },
                child: NestedScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  controller: controller,
                  headerSliverBuilder: (
                    BuildContext context,
                    bool innerBoxIsScrolled,
                  ) {
                    return [
                      _buildAppBar(context, ref, model),
                      SliverOverlapAbsorber(
                        handle: NestedScrollView.sliverOverlapAbsorberHandleFor(
                          context,
                        ),
                        sliver: SliverPersistentHeader(
                          pinned: true,
                          floating: false,
                          delegate: GlassSegmentedTabDelegate(
                            tabs: [
                              DependcyPageState.types[0].label,
                              DependcyPageState.types[1].label,
                              DependcyPageState.types[2].label,
                            ],
                            tabController: _tabController!,
                            editMode: editMode,
                            travelListenable: _tabTravel,
                          ),
                        ),
                      ),
                    ];
                  },
                  body: SlidableAutoCloseBehavior(
                    // 弹簧景深轨道（S1 纯盖上）：页面跟随顶部滑块弹簧；
                    // Slidable 关闭走 SlidableCloseNotifier，不再用 key 重建子树
                    child: RefreshIndicator(
                      color: Theme.of(context).primaryColor,
                      notificationPredicate: (_) => true,
                      onRefresh: () async {
                        return model.loadData(
                          context,
                          types[_tabController!.index].apiType,
                        );
                      },
                      child: SpringDepthPageTrack(
                        position: _tabTravel,
                        current: _tabController!.index,
                        children:
                            types.map((e) {
                              List<DependencyBean> list;
                              if (e.index == 0) {
                                list = model.nodeJsList;
                              } else if (e.index == 1) {
                                list = model.python3List;
                              } else {
                                list = model.linuxList;
                              }

                              return DepListView(
                                list: list,
                                type: e,
                                searchText: searchText.text,
                                editMode: editMode,
                                checked: checkedIds,
                                changed: (id) {
                                  if (checkedIds.contains(id)) {
                                    checkedIds.remove(id);
                                  } else {
                                    checkedIds.add(id);
                                  }
                                  setState(() {});
                                },
                              );
                            }).toList(),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    // 骨架机制已移除：容器转场 + PageSnapshot 冻结帧下，推入动画期间挂载的
    // 是页面自身 loading（轻量），重列表在数据到位后才挂载并柔和进场。
    return isCyber ? CyberBackground(child: scaffold) : scaffold;
  }

  void showLog(
    BuildContext context,
    String title,
    WidgetRef ref,
    String? sId,
    int? id,
  ) {
    String v = "";
    if (sId != null) {
      v = sId;
    } else {
      v = id.toString();
    }
    Navigator.of(context)
        .push(
          WallpaperPageRoute(
            blurSigma: 6,
            blurTintColor: CyberColors.bg.withValues(alpha: 0.50),
            builder: (context) => InTimeDepLogPage(v, true, title),
          ),
        )
        .then((value) async {
          if (!context.mounted) return;
          await ref
              .read(
                SingleAccountPageState.ofDependencyProvider(context)(
                  getProviderName(context),
                ),
              )
              .loadData(
                context,
                types[_tabController!.index].apiType,
              );
        });
  }

  // 对齐主题版：搜索框高度 48（搜索框自身更紧凑，顶部整体间距同步优化）
  double searchCellHeight = 48;

  SliverAppBar _buildAppBar(
    BuildContext context,
    WidgetRef ref,
    DependencyViewModel model,
  ) {
    return SliverAppBar(
      // 与任务页等顶部 tab 页面一致：搜索框随列表滚动，tab 保持 pinned
      pinned: false,
      floating: false,
      elevation: 0,
      // 不画 AppBar 背景层：搜索胶囊直接悬浮在页面背景上
      forceMaterialTransparency: true,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      scrolledUnderElevation: 0,
      automaticallyImplyLeading: false,
      snap: false,
      primary: false,
      toolbarHeight: searchCellHeight,
      flexibleSpace: searchCell(context, ref, model),
    );
  }

  Widget searchCell(
    BuildContext context,
    WidgetRef context1,
    DependencyViewModel model,
  ) {
    return Container(
      color: Colors.transparent,
      // 只保留顶部留白；底部不设留白，避免与顶部 tab 顶部 padding 拼成宽缝（对齐主题版间距优化）
      padding: const EdgeInsets.only(left: 15, right: 15, top: 10, bottom: 0),
      height: searchCellHeight.toDouble(),
      child: SearchCell(controller: searchText),
    );
  }

  AnimatedEditModeOverlay? _editModeOverlay;

  void showOverlay(BuildContext context) {
    // 已存在则继续进场（打断退场），否则创建新 overlay
    if (_editModeOverlay != null) {
      _editModeOverlay!.show();
      return;
    }
    _editModeOverlay = AnimatedEditModeOverlay(
      context: context,
      backgroundColorBuilder:
          (ref) =>
              ref
                  .read(themeProvider)
                  .currentTheme
                  .bottomNavigationBarTheme
                  .backgroundColor
                  ?.withValues(alpha: 1) ??
              Theme.of(context).bottomNavigationBarTheme.backgroundColor ??
              Colors.black,
      builder: (BuildContext context1) {
        return SizedBox(
          height: kBottomNavigationBarHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              EditModeButton(
                "重新安装",
                icon: CupertinoIcons.memories,
                color: CyberColors.cyan,
                onTap: () {
                  _executeCode(context, "重新安装");
                },
              ),
              EditModeButton(
                "删除",
                icon: CupertinoIcons.delete,
                color: CyberColors.neonRed,
                onTap: () {
                  HapticFeedback.mediumImpact();
                  _executeCode(context, "删除");
                },
              ),
            ],
          ),
        );
      },
    );
    _editModeOverlay!.show();
  }

  void _executeCode(BuildContext context1, String s) {
    if (checkedIds.isEmpty) {
      "至少选择1个依赖".toast();
      return;
    }

    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;

    void onConfirm() {
      editMode = false;
      removeOverlay();
      WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
        if (s == "重新安装") {
          List<String?> sids =
              ref
                  .read(
                    SingleAccountPageState.ofDependencyProvider(context)(
                      getProviderName(context),
                    ).notifier,
                  )
                  .getListByType(_tabController!.index)
                  .where((element) => checkedIds.contains(element.mustId))
                  .map((e) => e.sId)
                  .toList();

          List<int?> ids =
              ref
                  .read(
                    SingleAccountPageState.ofDependencyProvider(context)(
                      getProviderName(context),
                    ).notifier,
                  )
                  .getListByType(_tabController!.index)
                  .where((element) => checkedIds.contains(element.mustId))
                  .map((e) => e.id)
                  .toList();

          reInstalls(context, sids, ids);
        } else if (s == "删除") {
          List<String?> sids =
              ref
                  .read(
                    SingleAccountPageState.ofDependencyProvider(context)(
                      getProviderName(context),
                    ).notifier,
                  )
                  .getListByType(_tabController!.index)
                  .where((element) => checkedIds.contains(element.mustId))
                  .map((e) => e.sId)
                  .toList();

          List<int?> ids =
              ref
                  .read(
                    SingleAccountPageState.ofDependencyProvider(context)(
                      getProviderName(context),
                    ).notifier,
                  )
                  .getListByType(_tabController!.index)
                  .where((element) => checkedIds.contains(element.mustId))
                  .map((e) => e.id)
                  .toList();
          List<String?> keys =
              ref
                  .read(
                    SingleAccountPageState.ofDependencyProvider(context)(
                      getProviderName(context),
                    ).notifier,
                  )
                  .getListByType(_tabController!.index)
                  .where((element) => checkedIds.contains(element.mustId))
                  .map((e) => e.mustId)
                  .toList();
          ref
              .read(
                SingleAccountPageState.ofDependencyProvider(context)(
                  getProviderName(context),
                ).notifier,
              )
              .del(
                context,
                types[_tabController!.index].apiType,
                sids,
                ids,
                keys: keys,
              );
        }
      });
      setState(() {});
    }

    if (isCyber) {
      showConfirmDialog(
        context1,
        title: "确认$s",
        content: "确认$s吗",
        danger: true,
      ).then((confirmed) {
        if (confirmed == true) {
          onConfirm();
        }
      });
      return;
    }

    showConfirmDialog(context1, title: "确认$s", content: "确认$s吗").then((
      confirmed,
    ) {
      if (confirmed != true) return;
      onConfirm();
    });
  }

  void reInstalls(
    BuildContext context,
    List<String?>? sId,
    List<int?>? id,
  ) async {
    ref
        .read(
          SingleAccountPageState.ofDependencyProvider(context)(
            getProviderName(context),
          ),
        )
        .reInstall(context, types[_tabController!.index].apiType, sId, id);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    cancelPauseableTimer();
    _depModel?.detachPageContext();
    _tabController?.removeListener(_onInnerTabChanged);
    SlidableCloseNotifier.listenable.removeListener(_onSlidableClose);
    searchText.dispose();
    controller?.dispose();
    _tabController?.dispose();
    _tabTravel.dispose();
    _editModeOverlay?.dispose();
    super.dispose();
  }

  void removeOverlay() {
    _editModeOverlay?.hide();
  }

  Widget buildTitle(String title) {
    return Container(
      color: _tabController!.index == 0 ? Colors.white : Colors.grey,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
      child: Text(title, style: const TextStyle(fontSize: 14)),
    );
  }
}

class DepListView extends StatefulWidget {
  final List<DependencyBean> list;
  final String searchText;
  final DepedencyEnum type;

  final bool editMode;
  final Set<String> checked;
  final ValueChanged<String> changed;

  const DepListView({
    super.key,
    required this.list,
    required this.type,
    required this.searchText,
    required this.editMode,
    required this.checked,
    required this.changed,
  });

  @override
  State<DepListView> createState() => _DepListViewState();
}

class _DepListViewState extends State<DepListView>
    with AutomaticKeepAliveClientMixin {
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView.separated(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      // NestedScrollView 已为 header 留出空间，列表顶部不再额外加 padding
      padding: const EdgeInsets.only(bottom: 80, top: kToolbarHeight),
      itemBuilder: (context, index) {
        DependencyBean item = widget.list[index];
        if (widget.searchText.isEmpty ||
            (item.name?.toLowerCase().contains(
                  widget.searchText.toLowerCase(),
                ) ??
                false)) {
          return DependencyCell(
            widget.type,
            widget.list[index],
            editMode: widget.editMode,
            checkedCallback: (id) {
              widget.changed(id);
            },
            checked: widget.checked.contains(widget.list[index].mustId),
          );
        } else {
          return const SizedBox.shrink();
        }
      },
      itemCount: widget.list.length,
      separatorBuilder: (BuildContext context, int index) {
        DependencyBean item = widget.list[index];
        if (widget.searchText.isEmpty ||
            (item.name?.toLowerCase().contains(
                  widget.searchText.toLowerCase(),
                ) ??
                false)) {
          return const SizedBox(height: 12);
        } else {
          return const SizedBox.shrink();
        }
      },
    );
  }

  @override
  bool get wantKeepAlive => true;
}

class DependencyCell extends ConsumerWidget {
  final DepedencyEnum type;
  final DependencyBean bean;
  final bool editMode;
  final bool checked;
  final ValueChanged<String> checkedCallback;

  const DependencyCell(
    this.type,
    this.bean, {
    super.key,
    this.editMode = false,
    required this.checkedCallback,
    required this.checked,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    // watch 视图模型本体（不能 watch .notifier——那不订阅 notifyListeners），
    // 编辑模式批量删除的「删除中」徽章依赖这条订阅
    final bool remoteDeleting = ref
        .watch(
          SingleAccountPageState.ofDependencyProvider(context)(
            getProviderName(context),
          ),
        )
        .deletingKeys
        .contains(bean.mustId);
    final bool deleting = remoteDeleting;
    // 卡片内容行：真实卡片与共享转场源共用（两处布局必须一致）
    final Widget depRow = Row(
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          child: SizedBox(
            width: editMode ? 40 : 0,
            height: 40,
            child: Visibility(
              visible: editMode,
              child: Padding(
                padding: const EdgeInsets.only(left: 15),
                child: Icon(
                  checked
                      ? CupertinoIcons.checkmark_alt_circle
                      : CupertinoIcons.circle,
                  size: 25,
                  color:
                      checked
                          ? ref.watch(themeProvider).primaryColor
                          : ref.watch(themeProvider).themeColor.descColor(),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    Material(
                      color: Colors.transparent,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          bean.name ?? "",
                          maxLines: 1,
                          style: TextStyle(
                            overflow: TextOverflow.ellipsis,
                            color:
                                ref
                                    .watch(themeProvider)
                                    .themeColor
                                    .titleColor(),
                            fontSize: 17,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    deleting
                        ? const StatusWidget(
                          title: "删除中",
                          color: Color(0xffFB5858),
                        )
                        : (bean.status == 1
                            ? StatusWidget(
                              title: "已安装",
                              color: ref.watch(themeProvider).primaryColor,
                            )
                            : (bean.status == 2
                                ? const StatusWidget(
                                  title: "安装失败",
                                  color: Color(0xffFB5858),
                                )
                                : (bean.status == 6
                                    ? StatusWidget(
                                      title: "排队中",
                                      color:
                                          ref
                                              .watch(themeProvider)
                                              .themeColor
                                              .descColor(),
                                    )
                                    : const RunningWidget(text: "安装中")))),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Material(
                          color: Colors.transparent,
                          child: Text(
                            (bean.created == null || bean.created == 0)
                                ? (Utils.formatGMTTime(bean.timestamp ?? ""))
                                : Utils.formatMessageTime(bean.created!),
                            maxLines: 1,
                            style: TextStyle(
                              overflow: TextOverflow.ellipsis,
                              color:
                                  ref
                                      .watch(themeProvider)
                                      .themeColor
                                      .descColor(),
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );

    Widget cardContent = InkWell(
      // 非编辑模式由外层 CardTransitionSource 接管点击（内层 onTap
      // 为 null 不参与手势仲裁），编辑模式保留勾选行为
      onTap: editMode ? () => checkedCallback(bean.mustId ?? "") : null,
      child: depRow,
    );

    // 删除中的卡片：禁点禁滑，只展示「删除中」徽章，等删除完成后列表刷新消失
    if (deleting) {
      cardContent = IgnorePointer(child: cardContent);
    }

    // 统一用 GlassListItemCard 实现毛玻璃效果，替代手写的 BackdropFilter+Container
    // 解决：1.非赛博模式 BackdropFilter 在白色 Container 内部导致模糊层级错误
    //      2.列表项重复 BackdropFilter 导致滚动卡顿（GlassListItemCard 自带 RepaintBoundary）
    //      3.两种模式卡片样式不一致
    final slidableChild =
        isCyber
            ? CyberSlidable(
              slidableKey: ValueKey(bean.mustId),
              enabled: !editMode && !deleting,
              endActions: [
                CyberSlideAction(
                  label: '重装',
                  icon: CupertinoIcons.memories,
                  color: const Color(0xFF5D5E70),
                  onTap: () {
                    reInstall(bean.name ?? "", context, ref, bean.sId, bean.id);
                  },
                ),
                CyberSlideAction(
                  label: '日志',
                  icon: CupertinoIcons.text_justifyleft,
                  color: const Color(0xFFA356D6),
                  onTap: () {
                    showLog(context, bean.name ?? "", ref, bean.sId, bean.id);
                  },
                ),
                CyberSlideAction(
                  label: '删除',
                  icon: CupertinoIcons.delete,
                  color: const Color(0xFFFF3D5C),
                  onTap: () {
                    del(context, ref, bean, bean.sId, bean.id);
                  },
                ),
              ],
              // 卡片共享展开：点击卡片 → 卡片隐藏 → 容器从卡片矩形展开日志页
              child: CardTransitionSource(
                sourceBuilder: (ctx) => depRow,
                pageBuilder:
                    (context) => InTimeDepLogPage(
                      bean.sId ?? bean.id.toString(),
                      true,
                      bean.name ?? "",
                    ),
                blurSigma: 6,
                blurTintColor: CyberColors.bg.withValues(alpha: 0.50),
                onResult: (value) async {
                  await ref
                      .read(
                        SingleAccountPageState.ofDependencyProvider(context)(
                          getProviderName(context),
                        ),
                      )
                      .loadData(context, type.apiType);
                },
                child: cardContent,
              ),
            )
            : Slidable(
              key: ValueKey(bean.mustId),
              enabled: !editMode && !deleting,
              endActionPane: ActionPane(
                motion: const ScrollMotion(),
                extentRatio: 0.55,
                children: [
                  AppSlideButton(
                    context: context,
                    color: const Color(0xff5D5E70),
                    icon: CupertinoIcons.memories,
                    label: '重装',
                    cyberMode: false,
                    width: double.infinity,
                    onTap: () {
                      reInstall(
                        bean.name ?? "",
                        context,
                        ref,
                        bean.sId,
                        bean.id,
                      );
                    },
                  ),
                  AppSlideButton(
                    context: context,
                    color: const Color(0xffA356D6),
                    icon: CupertinoIcons.text_justifyleft,
                    label: '日志',
                    cyberMode: false,
                    width: double.infinity,
                    onTap: () {
                      showLog(context, bean.name ?? "", ref, bean.sId, bean.id);
                    },
                  ),
                  AppSlideButton(
                    context: context,
                    color: const Color(0xffEA4D3E),
                    icon: CupertinoIcons.delete,
                    label: '删除',
                    cyberMode: false,
                    width: double.infinity,
                    onTap: () {
                      del(context, ref, bean, bean.sId, bean.id);
                    },
                  ),
                ],
              ),
              // 卡片共享展开：点击卡片 → 卡片隐藏 → 容器从卡片矩形展开日志页
              child: CardTransitionSource(
                sourceBuilder: (ctx) => depRow,
                pageBuilder:
                    (context) => InTimeDepLogPage(
                      bean.sId ?? bean.id.toString(),
                      true,
                      bean.name ?? "",
                    ),
                blurSigma: 6,
                blurTintColor: CyberColors.bg.withValues(alpha: 0.50),
                onResult: (value) async {
                  await ref
                      .read(
                        SingleAccountPageState.ofDependencyProvider(context)(
                          getProviderName(context),
                        ),
                      )
                      .loadData(context, type.apiType);
                },
                child: cardContent,
              ),
            );

    return GlassListItemCard(
      sigma: 8,
      padding: EdgeInsets.zero,
      child: slidableChild,
    );
  }

  void showLog(
    BuildContext context,
    String title,
    WidgetRef ref,
    String? sId,
    int? id,
  ) {
    String v = "";
    if (sId != null) {
      v = sId;
    } else {
      v = id.toString();
    }

    Navigator.of(context)
        .push(
          WallpaperPageRoute(
            blurSigma: 6,
            blurTintColor: CyberColors.bg.withValues(alpha: 0.50),
            builder: (context) => InTimeDepLogPage(v, true, title),
          ),
        )
        .then((value) async {
          if (!context.mounted) return;
          await ref
              .read(
                SingleAccountPageState.ofDependencyProvider(context)(
                  getProviderName(context),
                ),
              )
              .loadData(context, type.apiType);
        });
  }

  void reInstall(
    String title,
    BuildContext context,
    WidgetRef ref,
    String? sId,
    int? id,
  ) async {
    ref
        .read(
          SingleAccountPageState.ofDependencyProvider(context)(
            getProviderName(context),
          ),
        )
        .reInstall(context, type.apiType, [sId], [id]);
    showLog(context, title, ref, sId, id);
  }

  void del(
    BuildContext context1,
    WidgetRef ref,
    DependencyBean bean,
    String? sId,
    int? id,
  ) {
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    if (isCyber) {
      showConfirmDialog(
        context1,
        title: "确认删除",
        content: "确认删除依赖 ${bean.name ?? ""} 吗",
        danger: true,
      ).then((confirmed) async {
        if (confirmed != true || !context1.mounted) return;
        await ref
            .read(
              SingleAccountPageState.ofDependencyProvider(context1)(
                getProviderName(context1),
              ).notifier,
            )
            .del(
              context1,
              type.apiType,
              [sId],
              [id],
              keys: [bean.mustId],
            );
      });
      return;
    }
    showConfirmDialog(
      context1,
      title: "确认删除",
      content: "确认删除依赖 ${bean.name ?? ""} 吗",
      danger: true,
    ).then((confirmed) async {
      if (confirmed != true || !context1.mounted) return;
      await ref
          .read(
            SingleAccountPageState.ofDependencyProvider(context1)(
              getProviderName(context1),
            ).notifier,
          )
          .del(
            context1,
            type.apiType,
            [sId],
            [id],
            keys: [bean.mustId],
          );
    });
  }
}
