import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/commit_button.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/routes.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/button.dart';
import 'package:qinglong_app/base/ui/confirm_dialog.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_background.dart';
import 'package:qinglong_app/base/ui/glass_card.dart';
import 'package:qinglong_app/base/ui/keyboard_inset.dart';
import 'package:qinglong_app/base/ui/lazy_load_state.dart';
import 'package:qinglong_app/module/login/user_bean.dart';
import 'package:qinglong_app/module/others/two_factor_sheet.dart';
import 'package:qinglong_app/module/subscribe/add_subscribe_page.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'package:qinglong_app/base/ui/copyable_selectable_text.dart';

class UpdatePasswordPage extends ConsumerStatefulWidget {
  const UpdatePasswordPage({super.key});

  @override
  ConsumerState<UpdatePasswordPage> createState() => _UpdatePasswordPageState();
}

class _UpdatePasswordPageState extends ConsumerState<UpdatePasswordPage>
    with LazyLoadState<UpdatePasswordPage> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _passwordAgainController =
      TextEditingController();

  FocusNode focusNode = FocusNode();

  /// 两步验证状态：null = 无法读取（老面板 / 应用密钥登录）
  bool? _twoFactorActivated;
  bool _loadingTwoFactor = true;

  @override
  void initState() {
    super.initState();
    // 首帧就开始读状态，不等入场转场结束：通常转场结束时按钮已就绪，
    // 不会出现「进入页面后按钮才补出来」的割裂感（focus 仍延迟到转场后）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadTwoFactorStatus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    final Widget scaffold = Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      appBar: QlAppBar(
        canBack: true,
        actions: [
          CommitButton(
            onTap: () {
              submit();
            },
          ),
        ],
        title: "修改用户名密码",
      ),
      body: KeyboardAvoidingView(child: SingleChildScrollView(
        primary: true,
        child: Column(
          children: [
            GlassCard(
              margin: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 15),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    const SizedBox(height: 15),
                    const TitleWidget("用户名", required: true),
                    const SizedBox(height: 10),
                    TextField(
                      contextMenuBuilder: copyableEditableTextMenu,
                      focusNode: focusNode,
                      controller: _nameController,
                      decoration: const InputDecoration(hintText: "请输入用户名"),
                      autofocus: false,
                    ),
                    const SizedBox(height: 15),
                    const TitleWidget("新密码", required: true),
                    const SizedBox(height: 10),
                    TextField(
                      contextMenuBuilder: copyableEditableTextMenu,
                      obscureText: true,
                      controller: _passwordController,
                      maxLines: 1,
                      decoration: const InputDecoration(hintText: "请输入新密码"),
                      autofocus: false,
                    ),
                    const SizedBox(height: 15),
                    const TitleWidget("再次输入新密码", required: true),
                    const SizedBox(height: 10),
                    TextField(
                      contextMenuBuilder: copyableEditableTextMenu,
                      obscureText: true,
                      maxLines: 1,
                      controller: _passwordAgainController,
                      decoration: const InputDecoration(hintText: "再次输入新密码"),
                      autofocus: false,
                    ),
                    const SizedBox(height: 15),
                  ],
                ),
              ),
            ),
            _buildTwoFactorCard(),
          ],
        ),
      )),
    );
    return isCyber ? CyberBackground(child: scaffold) : scaffold;
  }

  void submit() async {
    if (_nameController.text.isEmpty) {
      "用户名不能为空".toast();
      return;
    }
    if (_passwordController.text.isEmpty ||
        _passwordAgainController.text.isEmpty) {
      "密码不能为空".toast();
      return;
    }

    if (_passwordAgainController.text != _passwordController.text) {
      "两次输入的密码不一致".toast();
      return;
    }

    commitReal();
  }

  void commitReal() async {
    String name = _nameController.text;
    String password = _passwordController.text;
    HttpResponse<NullResponse> response = await SingleAccountPageState.ofApi(
      context,
    ).updatePassword(name, password);
    if (!mounted) return;

    if (response.success) {
      "更新成功".toast();

      if (!SingleAccountPageState.ofUserInfo(context).useSecretLogined) {
        SingleAccountPageState.ofUserInfo(context).updateUserName(
          SingleAccountPageState.ofUserInfo(context).host ?? "",
          name,
          password,
          false,
          // 使用 rawAlias 避免把 host 当作 alias 保存到历史账号
          SingleAccountPageState.ofUserInfo(context).rawAlias,
        );
      }
      Navigator.of(context)
          .pushNamedAndRemoveUntil(Routes.routeLogin, (route) => false);
    } else {
      response.message?.toast();
    }
  }

  /// 读取面板两步验证状态（GET /api/user）
  Future<void> _loadTwoFactorStatus() async {
    if (SingleAccountPageState.ofUserInfo(context).useSecretLogined) {
      // 应用密钥登录没有 /api/user 权限，无法操作两步验证
      if (!mounted) return;
      setState(() {
        _loadingTwoFactor = false;
        _twoFactorActivated = null;
      });
      return;
    }

    HttpResponse<UserBean> response = await SingleAccountPageState.ofApi(
      context,
    ).user();
    if (!mounted) return;
    setState(() {
      _loadingTwoFactor = false;
      _twoFactorActivated = response.success
          ? (response.bean?.twoFactorActivated ?? false)
          : null;
    });
  }

  Future<void> _enableTwoFactor() async {
    if (SingleAccountPageState.ofUserInfo(context).useSecretLogined) {
      "应用密钥登录的账号不支持两步验证".toast();
      return;
    }

    final bool? ok = await showTwoFactorSheet(context);
    if (!mounted) return;
    if (ok == true) {
      "两步验证已启用，请重新登录".toast();
      _exitToLogin();
    }
  }

  Future<void> _disableTwoFactor() async {
    final bool? confirmed = await showConfirmDialog(
      context,
      title: '确认关闭两步验证吗?',
      content: '关闭后当前登录会失效，需要重新登录。',
      danger: true,
      confirmLabel: '关闭',
    );
    if (!mounted) return;
    if (confirmed != true) return;

    HttpResponse<String> response = await SingleAccountPageState.ofApi(context)
        .twoFactorDeactivate();
    if (!mounted) return;
    if (response.success && response.bean?.trim() == "true") {
      "两步验证已关闭，请重新登录".toast();
      _exitToLogin();
    } else {
      (response.message ?? "关闭失败").toast();
    }
  }

  /// 面板启用/关闭两步验证都会清空所有 token，需清本地登录态并退回登录页
  void _exitToLogin() {
    SingleAccountPageState.ofUserInfo(context).updateToken(
      SingleAccountPageState.of(context)?.index ?? 0,
      SingleAccountPageState.ofUserInfo(context).host,
      "",
      false,
      SingleAccountPageState.ofUserInfo(context).rawAlias,
    );
    Navigator.of(context)
        .pushNamedAndRemoveUntil(Routes.routeLogin, (route) => false);
  }

  Widget _buildTwoFactorCard() {
    final theme = ref.watch(themeProvider);
    final Color descColor = theme.themeColor.descColor();
    final bool? activated = _twoFactorActivated;
    final String statusText = _loadingTwoFactor
        ? "读取中…"
        : activated == null
        ? "无法读取状态"
        : (activated ? "已启用" : "未启用");

    return GlassCard(
      margin: const EdgeInsets.fromLTRB(15, 0, 15, 15),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 15),
            Row(
              children: [
                const Expanded(child: TitleWidget("两步验证")),
                Text(
                  statusText,
                  style: TextStyle(
                    fontSize: 13,
                    color: activated == true ? theme.primaryColor : descColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              "启用后，登录面板时需要输入验证器 App 生成的 6 位验证码。",
              style: TextStyle(fontSize: 12, color: descColor, height: 1.5),
            ),
            const SizedBox(height: 12),
            // 按钮常驻（加载中显示“读取中…”置灰），保证卡片高度稳定，
            // 不会出现状态读完后按钮才出现、卡片突然变高的跳变。
            SizedBox(
              width: double.infinity,
              child: ButtonWidget(
                title:
                    _loadingTwoFactor
                        ? "读取中…"
                        : (activated == true ? "关闭两步验证" : "启用两步验证"),
                isDestructive: activated == true,
                enabled: !_loadingTwoFactor && activated != null,
                onTap: activated == true ? _disableTwoFactor : _enableTwoFactor,
              ),
            ),
            const SizedBox(height: 15),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _passwordController.dispose();
    _passwordAgainController.dispose();
    focusNode.dispose();
    super.dispose();
  }

  @override
  void onLazyLoad() {
    // 只保留焦点（转场结束后再弹键盘）；两步验证状态已在 initState 首帧读取
    focusNode.requestFocus();
  }
}
