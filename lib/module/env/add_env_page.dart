import 'package:material_ui/material_ui.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/commit_button.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/ui/glass_text_field.dart';
import 'package:qinglong_app/base/ui/keyboard_inset.dart';
import 'package:qinglong_app/base/ui/lazy_load_state.dart';
import 'package:qinglong_app/base/ui/selection_follow_text_field.dart';
import 'package:qinglong_app/module/env/env_bean.dart';
import 'package:qinglong_app/module/home/system_bean.dart';
import 'package:qinglong_app/utils/extension.dart';

import '../../main.dart';
import '../config/config_detail_page.dart';
import '../subscribe/add_subscribe_page.dart';

class AddEnvPage extends ConsumerStatefulWidget {
  final EnvBean? envBean;

  /// 是否为复制模式：预填原变量字段，但新建不带 id 的 EnvBean（走"新增"而非"编辑"）
  final bool isCopy;

  const AddEnvPage({super.key, this.envBean, this.isCopy = false});

  @override
  ConsumerState<AddEnvPage> createState() => _AddEnvPageState();
}

class _AddEnvPageState extends ConsumerState<AddEnvPage>
    with LazyLoadState<AddEnvPage> {
  late EnvBean envBean;

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _valueController = TextEditingController();
  final TextEditingController _remarkController = TextEditingController();
  FocusNode focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.isCopy) {
      // 复制模式：新建空 EnvBean（不带 id/sId，保证走新增），仅预填原变量字段
      // name 自动加 _copy 后缀：青龙后端 name+value 为联合唯一索引（compositeIndex），
      // 若 name/value 完全相同会违反唯一约束导致创建失败，改名后才能保存副本
      envBean = EnvBean();
      final String? rawName = widget.envBean?.name;
      _nameController.text =
          (rawName == null || rawName.isEmpty) ? "" : "${rawName}_copy";
      _valueController.text = widget.envBean?.value ?? "";
      _remarkController.text = widget.envBean?.remarks ?? "";
    } else if (widget.envBean != null) {
      envBean = widget.envBean!;
      _nameController.text = envBean.name ?? "";
      _valueController.text = envBean.value ?? "";
      _remarkController.text = envBean.remarks ?? "";
    } else {
      envBean = EnvBean();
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
        title: envBean.name == null ? "新增环境变量" : "编辑环境变量",
      ),
      body: KeyboardAvoidingView(child: SingleChildScrollView(
        child: SizedBox(
          height: MediaQuery.of(context).size.height - kToolbarHeight,
          child: Column(
            mainAxisSize: MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(
                      height: 15,
                    ),
                    const TitleWidget(
                      "名称",
                      required: true,
                    ),
                    const SizedBox(
                      height: 10,
                    ),
                    GlassTextField(
                      focusNode: (envBean.sId == null || envBean.sId!.isEmpty) ? focusNode : null,
                      controller: _nameController,
                      hintText: "请输入名称",
                      // 固定单行：输入框不随字符数撑高
                      maxLines: 1,
                      minLines: 1,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(
                      height: 15,
                    ),
                    const TitleWidget(
                      "值",
                      required: true,
                    ),
                    const SizedBox(
                      height: 10,
                    ),
                    SelectionFollowTextField(
                      debugLabel: 'AddEnvPage:值',
                      focusNode: (envBean.sId == null || envBean.sId!.isEmpty) ? null : focusNode,
                      controller: _valueController,
                      // 随内容增长，最多 4 行；超过后在框内滚动，不再继续撑高
                      maxLines: 4,
                      minLines: 1,
                      decoration: const InputDecoration(
                        hintText: "请输入值",
                      ),
                      autofocus: false,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(
                      height: 15,
                    ),
                    const TitleWidget(
                      "备注",
                    ),
                    const SizedBox(
                      height: 10,
                    ),
                    GlassTextField(
                      // 固定单行：超出内容左右滑动查看
                      maxLines: 1,
                      minLines: 1,
                      controller: _remarkController,
                      hintText: "请输入备注",
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      )),
    );
  }

  void submit() async {
    try {
      if (_nameController.text.isEmpty) {
        "名称不能为空".toast();
        return;
      }
      if (_valueController.text.isEmpty) {
        "值不能为空".toast();
        return;
      }
      // 青龙 2.25+：环境变量名称不可使用任务运行控制保留名 / 非法字符
      // （后端写操作会返回 400「环境变量名称不可使用」，这里提前拦截）
      final bool is25 = getIt<SystemBean>(
        instanceName:
            (SingleAccountPageState.of(context)?.index ?? 0).toString(),
      ).isUpperVersion2_25_0();
      if (is25 && !EnvBean.isAllowedTaskEnvName(_nameController.text)) {
        "环境变量名称不可使用（不能以 QL/BASH_/NODE_ 等保留前缀开头）".toast();
        return;
      }
      hideKeyboardFocus();

      envBean.name = _nameController.text;
      envBean.value = _valueController.text;
      envBean.remarks = _remarkController.text;

      await EasyLoading.show(status: " 提交中");
      if (!mounted) return;
      HttpResponse<NullResponse> response = await SingleAccountPageState.ofApi(context).addEnv(
        _nameController.text,
        _valueController.text,
        _remarkController.text,
        id: envBean.id,
        nId: envBean.nId,
      );
      await EasyLoading.show(status: " 提交中");
      if (!mounted) return;
      if (envBean.sId != null && envBean.sId!.isNotEmpty) {
        await SingleAccountPageState.ofApi(context).enableEnv(
          [envBean.sId!],
        );
      }
      await EasyLoading.dismiss();
      if (!mounted) return;
      if (response.success) {
        final bool editing = envBean.sId != null && envBean.sId!.isNotEmpty;
        (editing
                ? "修改成功${envBean.status == 1 ? ",并自动启用" : ""}"
                : "新增成功")
            .toast();
        // 编辑：留在本页继续调整；新增：接口不返回新记录 ID，返回列表避免重复新增
        if (!editing) Navigator.of(context).pop();
      } else {
        (response.message ?? "").toast();
      }
    } catch (e) {
      EasyLoading.dismiss();
    }
  }

  @override
  void dispose() {
    focusNode.dispose();
    super.dispose();
  }

  @override
  void onLazyLoad() {
    focusNode.requestFocus();
  }
}
