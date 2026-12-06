import 'dart:math';

import 'package:qinglong_app/utils/share_utils.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/app_colors.dart';
import 'package:qinglong_app/base/cupertino_sheet.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/routes.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/confirm_dialog.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_background.dart';
import 'package:qinglong_app/base/ui/highlight/selectable_code_view.dart';
import 'package:qinglong_app/base/ui/lazy_load_state.dart';
import 'package:qinglong_app/base/ui/loading_widget.dart';
import 'package:qinglong_app/base/ui/script_image_preview_page.dart';
import 'package:qinglong_app/module/task/add_task_page.dart';
import 'package:qinglong_app/module/task/task_bean.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'package:path/path.dart' as p;
import 'package:qinglong_app/utils/icloud_utils.dart';

import '../../../main.dart';
import '../../config/config_detail_page.dart';
import '../../home/system_bean.dart';
import 'script_upload_page.dart';
import 'script_history_page.dart';
import 'package:qinglong_app/base/ui/wallpaper_page_route.dart';

class ScriptDetailPage extends ConsumerStatefulWidget {
  final String title;
  final String? path;

  const ScriptDetailPage({super.key, required this.title, this.path});

  @override
  ConsumerState<ScriptDetailPage> createState() => _ScriptDetailPageState();
}

class _ScriptDetailPageState extends ConsumerState<ScriptDetailPage>
    with LazyLoadState<ScriptDetailPage> {
  String? content;

  List<Widget> actions = [];

  String getLanguageType(String title) {
    if (title.endsWith(".js")) {
      return 'javascript';
    }

    if (title.endsWith(".sh")) {
      return 'shell';
    }

    if (title.endsWith(".py")) {
      return 'python';
    }
    if (title.endsWith(".json")) {
      return 'json';
    }
    if (title.endsWith(".yaml")) {
      return 'yaml';
    }
    return "shell";
  }

  /// 二进制图片文件：不走文本加载链路（scriptDetail 按文本拉会得到乱码），
  /// body 直接换成图片预览
  bool get _isImageFile => isImageFileName(widget.title);

  @override
  void initState() {
    super.initState();
    actions.addAll([
      CupertinoSheer(
        title: "添加到任务",
        onTap: () {
          if (content == null || content!.isEmpty) {
            "未获取到脚本内容,请稍候重试".toast();
            return;
          }
          String command =
              "task ${widget.path}${(widget.path != null && widget.path!.isNotEmpty) ? p.separator : ""}${widget.title} ";
          String? cron = ScriptUploadPageState.getCronString(
            content!,
            widget.title,
          );

          Navigator.of(context).push(
            WallpaperPageRoute(
              builder:
                  (context) => AddTaskPage(
                    taskBean: TaskBean(
                      name: widget.title,
                      command: command,
                      schedule: cron,
                    ),
                    hideUploadFile: true,
                  ),
            ),
          );
        },
      ),
      addDivider(),
      // 2.23.0+ 面板支持脚本编辑历史（API 密钥方式无该路由，故一并排除）
      if (_supportsHistory()) ...[
        addDivider(),
        CupertinoSheer(title: "历史版本", onTap: _openHistory),
      ],
      addDivider(),
      CupertinoSheer(
        title: "编辑",
        onTap: () {
          if (content == null || content!.isEmpty) {
            "未获取到脚本内容,请稍候重试".toast();
            return;
          }
          Navigator.of(context)
              .pushNamed(
                Routes.routeScriptUpdate,
                arguments: {
                  "title": widget.title,
                  "path": widget.path,
                  "content": content,
                },
              )
              .then((value) {
                if (!mounted) return;
                if (value != null) {
                  content = value.toString();
                  setState(() {});
                } else {
                  // 编辑页保存后留在本页，返回时可能不带内容：重新拉取避免旧代码
                  loadData();
                }
              });
        },
      ),
      addDivider(),
      CupertinoSheer(
        title: "分享",
        onTap: () {
          // 脚本按文件分享（保留原文件名/扩展名），不走文本复制式分享
          ShareUtils.shareFileText(content ?? "", fileName: widget.title);
        },
      ),
      addDivider(),
      CupertinoSheer(
        title: "下载",
        onTap: () async {
          try {
            String name = "${Random().nextInt(40000)}_${widget.title}";
            await FileUtil(
              SingleAccountPageState.ofIndex(context),
            ).writeDownloadFile(name, content ?? "");
            "已写入Download/qinglong文件夹下,文件名$name".toast2();
          } catch (e) {
            e.toString().toast();
          }
        },
      ),
      addDivider(),
      CupertinoSheer(
        title: "删除",
        onTap: () async {
          HapticFeedback.mediumImpact();
          final bool cyber = ref.read(themeProvider).themeMode == modeCyber;

          if (cyber) {
            // 赛博模式：高斯模糊确认弹窗
            final confirmed = await showConfirmDialog(
              context,
              title: "确认删除",
              content: "确认删除该脚本吗",
              confirmLabel: "确定",
              danger: true,
            );
            if (confirmed != true) return;
            await _deleteScript();
          } else {
            // 非赛博模式：使用三模式通用 frosted glass 确认弹窗
            final confirmed = await showConfirmDialog(
              context,
              title: "确认删除",
              content: "确认删除该脚本吗",
              confirmLabel: "确定",
              danger: true,
            );
            if (confirmed != true) return;
            await _deleteScript();
          }
        },
      ),
    ]);
  }

  /// 删除脚本（提取公共逻辑，供赛博/非赛博弹窗共用）
  /// 面板是否支持脚本历史（2.23.0+ 且为账号密码登录）
  bool _supportsHistory() {
    try {
      if (SingleAccountPageState.ofUserInfo(context).useSecretLogined) {
        return false;
      }
      return getIt<SystemBean>(
        instanceName:
            (SingleAccountPageState.of(context)?.index ?? 0).toString(),
      ).isUpperVersion2_23_0();
    } catch (_) {
      return false;
    }
  }

  /// 打开历史版本页；恢复成功时同步页面内容
  Future<void> _openHistory() async {
    final dynamic value = await Navigator.of(context).push(
      WallpaperPageRoute(
        builder:
            (context) => ScriptHistoryPage(
              title: widget.title,
              path: widget.path,
            ),
        blurSigma: 6,
        blurTintColor: CyberColors.bg.withValues(alpha: 0.50),
      ),
    );
    if (!mounted) return;
    if (value is String && value != content) {
      content = value;
      setState(() {});
    }
  }

  Future<void> _deleteScript() async {
    SystemBean? systemBean;
    try {
      systemBean = getIt<SystemBean>(
        instanceName:
            (SingleAccountPageState.of(context)?.index ?? 0).toString(),
      );
    } catch (e) {
      systemBean = SystemBean(version: "2.10.13", fromAutoGet: false);
    }
    HttpResponse<NullResponse> result;
    if (systemBean.isUpperVersion2_14_5()) {
      result = await SingleAccountPageState.ofApi(
        context,
      ).delScriptNewVersion(widget.title, widget.path ?? "");
    } else {
      result = await SingleAccountPageState.ofApi(
        context,
      ).delScript(widget.title, widget.path ?? "");
    }
    if (!mounted) return;
    if (result.success) {
      "删除成功".toast();
      Navigator.of(context).pop(true);
    } else {
      result.message?.toast();
    }
  }

  @override
  void dispose() {
    EasyLoading.dismiss();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _ = ref.watch(themeProvider);
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;

    // 【CyberBackground套用位置】赛博模式下，CyberBackground作为根布局包裹Scaffold
    // Scaffold的backgroundColor设为Colors.transparent，让底层光影渐变透出来
    final Widget scaffold = Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor:
          isCyber
              ? Colors.transparent
              : ref.watch(themeProvider).themeColor.codeBgColor(),
      appBar: QlAppBar(
        canBack: true,
        backCall: () {
          Navigator.of(context).pop();
        },
        title: widget.title,
        // 图片预览时隐藏文本类操作（编辑/添加到任务均基于文本内容，对图片无意义）
        actions:
            _isImageFile
                ? []
                : [
                  CupertinoButton(
                    color: Colors.transparent,
                    padding: EdgeInsets.zero,
                    onPressed: () async {
                      await hideKeyboardFocus();
                      if (!context.mounted) return;
                      showMoreOperate(context, actions);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 15),
                      child: Center(
                        child: Icon(
                          Icons.more_horiz,
                          size: 26,
                          color:
                              isCyber
                                  ? CyberColors.cyan
                                  : Theme.of(
                                    context,
                                  ).appBarTheme.iconTheme?.color,
                        ),
                      ),
                    ),
                  ),
                ],
      ),
      body:
          _isImageFile
              ? ScriptImagePreviewBody(
                accountIndex: SingleAccountPageState.of(context)?.index ?? 0,
                fileName: widget.title,
                dirPath: widget.path,
              )
              : content == null
              ? Center(
                child: LoadingWidget(
                  color:
                      isCyber
                          ? CyberColors.cyan
                          : ref.watch(themeProvider).primaryColor,
                ),
              )
              : Container(
                color:
                    isCyber
                        ? Colors.transparent
                        : ref.watch(themeProvider).themeColor.codeBgColor(),
                child: SafeArea(
                  top: false,
                  bottom: false,
                  child: SelectableCodeView(
                    source: content ?? "",
                    language: getLanguageType(widget.title),
                  ),
                ),
              ),
    );

    // 赛博模式：CyberBackground包裹透明Scaffold，光影渐变穿透整个页面
    return isCyber ? CyberBackground(child: scaffold) : scaffold;
  }

  Future<void> loadData() async {
    HttpResponse<String> response = await SingleAccountPageState.ofApi(
      context,
    ).scriptDetail(widget.title, widget.path);

    if (response.success) {
      content = response.bean;
      setState(() {});
    } else {
      response.message?.toast();
    }
  }

  @override
  void onLazyLoad() {
    loadData();
  }
}
