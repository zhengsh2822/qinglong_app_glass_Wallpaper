import 'package:material_ui/material_ui.dart';
import 'package:qinglong_app/base/sp_const.dart';
import 'package:qinglong_app/utils/sp_utils.dart';

class AppColors {
  static const Color danger = Color(0xffEA4D3E);
  static const Color warning = Color(0xffF19A39);
  static const Color success = Color(0xff5D5E70);
  static const Color purple = Color(0xffA356D6);
  static const Color greyText = Color(0xff999999);
  static const Color greyBg = Color(0xffF7F7F7);
  static const Color divider = Color(0xffE0E0E0);
  static const Color dividerDark = Color(0xff444444);
}

/// 赛博终端配色方案（即 App 的深色模式）
///
/// 中性色一律不带色相：早期版本沿用了一套带蓝紫底调的深色（#0A0A0F / #12121A /
/// #1A1A2E / #4A4A5E / #E0E0FF / #8888AA），在 OLED 上整屏发紫。页面里不要再用
/// 色值字面量拼深色底，统一引用这里的常量。
class CyberColors {
  /// 页面底色：纯黑（OLED 纯黑，不发光）
  static const Color bg = Color(0xFF000000);

  /// 卡片背景（不带模糊，纯色保证列表滚动性能）
  static const Color cardBg = Color(0xFF121212);

  /// 比卡片再抬一级的深色面：置顶卡片 / 分段控件未选中 / 日志行底
  static const Color surfaceRaised = Color(0xFF1A1A1A);

  /// 赛博青色 - 主色
  static const Color cyan = Color(0xFF00F0FF);

  /// 荧光绿 - 成功状态
  static const Color neonGreen = Color(0xFF00FF94);

  /// 警告红 - 失败状态
  static const Color neonRed = Color(0xFFFF3B5C);

  /// 警告黄 - 暂停/停止状态
  static const Color neonYellow = Color(0xFFFFB800);

  /// 待机灰（输入框默认边框等）
  static const Color idleGray = Color(0xFF4A4A4A);

  /// 提示灰（底部导航未选中文案/图标颜色）
  static const Color hintGray = Color(0xFF808080);

  /// 网格线颜色
  static const Color gridLine = Color(0x14FFFFFF);

  /// 边框微光
  static const Color borderGlow = Color(0x3300F0FF);

  /// 卡片描边（统一所有卡片边缘，浅色/深色通用）：50% 透明度青色，
  /// 提升边缘清晰度，防止毛玻璃卡片在壁纸上"糊"成一团
  static const Color cardStroke = Color(0x8000F0FF);

  /// 主字体颜色（标题/任务名）
  /// 优先读 SP[spPrimaryTextColor] 自定义颜色，未设置（-1）默认白色 FFFFFF
  static Color get titleWhite {
    final custom = SpUtil.getInt(spPrimaryTextColor, defValue: -1);
    if (custom >= 0) return Color(custom);
    return const Color(0xFFFFFFFF);
  }

  /// 次字体颜色（时间/描述/命令）
  /// 优先读 SP[spSecondaryTextColor] 自定义颜色，未设置（-1）默认 9A9A9A
  static Color get descColor {
    final custom = SpUtil.getInt(spSecondaryTextColor, defValue: -1);
    if (custom >= 0) return Color(custom);
    return const Color(0xFF9A9A9A);
  }

  /// 等宽字体族（使用系统monospace字体，无需额外依赖）
  static const String monoFont = 'monospace';
}

/// Apple UI Design 配色与样式常量
/// 主色 #00cccc，遵循 iOS HIG 标准色板
class AppleColors {
  // ===== 间距 =====
  static const double spaceSm = 8.0;
  static const double spaceMd = 16.0;
  static const double spaceLg = 24.0;

  // ===== 圆角 =====
  static const double radiusSmall = 8.0;

  /// 胶囊形输入框圆角
  static const double radiusInput = 24.0;
  static const double radiusButton = 12.0;
  static const double radiusCard = 18.0;

  // ===== 背景色 =====
  /// 主背景（页面 scaffold）
  static const Color bgPrimary = Color(0xFFF9F9F9);

  /// 卡片/内容背景
  static const Color bgSecondary = Color(0xFFFFFFFF);

  /// 三级背景（分段控件等）
  static const Color bgTertiary = Color(0xFFF2F2F7);

  // ===== 文字色 =====
  static const Color textPrimary = Color(0xFF000000);
  static const Color textSecondary = Color(0x993C3C43);
  static const Color textTertiary = Color(0x4D3C3C43);

  // ===== 主色 =====
  static const Color accent = Color(0xFF00CCCC);

  // ===== 卡片装饰 =====
  static const Color cardBorder = Color(0xFFE5E5EA);
  static const Color cardShadow = Color(0x1A000000);

  /// 卡片纯色背景
  static const Color cardBgSolid = Color(0xFFFFFFFF);

  /// 玻璃效果边框
  static const Color glassBorder = Color(0xFFE5E5EA);

  /// 提示文字颜色
  static const Color textHint = Color(0x993C3C43);
}
