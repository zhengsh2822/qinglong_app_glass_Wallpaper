import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/button.dart';
import 'package:qinglong_app/base/ui/copyable_selectable_text.dart';
import 'package:qinglong_app/base/ui/glass_text_field.dart';
import 'package:qinglong_app/base/ui/glow_sheet.dart';
import 'package:qinglong_app/base/ui/keyboard_inset.dart';
import 'package:qinglong_app/base/ui/spring_sheet.dart';
import 'package:qinglong_app/utils/extension.dart';

/// 两步验证启用弹层（对齐青龙面板「安全设置 → 两步验证」三步流程）。
///
/// 第一步：提示安装验证器 App
/// 第二步：生成秘钥，展示二维码 + 秘钥（可复制）
/// 第三步：输入 6 位验证码完成设置
///
/// 返回 true 表示启用成功。面板启用后会清空所有 token，
/// 调用方需要清本地登录态并退回登录页。
Future<bool?> showTwoFactorSheet(BuildContext context) {
  // 统一走弹簧弹层（弹出/关闭/拖拽松手/中途打断与其它底部弹层同款）
  return showSpringSheet<bool>(
    context: context,
    builder: (context) => const _TwoFactorSheet(),
  );
}

class _TwoFactorSheet extends ConsumerStatefulWidget {
  const _TwoFactorSheet();

  @override
  ConsumerState<_TwoFactorSheet> createState() => _TwoFactorSheetState();
}

class _TwoFactorSheetState extends ConsumerState<_TwoFactorSheet> {
  final TextEditingController _codeController = TextEditingController();

  String? _secret;
  String? _otpauthUrl;
  bool _loading = false;
  bool _submitting = false;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  /// 生成秘钥：面板返回 {secret, url}，url 为 otpauth 链接（用于渲染二维码）
  Future<void> _initSecret() async {
    if (_loading) return;
    setState(() => _loading = true);

    HttpResponse<String> response = await SingleAccountPageState.ofApi(context)
        .twoFactorInit();
    if (!mounted) return;
    setState(() => _loading = false);

    if (!response.success || response.bean == null) {
      (response.message ?? "生成秘钥失败").toast();
      return;
    }

    try {
      final Map<String, dynamic> data =
          jsonDecode(response.bean!) as Map<String, dynamic>;
      final String secret = data["secret"]?.toString() ?? "";
      final String url = data["url"]?.toString() ?? "";
      if (secret.isEmpty || url.isEmpty) {
        "面板返回数据异常".toast();
        return;
      }
      setState(() {
        _secret = secret;
        _otpauthUrl = url;
      });
    } catch (_) {
      "面板返回数据异常".toast();
    }
  }

  /// 提交验证码启用。面板验证码错误时仍返回 code 200，data 为 false
  Future<void> _active() async {
    final String code = _codeController.text.trim();
    if (code.length != 6) {
      "请输入 6 位验证码".toast();
      return;
    }
    if (_submitting) return;
    setState(() => _submitting = true);

    HttpResponse<String> response = await SingleAccountPageState.ofApi(context)
        .twoFactorActive(code);
    if (!mounted) return;
    setState(() => _submitting = false);

    if (!response.success) {
      (response.message ?? "启用失败").toast();
      return;
    }
    if (response.bean?.trim() != "true") {
      "验证码错误，请重新输入".toast();
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final Color titleColor = theme.themeColor.titleColor();
    final Color descColor = theme.themeColor.descColor();
    final FontWeight fw = FontWeight(ref.watch(textWeightProvider));

    // 键盘避让统一走 KeyboardAvoidingView（main.dart 全局把
    // MediaQuery.viewInsets 归零了，读 MediaQuery 拿不到键盘高度）
    return KeyboardAvoidingView(
      child: SpringSheetBody(
        child: GlowSheetContainer(
          isCyber: theme.themeMode == modeCyber,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DragHandle(isCyber: theme.themeMode == modeCyber),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "启用两步验证",
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: fw,
                          color: titleColor,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        "第一步：下载两步验证手机应用，例如 Google Authenticator、Microsoft Authenticator、Authy、1Password、LastPass Authenticator。",
                        style: TextStyle(
                          fontSize: 13,
                          color: descColor,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        "第二步：扫描下方二维码，或者手动输入秘钥。",
                        style: TextStyle(
                          fontSize: 13,
                          color: descColor,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (_secret == null) ...[
                        SizedBox(
                          width: double.infinity,
                          child: ButtonWidget(
                            title: _loading ? "生成中…" : "生成秘钥",
                            onTap: _initSecret,
                          ),
                        ),
                      ] else ...[
                        Center(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            color: Colors.white,
                            child: QrImageView(
                              data: _otpauthUrl!,
                              size: 180,
                              backgroundColor: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        CopyableSelectableText(
                          "秘钥：$_secret",
                          style: TextStyle(fontSize: 13, color: titleColor),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          "第三步：输入手机应用上的 6 位数字",
                          style: TextStyle(
                            fontSize: 13,
                            color: descColor,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        GlassTextField(
                          controller: _codeController,
                          hintText: "请输入 6 位验证码",
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(6),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: ButtonWidget(
                            title: _submitting ? "提交中…" : "完成设置",
                            onTap: _active,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        "启用后当前登录会失效，需要重新登录，登录时需输入验证码。",
                        style: TextStyle(
                          fontSize: 12,
                          color: descColor,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
