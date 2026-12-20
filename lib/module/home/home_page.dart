import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/base_viewmodel.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/routes.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/sp_const.dart';
import 'package:qinglong_app/base/ui/spring_depth_page_track.dart';
import 'package:qinglong_app/base/cupertino_sheet.dart';
import 'package:qinglong_app/base/ui/glow_sheet.dart';
import 'package:qinglong_app/base/ui/spring_sheet.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/confirm_dialog.dart';
import 'package:qinglong_app/base/ui/liquid_glass_shapes.dart';
import 'package:qinglong_app/base/ui/slidable_close_notifier.dart';
import 'package:qinglong_app/main.dart';
import 'package:qinglong_app/module/config/config_page.dart';
import 'package:qinglong_app/module/env/env_page.dart';
import 'package:qinglong_app/module/home/panel_version_history.dart';
import 'package:qinglong_app/module/home/system_bean.dart';
import 'package:qinglong_app/module/others/other_page.dart';
import 'package:qinglong_app/module/others/about_page.dart';
import 'package:qinglong_app/module/task/task_page.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'package:qinglong_app/utils/login_helper.dart';
import 'package:qinglong_app/utils/sp_utils.dart';
import 'package:qinglong_app/utils/utils.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';

import '../../base/multi_account_userinfo_viewmodel.dart';
import '../../base/userinfo_viewmodel.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  HomePageState createState() => HomePageState();
}

class HomePageState extends ConsumerState<HomePage> {
  // 底部 tab 页面轨道：底部胶囊的 travel 弹簧是唯一物理源（连续页位置外发到
  // _navTravel），页面景深轨道直接跟随 —— 点击/连点打断/长按拖拽抓取全场景同步。
  // 惰性初始化：initial 值需读 provider，等首次 build 再建
  ValueNotifier<double>? _navTravel;

  /// 本账号的 Http：用来挂「面板证书被允许」的回调
  Http? _http;

  @override
  void initState() {
    super.initState();
    _slot = SingleAccountPageState.of(context)?.index ?? 0;
    _slots[_slot] = this;
    SingleAccountPageState.of(context)?.registerICloud();
    SingleAccountPageState.of(context)
        ?.registerHttp(SingleAccountPageState.ofUserInfo(context).host!);
    _http = SingleAccountPageState.ofHttp(context);
    _http?.onSelfSignedTrustGranted = _onSelfSignedTrustGranted;
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      _ensureSystemBean(notify: true);
    });
    // 主动提醒新版安装包：启动后延迟 5 秒检查一次 GitHub，
    // 同一 release 只提醒一次（检测到新包即写入 SP，下次启动不再重复）
    Future.delayed(const Duration(seconds: 5), () {
      if (mounted) {
        AboutPage.checkGithubUpdate(context, autoRemind: true);
      }
    });
  }

  /// 用户在确认弹窗里允许了面板的自签证书。
  ///
  /// 之前取版本号失败时登记的是兜底版本 2.10.13（会走旧接口），所以先重新取
  /// 版本号，再把停在失败态、或还在用兜底版本加载的主页面重新拉起来。
  Future<void> _onSelfSignedTrustGranted() async {
    if (!mounted) return;
    await _ensureSystemBean(notify: true);
    if (!mounted) return;
    final String name = getProviderName(context);
    final List<BaseViewModel> viewModels = <BaseViewModel>[
      ref.read(SingleAccountPageState.ofTaskProvider(context)(name)),
      ref.read(SingleAccountPageState.ofEnvProvider(context)(name)),
      ref.read(SingleAccountPageState.ofConfigProvider(context)(name)),
    ];
    for (final vm in viewModels) {
      if (vm.currentState == PageState.failed ||
          vm.currentState == PageState.loading) {
        vm.retry(context);
      }
    }
  }

  /// 各账号槽位对应的 HomePageState（按槽位下标）。推入导航栈的页面（脚本
  /// 历史、面板升级等）往上找不到 HomePage 祖先，它们的「重试」经
  /// [SingleAccountPageState.retry] → [refreshSystemBean] 回到这里。
  static final Map<int, HomePageState> _slots = <int, HomePageState>{};

  /// 版本号取失败时的提示。只提示当前账号：后台账号在切过去之前不该被
  /// toast 打扰（切过去后失败页自己会显示原因和「重试」）。
  static const String versionFetchFailedTip = "面板版本号获取失败，连接恢复后点「重试」重新获取";

  /// 本账号所在的槽位下标（initState 时确定）。
  late final int _slot;

  /// 页面「重试」前的入口：该账号的版本号还没自动取到过（启动时取失败，
  /// 暂按历史记录或兜底版本运行）就静默重取一次，取到后本账号后面的请求
  /// 立即按真实版本走；已经取到过则不发请求。
  static Future<void> refreshSystemBean(int slot) async {
    final HomePageState? home = _slots[slot];
    if (home == null || !home.mounted || home._systemBeanAutoFetched) return;
    await home._ensureSystemBean(notify: false);
  }

  /// 该账号当前登记的版本号是不是面板自动取到的（false = 取失败后按记录/
  /// 兜底值或用户手填的版本运行）。
  bool get _systemBeanAutoFetched {
    final String name = _slot.toString();
    if (!getIt.isRegistered<SystemBean>(instanceName: name)) return false;
    return getIt<SystemBean>(instanceName: name).fromAutoGet ?? false;
  }

  /// 同一时刻只发一个取版本号的请求，后到的（如重试时的静默刷新）等同一个结果。
  Future<void>? _systemBeanRequest;

  Future<void> _ensureSystemBean({required bool notify}) {
    return _systemBeanRequest ??= _getSystemBean(
      notify: notify,
    ).whenComplete(() => _systemBeanRequest = null);
  }

  bool getSystemBeanSuccess = false;

  void updateSystemBean() {
    setState(() {
      getSystemBeanSuccess = true;
    });
  }

  GlobalKey<TaskPageState> taskKey = GlobalKey();
  GlobalKey<EnvPageState> envKey = GlobalKey();
  GlobalKey<ConfigPageState> configKey = GlobalKey();
  GlobalKey<OtherPageState> meKey = GlobalKey();

  /// 底部导航双击回顶判定：记录上次点击的 tab 与时间
  int _lastNavTapIndex = -1;
  DateTime _lastNavTapAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// 双击同一 tab（500ms 内第二次点击当前 tab）时回到该页顶部；
  /// 单击当前 tab 保持无动作，切换 tab 正常切页。
  void _onNavTapRepeated(int index) {
    final now = DateTime.now();
    final isDoubleTap =
        index == _lastNavTapIndex &&
        now.difference(_lastNavTapAt) < const Duration(milliseconds: 500);
    _lastNavTapIndex = index;
    _lastNavTapAt = now;
    if (!isDoubleTap) return;
    switch (index) {
      case 0:
        taskKey.currentState?.move2Top();
        break;
      case 1:
        envKey.currentState?.move2Top();
        break;
      case 2:
        configKey.currentState?.move2Top();
        break;
      case 3:
        meKey.currentState?.move2Top();
        break;
    }
  }

  /// 双击顶部状态栏区域：让当前激活 tab 页面回到顶部
  void _onStatusBarDoubleTap(int homeIndex) {
    switch (homeIndex) {
      case 0:
        taskKey.currentState?.move2Top();
        break;
      case 1:
        envKey.currentState?.move2Top();
        break;
      case 2:
        configKey.currentState?.move2Top();
        break;
      case 3:
        meKey.currentState?.move2Top();
        break;
    }
  }

  /// 取面板版本号并登记为该账号的 SystemBean，登记完放行首页加载。
  ///
  /// [notify] 为 true（启动、允许自签证书后）时，取失败会提示当前账号的
  /// 用户；页面「重试」前的静默刷新传 false——失败页自己会显示原因。
  /// 取到的版本号会写进本地记录；取失败时按该面板的记录（没有则兜底
  /// 2.10.13）运行，但不把兜底值写成记录，重试时再取。
  Future<void> _getSystemBean({required bool notify}) async {
    var bean = await SingleAccountPageState.ofApi(context).system();
    if (!mounted) return;

    final String? host = SingleAccountPageState.ofUserInfo(context).host;
    final String fetched = bean.success ? (bean.bean?.version ?? "").trim() : "";
    final bool certRejected = bean.code == Http.codeCertificateRejected;
    final bool canNotify = notify && !certRejected && _isCurrentAccount;

    if (fetched.isNotEmpty) {
      PanelVersionHistory.record(host, fetched);
      _registerSystemBean(fetched, autoGet: true);
      return;
    }

    final String? recorded = PanelVersionHistory.lookup(host);
    if (recorded != null) {
      _registerSystemBean(recorded, autoGet: false);
      // 面板连得上、只是没报版本号（旧版面板）：按记录运行就行，重试也不会有
      // 变化，不提示；只有请求本身失败才提示去点「重试」
      if (canNotify && !bean.success) versionFetchFailedTip.toast();
      return;
    }

    if (!bean.success || certRejected || !notify) {
      // 没有任何记录：先按兜底版本运行。不把兜底值写进记录——它不是面板的
      // 真实版本，写进去之后设置页会把它显示成「上次用的版本」。
      // 证书校验失败时真正的版本号要等用户允许自签证书后才取得到（见
      // _onSelfSignedTrustGranted），证书提示已经说明原因，这里不再叠一条。
      if (canNotify) versionFetchFailedTip.toast();
      _registerSystemBean(PanelVersionHistory.fallbackVersion, autoGet: false);
      return;
    }

    // 面板连得上但没返回版本号（旧版面板）：让用户手动填一次
    if (_isCurrentAccount) "获取版本号失败，请手动配置".toast();
    // 取消 = 使用默认版本 2.10.13（与原弹窗行为一致）
    final String? input = await showInputDialog(
      context,
      title: "请输入版本号:",
      hintText: "请输入版本号",
      autofocus: false,
    );
    if (!mounted) return;
    final String version = input?.trim() ?? "";
    if (version.isEmpty) {
      "已默认为2.10.13版本".toast();
      // 用户明确选了默认版本：记下来，下次启动不再询问
      PanelVersionHistory.record(host, PanelVersionHistory.fallbackVersion);
      _registerSystemBean(
        PanelVersionHistory.fallbackVersion,
        autoGet: false,
      );
      return;
    }
    PanelVersionHistory.record(host, version);
    _registerSystemBean(version, autoGet: false);
  }

  /// 本账号是否就是用户正在看的那个（IndexedStack 里其余账号在后台）。
  bool get _isCurrentAccount => MultiAccountPageState.currentAccountIndex == _slot;

  void _registerSystemBean(String version, {required bool autoGet}) {
    SingleAccountPageState.of(context)?.registerSystemBean(version, autoGet);
    updateSystemBean();
  }

  @override
  void dispose() {
    // 只摘掉自己挂的回调：Http 可能已被新注册的实例替换
    final Http? http = _http;
    if (http != null &&
        http.onSelfSignedTrustGranted == _onSelfSignedTrustGranted) {
      http.onSelfSignedTrustGranted = null;
    }
    _navTravel?.dispose();
    if (identical(_slots[_slot], this)) _slots.remove(_slot);
    MultiAccountPageState.clearAction();
    super.dispose();
  }

  /// 长按「我的」→ 账号切换弹层（与配置文件长按弹层同款组件，
  /// 弹簧动效/拖拽收起/取消胶囊由 showSpringSheet 内置）
  /// 弹层重入防抖：长按手势会触发两次 onLongTapItem（间隔 ~30ms，组件双报），
  /// 不防抖会压入两张叠着的弹层路由（翻两次才能关完）
  DateTime? _lastSheetAt;

  /// 长按「我的」→ 账号切换弹层（弹簧动效/拖拽收起由 showSpringSheet 内置）
  void _showAccountSheet() {
    final DateTime now = DateTime.now();
    if (_lastSheetAt != null &&
        now.difference(_lastSheetAt!) < const Duration(milliseconds: 800)) {
      return;
    }
    _lastSheetAt = now;
    HapticFeedback.mediumImpact();
    final viewModel = getIt<MultiAccountUserInfoViewModel>();
    final List<Widget> rows = [];

    if (SpUtil.getBool(spSingleInstance, defValue: false)) {
      // 单账号模式：历史账号重登（与当前面板相同的仅收起）+ 登录新账号
      final int count = SpUtil.getInt(spVIP, defValue: typeNormal) == typeVIP
          ? (viewModel.historyAccounts.length > 3
                ? 3
                : viewModel.historyAccounts.length)
          : viewModel.historyAccounts.length;
      for (int index = 0; index < count; index++) {
        final userInfo = viewModel.historyAccounts[index];
        rows.add(
          CupertinoSheer(
            title: (userInfo.host ?? "")
                .replaceAll("http://", "")
                .replaceAll("https://", ""),
            onTap: () {
              // 与当前面板相同：仅收起弹层
              if (SingleAccountPageState.ofHttp(context)?.host ==
                  userInfo.host) {
                return;
              }
              WidgetsBinding.instance.addPostFrameCallback((timeStamp) async {
                await EasyLoading.show(status: " 登录中");
                if (!mounted) return;

                LoginHelper loginHelper = LoginHelper(
                  userInfo.host!,
                  userInfo.userName!,
                  userInfo.password!,
                  true,
                  userInfo.alias,
                  allowSelfSigned: userInfo.allowSelfSigned,
                );
                var response = await loginHelper.login(context);
                if (!mounted) return;

                EasyLoading.dismiss();

                dealLoginResponse(loginHelper, response);
              });
            },
          ),
        );
      }
      rows.add(
        CupertinoSheer(
          title: "登录新账号",
          onTap: () {
            Navigator.of(context).pushNamed(Routes.routeLogin, arguments: true);
          },
        ),
      );
    } else {
      // 多账号模式：账号切换 + 添加账户
      final int maxAccount = MultiAccountUserInfoViewModel.maxAccount;
      int count = viewModel.tokenBeans.length + 1;
      if (count > maxAccount) {
        count = maxAccount;
      }
      for (int index = 0; index < count; index++) {
        final bool isAddRow =
            index >= viewModel.tokenBeans.length ||
            (viewModel.tokenBeans.length < count && index == count - 1);
        if (isAddRow) {
          rows.add(
            CupertinoSheer(
              title: "添加账户",
              onTap: () {
                WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
                  context
                      .findAncestorStateOfType<MultiAccountPageState>()
                      ?.updateIndex(index);
                });
              },
            ),
          );
        } else {
          final userInfo = getIt<UserInfoViewModel>(
            instanceName: index.toString(),
          );
          rows.add(
            CupertinoSheer(
              title: (userInfo.host ?? "")
                  .replaceAll("http://", "")
                  .replaceAll("https://", ""),
              onTap: () {
                WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
                  context
                      .findAncestorStateOfType<MultiAccountPageState>()
                      ?.updateIndex(index);
                });
              },
            ),
          );
        }
      }
    }

    // 单卡结构：取消行并入主卡（账号切换弹层不用"主卡+取消胶囊"两层式）
    showSpringSheet<void>(
      context: context,
      builder: (ctx) => SpringSheetBody(
        child: GlowSheetContainer(
          isCyber: ref.read(themeProvider).themeMode == modeCyber,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DragHandle(
                isCyber: ref.read(themeProvider).themeMode == modeCyber,
              ),
              ...rows.asMap().entries.map((entry) {
                final int index = entry.key;
                final CupertinoSheer item = entry.value as CupertinoSheer;
                return CupertinoSheer(
                  title: item.title,
                  onTap: item.onTap,
                  danger: item.danger,
                  showDivider: index != rows.length - 1,
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final int homeIndex = ref.watch<int>(
      SingleAccountPageState.ofHomeIndexProvider(context)(
        getProviderName(context),
      ),
    );
    // 惰性创建 travel 值（首次 build 时 provider 才可读）；胶囊弹簧是唯一驱动源，
    // provider 只改 selectedIndex → 胶囊弹簧 → 页面跟随，无需 ref.listen 驱动画
    _navTravel ??= ValueNotifier<double>(homeIndex.toDouble());
    return PopScope(
      canPop: true,
      child: Material(
        color: Colors.transparent,
        child: Stack(
          children: [
            RepaintBoundary(
              child: Scaffold(
                extendBody: true,
                // 弹簧景深整页切换（S1 纯盖上，主题版 release_110~112 验收方案）：
                // 页面位移跟随底部胶囊 travel 弹簧（同一物理，滑块与页面像素级同步）；
                // 进入页全尺寸盖上、离开页原样沉底被盖，零缩放/零变暗/零投影。
                // 页面保活：轨道惰性挂载后常驻（滚动位置不丢）；
                // 功耗：轨道内非当前页 TickerMode 自动关闭，静止时零动画重绘
                body: SpringDepthPageTrack(
                  position: _navTravel!,
                  current: homeIndex,
                  children: [
                    TaskPage(key: taskKey, loading: !getSystemBeanSuccess),
                    EnvPage(key: envKey),
                    ConfigPage(key: configKey),
                    OtherPage(key: meKey),
                  ],
                ),
              ),
            ),
            // 官方液态玻璃底部导航（withImpeller：双管道自包含，实时采样页面背景）
            _buildLiquidGlassNav(context, homeIndex),
            // 安卓双击状态栏区域回到顶部：
            // 沉浸式 edgeToEdge 下内容延伸到状态栏后方，此处放状态栏高度的
            // 透明双击层，双击即让当前激活 tab 页面回到顶部（仅拦截双击，
            // 高程位于最上层；单击不响应，不影响 AppBar 内按钮）。
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: MediaQuery.of(context).padding.top,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onDoubleTap: () => _onStatusBarDoubleTap(homeIndex),
                child: const SizedBox(width: double.infinity),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 官方液态玻璃底部导航（withImpeller 双管道：实时采样页面背景，
  /// morph pill 滑动 + 长按拖拽抓取 + 变形，移植自主题版已验证方案）
  Widget _buildLiquidGlassNav(BuildContext context, int homeIndex) {
    final theme = ref.watch(themeProvider);
    final double screenW = MediaQuery.of(context).size.width;
    final double barWidth = (screenW - 16 * 2).clamp(280.0, 560.0);
    // 选中色：主色（cyan）；未选中：赛博=纯白、浅色=纯黑（主题独立常量）
    final activeColor = theme.primaryColor;
    final bool isCyber = theme.themeMode == modeCyber;
    final inactiveColor = isCyber ? Colors.white : Colors.black;

    // 胶囊底边距：withImpeller 内部把 MediaQuery.padding.bottom 全额加到
    // bottomMargin 上，这里用封顶后的 inset 包一层 MediaQuery，让悬浮胶囊
    // 距屏幕底 ≈ 22dp（与系统悬浮 dock 一致），不影响页面其它安全区避让
    final EdgeInsets mediaPadding = MediaQuery.of(context).padding;

    final LiquidGlassTabBar bar = LiquidGlassTabBar.withImpeller(
      items: _navItems,
      selectedIndex: homeIndex,
      onChanged: (index) async {
        final currentIdx = ref.read<int>(
          SingleAccountPageState.ofHomeIndexProvider(context)(
            getProviderName(context),
          ),
        );
        if (currentIdx == index) {
          // 点击当前 tab：双击判定（500ms 内第二次点击 → 回顶）
          _onNavTapRepeated(index);
          return;
        } else {
          // 切换 tab：重置双击记录，双击语义只针对"连续两次点击当前 tab"
          _lastNavTapIndex = -1;
          _lastNavTapAt = DateTime.fromMillisecondsSinceEpoch(0);
          // 切换 tab 时关闭所有打开的 Slidable 卡片
          SlidableCloseNotifier.notify();
          ref
                  .read(
                    SingleAccountPageState.ofHomeIndexProvider(context)(
                      getProviderName(context),
                    ).notifier,
                  )
                  .state =
              index;
        }
      },
      width: barWidth,
      height: 60,
      itemPadding: 3,
      // 每帧外发胶囊连续位置 → 页面景深轨道跟随（滑块与页面同一物理）
      travelListenable: _navTravel,
      // 悬浮胶囊下边距 2（safe-area inset 由 withImpeller 内部自动加）
      margin: const EdgeInsets.only(bottom: 2),
      style: LiquidGlassStyle(
        // 壁纸版仅赛博模式：固定深色半透明胶囊 + 光学边框
        shape: cyberShape(30),
        appearance: const LiquidGlassAppearance(
          // 底色不透明度 0x99(约60%)：40% 太透看不清文案、70% 偏实，取中间值
          // 色值 = CyberColors.cardBg 的 60%；这里是 const，没法引用常量再改透明度
          color: Color(0x99121212),
          // 模糊值 1：降低底部导航毛玻璃模糊（对齐主题版 2026-11-23 调参）
          blur: LiquidGlassBlur(sigmaX: 1, sigmaY: 1),
          shadow: LiquidGlassShadow(blur: 9, opacity: 0.2),
        ),
        refraction: const LiquidGlassRefraction(
          distortion: 0.06,
          distortionWidth: 26,
        ),
      ),
      itemStyle: LiquidGlassTabItemStyle(
        selectedColor: activeColor,
        unselectedColor: inactiveColor,
        iconSize: 24,
        labelFontSize: 10,
        iconLabelGap: 2,
        underGlassIconSize: 30,
        underGlassLabelFontSize: 10,
        selectedFontWeight: FontWeight(ref.watch(textWeightProvider)),
        unselectedFontWeight: FontWeight(ref.watch(textWeightProvider)),
      ),
      pillStyle: LiquidGlassTabPillStyle(
        mode: LiquidGlassPillMode.both,
        // travel 弹簧：统一弹簧规格，与弹窗卡片共用 SpringSheetSpec.open
        // （全局唯一，ζ≈0.74 过冲≈3%；页面景深轨道跟随此弹簧，天然同步）
        travelStiffness: SpringSheetSpec.open.stiffness,
        travelDamping: SpringSheetSpec.open.damping,
        rest: LiquidGlassStyle(
          shape: cyberShape(28),
          appearance: const LiquidGlassAppearance(
            // 选中 pill 统一浅灰微光，深色胶囊上可见（不再深色隐没）
            color: Color(0x2EAEAEB2),
          ),
        ),
      ),
      // 长按识别：其余 tab 默认 0.1s 抓取拖拽（放大镜跟随）；仅"我的"tab 覆盖为
      // 0.5s —— 满 0.5s 未滑动才弹账号窗，0.5s 内滑动位置仍走 Pan 抓取放大镜
      longPressDuration: const Duration(milliseconds: 100),
      longPressDurationByIndex: const {3: Duration(milliseconds: 500)},
      onLongTapItem: (i) {
        if (i == 3) {
          _showAccountSheet();
          return true;
        }
        return false;
      },
      // 按住胶囊直接左右滑动切换（无需长按等待，对齐 demo 手感）
      directDragSwitch: true,
      // q 弹（按压缩放）：按下导航栏区域整栏放大（胶囊+图标+文案），松开
      // easeOutBack 回弹；1.0256 = 放大量 0.0256（对齐主题版 demo 最终方案）
      pressScale: 1.0256,
    );

    // 只对导航栏子树封顶底部 inset（页面其它地方仍用系统原值做安全区避让）
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        padding: mediaPadding.copyWith(
          bottom: cappedBottomInset(mediaPadding.bottom),
        ),
      ),
      child: bar,
    );
  }

  /// 底部导航项（图标与 demo 一致，随 active 着色 + 选中发光）
  static final List<LiquidGlassTabBarItem> _navItems = _buildNavItems();

  static List<LiquidGlassTabBarItem> _buildNavItems() {
    const labels = ['定时任务', '环境变量', '配置文件', '我的'];
    const icons = [
      (Icons.schedule_outlined, Icons.schedule),
      (Icons.settings_ethernet_outlined, Icons.settings_ethernet),
      (Icons.description_outlined, Icons.description),
      (Icons.person_outline, Icons.person),
    ];
    return List.generate(4, (i) {
      final (outlined, filled) = icons[i];
      return LiquidGlassTabBarItem(
        label: labels[i],
        // 标签颜色与图标同源（对齐主题版 2026-11-23：不再跟随字体设置）——
        // label.color 即 itemStyle.colorFor(selected)：未选中白/黑、选中主色；
        // 仅保留全局字重
        labelBuilder: (context, label) {
          final FontWeight fw = FontWeight(
            ProviderScope.containerOf(context).read(textWeightProvider),
          );
          return Text(
            label.text ?? '',
            style: label.textStyle.copyWith(color: label.color, fontWeight: fw),
          );
        },
        iconBuilder: (context, g) => Icon(
          g.selected ? filled : outlined,
          size: g.underGlass == true ? 24 : 24,
          color: g.color,
          shadows: g.selected
              ? [Shadow(color: g.color.withValues(alpha: 0.85), blurRadius: 14)]
              : null,
        ),
      );
    });
  }

  Future<void> twoFact(LoginHelper helper) async {
    final String? code = await showInputDialog(
      context,
      title: "两步验证",
      hintText: "请输入code",
      keyboardType: TextInputType.number,
    );
    if (code == null || !mounted) return;
    final int response = await helper.loginTwice(context, code);
    if (!mounted) return;
    dealLoginResponse(helper, response);
  }

  void dealLoginResponse(LoginHelper hepler, int response) {
    if (response == LoginHelper.success) {
      Navigator.of(context).pushReplacementNamed(Routes.routeHomePage);
    } else if (response == LoginHelper.failed) {
      EasyLoading.showError("登录失败，请检查账号");
    } else {
      twoFact(hepler);
    }
  }
}
