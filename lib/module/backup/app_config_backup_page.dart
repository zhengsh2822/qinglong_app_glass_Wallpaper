import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/button.dart';
import 'package:qinglong_app/base/ui/confirm_dialog.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_background.dart';
import 'package:qinglong_app/base/ui/glass_card.dart';
import 'package:qinglong_app/base/ui/lazy_load_state.dart';
import 'package:qinglong_app/base/ui/settings_widgets.dart';
import 'package:qinglong_app/base/ui/spring_scroll_view.dart';
import 'package:qinglong_app/utils/app_config_backup.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'package:qinglong_app/utils/file_picker_utils.dart';
import 'package:share_plus/share_plus.dart';

/// App 配置备份页：账号连接信息 + 本地界面设置的加密导出/导入。
/// 不依赖青龙登录态，登录页也可直接调用 [showAppConfigImportFlow]。
class AppConfigBackupPage extends ConsumerStatefulWidget {
  const AppConfigBackupPage({super.key});

  @override
  ConsumerState<AppConfigBackupPage> createState() =>
      _AppConfigBackupPageState();
}

class _AppConfigBackupPageState extends ConsumerState<AppConfigBackupPage>
    with LazyLoadState<AppConfigBackupPage> {
  bool _busy = false;

  @override
  void onLazyLoad() {}

  @override
  Widget build(BuildContext context) {
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    final Color descColor = ref.watch(themeProvider).themeColor.descColor();
    final Widget scaffold = Scaffold(
      backgroundColor: Colors.transparent,
      appBar: QlAppBar(title: "App 配置备份"),
      body: SpringScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 15),
              const SectionHeader(
                title: "备份内容",
                padding: EdgeInsets.symmetric(horizontal: 15),
              ),
              const SizedBox(height: 5),
              GlassCard(
                margin: EdgeInsets.zero,
                padding: const EdgeInsets.all(15),
                child: Text(
                  "账号信息（域名 / 用户名 / 别名 / Token）\n"
                  "本地设置（主题、壁纸、字体、模糊、卡片样式、WebDAV、单实例等）\n"
                  "AI 助手（模型与密钥、场景授权、MCP 配置、会话记录）\n"
                  "京东助手（账号、面板绑定、Cookie / Token）\n\n"
                  "不含青龙面板数据。\n"
                  "未登录状态也能导出和导入，备份文件全程加密。",
                  style: TextStyle(fontSize: 13, height: 1.6, color: descColor),
                ),
              ),
              const SizedBox(height: 25),
              ButtonWidget(
                title: _busy ? "处理中…" : "导出 App 配置",
                enabled: !_busy,
                onTap: _export,
              ),
              const SizedBox(height: 12),
              ButtonWidget(
                title: "从备份导入",
                enabled: !_busy,
                onTap: () async {
                  setState(() => _busy = true);
                  await showAppConfigImportFlow(context);
                  if (mounted) setState(() => _busy = false);
                },
              ),
              const SizedBox(height: 18),
              Text(
                "导入成功后建议重启 App，主题、壁纸等界面设置会完全生效。",
                style: TextStyle(fontSize: 12, color: descColor),
              ),
              const SizedBox(height: 30),
            ],
          ),
        ),
      ),
    );
    return isCyber ? CyberBackground(child: scaffold) : scaffold;
  }

  Future<void> _export() async {
    final String? pass = await showInputDialog(
      context,
      title: "设置备份口令",
      content: "备份文件用该口令加密，导入时必须输入，请牢记。",
      hintText: "至少 4 位",
      obscureText: true,
      confirmLabel: "开始导出",
    );
    if (!mounted || pass == null) return;
    if (pass.trim().length < 4) {
      "口令至少 4 位".toast();
      return;
    }
    setState(() => _busy = true);
    try {
      final bytes = await AppConfigBackup.exportBytes(pass.trim());
      final name = AppConfigBackup.suggestFileName();
      // 走系统「另存为」，由用户选择下载目录/网盘等可访问位置
      final status = await FilePickerUtils.saveFile(name: name, bytes: bytes);
      if (!mounted) return;
      if (status == "saved") {
        await showConfirmDialog(
          context,
          title: "导出成功",
          content: "加密备份已保存到你选择的位置。\n文件名：$name",
          cancelLabel: null,
          confirmLabel: "知道了",
        );
      } else if (status == "unsupported") {
        // 非 Android 平台兜底：写入临时文件后走分享面板
        final file = await AppConfigBackup.writeTempFile(bytes, name);
        if (!mounted) return;
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: "application/octet-stream")],
            text: "青龙客户端 App 配置备份（加密）",
          ),
        );
      } else if (status == "error") {
        "导出失败，请重试".toast();
      }
      // canceled：用户主动取消保存，不额外提示
    } catch (e) {
      if (mounted) "导出失败：$e".toast();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// 未登录可用的「选择文件 → 输入口令 → 恢复」流程。
/// 返回是否导入成功。登录页与 App 配置备份页共用。
Future<bool> showAppConfigImportFlow(BuildContext context) async {
  final FilePickerResult? picked = await FilePickerUtils.pickFile();
  if (picked?.path == null) return false;
  if (!context.mounted) return false;

  final String? pass = await showInputDialog(
    context,
    title: "输入备份口令",
    content: "请输入导出 App 配置时设置的加密口令。",
    hintText: "加密口令",
    obscureText: true,
    confirmLabel: "开始导入",
  );
  if (pass == null || pass.isEmpty) return false;

  try {
    await AppConfigBackup.restoreFromFile(picked!.path!, pass);
    if (!context.mounted) return true;
    await showConfirmDialog(
      context,
      title: "导入成功",
      content: "账号与本地设置已恢复。\n主题、壁纸等界面设置需重启 App 后完全生效。",
      cancelLabel: null,
      confirmLabel: "知道了",
    );
    return true;
  } catch (e) {
    if (context.mounted) "导入失败：口令错误或文件损坏".toast();
    return false;
  }
}
