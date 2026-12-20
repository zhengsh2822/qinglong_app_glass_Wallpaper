import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animator/flutter_animator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/app_colors.dart';
import 'package:qinglong_app/base/multi_account_userinfo_viewmodel.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/sp_const.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/app_corner.dart';
import 'package:qinglong_app/base/ui/spring_sheet.dart';
import 'package:qinglong_app/base/ui/account_page_transition.dart';
import 'package:qinglong_app/base/ui/container_transform_route.dart';
import 'package:qinglong_app/base/ui/wallpaper_background.dart';
import 'package:qinglong_app/module/home/home_page.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_background.dart';
import 'package:qinglong_app/base/ui/confirm_dialog.dart';
import 'package:qinglong_app/base/ui/g2_text_field.dart';
import 'package:qinglong_app/base/ui/glass_card.dart';
import 'package:qinglong_app/base/ui/glow_sheet.dart';
import 'package:qinglong_app/base/ui/keyboard_inset.dart';
import 'package:qinglong_app/base/ui/loading_widget.dart';
import 'package:qinglong_app/base/userinfo_viewmodel.dart';
import 'package:qinglong_app/main.dart';
import 'package:qinglong_app/module/in_app_purchase_page.dart';
import 'package:qinglong_app/module/backup/app_config_backup_page.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'package:qinglong_app/utils/login_helper.dart';
import 'package:qinglong_app/utils/sp_utils.dart';
import 'package:qinglong_app/utils/utils.dart';
import 'package:flip_card/flip_card.dart';

import '../others/change_account_page.dart';

import 'package:qinglong_app/base/ui/wallpaper_page_route.dart';

class LoginPage extends ConsumerStatefulWidget {
  final bool fromAddNewAccount;

  /// 添加账号流程的目标空槽位。
  /// 非空时本页以该槽位的 UserInfo/Http 登录；成功后切到该槽位首页。
  final int? targetAccountIndex;

  const LoginPage({
    super.key,
    this.fromAddNewAccount = false,
    this.targetAccountIndex,
  });

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final TextEditingController _hostController = TextEditingController();
  final TextEditingController _aliasController = TextEditingController();
  final TextEditingController _userNameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _cIdController = TextEditingController();
  final TextEditingController _cSecretController = TextEditingController();
  GlobalKey<FlipCardState> cardKey = GlobalKey<FlipCardState>();

  /// 顶部“账号登录”标题：共享转场源
  final GlobalKey _accountTitleKey = GlobalKey();
  bool _loginTitleOpening = false;
  TextStyle? _headerTitleStyle;

  bool rememberPassword = false;

  /// 是否信任面板的自签证书（仅 https 面板显示入口，随账号保存）。
  bool _allowSelfSigned = false;

  @override
  void initState() {
    super.initState();
    if (!widget.fromAddNewAccount) {
      _hostController.text =
          SingleAccountPageState.ofUserInfo(context).host ?? "";
      _allowSelfSigned =
          SingleAccountPageState.ofUserInfo(context).allowSelfSigned;
      if (SingleAccountPageState.ofUserInfo(context).userName != null &&
          SingleAccountPageState.ofUserInfo(context).userName!.isNotEmpty) {
        if (SingleAccountPageState.ofUserInfo(context).useSecretLogined) {
          _cIdController.text = SingleAccountPageState.ofUserInfo(context)
              .userName!;
        } else {
          _userNameController.text = SingleAccountPageState.ofUserInfo(context)
              .userName!;
        }
        rememberPassword = true;
      } else {
        rememberPassword = false;
      }
      if (SingleAccountPageState.ofUserInfo(context).passWord != null &&
          SingleAccountPageState.ofUserInfo(context).passWord!.isNotEmpty) {
        if (SingleAccountPageState.ofUserInfo(context).useSecretLogined) {
          _cSecretController.text = SingleAccountPageState.ofUserInfo(context)
              .passWord!;
        } else {
          _passwordController.text = SingleAccountPageState.ofUserInfo(context)
              .passWord!;
        }
      }

      if (SingleAccountPageState.ofUserInfo(context).rawAlias != null &&
          SingleAccountPageState.ofUserInfo(context).rawAlias!.isNotEmpty) {
        _aliasController.text = SingleAccountPageState.ofUserInfo(context)
            .rawAlias!;
      }
    }
    // 监听输入变化以刷新登录按钮可用状态
    _hostController.addListener(_refresh);
    _hostController.addListener(_ensureHttpPrefix);
    _userNameController.addListener(_refresh);
    _passwordController.addListener(_refresh);
    _cIdController.addListener(_refresh);
    _cSecretController.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// 自动补全 http:// 前缀
  void _ensureHttpPrefix() {
    final text = _hostController.text;
    if (text.isEmpty) return;
    if (text.startsWith('http://') || text.startsWith('https://')) return;
    // 用户正在输入 http:// 或 https:// 的前缀时不干预，避免打断输入
    if ('http://'.startsWith(text) || 'https://'.startsWith(text)) return;
    final newText = 'http://$text';
    int baseOffset = _hostController.selection.baseOffset;
    if (baseOffset < 0 || baseOffset > text.length) {
      baseOffset = text.length;
    }
    int newOffset = baseOffset + 7;
    if (newOffset > newText.length) newOffset = newText.length;
    if (newOffset < 0) newOffset = 0;
    _hostController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newOffset),
    );
  }

  GlobalKey<AnimatorWidgetState> loginKey = GlobalKey<AnimatorWidgetState>();

  bool _isCyber() {
    final mode = ref.read(themeProvider).themeMode;
    return mode == modeCyber || mode == modeDark;
  }

  @override
  Widget build(BuildContext context) {
    final bool isCyber = _isCyber();
    Widget scaffold = Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.transparent,
      body: KeyboardAvoidingView(
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: isCyber
              ? SystemUiOverlayStyle.light
              : (ref.watch(themeProvider).themeMode == modeDark
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark),
          child: SizedBox(
            height: MediaQuery.of(context).size.height,
            child: SingleChildScrollView(
              primary: true,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 25),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: MediaQuery.of(context).size.height / 10,
                        ),
                        // 标题
                        _buildHeader(isCyber),
                        SizedBox(
                          height: MediaQuery.of(context).size.height / 18,
                        ),
                        // 表单卡片（统一使用 GlassCard，模糊由 SP spCardBlurSigma 调节）
                        GlassCard(
                          sigma: 10,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 24,
                          ),
                          child: _buildFormFields(isCyber),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                  // 记住密码
                  _buildRememberPassword(isCyber),
                  const SizedBox(height: 30),
                  // 登录按钮
                  _buildLoginButton(isCyber),
                  const SizedBox(height: 16),
                  // 未登录状态也可从加密备份恢复账号与本地配置
                  _buildImportBackupEntry(isCyber),
                  const SizedBox(height: 16),
                  // 历史账号
                  _buildHistoryAccounts(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final hasLoggedInAccount = getIt<MultiAccountUserInfoViewModel>().tokenBeans
        .any((bean) => bean.token != null && bean.token!.isNotEmpty);

    final Widget content = isCyber
        ? CyberBackground(child: scaffold)
        : scaffold;

    // 添加新账号 → 返回上一级；已有账号登录 → 返回首页；全新安装无账号 → 退出App
    if (widget.fromAddNewAccount || !hasLoggedInAccount) {
      return content;
    }
    // 未登录槽位的初始登录页：返回 → 账号切换页（容器展开，与进入路径对称）。
    // 原逻辑 push routeHomePage 会在未登录层渲染空首页（观感=退出登录）。
    if (!widget.fromAddNewAccount) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            _openAccountPageFromHeader();
          }
        },
        child: content,
      );
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          final Size screen = MediaQuery.of(context).size;
          Navigator.of(context).pushReplacement(
            ContainerTransformRoute(
              sourceRect: Rect.fromLTWH(0, 0, screen.width, screen.height),
              background: const WallpaperBackground(cacheBlur: true),
              pageBackground: const Color(0xFF080A0D),
              pageBuilder: (context, animation) => const HomePage(),
            ),
          );
        }
      },
      child: content,
    );
  }

  /// 标题
  Widget _buildHeader(bool isCyber) {
    final TextStyle titleStyle = TextStyle(
      fontSize: 26,
      fontWeight: FontWeight.bold,
      color: isCyber
          ? CyberColors.titleWhite
          : ref.watch(themeProvider).themeColor.title2Color(),
      fontFamily: 'MiSans',
    );
    _headerTitleStyle = titleStyle;

    return GestureDetector(
      onTap: () {
        // 添加账号流程停留在当前账号页之上，不允许再从标题进入账号切换
        if (widget.targetAccountIndex != null) return;
        if (SpUtil.getInt(spVIP, defValue: typeNormal) == typeNormal) {
          Navigator.of(context).push(
            WallpaperPageRoute(
              builder: (context) => const InAppPurchasePage(fromDirectly: true),
            ),
          );
          return;
        }
        if (SpUtil.getBool(spSingleInstance, defValue: false)) {
          Navigator.pop(context);
          return;
        }
        _openAccountPageFromHeader();
      },
      child: Row(
        children: [
          Visibility(
            visible:
                SpUtil.getBool(spSingleInstance, defValue: false) ||
                widget.targetAccountIndex != null,
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => Navigator.of(context).pop(),
              child: Icon(
                CupertinoIcons.chevron_back,
                color: isCyber
                    ? CyberColors.cyan
                    : ref.watch(themeProvider).primaryColor,
                size: 26,
              ),
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: KeyedSubtree(
                key: _accountTitleKey,
                child: Opacity(
                  opacity: _loginTitleOpening ? 0 : 1,
                  child: Text("账号登录", style: titleStyle),
                ),
              ),
            ),
          ),
          GestureDetector(
            onDoubleTap: () {},
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: appCornerBorder(radius: 12)),
              child: Image.asset("assets/images/ql.png", height: 45),
            ),
          ),
        ],
      ),
    );
  }

  /// 登录页顶部标题 → 账号切换页（共享转场，标题与空白区域统一触发）
  void _openAccountPageFromHeader() {
    if (_loginTitleOpening) return;
    final RenderBox? box =
        _accountTitleKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      Navigator.of(context).push(
        PageRouteBuilder(
          pageBuilder: (context, animation1, animation2) =>
              const ChangeAccountPage(),
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
        ),
      );
      return;
    }

    final Rect textRect = box.localToGlobal(Offset.zero) & box.size;
    // 标题盒子本身贴文字，圆角会切到首字；向外扩 8px 并同步内边距，
    // 保证首帧文字位置不变，同时给圆角留出空间。
    final Rect rect = textRect.inflate(8);
    final TextStyle style =
        _headerTitleStyle ??
        TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.bold,
          color: CyberColors.titleWhite,
          fontFamily: 'MiSans',
        );

    HapticFeedback.lightImpact();
    setState(() => _loginTitleOpening = true);

    pushAccountPageFromTitle(
      context: context,
      sourceRect: rect,
      sourceChild: Padding(
        padding: const EdgeInsets.all(8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text("账号登录", style: style),
        ),
      ),
    ).whenComplete(() {
      if (mounted) {
        setState(() => _loginTitleOpening = false);
      }
    });
  }

  /// 表单字段
  Widget _buildFormFields(bool isCyber) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildField(
          isCyber,
          label: '域名',
          controller: _hostController,
          hint: 'http://1.1.1.1:5700（支持 IPv6）',
        ),
        const SizedBox(height: 16),
        _buildField(
          isCyber,
          label: '账户',
          controller: _userNameController,
          hint: '请输入账户',
        ),
        const SizedBox(height: 16),
        _buildField(
          isCyber,
          label: '密码',
          controller: _passwordController,
          hint: '请输入密码',
          obscureText: true,
        ),
        const SizedBox(height: 16),
        _buildField(
          isCyber,
          label: '别名',
          controller: _aliasController,
          hint: '请输入别名(选填),仅用于展示',
          inputFormatters: [LengthLimitingTextInputFormatter(20)],
        ),
      ],
    );
  }

  /// 单个表单字段
  Widget _buildField(
    bool isCyber, {
    required String label,
    required TextEditingController controller,
    required String hint,
    bool obscureText = false,
    List<TextInputFormatter>? inputFormatters,
  }) {
    final labelStyle = isCyber
        ? const TextStyle(
            fontSize: 14,
            color: CyberColors.cyan,
            fontFamily: 'MiSans',
          )
        : TextStyle(
            fontSize: 14,
            color: ref.watch(themeProvider).themeColor.descColor(),
          );
    final Widget field = G2TextField(
      controller: controller,
      obscureText: obscureText,
      inputFormatters: inputFormatters,
      autofocus: false,
      onChanged: (_) => setState(() {}),
      style: isCyber
          ? TextStyle(
              fontSize: 14,
              color: CyberColors.titleWhite,
              fontFamily: 'MiSans',
            )
          : TextStyle(
              fontSize: 16,
              color: ref.watch(themeProvider).themeColor.title2Color(),
            ),
      hintText: hint,
      hintStyle: isCyber
          ? TextStyle(
              fontSize: 14,
              color: Colors.white.withValues(alpha: 0.3),
              fontFamily: 'MiSans',
            )
          : TextStyle(
              fontSize: 15,
              color: ref.watch(themeProvider).themeColor.hintColor(),
            ),
      fillColor: isCyber
          ? Colors.white.withValues(alpha: 0.05)
          : (ref.watch(themeProvider).themeMode == modeWhite
                ? Colors.black.withValues(alpha: 0.03)
                : Colors.white.withValues(alpha: 0.05)),
      borderColor: isCyber
          ? Colors.transparent
          : ref
                .watch(themeProvider)
                .themeColor
                .title2Color()
                .withValues(alpha: 0.2),
      focusColor: isCyber
          ? CyberColors.cyan
          : ref.watch(themeProvider).primaryColor,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: labelStyle),
        const SizedBox(height: 6),
        field,
      ],
    );
  }

  /// 记住密码；面板是 https 时额外提供「允许自签证书」开关。
  Widget _buildRememberPassword(bool isCyber) {
    // 按规范化后的地址判断：中文输入法打出的全角「：」「。」或大写协议头也是 https
    final bool https = Utils.normalizeHost(
      _hostController.text,
    ).startsWith("https://");
    final Color descColor = ref.watch(themeProvider).themeColor.descColor();
    final TextStyle labelStyle = TextStyle(color: descColor, fontSize: 14);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 25),
      child: Row(
        children: [
          _buildCheckbox(
            value: rememberPassword,
            isCyber: isCyber,
            onChanged: (checked) {
              rememberPassword = checked ?? false;
              setState(() {});
            },
          ),
          Text(
            "记住密码",
            style: labelStyle,
          ),
          const SizedBox(width: 10),
          if (https) ...[
            const Spacer(),
            _buildCheckbox(
              value: _allowSelfSigned,
              isCyber: isCyber,
              onChanged: (checked) {
                _allowSelfSigned = checked ?? false;
                // 取消勾选立即收回该账号已保存的信任（勾选仍要登录成功才保存，
                // 避免误触后默认信任）
                if (!_allowSelfSigned) {
                  SingleAccountPageState.ofUserInfo(
                    context,
                  ).revokeSelfSignedTrust(
                    SingleAccountPageState.ofIndex(context),
                    Utils.normalizeHost(_hostController.text),
                  );
                }
                setState(() {});
              },
            ),
            Text(
              "允许自签证书",
              style: labelStyle,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCheckbox({
    required bool value,
    required ValueChanged<bool?> onChanged,
    required bool isCyber,
  }) {
    final Color primaryColor = ref.watch(themeProvider).primaryColor;
    return Checkbox(
      value: value,
      onChanged: onChanged,
      checkColor: isCyber ? CyberColors.bg : Colors.white,
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return isCyber ? CyberColors.cyan : primaryColor;
        }
        return null;
      }),
    );
  }

  /// 登录按钮
  Widget _buildLoginButton(bool isCyber) {
    final canClick = canClickLoginBtn();
    return Shake(
      preferences: const AnimationPreferences(
        autoPlay: AnimationPlayStates.None,
      ),
      key: loginKey,
      child: Center(
        child: Container(
          alignment: Alignment.center,
          width: MediaQuery.of(context).size.width * 0.8,
          padding: const EdgeInsets.symmetric(horizontal: 40),
          decoration: ShapeDecoration(
            gradient: LinearGradient(
              colors: canClick
                  ? [
                      ref.watch(themeProvider).primaryColor,
                      ref.watch(themeProvider).primaryColor,
                    ]
                  : [
                      ref
                          .watch(themeProvider)
                          .primaryColor
                          .withValues(alpha: 0.6),
                      ref
                          .watch(themeProvider)
                          .primaryColor
                          .withValues(alpha: 0.6),
                    ],
            ),
            shape: appCornerBorder(radius: AppleColors.radiusButton),
          ),
          child: SizedBox(
            width: MediaQuery.of(context).size.width - 80,
            child: IgnorePointer(
              ignoring: !canClick,
              child: CupertinoButton(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: isLoading
                    ? const LoadingWidget(color: Colors.white)
                    : Text(
                        "登录",
                        style: TextStyle(
                          fontSize: 16,
                          color: Colors.white,
                          fontWeight: isCyber
                              ? FontWeight.bold
                              : FontWeight.normal,
                          fontFamily: 'MiSans',
                        ),
                      ),
                onPressed: () async {
                  // 规范化面板地址：自动补 http:// 前缀 + 裸 IPv6 自动补方括号
                  // 如 192.168.31.109:5700 → http://192.168.31.109:5700
                  //    240e:1a2b::1:5700   → http://[240e:1a2b::1]:5700
                  final host = Utils.normalizeHost(_hostController.text);
                  if (host.isEmpty) {
                    "请输入域名".toast();
                    return;
                  }
                  if (host != _hostController.text) {
                    // 回写输入框，保证历史账号/重新注册用的都是规范化后的地址
                    _hostController.text = host;
                    _hostController.selection = TextSelection.fromPosition(
                      TextPosition(offset: host.length),
                    );
                  }
                  SingleAccountPageState.registerHttpFor(
                    context,
                    host,
                    allowSelfSigned: _allowSelfSigned,
                  );
                  SingleAccountPageState.ofHttp(context)?.pushedLoginPage =
                      false;
                  Utils.hideKeyBoard(context);
                  if (loginByUserName()) {
                    login(_userNameController.text, _passwordController.text);
                  } else {
                    login(_cIdController.text, _cSecretController.text);
                  }
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 未登录状态导入 App 配置备份（账号 + 本地设置）
  Widget _buildImportBackupEntry(bool isCyber) {
    final Color color = isCyber
        ? CyberColors.descColor
        : const Color(0xff555555);
    return SafeArea(
      top: false,
      child: SizedBox(
        width: MediaQuery.of(context).size.width,
        child: Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              final bool ok = await showAppConfigImportFlow(context);
              if (ok && mounted) setState(() {});
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    CupertinoIcons.arrow_counterclockwise,
                    size: 15,
                    color: color,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    "从备份恢复 App 配置",
                    style: TextStyle(
                      color: color,
                      fontSize: 14,
                      fontFamily: 'MiSans',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 历史账号入口
  Widget _buildHistoryAccounts() {
    if (getIt<MultiAccountUserInfoViewModel>().historyAccounts.isEmpty) {
      return const SizedBox.shrink();
    }
    final bool isCyber = _isCyber();
    return SafeArea(
      top: false,
      child: SizedBox(
        width: MediaQuery.of(context).size.width,
        child: Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _showHistoryAccountsSheet(isCyber),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  "assets/images/icon_history.png",
                  fit: BoxFit.cover,
                  width: 16,
                ),
                const SizedBox(width: 5),
                Text(
                  "历史账号",
                  style: TextStyle(
                    color: isCyber
                        ? CyberColors.descColor
                        : const Color(0xff555555),
                    fontSize: 14,
                    fontFamily: 'MiSans',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 历史账号底部弹窗（统一弹簧弹层 + 高光卡片）
  void _showHistoryAccountsSheet(bool isCyber) {
    showSpringSheet(
      context: context,
      builder: (sheetContext) {
        final accounts = getIt<MultiAccountUserInfoViewModel>().historyAccounts;
        return SpringSheetBody(
          child: GlowSheetContainer(
            isCyber: isCyber,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.7,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DragHandle(isCyber: isCyber),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 20,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        "历史账号",
                        style: TextStyle(
                          fontSize: 16,
                          // 弹窗卡片标题跟随全局字体粗细
                          fontWeight: FontWeight(ref.read(textWeightProvider)),
                          color: isCyber
                              ? CyberColors.cyan
                              : ref.read(themeProvider).themeColor.titleColor(),
                          fontFamily: 'MiSans',
                        ),
                      ),
                    ),
                  ),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(bottom: 20),
                      itemCount: accounts.length,
                      itemBuilder: (context, index) =>
                          _buildHistoryAccountCard(accounts[index], isCyber),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// 历史账号卡片（统一使用 GlassListItemCard，模糊由 SP spCardBlurSigma 调节）
  Widget _buildHistoryAccountCard(UserInfoBean bean, bool isCyber) {
    final isDark = ref.read(themeProvider).themeMode == modeDark;
    return GlassListItemCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      onTap: () {
        Navigator.of(context).pop();
        selected(bean);
      },
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // 服务器名（长按修改名称）
                GestureDetector(
                  onLongPress: () => _editAlias(bean),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          bean.host ?? "",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'MiSans',
                            color: isCyber
                                ? CyberColors.titleWhite
                                : ref
                                      .read(themeProvider)
                                      .themeColor
                                      .titleColor(),
                            fontSize: 15,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        CupertinoIcons.pencil,
                        size: 12,
                        color: isCyber
                            ? CyberColors.descColor
                            : (isDark ? Colors.white54 : Colors.black45),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  (bean.alias == null || bean.alias!.isEmpty)
                      ? (bean.userName ?? "")
                      : bean.alias!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isCyber
                        ? CyberColors.descColor
                        : ref.read(themeProvider).themeColor.descColor(),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              getIt<MultiAccountUserInfoViewModel>().removeHistoryAccount(
                bean.host,
              );
              Navigator.of(context).pop();
              setState(() {});
            },
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                CupertinoIcons.clear_thick,
                size: 18,
                color: isCyber
                    ? CyberColors.descColor
                    : (isDark ? Colors.white54 : Colors.black45),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 长按修改名称（别名）
  void _editAlias(UserInfoBean bean) {
    showInputDialog(
      context,
      title: '修改名称',
      hintText: '请输入名称',
      initialValue: bean.alias ?? '',
      inputFormatters: [LengthLimitingTextInputFormatter(20)],
    ).then((newAlias) {
      if (newAlias == null) return;
      final trimmed = newAlias.trim();
      if (trimmed == (bean.alias ?? '')) return;
      // 更新历史账号
      bean.alias = trimmed.isEmpty ? null : trimmed;
      getIt<MultiAccountUserInfoViewModel>().save2HistoryAccount(bean);
      // 同步更新 tokenBean 的别名
      final tokenBeans = getIt<MultiAccountUserInfoViewModel>().tokenBeans;
      for (int i = 0; i < tokenBeans.length; i++) {
        if (tokenBeans[i].host == bean.host) {
          getIt<MultiAccountUserInfoViewModel>().updateToken(
            i,
            tokenBeans[i].host,
            tokenBeans[i].token,
            tokenBeans[i].useSecretLogined,
            trimmed.isEmpty ? null : trimmed,
          );
          break;
        }
      }
      "名称已更新".toast();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _hostController.removeListener(_refresh);
    _hostController.removeListener(_ensureHttpPrefix);
    _userNameController.removeListener(_refresh);
    _passwordController.removeListener(_refresh);
    _cIdController.removeListener(_refresh);
    _cSecretController.removeListener(_refresh);
    _hostController.dispose();
    _aliasController.dispose();
    _userNameController.dispose();
    _passwordController.dispose();
    _cIdController.dispose();
    _cSecretController.dispose();
    super.dispose();
  }

  bool isLoading = false;

  bool loginByUserName() {
    return true;
  }

  LoginHelper? helper;

  Future<void> login(String userName, String password) async {
    isLoading = true;
    setState(() {});

    helper = LoginHelper(
      _hostController.text,
      userName,
      password,
      rememberPassword,
      _aliasController.text,
      allowSelfSigned: _allowSelfSigned,
    );
    var response = await helper!.login(context);
    if (!mounted) return;
    _syncSelfSignedSwitch();
    dealLoginResponse(response);
  }

  /// 登录后把开关回写成本次登录实际生效的信任状态。
  ///
  /// 经确认弹窗为本账号放行时，开关要如实显示为已勾选：每次点登录都会按开关状态
  /// 重建连接，否则下一次点击又会以「不信任」发请求、再弹一次。
  /// 只看开关和当前连接，不看账号里保存的旧标记：用户取消勾选后在弹窗里点了
  /// 「取消」，不能被退出登录时保留下来的旧信任改回勾选，否则下一次点登录会
  /// 不经确认直接信任。
  void _syncSelfSignedSwitch() {
    final bool trusted = LoginHelper.trustToPersist(
      fromSwitch: _allowSelfSigned,
      http: SingleAccountPageState.ofHttp(context),
    );
    if (trusted == _allowSelfSigned) return;
    _allowSelfSigned = trusted;
    setState(() {});
  }

  void dealLoginResponse(int response) {
    if (response == LoginHelper.success) {
      if (widget.targetAccountIndex != null) {
        _finishAddAccount(widget.targetAccountIndex!);
      } else {
        final Size screen = MediaQuery.of(context).size;
        Navigator.of(context).pushReplacement(
          ContainerTransformRoute(
            sourceRect: Rect.fromLTWH(0, 0, screen.width, screen.height),
            background: const WallpaperBackground(cacheBlur: true),
            pageBackground: const Color(0xFF080A0D),
            pageBuilder: (context, animation) => const HomePage(),
          ),
        );
      }
    } else if (response == LoginHelper.failed) {
      loginFailed();
    } else {
      twoFact();
    }
  }

  /// 添加账号成功：把目标空槽位切到首页并设为当前账号。
  ///
  /// 当前添加页与账号切换页都位于旧槽位导航栈，切换后旧槽位被 IndexedStack
  /// 隐藏，再清理其路由栈；用户看到的是新账号首页。
  void _finishAddAccount(int targetIndex) {
    final String name = targetIndex.toString();
    if (getIt.isRegistered<GlobalKey<NavigatorState>>(instanceName: name)) {
      getIt<GlobalKey<NavigatorState>>(instanceName: name).currentState
          ?.pushReplacement(
            ContainerTransformRoute(
              sourceRect: Rect.fromLTWH(
                0,
                0,
                MediaQuery.of(context).size.width,
                MediaQuery.of(context).size.height,
              ),
              background: const WallpaperBackground(cacheBlur: true),
              pageBackground: const Color(0xFF080A0D),
              pageBuilder: (context, animation) => const HomePage(),
            ),
          );
    }
    context.findAncestorStateOfType<MultiAccountPageState>()?.updateIndex(
      targetIndex,
    );
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void loginFailed() {
    isLoading = false;
    loginKey.currentState?.forward();
    setState(() {});
  }

  bool canClickLoginBtn() {
    if (isLoading) return false;
    if (_hostController.text.isEmpty) return false;
    if (!loginByUserName()) {
      return _cIdController.text.isNotEmpty &&
          _cSecretController.text.isNotEmpty;
    } else {
      return _userNameController.text.isNotEmpty &&
          _passwordController.text.isNotEmpty;
    }
  }

  void twoFact() {
    showInputDialog(
      context,
      title: '两步验证',
      hintText: '请输入code',
      keyboardType: TextInputType.number,
    ).then((value) async {
      if (!mounted) return;
      if (value == null || value.isEmpty) {
        isLoading = false;
        setState(() {});
        return;
      }
      if (helper != null) {
        var response = await helper!.loginTwice(context, value);
        dealLoginResponse(response);
      } else {
        "状态异常，请重新点登录按钮".toast();
      }
    });
  }

  void selected(UserInfoBean result) {
    _hostController.text = result.host ?? "";
    if (result.useSecretLogined) {
      _cIdController.text = result.userName ?? "";
      _cSecretController.text = result.password ?? "";
      if (cardKey.currentState?.isFront ?? false) {
        WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
          cardKey.currentState?.toggleCard();
        });
      }
    } else {
      _userNameController.text = result.userName ?? "";
      _passwordController.text = result.password ?? "";
      if (!(cardKey.currentState?.isFront ?? false)) {
        WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
          cardKey.currentState?.toggleCard();
        });
      }
    }
    _aliasController.text = result.alias ?? "";
    _allowSelfSigned = result.allowSelfSigned;
    rememberPassword = true;
    setState(() {});
  }
}
