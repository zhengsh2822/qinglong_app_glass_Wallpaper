import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_colors.dart';
import '../sp_const.dart';
import '../theme.dart';
import 'optimized_frosted_glass.dart';
import '../../utils/sp_utils.dart';
import 'package:qinglong_app/base/ui/copyable_selectable_text.dart';

class SearchCell extends ConsumerStatefulWidget {
  final TextEditingController controller;

  const SearchCell({super.key, required this.controller});

  @override
  ConsumerState createState() => _SearchCellState();
}

class _SearchCellState extends ConsumerState<SearchCell> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
  }

  void _onTextChanged() {
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveSigma = SpUtil.getDouble(spCardBlurSigma, defValue: 8);
    final theme = ref.watch(themeProvider);
    final bool isCyber = theme.themeMode == modeCyber;
    // 卡片纯色模式：模糊关闭时搜索框退化为纯色，无 BackdropFilter
    final bool solidMode = isCardSolidMode();
    final bool isDark = theme.themeMode == modeDark || isCyber;

    // 纯色模式背景：固定 100% 不透明（不跟随卡片不透明度调节），
    // 颜色仍可自定义（spCardSolidColor，-1 时浅色白/深色黑随壁纸深浅）
    final Color solidBgColor = (() {
      final custom = SpUtil.getInt(spCardSolidColor, defValue: -1);
      return custom >= 0 ? Color(custom) : (isDark ? Colors.black : Colors.white);
    })();

    final Color bgColor =
        isCyber ? const Color(0xFF12121A) : AppleColors.bgTertiary;
    final Color bgEndColor =
        isCyber ? const Color(0xFF12121A) : AppleColors.cardBgSolid;
    final Color borderColor =
        isCyber ? CyberColors.borderGlow : AppleColors.glassBorder;
    final Color textColor =
        isCyber ? CyberColors.titleWhite : AppleColors.textPrimary;
    final Color hintColor =
        isCyber ? CyberColors.descColor : AppleColors.textHint;
    final Color iconColor = isCyber ? CyberColors.cyan : AppleColors.textHint;

    final Widget box = Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: solidMode ? solidBgColor : null,
        gradient: solidMode
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  bgColor.withValues(alpha: isCyber ? 0.5 : 0.85),
                  bgEndColor.withValues(alpha: isCyber ? 0.5 : 0.85),
                ],
              ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderColor, width: isCyber ? 0.5 : 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(CupertinoIcons.search, size: 16, color: iconColor),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              contextMenuBuilder: copyableEditableTextMenu,
              controller: widget.controller,
              maxLines: 1,
              textAlign: TextAlign.left,
              textAlignVertical: TextAlignVertical.center,
              style: TextStyle(fontSize: 14, color: textColor),
              cursorColor: iconColor,
              decoration: InputDecoration(
                hintText: "搜索",
                hintStyle: TextStyle(fontSize: 14, color: hintColor),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              onSubmitted: (_) {
                FocusManager.instance.primaryFocus?.unfocus();
              },
            ),
          ),
          if (widget.controller.text.isNotEmpty)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                widget.controller.text = "";
              },
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Icon(
                  CupertinoIcons.clear_circled_solid,
                  size: 16,
                  color: iconColor,
                ),
              ),
            ),
        ],
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: solidMode
          ? box
          : BackdropFilter(
              filter:
                  ImageFilter.blur(sigmaX: effectiveSigma, sigmaY: effectiveSigma),
              child: box,
            ),
    );
  }
}
