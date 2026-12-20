import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/ui/lazy_load_state.dart';
import 'package:qinglong_app/base/ui/loading_widget.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'base_viewmodel.dart';
import 'ui/button.dart';

class BaseStateWidget<T extends BaseViewModel> extends ConsumerStatefulWidget {
  final Widget Function(WidgetRef context, T value, Widget? child) builder;
  final ChangeNotifierProvider<T> model;
  final Widget? child;
  final Function(T)? onReady;
  final Function(T)? onPre;
  final bool lazyLoad;

  const BaseStateWidget({
    super.key,
    required this.builder,
    required this.model,
    this.child,
    this.onReady,
    this.onPre,
    this.lazyLoad = true,
  });

  @override
  ConsumerState<BaseStateWidget<T>> createState() => _BaseStateWidgetState<T>();
}

class _BaseStateWidgetState<T extends BaseViewModel>
    extends ConsumerState<BaseStateWidget<T>>
    with LazyLoadState<BaseStateWidget<T>> {
  @override
  Widget build(BuildContext context) {
    var viewModel = ref.watch<T>(widget.model);
    if (viewModel.failedToast != null) {
      WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
        (viewModel.failedToast ?? "").toast();
        viewModel.clearToast();
      });
    }
    if (viewModel.currentState == PageState.content) {
      return widget.builder(ref, viewModel, widget.child);
    }

    if (viewModel.currentState == PageState.loading) {
      return Container(
        alignment: Alignment.center,
        child: const LoadingWidget(),
      );
    }

    if (viewModel.currentState == PageState.failed) {
      // 视图模型没带原因时兜底，别只剩一个光秃秃的「重试」
      final String reason = (viewModel.failReason ?? "").trim().isEmpty
          ? "加载失败"
          : viewModel.failReason!;
      return Container(
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 15,
              ),
              child: Text(
                reason,
                style: TextStyle(
                  color: ref.watch(themeProvider).customSecondaryTextColor,
                  fontSize: 12,
                ),
              ),
            ),
            const SizedBox(
              height: 15,
            ),
            SizedBox(
              width: 100,
              child: ButtonWidget(
                onTap: () => _retry(viewModel),
                title: "重试",
              ),
            ),
          ],
        ),
      );
    }

    if (viewModel.currentState == PageState.empty) {
      return Container(
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 15,
              ),
              child: Text(
                "暂无数据",
                style: TextStyle(
                  color: ref.watch(themeProvider).customSecondaryTextColor,
                  fontSize: 12,
                ),
              ),
            ),
            const SizedBox(
              height: 5,
            ),
            SizedBox(
              width: 100,
              child: ButtonWidget(
                onTap: () => _retry(viewModel),
                title: "重试",
              ),
            ),
          ],
        ),
      );
    }

    return Container();
  }

  /// 失败态 / 空态的「重试」。
  void _retry(T viewModel) {
    SingleAccountPageState.retry(
      context,
      () => viewModel.retry(context, showLoading: true),
    );
  }

  @override
  void onLazyLoad() {
    if (widget.onReady != null && widget.lazyLoad) {
      widget.onReady!(ref.read<T>(widget.model));
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.onPre != null) {
      widget.onPre!(ref.read<T>(widget.model));
    }
    if (!widget.lazyLoad) {
      WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
        if (widget.onReady != null) {
          widget.onReady!(ref.read<T>(widget.model));
        }
      });
    }
  }
}
