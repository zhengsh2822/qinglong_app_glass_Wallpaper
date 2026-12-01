import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:qinglong_app/base/app_colors.dart';
import 'package:qinglong_app/base/base_state_widget.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/confirm_dialog.dart';
import 'package:qinglong_app/base/ui/card_transition_source.dart';
import 'package:qinglong_app/module/subscribe/subscribe_detail_page.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_background.dart';
import 'package:qinglong_app/base/ui/enable_widget.dart';
import 'package:qinglong_app/base/ui/content_entrance.dart';
import 'package:qinglong_app/base/ui/swipe_glass_card.dart';
import 'package:qinglong_app/base/ui/floating_search_bar_area.dart';
import 'package:qinglong_app/base/ui/running_widget.dart';
import 'package:qinglong_app/base/ui/slidable_close_notifier.dart';
import 'package:qinglong_app/module/subscribe/add_subscribe_page.dart';
import 'package:qinglong_app/module/task/intime_log/intime_subscribe_log_page.dart';
import 'package:qinglong_app/module/task/task_viewmodel.dart';
import 'package:qinglong_app/utils/utils.dart';

import 'subscribe_viewmodel.dart';
import 'package:qinglong_app/base/ui/wallpaper_page_route.dart';

class SubscribePage extends ConsumerStatefulWidget {
  const SubscribePage({super.key});

  @override
  ConsumerState<SubscribePage> createState() => _SubscribePageState();
}

class _SubscribePageState extends ConsumerState<SubscribePage> {
  TextEditingController searchText = TextEditingController();
  Timer? _searchDebounce;

  String currentState = TaskViewModel.allStr;
  ScrollController controller = ScrollController();

  bool buttonshow = false;

  /// Slidable 关闭信号值（用于生成 Key 重置卡片状态）
  int _slidableResetKey = 0;

  void scrollToTop() {
    controller.animateTo(
      0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.linear,
    );
  }

  @override
  void initState() {
    super.initState();
    controller.addListener(floatingButtonVisibility);
    searchText.addListener(() {
      _searchDebounce?.cancel();
      _searchDebounce = Timer(const Duration(milliseconds: 300), () {
        setState(() {});
      });
    });
    SlidableCloseNotifier.listenable.addListener(_onSlidableClose);
  }

  void _onSlidableClose() {
    setState(() {
      _slidableResetKey = SlidableCloseNotifier.value;
    });
  }

  void floatingButtonVisibility() {
    double y = controller.offset;
    if (y > MediaQuery.of(context).size.height / 2) {
      if (buttonshow == true) return;
      setState(() {
        buttonshow = true;
      });
    } else {
      if (buttonshow == false) return;
      setState(() {
        buttonshow = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final _ = ref.watch(themeProvider);
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    Widget scaffold = Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: Visibility(
        visible: buttonshow,
        child: FloatingActionButton(
          mini: true,
          onPressed: () {
            scrollToTop();
          },
          elevation: 2,
          backgroundColor: isCyber ? CyberColors.cyan : Colors.white,
          child: Icon(
            CupertinoIcons.up_arrow,
            color: isCyber ? CyberColors.bg : Colors.black,
          ),
        ),
      ),
      appBar: QlAppBar(
        title: "订阅管理",
        actions: [
          GestureDetector(
            onTap: () {
              Navigator.of(context)
                  .push(
                    WallpaperPageRoute(
                      builder:
                          (context) => const AddSubscribePage(taskBean: {}),
                      blurSigma: 6,
                      blurTintColor: CyberColors.bg.withValues(alpha: 0.50),
                    ),
                  )
                  .then((value) {
                    if (!context.mounted) return;
                    if (value != null && value == true) {
                      ref
                          .read(
                            SingleAccountPageState.ofSubscribeProvider(context)(
                              getProviderName(context),
                            ),
                          )
                          .loadData(context);
                    }
                  });
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 15),
              child: Center(child: Icon(CupertinoIcons.add, size: 24)),
            ),
          ),
        ],
      ),
      body: BaseStateWidget<SubscribeViewModel>(
        builder: (ref, model, child) {
          // LOADING→CONTENT 切换时内容柔和进场（首次挂载播放一次）。
          // 纯淡入：列表为毛玻璃卡片，整体位移会迫使 BackdropFilter 逐帧
          // 重采样模糊（进场掉帧、观感生硬），位置保持不动只做透明度过渡。
          return ContentEntrance(
            offsetY: 0,
            child: body(model, getListByType(model), ref),
          );
        },
        model: SingleAccountPageState.ofSubscribeProvider(context)(
          getProviderName(context),
        ),
        lazyLoad: true,
        onReady: (viewModel) {
          viewModel.loadData(context);
        },
      ),
    );
    // 骨架机制已移除：容器转场 + PageSnapshot 冻结帧下，推入动画期间挂载的
    // 是页面自身 loading（轻量），重列表在数据到位后才挂载并柔和进场。
    return isCyber ? CyberBackground(child: scaffold) : scaffold;
  }

  Widget body(
    SubscribeViewModel model,
    List<Map<String, dynamic>> list,
    WidgetRef ref,
  ) {
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    // ⑨ 悬浮搜索框：搜索框固定悬浮顶部，列表从顶部铺满
    return FloatingSearchBarArea(
      controller: searchText,
      listView: RefreshIndicator(
        color: Theme.of(context).primaryColor,
        onRefresh: () async {
          return model.loadData(context, false);
        },
        child: IconTheme(
          data: const IconThemeData(size: 25),
          child: SlidableAutoCloseBehavior(
            key: ValueKey('subscribe_slidable_$_slidableResetKey'),
            child: ListView.separated(
              // 顶部间距 64 = 搜索框区域(10+44) + 间距10
              padding: const EdgeInsets.only(top: 64, bottom: 80),
              controller: controller,
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemBuilder: (context, index) {
                Map<String, dynamic> item = list[index];
                if (searchText.text.isEmpty ||
                    (item["name"]?.toLowerCase().contains(
                          searchText.text.toLowerCase(),
                        ) ??
                        false) ||
                    (item["url"]?.toLowerCase().contains(
                          searchText.text.toLowerCase(),
                        ) ??
                        false)) {
                  return TaskItemCell(item, ref);
                } else {
                  return const SizedBox.shrink();
                }
              },
              itemCount: list.length,
              separatorBuilder: (BuildContext context, int index) {
                Map<String, dynamic> item = list[index];
                if (searchText.text.isEmpty ||
                    (item["name"]?.toLowerCase().contains(
                          searchText.text.toLowerCase(),
                        ) ??
                        false) ||
                    (item["url"]?.toLowerCase().contains(
                          searchText.text.toLowerCase(),
                        ) ??
                        false)) {
                  // 赛博模式：用 SizedBox 间距替代 Divider
                  if (isCyber) return const SizedBox(height: 12);
                  // Apple主题：卡片间距12px，无分割线
                  return const SizedBox(height: 12);
                } else {
                  return const SizedBox.shrink();
                }
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    SlidableCloseNotifier.listenable.removeListener(_onSlidableClose);
    searchText.dispose();
    controller.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> getListByType(SubscribeViewModel model) {
    return model.list.where((item) {
      if (searchText.text.isEmpty ||
          (item["name"]?.toLowerCase().contains(
                searchText.text.toLowerCase(),
              ) ??
              false) ||
          (item["url"]?.toLowerCase().contains(searchText.text.toLowerCase()) ??
              false)) {
        return true;
      } else {
        return false;
      }
    }).toList();
  }
}

class TaskItemCell extends StatelessWidget {
  final Map<String, dynamic> bean;
  final WidgetRef ref;

  const TaskItemCell(this.bean, this.ref, {super.key});

  @override
  Widget build(BuildContext context) {
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    return SwipeGlassCard(
      slidableKey: ValueKey(bean["id"] as int),
      margin: EdgeInsets.symmetric(
        horizontal: isCyber ? 12 : AppleColors.spaceMd,
      ),
      radius: 18,
      startActions: [
        SwipeActionSpec(
          label: bean["status"] == 1 ? '运行' : '停止',
          icon:
              bean["status"] == 1
                  ? CupertinoIcons.memories
                  : CupertinoIcons.stop_circle,
          color: const Color(0xFFFFB800),
          normalColor: const Color(0xffD25535),
          onTap: () {
            if (bean["status"] == 1) {
              _startCron(context, ref, true);
            } else {
              _stopCron(context, ref);
            }
          },
        ),
        SwipeActionSpec(
          label: '日志',
          icon: CupertinoIcons.text_justifyleft,
          color: const Color(0xFF00FF94),
          normalColor: const Color(0xff606467),
          onTap: () {
            Future.delayed(const Duration(milliseconds: 250), () {
              if (!context.mounted) return;
              logCron(context, ref);
            });
          },
        ),
      ],
      endActions: [
        SwipeActionSpec(
          label: '编辑',
          icon: CupertinoIcons.pencil_outline,
          color: const Color(0xFF00F0FF),
          normalColor: const Color(0xff5D5E70),
          onTap: () {
            Navigator.of(context)
                .push(
                  WallpaperPageRoute(
                    builder: (context) => AddSubscribePage(taskBean: bean),
                    blurSigma: 6,
                    blurTintColor: CyberColors.bg.withValues(alpha: 0.50),
                  ),
                )
                .then((value) {
                  if (!context.mounted) return;
                  if (value != null && value == true) {
                    ref
                        .read(
                          SingleAccountPageState.ofSubscribeProvider(context)(
                            getProviderName(context),
                          ),
                        )
                        .loadData(context);
                  }
                });
          },
        ),
        SwipeActionSpec(
          label: (bean["is_disabled"] ?? 0) != 1 ? '禁用' : '启用',
          icon:
              (bean["is_disabled"] ?? 0) != 1
                  ? Icons.dnd_forwardslash
                  : Icons.check_circle_outline_sharp,
          color: const Color(0xFFA356D6),
          normalColor: const Color(0xffA356D6),
          onTap: () {
            WidgetsBinding.instance.endOfFrame.then((value) {
              if (!context.mounted) return;
              _enableSubscribe(context, bean["is_disabled"] ?? 0);
            });
          },
        ),
        SwipeActionSpec(
          label: '删除',
          icon: CupertinoIcons.delete,
          color: const Color(0xFFFF3D5C),
          normalColor: const Color(0xffEA4D3E),
          onTap: () {
            WidgetsBinding.instance.endOfFrame.then((value) {
              if (!context.mounted) return;
              _delSubscribe(context, ref);
            });
          },
        ),
      ],
      child: _buildCardChild(context, isCyber: isCyber),
    );
  }

  /// 卡片内容（共享转场源）：纯内容，毛玻璃/描边由外层静态外壳承载
  Widget _buildCardChild(BuildContext context, {required bool isCyber}) {
    return CardTransitionSource(
      sourceBuilder:
          (ctx) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
            child: _buildSubscribeContent(ctx, isCyber),
          ),
      pageBuilder: (context) => SubscribeDetailPage(bean),
      blurSigma: 6,
      blurTintColor: CyberColors.bg.withValues(alpha: 0.50),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
        child: SizedBox(
          width: double.infinity,
          child: _buildSubscribeContent(context, isCyber),
        ),
      ),
    );
  }

  /// 订阅卡片内容列（真实卡片与共享转场源共用，两处布局必须一致）。
  Widget _buildSubscribeContent(BuildContext context, bool isCyber) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            Expanded(
              child: Row(
                mainAxisSize: MainAxisSize.max,
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints.loose(
                      Size.fromWidth(MediaQuery.of(context).size.width / 2),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: Text(
                        bean["name"] ?? "",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          overflow: TextOverflow.ellipsis,
                          color:
                              isCyber
                                  ? CyberColors.titleWhite
                                  : ref
                                      .watch(themeProvider)
                                      .themeColor
                                      .titleColor(),
                          fontSize: 16,
                          fontFamily: 'MiSans',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  bean["status"] == 0
                      ? const RunningWidget()
                      : const SizedBox.shrink(),
                  const SizedBox(width: 7),
                  (bean["is_disabled"] ?? 0) == 1
                      ? const StatusWidget(
                        title: "已禁用",
                        color: Color(0xffFB5858),
                      )
                      : const SizedBox.shrink(),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Material(
          color: Colors.transparent,
          child: Text(
            bean["schedule"] ?? "",
            maxLines: 1,
            style: TextStyle(
              overflow: TextOverflow.ellipsis,
              color:
                  isCyber
                      ? CyberColors.cyan.withValues(alpha: 0.7)
                      : ref.watch(themeProvider).themeColor.descColor(),
              fontSize: 12,
              fontFamily: 'MiSans',
            ),
          ),
        ),
        const SizedBox(height: 5),
        Material(
          color: Colors.transparent,
          child: Text(
            bean["url"] ?? "",
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              overflow: TextOverflow.ellipsis,
              color:
                  isCyber
                      ? CyberColors.descColor
                      : ref.watch(themeProvider).themeColor.descColor(),
              fontSize: 12,
              fontFamily: 'MiSans',
            ),
          ),
        ),
      ],
    );
  }

  _startCron(BuildContext context, WidgetRef ref, bool showLog) async {
    await ref
        .read(
          SingleAccountPageState.ofSubscribeProvider(context)(
            getProviderName(context),
          ),
        )
        .runCrons(context, bean["id"]);
    if (!context.mounted) return;
    if (showLog) {
      Future.delayed(const Duration(milliseconds: 250), () {
        if (!context.mounted) return;
        logCron(context, ref);
      });
    }
  }

  _stopCron(BuildContext context, WidgetRef ref) {
    ref
        .read(
          SingleAccountPageState.ofSubscribeProvider(context)(
            getProviderName(context),
          ),
        )
        .stopCrons(context, bean["id"]);
  }

  logCron(BuildContext context, WidgetRef ref) {
    Navigator.of(context).push(
      WallpaperPageRoute(
        blurSigma: 6,
        blurTintColor: CyberColors.bg.withValues(alpha: 0.50),
        builder:
            (context) =>
                InTimeSubscribeLogPage(bean["id"], true, bean["name"] ?? ""),
      ),
    );
  }

  void _delSubscribe(BuildContext context1, WidgetRef ref) {
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    if (isCyber) {
      showConfirmDialog(
        context1,
        title: '确认删除',
        content: '确认删除订阅 ${bean["name"] ?? ""} 吗',
        danger: true,
      ).then((confirmed) {
        if (!context1.mounted) return;
        if (confirmed == true) {
          ref
              .read(
                SingleAccountPageState.ofSubscribeProvider(context1)(
                  getProviderName(context1),
                ),
              )
              .delSubscribe(context1, bean["id"]);
        }
      });
      return;
    }
    showConfirmDialog(
      context1,
      title: "确认删除",
      content: "确认删除订阅 ${bean["name"] ?? ""} 吗",
      danger: true,
    ).then((confirmed) {
      if (!context1.mounted) return;
      if (confirmed != true) return;
      ref
          .read(
            SingleAccountPageState.ofSubscribeProvider(context1)(
              getProviderName(context1),
            ),
          )
          .delSubscribe(context1, bean["id"]);
    });
  }

  void _enableSubscribe(BuildContext context, int disabled) {
    ref
        .read(
          SingleAccountPageState.ofSubscribeProvider(context)(
            getProviderName(context),
          ),
        )
        .enableSubscribe(context, bean["id"], disabled);
  }
}
