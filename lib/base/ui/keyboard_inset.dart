import 'package:flutter/widgets.dart';

/// 真实键盘高度（逻辑像素，底部 inset）。
///
/// main.dart 在 MaterialApp.builder 里把 MediaQuery.viewInsets 归零了
/// （键盘动画期间 viewInsets 逐帧变化会让整棵子树 rebuild，见 main.dart 注释），
/// 所以任何需要键盘高度的地方都**不能**读 `MediaQuery.of(context).viewInsets`，
/// 必须走这里从 View 取原始值。
///
/// 注意：`View.viewInsets` 是物理像素，直接用会把避让量放大 devicePixelRatio 倍，
/// 必须经 [MediaQueryData.fromView] 转换。
double keyboardInsetOf(BuildContext context) =>
    MediaQueryData.fromView(View.of(context)).viewInsets.bottom;

/// 键盘避让容器：底部按真实键盘高度留白，把内容整体顶到键盘上方。
///
/// 页面/弹层只要把它包在 `Scaffold.body`（或弹层内容）外面即可：
/// ```dart
/// body: KeyboardAvoidingView(child: SingleChildScrollView(...)),
/// ```
///
/// 只在自身 State 里监听 `didChangeMetrics`，键盘动画期间仅重建本组件的
/// [Padding]（child 是同一个 widget 实例，子树不会重建），与 main.dart
/// 归零 viewInsets 的性能初衷一致。
class KeyboardAvoidingView extends StatefulWidget {
  const KeyboardAvoidingView({
    super.key,
    required this.child,
    this.extraBottom = 0,
  });

  final Widget child;

  /// 额外底部留白（键盘收起时也生效），一般不需要。
  final double extraBottom;

  @override
  State<KeyboardAvoidingView> createState() => _KeyboardAvoidingViewState();
}

class _KeyboardAvoidingViewState extends State<KeyboardAvoidingView>
    with WidgetsBindingObserver {
  double _inset = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 依赖就绪后取一次初始值（键盘已弹起时新建的弹层/页面直接带上避让）。
    // 此处元素紧接着就会 build，直接赋值即可，不能调 setState（build 期间调用会断言）。
    _inset = keyboardInsetOf(context);
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final double next = keyboardInsetOf(context);
    if ((next - _inset).abs() < 0.01) return;
    setState(() => _inset = next);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 必须始终返回同一层结构（Padding 不能时有时无）：键盘高度 0 → 非 0 时若
    // 从「直接返回 child」切到「Padding(child)」，框架会 deactivate 原 child 元素
    // 并重新 inflate，整棵子树重建 → 输入框 EditableTextState 被销毁、焦点丢失，
    // 表现为「键盘弹起后秒退」。始终包一层 Padding 后，键盘动画期间只有 Padding
    // 自己的 padding 变化，child 是同一个 widget 实例，子树完全不动。
    return Padding(
      padding: EdgeInsets.only(bottom: _inset + widget.extraBottom),
      child: widget.child,
    );
  }
}
