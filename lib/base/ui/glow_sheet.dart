import 'package:material_ui/material_ui.dart';
import 'package:qinglong_app/base/app_colors.dart';
import 'package:qinglong_app/base/ui/app_corner.dart';

/// 高光内发光底部弹层容器（与 CapsuleGlowCard 同设计语言）
///
/// 用于底部弹层（ActionSheet / 选择器 / 输入弹窗等）：
/// - 苹果：纯色 #F7F7F7 + 纯白边框 + 浅灰顶部高光 + 纯白内发光
///   + 外阴影（底部弹层阴影向上 offset(0,-4)）
/// - 赛博：深色 cardBg + 青色发光边框(alpha 0.2) + 青色顶部高光
///   + 青色内发光 + 青色外发光
class GlowSheetContainer extends StatelessWidget {
  final bool isCyber;
  final Widget child;

  const GlowSheetContainer({
    super.key,
    required this.isCyber,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final List<BoxShadow> glow;
    final Color bg;
    final BorderSide border;

    if (isCyber) {
      bg = CyberColors.cardBg;
      border = BorderSide(
        color: CyberColors.cyan.withValues(alpha: 0.2),
        width: 1,
      );
      glow = [
        // 顶部青色高光（内发光）
        BoxShadow(
          color: CyberColors.cyan.withValues(alpha: 0.16),
          blurRadius: 2.5,
          spreadRadius: 0.2,
          offset: const Offset(0, -1),
        ),
        // 底部青色内发光
        BoxShadow(
          color: CyberColors.cyan.withValues(alpha: 0.07),
          blurRadius: 8,
          spreadRadius: 0.4,
          offset: const Offset(0, 2),
        ),
        // 青色外发光
        BoxShadow(
          color: CyberColors.cyan.withValues(alpha: 0.03),
          blurRadius: 14,
          spreadRadius: 0.5,
        ),
      ];
    } else {
      bg = const Color(0xFFF7F7F7); // 未置顶卡片纯色
      border = BorderSide(color: Colors.white, width: 1);
      glow = [
        // 顶部浅灰高光（内发光）
        BoxShadow(
          color: const Color(0xFFF2F2F4).withValues(alpha: 0.20),
          blurRadius: 2.5,
          spreadRadius: 0.2,
          offset: const Offset(0, -1),
        ),
        // 底部纯白内发光
        BoxShadow(
          color: Colors.white.withValues(alpha: 0.16),
          blurRadius: 8,
          spreadRadius: 0.4,
          offset: const Offset(0, 2),
        ),
        // 外阴影（底部弹层阴影向上）
        BoxShadow(
          color: const Color(0x0F000000),
          blurRadius: 12,
          offset: const Offset(0, -4),
        ),
      ];
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(
        shape: appCornerBorder(radius: 18, side: border),
        color: bg,
        shadows: glow,
      ),
      child: child,
    );
  }
}

/// 顶部圆角拖拽条（底部弹层通用）
class DragHandle extends StatelessWidget {
  final bool isCyber;

  const DragHandle({super.key, required this.isCyber});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 4,
      margin: const EdgeInsets.only(top: 10, bottom: 6),
      decoration: BoxDecoration(
        color:
            isCyber
                ? CyberColors.cyan.withValues(alpha: 0.4)
                : Colors.black.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
