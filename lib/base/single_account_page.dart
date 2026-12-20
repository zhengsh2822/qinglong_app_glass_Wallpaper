
import 'dart:async';

import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/http/api.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/http/url.dart';
import 'package:qinglong_app/base/multi_account_userinfo_viewmodel.dart';
import 'package:qinglong_app/base/userinfo_viewmodel.dart';
import 'package:qinglong_app/base/wait_within.dart';
import 'package:qinglong_app/main.dart';
import 'package:qinglong_app/module/appkey/appkey_viewmodel.dart';
import 'package:qinglong_app/module/config/config_viewmodel.dart';
import 'package:qinglong_app/module/env/env_viewmodel.dart';
import 'package:qinglong_app/module/home/home_page.dart';
import 'package:qinglong_app/module/home/system_bean.dart';
import 'package:qinglong_app/module/others/dependencies/dependency_viewmodel.dart';
import 'package:qinglong_app/module/subscribe/subscribe_viewmodel.dart';
import 'package:qinglong_app/module/task/task_viewmodel.dart';
import 'package:qinglong_app/utils/icloud_utils.dart';
import 'package:qinglong_app/utils/utils.dart';
import 'package:qinglong_app/base/ui/keyboard_dismiss_observer.dart';
import 'routes.dart';

class SingleAccountPage extends StatefulWidget {
  final int index;

  const SingleAccountPage({super.key, required this.index});

  @override
  State<SingleAccountPage> createState() => SingleAccountPageState();
}

/// 账号槽位上下文重定向。
///
/// 用于「添加账号」这类场景：页面仍留在当前导航栈（保证共享转场可以收回
/// 到添加账号卡片），但登录相关的 UserInfo / Http / Api 需要以**空槽位**
/// 的身份解析。子树内所有 SingleAccountPageState 静态辅助方法都会优先读取
/// 本作用域的 index，不改变页面自身的 SingleAccountPageState。
class AccountIndexScope extends InheritedWidget {
  const AccountIndexScope({
    super.key,
    required this.index,
    required super.child,
  });

  final int index;

  static int? maybeOf(BuildContext context) =>
      context.findAncestorWidgetOfExactType<AccountIndexScope>()?.index;

  @override
  bool updateShouldNotify(AccountIndexScope oldWidget) =>
      oldWidget.index != index;
}

class SingleAccountPageState extends State<SingleAccountPage> {
  late int index;

  late ChangeNotifierProviderFamily<ConfigViewModel, String?> configProvider;
  late ChangeNotifierProviderFamily<DependencyViewModel, String?>
  dependencyProvider;
  late ChangeNotifierProviderFamily<EnvViewModel, String?> envProvider;
  late ChangeNotifierProviderFamily<TaskViewModel, String?> taskProvider;
  late ChangeNotifierProviderFamily<SubscribeViewModel, String?>
  subscribeProvider;
  late ChangeNotifierProviderFamily<AppKeyViewModel, String?> appKeyProvider;
  late StateProviderFamily<int, String?> homeIndexProvider;
  late StateProviderFamily<String, String?> codeSearchProvider;

  @override
  void initState() {
    index = widget.index;
    findLoginInfo();
    super.initState();
    registerGlobalKey();
  }

  void registerProvider() {
    // Register default SystemBean so other pages can access it immediately
    if (!getIt.isRegistered<SystemBean>(
      instanceName: widget.index.toString(),
    )) {
      getIt.registerSingleton(
        SystemBean(version: "2.13.0", fromAutoGet: false),
        instanceName: widget.index.toString(),
      );
    }
    configProvider = ChangeNotifierProvider.family(
      (ref, _) => ConfigViewModel(),
      name: getProviderName(context),
    );
    dependencyProvider = ChangeNotifierProvider.family(
      (ref, _) => DependencyViewModel(),
      name: getProviderName(context),
    );
    envProvider = ChangeNotifierProvider.family(
      (ref, _) => EnvViewModel(),
      name: getProviderName(context),
    );
    taskProvider = ChangeNotifierProvider.family(
      (ref, _) => TaskViewModel(),
      name: getProviderName(context),
    );
    subscribeProvider = ChangeNotifierProvider.family(
      (ref, _) => SubscribeViewModel(),
      name: getProviderName(context),
    );
    appKeyProvider = ChangeNotifierProvider.family(
      (ref, _) => AppKeyViewModel(),
      name: getProviderName(context),
    );
    homeIndexProvider = StateProvider.family(
      (ref, _) => 0,
      name: getProviderName(context),
    );
    codeSearchProvider = StateProvider.family(
      (ref, _) => "",
      name: getProviderName(context),
    );
  }

  static StateProviderFamily<String, String?> ofCodeSearchProvider(
    BuildContext context,
  ) {
    return context
        .findAncestorStateOfType<SingleAccountPageState>()!
        .codeSearchProvider;
  }

  static StateProviderFamily<int, String?> ofHomeIndexProvider(
    BuildContext context,
  ) {
    return context
        .findAncestorStateOfType<SingleAccountPageState>()!
        .homeIndexProvider;
  }

  static ChangeNotifierProviderFamily<SubscribeViewModel, String?>
  ofSubscribeProvider(BuildContext context) {
    return context
        .findAncestorStateOfType<SingleAccountPageState>()!
        .subscribeProvider;
  }

  static ChangeNotifierProviderFamily<TaskViewModel, String?> ofTaskProvider(
    BuildContext context,
  ) {
    return context
        .findAncestorStateOfType<SingleAccountPageState>()!
        .taskProvider;
  }

  static ChangeNotifierProviderFamily<AppKeyViewModel, String?>
  ofAppKeyProvider(BuildContext context) {
    return context
        .findAncestorStateOfType<SingleAccountPageState>()!
        .appKeyProvider;
  }

  static ChangeNotifierProviderFamily<EnvViewModel, String?> ofEnvProvider(
    BuildContext context,
  ) {
    return context
        .findAncestorStateOfType<SingleAccountPageState>()!
        .envProvider;
  }

  static ChangeNotifierProviderFamily<ConfigViewModel, String?>
  ofConfigProvider(BuildContext context) {
    return context
        .findAncestorStateOfType<SingleAccountPageState>()!
        .configProvider;
  }

  static ChangeNotifierProviderFamily<DependencyViewModel, String?>
  ofDependencyProvider(BuildContext context) {
    return context
        .findAncestorStateOfType<SingleAccountPageState>()!
        .dependencyProvider;
  }

  static SingleAccountPageState? of(BuildContext context) {
    return context.findAncestorStateOfType<SingleAccountPageState>();
  }

  /// 当前上下文解析到的账号槽位下标（优先使用 AccountIndexScope 重定向）。
  static int? _slotIndex(BuildContext context) {
    final override = AccountIndexScope.maybeOf(context);
    if (override != null) return override;
    return context.findAncestorStateOfType<SingleAccountPageState>()?.index;
  }

  static int ofIndex(BuildContext context) => _slotIndex(context) ?? 0;

  static UserInfoViewModel ofUserInfo(BuildContext context) {
    final index = _slotIndex(context);

    if (index == null) return UserInfoViewModel();
    if (!getIt.isRegistered<UserInfoViewModel>(
      instanceName: index.toString(),
    )) {
      return UserInfoViewModel();
    }

    return getIt<UserInfoViewModel>(instanceName: index.toString());
  }

  static Http? ofHttp(BuildContext context) {
    final index = _slotIndex(context);

    if (index == null) return null;
    if (!getIt.isRegistered<Http>(instanceName: index.toString())) return null;

    return getIt<Http>(instanceName: index.toString());
  }

  /// 页面「重试」按钮统一入口（失败态 / 空态 / 各页面自定义的重试都走这里）：
  /// 1. 该账号的面板版本号还没自动取到过（启动时取失败，暂按记录或兜底版本
  ///    运行）→ 先静默重取一次，取到后本账号后面的请求立即按真实版本走；
  /// 2. 重新允许证书校验失败的确认弹窗：弹窗点过「取消」后同一批请求不再
  ///    连环弹，用户主动重试是新的意图，要再问一次（见 [Http.resetCertificatePrompt]）；
  /// 3. 执行页面自己的重试。
  ///
  /// 第 1 步最多等 [versionRefreshWait]：面板不可达（丢包要等连接超时，一次
  /// 请求就是几十秒）时到点先放行第 3 步，不让「重试」被拖成两倍时长。等待
  /// 期间页面还停在失败态、「重试」按钮还能点：超过 300ms 才显示「重试中」，
  /// 连点只处理一次。
  /// 当前上下文所属账号的面板是否青龙 2.25+（版本未取到或异常时按 false）。
  /// 2.25 新能力门控统一走这里，避免各页面重复复制 try/catch + getIt 逻辑。
  static bool isPanel25(BuildContext context) {
    try {
      return getIt<SystemBean>(
        instanceName: ofIndex(context).toString(),
      ).isUpperVersion2_25_0();
    } catch (_) {
      return false;
    }
  }

  static Future<void> retry(
    BuildContext context,
    FutureOr<void> Function() retry,
  ) async {
    final int index = ofIndex(context);
    if (!_retrying.add(index)) return;
    try {
      await _withSlowIndicator(
        () => waitWithin(
          HomePageState.refreshSystemBean(index),
          versionRefreshWait,
        ),
      );
    } catch (_) {
      // 版本号刷新出错不拦着页面自己的重试，页面会给出它自己的失败原因
    } finally {
      _retrying.remove(index);
    }
    if (!context.mounted) return;
    _rearmCertificatePrompt(context);
    await retry();
  }

  /// 重取版本号最多等多久。网络已恢复时 `/api/system` 远快于这个数；超过它
  /// 基本就是面板不可达，继续等只会让「重试」白等。
  static const Duration versionRefreshWait = Duration(seconds: 5);

  static final Set<int> _retrying = <int>{};

  /// 等待期间超过 300ms 才显示「重试中」：快速返回时不闪一下。
  /// 带黑色遮罩：失败页的原因文字和「重试」按钮都在屏幕中间，不遮罩时提示
  /// 会和它们叠在一起；遮罩同时挡住等待期间的点击。
  static Future<void> _withSlowIndicator(Future<void> Function() wait) async {
    bool shown = false;
    final Timer timer = Timer(const Duration(milliseconds: 300), () {
      shown = true;
      EasyLoading.show(status: "重试中", maskType: EasyLoadingMaskType.black);
    });
    try {
      await wait();
    } finally {
      timer.cancel();
      if (shown) EasyLoading.dismiss();
    }
  }

  /// 重新允许证书校验失败的确认弹窗。
  static void _rearmCertificatePrompt(BuildContext context) {
    ofHttp(context)?.resetCertificatePrompt();
  }

  static Api ofApi(BuildContext context) {
    final index = _slotIndex(context);

    if (index == null) return Api(0);

    return Api(index);
  }

  /// 以当前上下文解析到的槽位为目标注册 Http。
  /// 添加账号页配合 AccountIndexScope 使用，可写入空槽位而不在当前账号上登录。
  /// [allowSelfSigned] 是本次登录对该面板的证书信任设置，随 Http 实例生效。
  static void registerHttpFor(
    BuildContext context,
    String host, {
    bool allowSelfSigned = false,
  }) {
    final int index = ofIndex(context);
    final String name = index.toString();
    if (getIt.isRegistered<Http>(instanceName: name)) {
      getIt.unregister<Http>(instanceName: name);
    }
    getIt.registerSingleton(
      Http(host, index, allowSelfSigned: allowSelfSigned),
      instanceName: name,
    );
  }

  GlobalKey<NavigatorState> navigator = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) {
        return Navigator(
          key: navigator,
          restorationScopeId: index.toString(),
          // 退场键盘错峰（并行优化 B 方案）：手势返回/pop 开始瞬间即收键盘，
          // 键盘动画与退场动画时间重叠被吸收。必须挂在本自建 Navigator 上——
          // MaterialApp.navigatorObservers 只对默认 Navigator 生效，业务页面
          // 全部在本 Navigator 内，挂错位置 observer 不会触发（实测仍掉帧）
          observers: [KeyboardDismissNavigatorObserver()],
          onGenerateRoute: (setting) {
            return Routes.generateRoute(setting);
          },
          initialRoute:
              ofUserInfo(context).isLogined()
                  ? Routes.routeHomePage
                  : Routes.routeLogin,
        );
      },
    );
  }

  void findLoginInfo() {
    registerProvider();
    if (getIt<MultiAccountUserInfoViewModel>().tokenBeans.isNotEmpty &&
        getIt<MultiAccountUserInfoViewModel>().tokenBeans.length >
            widget.index) {
      var bean = getIt<MultiAccountUserInfoViewModel>().tokenBeans[index];
      UserInfoBean history = getIt<MultiAccountUserInfoViewModel>()
          .historyAccounts
          .firstWhere(
            (element) => element.host == bean.host,
            orElse: () {
              return UserInfoBean();
            },
          );
      UserInfoViewModel userInfoViewModel = UserInfoViewModel(
        token: bean.token,
        useSecret: bean.useSecretLogined,
        host: bean.host,
        name: history.userName,
        password: history.password,
        // alias 优先从 historyAccounts 取，回退到 tokenBeans，避免 historyAccounts 缺失时别名丢失
        alias: history.alias ?? bean.alias,
        allowSelfSigned: bean.allowSelfSigned || history.allowSelfSigned,
      );

      getIt.registerSingleton(
        userInfoViewModel,
        instanceName: widget.index.toString(),
      );
    } else if (getIt<MultiAccountUserInfoViewModel>()
            .historyAccounts
            .isNotEmpty &&
        getIt<MultiAccountUserInfoViewModel>().historyAccounts.length >
            widget.index) {
      var history =
          getIt<MultiAccountUserInfoViewModel>().historyAccounts[index];
      UserInfoViewModel userInfoViewModel = UserInfoViewModel(
        host: history.host,
        useSecret: history.useSecretLogined,
        name: history.userName,
        password: history.password,
        alias: history.alias,
        allowSelfSigned: history.allowSelfSigned,
      );
      getIt.registerSingleton(
        userInfoViewModel,
        instanceName: widget.index.toString(),
      );
    } else {
      getIt.registerSingleton(
        UserInfoViewModel(),
        instanceName: widget.index.toString(),
      );
    }
    getIt.registerSingleton(
      Url(widget.index),
      instanceName: widget.index.toString(),
    );
  }

  void registerSystemBean(String version, bool autoGet) {
    if (getIt.isRegistered<SystemBean>(instanceName: widget.index.toString())) {
      getIt.unregister<SystemBean>(instanceName: widget.index.toString());
    }
    getIt.registerSingleton(
      SystemBean(version: version, fromAutoGet: autoGet),
      instanceName: widget.index.toString(),
    );
  }

  void registerHttp(String host) {
    if (getIt.isRegistered<Http>(instanceName: widget.index.toString())) {
      getIt.unregister<Http>(instanceName: widget.index.toString());
    }
    final String name = widget.index.toString();
    // 该账号若已信任面板的自签证书，重建的 Http 需要带上这个设置
    final bool trustSelfSigned =
        getIt.isRegistered<UserInfoViewModel>(instanceName: name) &&
        getIt<UserInfoViewModel>(instanceName: name).allowSelfSigned;
    getIt.registerSingleton(
      Http(
        host,
        widget.index,
        allowSelfSigned: trustSelfSigned,
      ),
      instanceName: widget.index.toString(),
    );
  }

  void registerGlobalKey() {
    if (getIt.isRegistered<GlobalKey<NavigatorState>>(
      instanceName: widget.index.toString(),
    )) {
      getIt.unregister<GlobalKey<NavigatorState>>(
        instanceName: widget.index.toString(),
      );
    }
    getIt.registerSingleton<GlobalKey<NavigatorState>>(
      navigator,
      instanceName: widget.index.toString(),
    );
  }

  void registerICloud() {
    if (getIt.isRegistered<ICloudUtils>(
      instanceName: widget.index.toString(),
    )) {
      getIt.unregister<ICloudUtils>(instanceName: widget.index.toString());
    }
    getIt.registerSingleton<ICloudUtils>(
      ICloudUtils(widget.index),
      instanceName: widget.index.toString(),
    );
  }
}
