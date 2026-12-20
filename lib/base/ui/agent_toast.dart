import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:qinglong_app/base/ui/keyboard_inset.dart';

/// 轻量浮动提示：不拦截点击、自动消失、可手动关闭。
///
/// 比 SnackBar 更适合「已保存」这类反馈：
/// - `IgnorePointer` 确保不挡住输入框/按钮的点击；
/// - 2 秒自动消失，也可点一下或调 [hide] 提前关闭；
/// - 浮在输入区上方，带圆角与淡入淡出，视觉更轻。
class AgentToast {
  AgentToast._();

  static OverlayEntry? _entry;
  static VoidCallback? _dismiss;

  static bool get isShowing => _entry != null;

  static void show(
    BuildContext context,
    String message, {
    IconData icon = Icons.check_circle_outline,
    Duration duration = const Duration(seconds: 2),
  }) {
    hide();
    if (!context.mounted) return;

    late final AnimationController controller;
    controller = AnimationController(
      vsync: _Ticker(),
      duration: const Duration(milliseconds: 180),
      reverseDuration: const Duration(milliseconds: 150),
    );

    late final OverlayEntry entry;

    void remove() {
      // 只允许移除当前这一条 toast：旧 toast 残留的延时回调不能清掉新 toast 的
      // 全局状态，否则新 toast 的 _entry 被误置空，其延时回调会直接 return，
      // 导致「获取模型失败」这类后弹出的提示永远不消失。
      if (!identical(_entry, entry)) return;
      _entry = null;
      _dismiss = null;
      controller.reverse().whenComplete(() {
        entry.remove();
        controller.dispose();
      });
    }

    _dismiss = remove;

    entry = OverlayEntry(
      builder: (ctx) {
        return Positioned(
          left: 24,
          right: 24,
          // 浮在输入区上方，不贴底、不遮挡输入框；键盘弹起时由
          // KeyboardAvoidingView 整体上移（MediaQuery.viewInsets 已被归零）
          bottom: 84,
          child: KeyboardAvoidingView(child: IgnorePointer(
            // 关键：完全不拦截点击，输入框/按钮照常可点
            child: FadeTransition(
              opacity: CurvedAnimation(parent: controller, curve: Curves.easeOut),
              child: Center(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: remove,
                    borderRadius: BorderRadius.circular(22),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.82),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(icon,
                              size: 16, color: Colors.white.withValues(alpha: 0.9)),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              message,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.95),
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          )),
        );
      },
    );

    _entry = entry;
    Overlay.of(context).insert(entry);
    controller.forward();

    Future<void>.delayed(duration, remove);
  }

  /// 提前关闭（输入框获取焦点、点击任意处等场景）。
  static void hide() => _dismiss?.call();
}

/// 极简 ticker，仅用于 Overlay 内的淡入淡出动画。
class _Ticker implements TickerProvider {
  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}
