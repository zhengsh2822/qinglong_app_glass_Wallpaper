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
    _sync();
  }

  @override
  void didChangeMetrics() => _sync();

  void _sync() {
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
    final double bottom = _inset + widget.extraBottom;
    if (bottom <= 0) return widget.child;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: widget.child,
    );
  }
}
