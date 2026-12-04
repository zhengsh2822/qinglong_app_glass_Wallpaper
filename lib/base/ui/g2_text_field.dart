import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:qinglong_app/base/ui/app_corner.dart';
import 'package:qinglong_app/base/ui/copyable_selectable_text.dart';

/// G2 连续曲率输入框（纯色填充，非毛玻璃）
///
/// Flutter 的 [InputDecoration.border] 只接受 [InputBorder]（圆弧），
/// 无法直接使用 [RoundedSuperellipseBorder]。这里把 TextField 边框设为
/// none，由外层 [ShapeDecoration] + [appCornerBorder] 绘制 G2 描边，
/// 聚焦时描边高亮，供登录页、输入弹窗等场景统一使用。
class G2TextField extends StatefulWidget {
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hintText;
  final TextStyle? hintStyle;
  final TextStyle? style;

  /// 字段标题：渲染在输入框上方（与项目其他表单字段一致）
  final String? labelText;
  final TextStyle? labelStyle;
  final Widget? suffixIcon;
  final int? maxLines;
  final int? minLines;
  final TextAlignVertical? textAlignVertical;
  final bool obscureText;
  final bool autofocus;
  final bool enabled;
  final TextInputType? keyboardType;
  final TextAlign textAlign;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;
  final Color fillColor;
  final Color borderColor;
  final Color focusColor;
  final double radius;
  final double borderWidth;
  final double focusBorderWidth;
  final EdgeInsets padding;

  const G2TextField({
    super.key,
    this.controller,
    this.focusNode,
    this.hintText,
    this.hintStyle,
    this.style,
    this.labelText,
    this.labelStyle,
    this.suffixIcon,
    this.maxLines,
    this.minLines,
    this.textAlignVertical,
    this.obscureText = false,
    this.autofocus = false,
    this.enabled = true,
    this.keyboardType,
    this.textAlign = TextAlign.start,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction,
    required this.fillColor,
    required this.borderColor,
    required this.focusColor,
    this.radius = 14,
    this.borderWidth = 1,
    this.focusBorderWidth = 1.5,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
  });

  @override
  State<G2TextField> createState() => _G2TextFieldState();
}

class _G2TextFieldState extends State<G2TextField> {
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
  void didUpdateWidget(covariant G2TextField oldWidget) {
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
    final bool focused = _focusNode.hasFocus;
    final ShapeBorder shape = appCornerBorder(
      radius: widget.radius,
      style: AppCornerStyle.continuous,
      side: BorderSide(
        color: focused ? widget.focusColor : widget.borderColor,
        width: focused ? widget.focusBorderWidth : widget.borderWidth,
      ),
    );

    final Widget field = Container(
      decoration: ShapeDecoration(shape: shape, color: widget.fillColor),
      padding: widget.padding,
      child: TextField(
        contextMenuBuilder: copyableEditableTextMenu,
        controller: widget.controller,
        focusNode: _focusNode,
        obscureText: widget.obscureText,
        autofocus: widget.autofocus,
        enabled: widget.enabled,
        keyboardType: widget.keyboardType,
        textAlign: widget.textAlign,
        textAlignVertical: widget.textAlignVertical,
        maxLines: widget.maxLines,
        minLines: widget.minLines,
        inputFormatters: widget.inputFormatters,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        textInputAction: widget.textInputAction,
        style: widget.style,
        decoration: InputDecoration(
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          hintText: widget.hintText,
          hintStyle: widget.hintStyle,
          suffixIcon: widget.suffixIcon,
          contentPadding: EdgeInsets.zero,
          isDense: true,
        ),
      ),
    );

    if (widget.labelText == null) return field;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.labelText!, style: widget.labelStyle),
        const SizedBox(height: 6),
        field,
      ],
    );
  }
}
