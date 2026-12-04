import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/app_colors.dart';
import 'package:qinglong_app/base/sp_const.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/app_corner.dart';
import 'package:qinglong_app/base/ui/optimized_frosted_glass.dart';
import 'package:qinglong_app/utils/sp_utils.dart';
import 'package:qinglong_app/base/ui/copyable_selectable_text.dart';

/// 毛玻璃输入框（G2 连续曲率圆角矩形）
///
/// 统一封装：OptimizedFrostedGlass + G2 圆角矩形描边。
/// 输入框嵌在卡片/弹层（本身是圆角矩形）里，用 14 的圆角矩形比胶囊更协调；
/// 胶囊圆角仅保留给独立的顶部搜索框（SearchCell）。
/// 描边比卡片更细（0.5 vs 1.0），聚焦（选中）状态描边高亮为主题色/青色。
class GlassTextField extends ConsumerStatefulWidget {
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hintText;
  final int? maxLines;
  final int? minLines;
  final bool autofocus;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextAlignVertical? textAlignVertical;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onEditingComplete;
  final TextInputAction? textInputAction;
  final TextStyle? style;
  final EdgeInsets padding;
  final List<TextInputFormatter>? inputFormatters;

  const GlassTextField({
    super.key,
    this.controller,
    this.focusNode,
    this.hintText,
    this.maxLines,
    this.minLines,
    this.autofocus = false,
    this.obscureText = false,
    this.keyboardType,
    this.textAlignVertical,
    this.onChanged,
    this.onEditingComplete,
    this.textInputAction,
    this.style,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    this.inputFormatters,
  });

  @override
  ConsumerState<GlassTextField> createState() => _GlassTextFieldState();
}

class _GlassTextFieldState extends ConsumerState<GlassTextField> {
  // 外部未传 focusNode 时内部自建（复用外部则无需管理生命周期）
  FocusNode? _internalFocusNode;

  FocusNode get _focusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant GlassTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode?.removeListener(_onFocusChanged);
      widget.focusNode?.removeListener(_onFocusChanged);
      _focusNode.addListener(_onFocusChanged);
    }
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _internalFocusNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeProvider).themeMode;
    final isDark = themeMode == modeDark || themeMode == modeCyber;
    final bool isCyber = themeMode == modeCyber;
    // 与卡片同色系描边，但宽度更细（0.5 vs 卡片 1.0）
    final borderColor =
        isDark ? CyberColors.borderGlow : AppleColors.cardBorder;
    // 聚焦（选中）高亮色：cyber 青色 / 非 cyber 主题色
    final focusColor = isCyber ? CyberColors.cyan : AppleColors.accent;
    // 输入框圆角：14 的 G2 连续曲率圆角矩形（卡片 18 / 按钮 12 之间），
    // 嵌在矩形卡片/弹层里比胶囊更协调；胶囊只用于独立搜索框 SearchCell
    const radius = 14.0;
    final BorderRadius br = BorderRadius.circular(radius);
    final bool focused = _focusNode.hasFocus;
    final ShapeBorder shape = appCornerBorder(
      borderRadius: br,
      style: AppCornerStyle.continuous,
      side: BorderSide(
        color: focused ? focusColor : borderColor,
        width: focused ? 1 : 0.5,
      ),
    );

    // 卡片模糊：SP 有设置时覆盖默认 sigma（用户在设置页调节）
    final effectiveSigma = SpUtil.getDouble(spCardBlurSigma, defValue: 4);

    return OptimizedFrostedGlass(
      sigma: effectiveSigma,
      borderRadius: br,
      cornerStyle: AppCornerStyle.continuous,
      child: Container(
        decoration: ShapeDecoration(shape: shape),
        padding: widget.padding,
        child: TextField(
          contextMenuBuilder: copyableEditableTextMenu,
          controller: widget.controller,
          focusNode: _focusNode,
          maxLines: widget.maxLines,
          minLines: widget.minLines,
          autofocus: widget.autofocus,
          obscureText: widget.obscureText,
          keyboardType: widget.keyboardType,
          textAlignVertical: widget.textAlignVertical,
          onChanged: widget.onChanged,
          onEditingComplete: widget.onEditingComplete,
          textInputAction: widget.textInputAction,
          style: widget.style,
          inputFormatters: widget.inputFormatters,
          decoration: InputDecoration(
            hintText: widget.hintText,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.zero,
            isDense: true,
          ),
        ),
      ),
    );
  }
}
