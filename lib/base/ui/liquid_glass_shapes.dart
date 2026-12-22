import 'package:liquid_glass_easy/liquid_glass_easy.dart';

/// 液态玻璃胶囊形状工具 —— 苹果（浅色）/ 赛博两套视觉。
///
/// 对齐 demos/liquid_glass_easy/example/lib/tab_bar_page.dart 的
/// `_glassShape` / `_cyberShape`，供底部导航（home_page）与顶部 tab
/// （glass_segmented_tab）复用，避免两处重复定义。
///
/// 5.0 起 `LiquidGlassShape` 只保留轮廓（cornerStyle/cornerRadius/
/// clipQuality），边框光改由 `LiquidGlassStyle.specular / glow` 描述，
/// 所以这里同时提供两套主题的边框光常量（同一份数据只定义一次）。

/// 苹果风格胶囊轮廓（连续圆角 + 精确裁剪）。
LiquidGlassShape glassShape(double cornerRadius) =>
    LiquidGlassShape.continuousRoundedRectangle(
      cornerRadius: cornerRadius,
      clipQuality: LiquidGlassClipQuality.exact,
    );

/// 赛博风格胶囊轮廓（连续圆角 + 精确裁剪）。
LiquidGlassShape cyberShape(double cornerRadius) =>
    LiquidGlassShape.continuousRoundedRectangle(
      cornerRadius: cornerRadius,
      clipQuality: LiquidGlassClipQuality.exact,
    );

/// 苹果胶囊的高光（对齐 4.x：borderWidth 0.4、lightIntensity 1.3、
/// lightDirection 80°、OpticalBorder(borderSolidity 0.5)）。
/// 5.x thickness 是逻辑像素带宽：旧 borderWidth 0.4 × 5.4 = 2.16 实机偏细
/// （5.2 默认 5.0），按观感上调到 4.0。
const LiquidGlassLight glassSpecular = LiquidGlassLight.specular(
  thickness: 4.0,
  sharpness: 0.5,
  angle: 80,
  intensity: 1.3,
);

/// 苹果胶囊的柔光（对齐 4.x：borderWidth 0.4、lightDirection+90°、
/// ambientIntensity 1.0；旧 borderWidth 0.4 × 29.4 = 11.76）。
const LiquidGlassLight glassGlow = LiquidGlassLight.glow(
  thickness: 11.76,
  angle: 170,
  intensity: 1.0,
);

/// 赛博胶囊的高光（对齐 4.x：borderWidth 0.5、lightIntensity 1.0、
/// lightDirection 80°、OpticalBorder(borderSolidity 0.5)；0.5 × 5.4 = 2.7
/// 实机偏细，按观感上调到 4.5；2026-12-22 微调到 5.0 略增高光厚度）。
const LiquidGlassLight cyberSpecular = LiquidGlassLight.specular(
  thickness: 5.0,
  sharpness: 0.5,
  angle: 80,
  intensity: 1.0,
);

/// 赛博胶囊的柔光（对齐 4.x：borderWidth 0.5、lightDirection+90°、
/// ambientIntensity 1.0；0.5 × 29.4）。
const LiquidGlassLight cyberGlow = LiquidGlassLight.glow(
  thickness: 14.7,
  angle: 170,
  intensity: 1.0,
);
