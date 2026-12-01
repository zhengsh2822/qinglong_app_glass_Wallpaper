import 'package:material_ui/material_ui.dart';

/// 短页面滚动容器。
///
/// 与「存储清理」「IP 与代理」页保持完全一致的结构：
/// `ListView` + `AlwaysScrollableScrollPhysics` + 底部安全区留白。
/// 内容不足一屏时由系统过滚动（拉伸/回弹）处理，松手自动复位，
/// 不额外制造滚动范围，也不使用 Bouncing 位移。
class SpringScrollView extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const SpringScrollView({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding.add(
        EdgeInsets.only(
          bottom: MediaQuery.of(context).viewPadding.bottom + 30,
        ),
      ),
      children: [child],
    );
  }
}
