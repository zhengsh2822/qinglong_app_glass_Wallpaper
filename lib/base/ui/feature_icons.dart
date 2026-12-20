import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qinglong_app/base/app_colors.dart';
import 'package:qinglong_app/base/theme.dart';

/// 「我的」页顶部 4 个入口图标的矢量实现（双色轻质感，代码生成、无图片资源）。
///
/// 与定稿 demo（demo_trend_and_icons.html）的 48×48 viewBox 坐标 1:1 对应：
/// 主色描边 + 浅填充面层 + 弱强调叠层 + 右下角徽章；颜色随主题自动切换：
/// - 赛博深色：描边 CyberColors.cyan(#00F0FF)、强调 #7CF8FF、徽章底色 CyberColors.cardBg(#121212)
/// - 浅色主题：描边 theme.primaryColor(#00CCCC)、强调 #009B9F、徽章底色 #F3F3F6（贴近胶囊卡底色）
enum AppFeatureIcon { dashboard, subscribe, script, dependency }

class FeatureIconView extends ConsumerWidget {
  final AppFeatureIcon icon;
  final double size;

  const FeatureIconView(this.icon, {super.key, this.size = 28});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final bool isCyber = theme.themeMode == modeCyber;
    final Color stroke = isCyber ? CyberColors.cyan : theme.primaryColor;
    final _IconColors colors = _IconColors(
      stroke: stroke,
      accent: isCyber ? const Color(0xFF7CF8FF) : const Color(0xFF009B9F),
      fill: stroke.withValues(alpha: 0.14),
      fillStrong: stroke.withValues(alpha: isCyber ? 0.24 : 0.22),
      soft: stroke.withValues(alpha: isCyber ? 0.28 : 0.24),
      badgeBg: isCyber ? CyberColors.cardBg : const Color(0xFFF3F3F6),
    );
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _FeatureIconPainter(icon, colors)),
    );
  }
}

class _IconColors {
  final Color stroke;
  final Color accent;
  final Color fill;
  final Color fillStrong;
  final Color soft;
  final Color badgeBg;

  const _IconColors({
    required this.stroke,
    required this.accent,
    required this.fill,
    required this.fillStrong,
    required this.soft,
    required this.badgeBg,
  });
}

class _FeatureIconPainter extends CustomPainter {
  final AppFeatureIcon icon;
  final _IconColors colors;

  const _FeatureIconPainter(this.icon, this.colors);

  Paint _stroke(
    Color c,
    double w, {
    StrokeCap cap = StrokeCap.butt,
    StrokeJoin join = StrokeJoin.miter,
  }) =>
      Paint()
        ..color = c
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = cap
        ..strokeJoin = join;

  Paint _fill(Color c) => Paint()
    ..color = c
    ..style = PaintingStyle.fill;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.width.clamp(0.0, double.infinity) / 48.0;
    canvas.save();
    canvas.scale(s);
    switch (icon) {
      case AppFeatureIcon.dashboard:
        _drawDashboard(canvas);
        break;
      case AppFeatureIcon.subscribe:
        _drawSubscribe(canvas);
        break;
      case AppFeatureIcon.script:
        _drawScript(canvas);
        break;
      case AppFeatureIcon.dependency:
        _drawDependency(canvas);
        break;
    }
    canvas.restore();
  }

  /// 1) 仪表盘：浅填充圆底 + 背景弧/进度弧 + 指针 + 轴心 + 刻度点
  void _drawDashboard(Canvas c) {
    final Color stroke = colors.stroke;
    // 浅填充圆底 + 外描边
    c.drawCircle(const Offset(24, 24), 18, _fill(colors.fill));
    c.drawCircle(const Offset(24, 24), 18, _stroke(stroke, 2.4));
    // 弧：圆心 (24,24)、半径 13.2；起点 (13.5,32) 在左下
    final Rect arcRect = Rect.fromCircle(
      center: const Offset(24, 24),
      radius: 13.2,
    );
    final double startA = math.atan2(32 - 24, 13.5 - 24);
    double sweepTo(double ex, double ey) {
      double sw = math.atan2(ey - 24, ex - 24) - startA;
      while (sw <= 0) {
        sw += 2 * math.pi;
      }
      return sw;
    }

    // 背景弧（弱强调）
    c.drawArc(
      arcRect,
      startA,
      sweepTo(34.5, 32),
      false,
      _stroke(colors.soft, 2.8, cap: StrokeCap.round),
    );
    // 进度弧（主色）
    c.drawArc(
      arcRect,
      startA,
      sweepTo(31.8, 13.6),
      false,
      _stroke(stroke, 2.8, cap: StrokeCap.round),
    );
    // 指针
    c.drawLine(
      const Offset(22.8, 25.4),
      const Offset(30.8, 17.6),
      _stroke(colors.accent, 2.8, cap: StrokeCap.round),
    );
    // 轴心
    c.drawCircle(const Offset(24, 25.5), 3.2, _fill(stroke));
    c.drawCircle(const Offset(24, 25.5), 1.2, _fill(colors.badgeBg));
    // 刻度点
    c.drawCircle(
      const Offset(24, 11.2),
      1.15,
      _fill(stroke.withValues(alpha: 0.7)),
    );
    c.drawCircle(
      const Offset(13.2, 22.5),
      1.15,
      _fill(stroke.withValues(alpha: 0.55)),
    );
    c.drawCircle(
      const Offset(34.8, 22.5),
      1.15,
      _fill(stroke.withValues(alpha: 0.55)),
    );
  }

  /// 2) 订阅管理：主卡 + 后叠层卡 + 书签旗 + 两行内容 + 右下对勾徽章
  void _drawSubscribe(Canvas c) {
    final Color stroke = colors.stroke;
    // 后叠层卡（弱强调）
    final RRect back = RRect.fromRectAndRadius(
      const Rect.fromLTWH(14.5, 6.5, 21, 27.5),
      const Radius.circular(4.5),
    );
    c.drawRRect(back, _fill(colors.soft));
    // 主卡
    final RRect main = RRect.fromRectAndRadius(
      const Rect.fromLTWH(9.5, 9.5, 23, 29.5),
      const Radius.circular(5),
    );
    c.drawRRect(main, _fill(colors.fill));
    c.drawRRect(main, _stroke(stroke, 2.4));
    // 书签旗（填充 + 细描边，圆角连接）
    final Path ribbon = Path()
      ..moveTo(15.5, 9.5)
      ..lineTo(15.5, 22.2)
      ..lineTo(19.5, 19.3)
      ..lineTo(23.5, 22.2)
      ..lineTo(23.5, 9.5)
      ..close();
    c.drawPath(ribbon, _fill(stroke));
    c.drawPath(ribbon, _stroke(stroke, 1.4, join: StrokeJoin.round));
    // 内容线
    c.drawLine(
      const Offset(15, 27.5),
      const Offset(27, 27.5),
      _stroke(stroke.withValues(alpha: 0.9), 2.2, cap: StrokeCap.round),
    );
    c.drawLine(
      const Offset(15, 32.5),
      const Offset(22.5, 32.5),
      _stroke(stroke.withValues(alpha: 0.6), 2.2, cap: StrokeCap.round),
    );
    // 右下对勾徽章
    c.drawCircle(const Offset(34, 34), 8.2, _fill(colors.badgeBg));
    c.drawCircle(const Offset(34, 34), 8.2, _stroke(stroke, 2.3));
    c.drawCircle(const Offset(34, 34), 6.2, _fill(colors.fillStrong));
    final Path check = Path()
      ..moveTo(30.8, 34)
      ..lineTo(33.1, 36.3)
      ..lineTo(37.5, 31.8);
    c.drawPath(
      check,
      _stroke(stroke, 2.3, cap: StrokeCap.round, join: StrokeJoin.round),
    );
  }

  /// 3) 脚本管理：折角文档 + 终端提示符 >_ + 右下时钟徽章
  void _drawScript(Canvas c) {
    final Color stroke = colors.stroke;
    // 文档主体（右上折角）
    final Path doc = Path()
      ..moveTo(14, 7.5)
      ..lineTo(26.5, 7.5)
      ..lineTo(34.5, 15.5)
      ..lineTo(34.5, 36)
      ..cubicTo(34.5, 38.2, 32.7, 40, 30.5, 40)
      ..lineTo(14, 40)
      ..cubicTo(11.8, 40, 10, 38.2, 10, 36)
      ..lineTo(10, 11.5)
      ..cubicTo(10, 9.3, 11.8, 7.5, 14, 7.5)
      ..close();
    c.drawPath(doc, _fill(colors.fill));
    c.drawPath(doc, _stroke(stroke, 2.4, join: StrokeJoin.round));
    // 折角（填充三角 + 折线描边）
    final Path fold = Path()
      ..moveTo(26.5, 7.5)
      ..lineTo(26.5, 13.5)
      ..cubicTo(26.5, 14.6, 27.4, 15.5, 28.5, 15.5)
      ..lineTo(34.5, 15.5);
    c.drawPath(Path.from(fold)..close(), _fill(colors.soft));
    c.drawPath(fold, _stroke(stroke, 2.1, join: StrokeJoin.round));
    // 终端提示符 >_
    final Path prompt = Path()
      ..moveTo(15.2, 21.2)
      ..lineTo(19.2, 24.4)
      ..lineTo(15.2, 27.6);
    c.drawPath(
      prompt,
      _stroke(stroke, 2.3, cap: StrokeCap.round, join: StrokeJoin.round),
    );
    c.drawLine(
      const Offset(21.5, 27.6),
      const Offset(26.5, 27.6),
      _stroke(stroke, 2.3, cap: StrokeCap.round),
    );
    // 额外细行
    c.drawLine(
      const Offset(15.2, 33),
      const Offset(23.2, 33),
      _stroke(stroke.withValues(alpha: 0.55), 2.1, cap: StrokeCap.round),
    );
    // 右下时钟徽章
    c.drawCircle(const Offset(34, 34), 8.2, _fill(colors.badgeBg));
    c.drawCircle(const Offset(34, 34), 8.2, _stroke(stroke, 2.3));
    c.drawCircle(const Offset(34, 34), 6.2, _fill(colors.fillStrong));
    final Path clock = Path()
      ..moveTo(34, 29.8)
      ..lineTo(34, 34.2)
      ..lineTo(36.8, 36);
    c.drawPath(
      clock,
      _stroke(stroke, 2.2, cap: StrokeCap.round, join: StrokeJoin.round),
    );
  }

  /// 4) 依赖管理：等距依赖包立方体（三面浅填充 + 描边 + 顶部胶带）+ 右下齿轮徽章
  void _drawDependency(Canvas c) {
    final Color stroke = colors.stroke;
    // 顶面
    final Path top = Path()
      ..moveTo(22.5, 8.5)
      ..lineTo(35.5, 15.7)
      ..lineTo(22.5, 22.9)
      ..lineTo(9.5, 15.7)
      ..close();
    c.drawPath(top, _fill(colors.soft));
    c.drawPath(top, _stroke(stroke, 2.3, join: StrokeJoin.round));
    // 左面
    final Path left = Path()
      ..moveTo(9.5, 15.7)
      ..lineTo(22.5, 22.9)
      ..lineTo(22.5, 37.8)
      ..lineTo(9.5, 30.6)
      ..close();
    c.drawPath(left, _fill(colors.fill));
    c.drawPath(left, _stroke(stroke, 2.3, join: StrokeJoin.round));
    // 右面
    final Path right = Path()
      ..moveTo(35.5, 15.7)
      ..lineTo(22.5, 22.9)
      ..lineTo(22.5, 37.8)
      ..lineTo(35.5, 30.6)
      ..close();
    c.drawPath(right, _fill(colors.fillStrong));
    c.drawPath(right, _stroke(stroke, 2.3, join: StrokeJoin.round));
    // 顶部胶带线
    c.drawLine(
      const Offset(16, 12.1),
      const Offset(29, 19.3),
      _stroke(stroke.withValues(alpha: 0.65), 1.8, cap: StrokeCap.round),
    );
    // 右下齿轮徽章
    c.drawCircle(const Offset(34.5, 34.5), 8.2, _fill(colors.badgeBg));
    c.drawCircle(const Offset(34.5, 34.5), 8.2, _stroke(stroke, 2.3));
    // 齿轮齿形（24 顶点闭合多边形，实心主色）+ 中心镂空圆孔
    const List<Offset> gearPts = <Offset>[
      Offset(38.47, 33.13),
      Offset(40.35, 33.15),
      Offset(40.35, 35.85),
      Offset(38.47, 35.87),
      Offset(37.67, 37.26),
      Offset(38.59, 38.89),
      Offset(36.25, 40.24),
      Offset(35.30, 38.62),
      Offset(33.70, 38.62),
      Offset(32.75, 40.24),
      Offset(30.41, 38.89),
      Offset(31.33, 37.26),
      Offset(30.53, 35.87),
      Offset(28.65, 35.85),
      Offset(28.65, 33.15),
      Offset(30.53, 33.13),
      Offset(31.33, 31.74),
      Offset(30.41, 30.11),
      Offset(32.75, 28.76),
      Offset(33.70, 30.38),
      Offset(35.30, 30.38),
      Offset(36.25, 28.76),
      Offset(38.59, 30.11),
      Offset(37.67, 31.74),
    ];
    final Path gear = Path()..moveTo(gearPts.first.dx, gearPts.first.dy);
    for (int i = 1; i < gearPts.length; i++) {
      gear.lineTo(gearPts[i].dx, gearPts[i].dy);
    }
    gear.close();
    c.drawPath(gear, _fill(stroke));
    c.drawCircle(const Offset(34.5, 34.5), 2.0, _fill(colors.badgeBg));
  }

  @override
  bool shouldRepaint(covariant _FeatureIconPainter old) =>
      old.icon != icon ||
      old.colors.stroke != colors.stroke ||
      old.colors.accent != colors.accent ||
      old.colors.badgeBg != colors.badgeBg;
}
