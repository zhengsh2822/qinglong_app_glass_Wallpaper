import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/highlight/selectable_code_view.dart';
import 'package:qinglong_app/base/ui/loading_widget.dart';
import 'package:qinglong_app/module/config/config_actions.dart';
import 'package:qinglong_app/module/config/config_bean.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'package:qinglong_app/utils/language_utils.dart';

class ConfigDetailPage extends ConsumerStatefulWidget {
  final ConfigBean bean;
  final String? content;

  const ConfigDetailPage({super.key, required this.bean, this.content});

  @override
  ConsumerState<ConfigDetailPage> createState() => _ConfigDetailPageState();
}

class _ConfigDetailPageState extends ConsumerState<ConfigDetailPage> {
  String? sourceContent;
  String? _pendingContent;
  Animation<double>? _routeAnimation;

  @override
  void initState() {
    super.initState();
    sourceContent = widget.content;
    if (sourceContent != null && sourceContent!.isNotEmpty) {
      isLoading = false;
    } else {
      // 转场一开始就发起请求，与容器展开动画并行；
      // 不再等动画结束才开始加载（那是打开大文件的主要延迟来源）
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadContent());
    }
  }

  @override
  Widget build(BuildContext context) {
    final _ = ref.watch(themeProvider);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.transparent,
      appBar: QlAppBar(
        canBack: true,
        title: widget.bean.title ?? "",
        actions: [
          CupertinoButton(
            color: Colors.transparent,
            padding: EdgeInsets.zero,
            onPressed: () async {
              hideKeyboardFocus();
              // 操作集与列表页长按共用同一弹层（编辑/分享/下载/删除）
              showConfigActions(
                context,
                bean: widget.bean,
                content: sourceContent,
                onContentChanged: (value) {
                  sourceContent = value;
                  setState(() {});
                },
                onDeleted: () => Navigator.of(context).pop(true),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15),
              child: Center(
                child: Icon(
                  Icons.more_horiz,
                  color: Theme.of(context).appBarTheme.iconTheme?.color,
                  size: 26,
                ),
              ),
            ),
          ),
        ],
      ),
      body:
          isLoading
              ? const Center(child: LoadingWidget())
              : SafeArea(
                top: false,
                bottom: false,
                child: SelectableCodeView(
                  source: sourceContent ?? "",
                  language: LanguageUtils.fromFileName(widget.bean.title ?? ""),
                ),
              ),
    );
  }

  Future<void> _loadContent() async {
    if (!mounted) return;
    HttpResponse<String> result = await SingleAccountPageState.ofApi(
      context,
    ).content(widget.bean.value!);
    if (!mounted) return;
    if (result.success && result.bean != null) {
      _applyContent(result.bean!);
    } else {
      result.message!.toast();
    }
  }

  /// 请求可能先于转场结束返回：先暂存，等展开动画完成后再一次性刷新，
  /// 避免内容构建与转场动画叠加导致掉帧（体感仍是转场结束即出内容）。
  void _applyContent(String content) {
    final Animation<double>? anim = ModalRoute.of(context)?.animation;
    if (anim != null && anim.status != AnimationStatus.completed) {
      _pendingContent = content;
      _routeAnimation = anim;
      anim.addStatusListener(_onRouteAnimStatus);
      return;
    }
    _setContent(content);
  }

  void _onRouteAnimStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _routeAnimation?.removeStatusListener(_onRouteAnimStatus);
    _routeAnimation = null;
    final String? content = _pendingContent;
    _pendingContent = null;
    if (content != null) {
      _setContent(content);
    }
  }

  void _setContent(String content) {
    if (!mounted) return;
    setState(() {
      sourceContent = content;
      isLoading = false;
    });
  }

  bool isLoading = true;

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteAnimStatus);
    EasyLoading.dismiss();
    super.dispose();
  }
}

Future<void> hideKeyboardFocus() async {
  FocusManager.instance.primaryFocus?.unfocus();
}
