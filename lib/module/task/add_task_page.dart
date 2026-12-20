import 'package:material_ui/material_ui.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/commit_button.dart';
import 'package:path/path.dart' as p;
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/glass_text_field.dart';
import 'package:qinglong_app/base/ui/keyboard_inset.dart';
import 'package:qinglong_app/base/ui/lazy_load_state.dart';
import 'package:qinglong_app/base/upload_script_widget.dart';
import 'package:qinglong_app/module/others/scripts/script_upload_page.dart';
import 'package:qinglong_app/module/subscribe/add_subscribe_page.dart';
import 'package:qinglong_app/module/task/task_bean.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'package:qinglong_app/utils/utils.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/config_detail_page.dart';

class AddTaskPage extends ConsumerStatefulWidget {
  final TaskBean? taskBean;
  final bool hideUploadFile;

  const AddTaskPage({super.key, this.taskBean, required this.hideUploadFile});

  @override
  ConsumerState<AddTaskPage> createState() => _AddTaskPageState();
}

class _AddTaskPageState extends ConsumerState<AddTaskPage>
    with LazyLoadState<AddTaskPage> {
  late TaskBean taskBean;

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _commandController = TextEditingController();
  final TextEditingController _cronController = TextEditingController();

  /// 附加定时规则输入控制器（青龙 2.24+ 一任务多规则，Issue #3）
  final List<TextEditingController> _extraCronControllers = [];

  /// 青龙 2.25+ 调度选项：跳过重复触发 / 排队时限（秒）/ 重启补跑回看（秒）
  bool _skipIfPending = false;
  final TextEditingController _maxQueueWaitController = TextEditingController();
  final TextEditingController _catchupSecondsController =
      TextEditingController();

  FocusNode focusNode = FocusNode();

  /// 当前面板是否 2.25+（调度选项等新字段仅对新面板展示/提交）
  bool get _is25 => SingleAccountPageState.isPanel25(context);

  @override
  void initState() {
    super.initState();
    if (widget.taskBean != null) {
      taskBean = widget.taskBean!;
      _nameController.text = taskBean.name ?? "";
      _commandController.text = taskBean.command ?? "";
      _cronController.text = taskBean.schedule ?? "";
      // 编辑回填附加规则
      for (final String s in taskBean.extraSchedules ?? const []) {
        _extraCronControllers.add(TextEditingController(text: s));
      }
      // 2.25 调度选项回填（0 表示不限/关闭，不回填空文本）
      _skipIfPending = taskBean.skipIfPending ?? false;
      if (taskBean.maxQueueWait != null && taskBean.maxQueueWait! > 0) {
        _maxQueueWaitController.text = taskBean.maxQueueWait.toString();
      }
      if (taskBean.catchupSeconds != null && taskBean.catchupSeconds! > 0) {
        _catchupSecondsController.text = taskBean.catchupSeconds.toString();
      }
    } else {
      taskBean = TaskBean();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
        title:
            (taskBean.sId == null || taskBean.sId!.isEmpty) ? "新增任务" : "编辑任务",
      ),
      body: KeyboardAvoidingView(child: SingleChildScrollView(
        primary: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 15),
                  const TitleWidget("名称", required: true),
                  const SizedBox(height: 10),
                  GlassTextField(
                    focusNode: focusNode,
                    controller: _nameController,
                    hintText: "请输入名称",
                    maxLines: 3,
                    minLines: 1,
                    textAlignVertical: TextAlignVertical.center,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 15),
                  const TitleWidget("命令", required: true),
                  const SizedBox(height: 10),
                  GlassTextField(
                    controller: _commandController,
                    hintText: "请输入命令",
                    maxLines: 4,
                    minLines: 1,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 15),
                  const TitleWidget("定时规则", required: true),
                  const SizedBox(height: 10),
                  GlassTextField(
                    controller: _cronController,
                    hintText: "可选，多个命令用换行分隔",
                    minLines: 1,
                    textAlignVertical: TextAlignVertical.center,
                  ),
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: () async {
                      try {
                        var cron = _cronController.text.replaceAll(" ", "_");
                        await launchUrl(
                          Uri.tryParse("https://crontab.guru/#$cron")!,
                        );
                      } catch (e) { /* ignore: failure is non-critical */ }
                    },
                    child: Text(
                      "在线测试",
                      style: TextStyle(
                        fontSize: 12,
                        color: ref.watch(themeProvider).primaryColor,
                      ),
                    ),
                  ),
                  // ── 附加定时规则（动态列表，仿网页版「新增定时规则」）──
                  const SizedBox(height: 20),
                  const TitleWidget("附加定时规则"),
                  const SizedBox(height: 10),
                  ...List.generate(_extraCronControllers.length, (i) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: GlassTextField(
                              controller: _extraCronControllers[i],
                              hintText: "秒(可选) 分 时 天 月 周",
                              minLines: 1,
                              textAlignVertical: TextAlignVertical.center,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.remove_circle_outline),
                            color: Colors.redAccent,
                            tooltip: "删除该规则",
                            onPressed: () {
                              setState(() {
                                _extraCronControllers.removeAt(i).dispose();
                              });
                            },
                          ),
                        ],
                      ),
                    );
                  }),
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        _extraCronControllers.add(TextEditingController());
                      });
                    },
                    child: Text(
                      "+ 新增定时规则",
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: ref.watch(themeProvider).primaryColor,
                      ),
                    ),
                  ),
                  // ── 青龙 2.25+ 调度选项（并发排队 / 跳过重复 / 重启补跑）──
                  if (_is25) ...[
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const TitleWidget("跳过重复触发"),
                              const SizedBox(height: 4),
                              Text(
                                "上一次触发仍在排队或运行时，跳过新的触发",
                                style: TextStyle(
                                  fontSize: 12,
                                  color:
                                      ref
                                          .watch(themeProvider)
                                          .themeColor
                                          .descColor(),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Transform.scale(
                          scale: 0.8,
                          child: Switch(
                            value: _skipIfPending,
                            onChanged: (v) {
                              setState(() => _skipIfPending = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 15),
                    const TitleWidget("排队时限（秒）"),
                    const SizedBox(height: 10),
                    GlassTextField(
                      controller: _maxQueueWaitController,
                      hintText: "0 或留空表示不限，最大 86400",
                      keyboardType: TextInputType.number,
                      minLines: 1,
                      textAlignVertical: TextAlignVertical.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      "排队等待超过该时长仍未开始执行时跳过本次触发",
                      style: TextStyle(
                        fontSize: 12,
                        color: ref.watch(themeProvider).themeColor.descColor(),
                      ),
                    ),
                    const SizedBox(height: 15),
                    const TitleWidget("重启补跑回看（秒）"),
                    const SizedBox(height: 10),
                    GlassTextField(
                      controller: _catchupSecondsController,
                      hintText: "0 或留空表示关闭，最大 86400",
                      keyboardType: TextInputType.number,
                      minLines: 1,
                      textAlignVertical: TextAlignVertical.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      "面板重启后补跑该时长内最近一次错过的触发",
                      style: TextStyle(
                        fontSize: 12,
                        color: ref.watch(themeProvider).themeColor.descColor(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 30),
                  Visibility(
                    visible: !widget.hideUploadFile,
                    child: UploadScriptWidget(
                      key: fileKey,
                      nameCallBack: (name) async {
                        _nameController.text = name ?? "";
                        if (name == null || name.isEmpty) {
                          _commandController.text = "";
                          _cronController.text = "";
                        } else {
                          String command =
                              "task ${fileKey.currentState?.scriptPath}${(fileKey.currentState != null && fileKey.currentState!.scriptPath.isNotEmpty) ? p.separator : ""}${fileKey.currentState?.getFileName()}";

                          _commandController.text = command;

                          String data =
                              await fileKey.currentState?.file
                                  ?.readAsString() ??
                              "";

                          _cronController.text =
                              ScriptUploadPageState.getCronString(data, name) ??
                              "";
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      )),
    );
  }

  GlobalKey<UploadScriptWidgetState> fileKey = GlobalKey();

  void submit() async {
    if (_nameController.text.isEmpty) {
      "任务名称不能为空".toast();
      return;
    }
    if (_commandController.text.isEmpty) {
      "命令不能为空".toast();
      return;
    }
    if (_cronController.text.isEmpty) {
      "定时规则不能为空".toast();
      return;
    }

    // 附加规则轻量校验：非空行须为 5 或 6 段（秒可选）cron 表达式，
    // 空行静默丢弃（网页版 required 逻辑的宽松版）
    for (final TextEditingController c in _extraCronControllers) {
      final String s = c.text.trim();
      if (s.isEmpty) continue;
      final int fields = s.split(RegExp(r"\s+")).length;
      if (fields != 5 && fields != 6) {
        "附加规则格式有误：$s（应为 分 时 天 月 周，秒可选）".toast();
        return;
      }
    }

    // 2.25 调度选项：0~86400 整数，留空按 0（不限/关闭）处理
    if (_is25) {
      final String qw = _maxQueueWaitController.text.trim();
      if (qw.isNotEmpty) {
        final int? v = int.tryParse(qw);
        if (v == null || v < 0 || v > 86400) {
          "排队时限应为 0~86400 的整数".toast();
          return;
        }
      }
      final String cu = _catchupSecondsController.text.trim();
      if (cu.isNotEmpty) {
        final int? v = int.tryParse(cu);
        if (v == null || v < 0 || v > 86400) {
          "重启补跑回看应为 0~86400 的整数".toast();
          return;
        }
      }
    }

    commitReal();
  }

  /// 新建任务 503（PendingCronInstall）时响应体带 `{data:{id, saved:false}}`：
  /// 任务已入库，只是调度规则暂时未注册成功（服务端会继续重试），返回任务 id
  String? _pendingInstallId(HttpResponse<dynamic> response) {
    if (response.code != 503) return null;
    final dynamic data = response.extra?['data'];
    if (data is Map && data['id'] != null) return data['id'].toString();
    return null;
  }

  void commitReal() async {
    try {
      hideKeyboardFocus();
      if (fileKey.currentState != null && fileKey.currentState!.file != null) {
        String content = await fileKey.currentState!.file!.readAsString();
        if (!mounted) return;
        HttpResponse<NullResponse> responseS =
            await SingleAccountPageState.ofApi(context).addScript(
              fileKey.currentState?.getFileName() ??
                  _commandController.text.split(" ").last,
              fileKey.currentState?.scriptPath ?? "",
              content,
            );
        if (!responseS.success) {
          responseS.message?.toast();
          return;
        }
      }

      taskBean.name = _nameController.text;
      taskBean.command = _commandController.text.trim();
      taskBean.schedule = _cronController.text.trim();
      // 附加规则：丢弃空行；编辑场景总是全量提交（含空=清空），新增场景
      // 无附加规则时不带字段
      final List<String> extras = _extraCronControllers
          .map((c) => c.text.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      taskBean.extraSchedules = extras;
      final bool is25 = _is25;
      final int? maxQueueWait =
          is25 && _maxQueueWaitController.text.trim().isNotEmpty
              ? int.tryParse(_maxQueueWaitController.text.trim())
              : null;
      final int? catchupSeconds =
          is25 && _catchupSecondsController.text.trim().isNotEmpty
              ? int.tryParse(_catchupSecondsController.text.trim())
              : null;
      if (is25) {
        taskBean.skipIfPending = _skipIfPending;
        taskBean.maxQueueWait = maxQueueWait;
        taskBean.catchupSeconds = catchupSeconds;
      }

      await EasyLoading.show(status: "提交中");
      if (!mounted) return;
      HttpResponse<NullResponse> response = await SingleAccountPageState.ofApi(
        context,
      ).addTask(
        _nameController.text,
        _commandController.text.trim(),
        _cronController.text.trim(),
        id: taskBean.id,
        nId: taskBean.nId,
        extraSchedules: extras,
        skipIfPending: is25 ? _skipIfPending : null,
        maxQueueWait: maxQueueWait,
        catchupSeconds: catchupSeconds,
      );
      await EasyLoading.dismiss();
      if (!mounted) return;
      final String? pendingId = _pendingInstallId(response);
      if (response.success || pendingId != null) {
        final bool editing =
            widget.taskBean?.sId != null && widget.taskBean!.sId!.isNotEmpty;
        if (pendingId != null) {
          // 2.25+：任务已入库但调度规则暂未注册成功，服务端会自动重试同步
          "任务已保存，规则待同步（调度稍后自动重试）".toast();
          taskBean.saved = false;
          if (taskBean.id == null) {
            taskBean.id = int.tryParse(pendingId);
            if (taskBean.sId == null || taskBean.sId!.isEmpty) {
              taskBean.sId = pendingId;
            }
          }
        } else {
          (editing ? "修改成功" : "新增成功").toast();
        }
        ref
            .read(
              SingleAccountPageState.ofTaskProvider(context)(
                getProviderName(context),
              ),
            )
            .updateBean(context, taskBean);
        // 编辑：留在本页继续调整；新增：返回列表避免再次提交重复创建
        if (!editing) Navigator.of(context).pop();
      } else {
        response.message?.toast();
      }
    } catch (e) {
      e.toString().toast();
      EasyLoading.dismiss();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _commandController.dispose();
    _cronController.dispose();
    _maxQueueWaitController.dispose();
    _catchupSecondsController.dispose();
    for (final TextEditingController c in _extraCronControllers) {
      c.dispose();
    }
    focusNode.dispose();
    super.dispose();
  }

  @override
  void onLazyLoad() {
    if (widget.hideUploadFile) {
      focusNode.requestFocus();
    }
  }
}
