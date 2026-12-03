import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/http/api.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/confirm_dialog.dart';
import 'package:qinglong_app/base/ui/copyable_selectable_text.dart';
import 'package:qinglong_app/base/ui/glow_sheet.dart';
import 'package:qinglong_app/base/ui/spring_sheet.dart';
import 'package:qinglong_app/utils/extension.dart';

import 'log_models.dart';
import 'log_image_preview_page.dart';
import 'log_ascii_art_preview_page.dart';

/// ============================================================
/// 识别工具（纯函数，可被单元测试直接调用）
/// ============================================================

/// 识别 .png/.jpg/.jpeg 图片路径
/// 兼容：/xxx/...png、相对路径、URI 编码
/// 不要求路径以 / 开头，避免误判
final RegExp _imgPathRe = RegExp(
  r'([\w./\-%]+\.(?:png|jpg|jpeg))(?=\s|$|[,;\)\]])',
  caseSensitive: false,
);

/// 识别 data URI: data:image/png;base64,xxxxx
final RegExp _dataUriRe = RegExp(
  r'data:image/(png|jpe?g);base64,([A-Za-z0-9+/=]+)',
  caseSensitive: false,
);

/// 识别 [QR_BASE64]xxxxx 或 [BASE64_IMAGE]xxxxx
final RegExp _taggedBase64Re = RegExp(
  r'\[(?:QR_BASE64|BASE64_IMAGE|IMG_BASE64)\]\s*([A-Za-z0-9+/=]{64,})',
  caseSensitive: false,
);

/// Unicode block elements（qrcode-terminal 字符画的主要字符集）
///
/// 注意：这里**只能**放真正的方块（█▀▄▌▐ 等）与全角方块，
/// 不能放 ●○■□▪▫ 这类"圆点/小方块"符号 —— 大量脚本用它们做列表前缀
/// （`● 开始执行` / `○ 跳过` / `■ 完成`），混进来会让普通日志行被判成
/// 字符画，塞进 64×64 缩略图卡片里，正文就此丢失（"日志显示不全/没有日志"）。
const String _blockChars = '█▀▄▌▐▛▜▙▟▚▞▗▖▝▘░▒▓';

/// 单行 block 字符的最小密度阈值（占比）
const double _asciiArtLineDensity = 0.15;

/// 文字统计时忽略空白（全角空格/制表符是字符画的一部分，不算内容）
bool _isSpacingChar(String ch) =>
    ch == ' ' || ch == '\t' || ch == '\u3000' || ch == '\n' || ch == '\r';

/// 过滤 ANSI 控制字符（颜色码 \u001b[31m 等）
/// 实际日志里还可能出现 \r、\u0000 等
String stripAnsiAndControls(String s) {
  // 去掉 ANSI 转义序列（[0-9;:?]* + 任意终止符，兼容 \x1b[K / \x1b[2J 等）
  var result = s.replaceAll(RegExp(r'\x1B\[[0-9;:?]*[A-Za-z@`~]'), '');
  // 去掉 OSC 序列：\x1b]0;title\x07 这类标题设置
  result = result.replaceAll(RegExp(r'\x1B\][^\x07]*\x07'), '');
  // 去掉剩余孤立 ESC 与光标移动
  result = result.replaceAll('\x1B', '');
  // 进度条/进度覆盖用 \r：取最后一个 \r 之后的内容（避免和上一行内容视觉重叠）
  if (result.contains('\r')) {
    result = result.substring(result.lastIndexOf('\r') + 1);
  }
  // 去掉 NUL 和 BEL
  result = result.replaceAll('\x00', '').replaceAll('\x07', '');
  return result;
}

/// 图片路径识别的辅助：判断命中是否值得做"图片卡片"
///
/// 原实现只要行内含 `xxx.png` 且带 `/` 就整行转成卡片，
/// 于是 `导出结果到 /ql/data/scripts/out.png 完成` 这种日志正文也会被吞成
/// 一张只有一个文件名的卡片 —— 用户看到的就是"日志少了一段"。
/// 这里要求：要么整行几乎就是路径本身，要么行内文字量很少。
bool _shouldRenderAsImageCard(String raw, String path) {
  final String trimmed = raw.trim();
  // 1) 整行就是路径（可带引号）：最典型的脚本"输出图片路径"
  if (trimmed == path ||
      trimmed == '"$path"' ||
      trimmed == "'$path'" ||
      trimmed.endsWith(path) && trimmed.length <= path.length + 6) {
    return true;
  }
  // 2) 去掉路径后，剩下的非空白文字很少（如"二维码已保存: "）
  final String rest = trimmed.replaceAll(path, '').trim();
  int visible = 0;
  for (final rune in rest.runes) {
    final ch = String.fromCharCode(rune);
    if (!_isSpacingChar(ch)) visible++;
  }
  // 中文日志常见"二维码图片已保存: "约 8~10 字，允许到 12
  return visible <= 12;
}

ImagePathLine? tryExtractImagePath(String line) {
  final m = _imgPathRe.firstMatch(line);
  if (m == null) return null;
  final path = m.group(1)!;
  // 启发式：路径必须包含 / 或 \，避免把普通文本中的 .png 字误判
  if (!path.contains('/') && !path.contains('\\')) return null;
  // 正文夹带图片名（日志段落）→ 保持纯文本，不要吞成卡片
  if (!_shouldRenderAsImageCard(line, path)) return null;
  return ImagePathLine(line, path);
}

Base64ImageLine? tryExtractBase64Image(String line) {
  final m = _dataUriRe.firstMatch(line);
  if (m != null) {
    return Base64ImageLine(
      base64: m.group(2)!,
      mime: m.group(1)!.toLowerCase().contains('jp') ? 'image/jpeg' : 'image/png',
      raw: line,
    );
  }
  final m2 = _taggedBase64Re.firstMatch(line);
  if (m2 != null) {
    return Base64ImageLine(
      base64: m2.group(1)!,
      mime: 'image/png',
      raw: line,
    );
  }
  return null;
}

/// 单行是否是 block characters 字符画行
///
/// 条件：非空白字符数 ≥ 8 且 block 字符占比 ≥ 15%。
/// 统计口径改为"非空白字符"——字符画行里全角空格/空格占大头，
/// 按整行长度算会把真正的字符画行判成普通文本（显示成乱码方块）。
bool isAsciiArtLine(String line) {
  int blockCount = 0;
  int visible = 0;
  for (final rune in line.runes) {
    final ch = String.fromCharCode(rune);
    if (_isSpacingChar(ch)) continue;
    visible++;
    if (_blockChars.contains(ch)) blockCount++;
  }
  if (visible < 8) return false;
  return blockCount / visible >= _asciiArtLineDensity;
}

/// ============================================================
/// 行渲染器
/// ============================================================

/// 连续文本块（多行合并成一个 SelectableText，跨行自由框选复制）
Widget buildTextBlock(String text, TextStyle? baseStyle) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 1),
    child: CopyableSelectableText(
      text,
      style: baseStyle ?? const TextStyle(fontSize: 12),
    ),
  );
}

/// 图片路径行卡片
Widget buildImagePathCard({
  required BuildContext context,
  required ImagePathLine line,
  required int accountIndex,
}) {
  return _ImagePathCard(
    path: line.path,
    raw: line.raw,
    accountIndex: accountIndex,
  );
}

/// Base64 图片行卡片
Widget buildBase64ImageCard({
  required BuildContext context,
  required Base64ImageLine line,
}) {
  return _Base64ImageCard(line: line);
}

/// ASCII 字符画卡片
Widget buildAsciiArtCard({
  required BuildContext context,
  required AsciiArtLine line,
}) {
  return _AsciiArtCard(line: line);
}

// ============================================================
// 图片路径行
// ============================================================
class _ImagePathCard extends ConsumerStatefulWidget {
  final String path;
  final String raw;
  final int accountIndex;

  const _ImagePathCard({
    required this.path,
    required this.raw,
    required this.accountIndex,
  });

  @override
  ConsumerState<_ImagePathCard> createState() => _ImagePathCardState();
}

class _ImagePathCardState extends ConsumerState<_ImagePathCard> {
  String get _fileName {
    final p = widget.path;
    final idx = p.lastIndexOf('/');
    final name = idx >= 0 ? p.substring(idx + 1) : p;
    return name.isEmpty ? p : name;
  }

  String get _prefix {
    // 提取路径在原始行中之前的内容（如"二维码图片已保存: "）
    final idx = widget.raw.indexOf(widget.path);
    if (idx <= 0) return '';
    return widget.raw.substring(0, idx).trim();
  }

  void _showActionSheet() {
    // 统一走弹簧弹层，与全 App 其它底部弹层手感一致
    showSpringSheet<void>(
      context: context,
      builder:
          (_) => Material(
            type: MaterialType.transparency,
            child: _PathActionSheet(
              path: widget.path,
              accountIndex: widget.accountIndex,
            ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final isCyber = theme.themeMode == modeCyber;
    final accent = theme.primaryColor;
    final borderColor = accent.withValues(alpha: isCyber ? 0.55 : 0.35);
    final textColor = isCyber
        ? CupertinoColors.white
        : CupertinoColors.label.resolveFrom(context);
    final dimColor = isCyber
        ? const Color(0xFF8D8D8D)
        : CupertinoColors.secondaryLabel.resolveFrom(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: _showActionSheet,
          child: Container(
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.08),
              border: Border.all(color: borderColor, width: 1),
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: isCyber
                        ? const Color(0xFF1A1A24)
                        : CupertinoColors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: borderColor.withValues(alpha: 0.4),
                      width: 0.5,
                    ),
                  ),
                  child: Icon(
                    CupertinoIcons.photo,
                    size: 20,
                    color: textColor,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _fileName,
                        style: TextStyle(
                          color: accent,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _prefix.isNotEmpty
                            ? '$_prefix · 长按选择操作'
                            : '长按选择操作',
                        style: TextStyle(color: dimColor, fontSize: 11),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Icon(
                  CupertinoIcons.chevron_right,
                  color: dimColor,
                  size: 16,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 路径行点击后的动作弹窗
class _PathActionSheet extends ConsumerStatefulWidget {
  final String path;
  final int accountIndex;

  const _PathActionSheet({required this.path, required this.accountIndex});

  @override
  ConsumerState<_PathActionSheet> createState() => _PathActionSheetState();
}

class _PathActionSheetState extends ConsumerState<_PathActionSheet> {
  bool _loading = false;

  Future<void> _tryFetchImage() async {
    setState(() => _loading = true);
    try {
      final api = Api(widget.accountIndex);
      // 脚本可能 print 绝对路径（/ql/data/scripts/sub/x.png）或相对路径；
      // POST /scripts/download 需要 filename + scripts 相对子目录，先归一化
      final p = widget.path.replaceAll('\\', '/');
      final idx = p.lastIndexOf('/');
      final filename =
          (idx >= 0 && idx < p.length - 1) ? p.substring(idx + 1) : p;
      var dir = idx >= 0 ? p.substring(0, idx) : '';
      const serverPrefixes = [
        '/ql/data/scripts/',
        '/ql/scripts/',
        'data/scripts/',
        'scripts/',
      ];
      for (final prefix in serverPrefixes) {
        if (dir.startsWith(prefix)) {
          dir = dir.substring(prefix.length);
          break;
        }
      }
      if (dir.startsWith('/')) dir = dir.substring(1);

      // 传入子目录形态优先，空路径兜底（文件实际在 scripts 根）
      GetBytesResult r = await api.scriptFileDownload(filename, dir);
      if (!r.success && dir.isNotEmpty) {
        r = await api.scriptFileDownload(filename, '');
      }

      if (!mounted) return;
      Navigator.of(context).pop();

      if (r.success && r.bytes.isNotEmpty) {
        final bytes = Uint8List.fromList(r.bytes);
        Navigator.of(context).push(
          PageRouteBuilder(
            opaque: false,
            barrierColor: Colors.black87,
            pageBuilder: (_, __, ___) => LogImagePreviewPage(
              path: widget.path,
              bytes: bytes,
            ),
          ),
        );
      } else {
        _showFetchFailedDialog(r);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showFetchFailedDialog(GetBytesResult? r) {
    showConfirmDialog(
      context,
      title: '拉取失败',
      contentWidget: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 260),
        child: SingleChildScrollView(
          child: Text(
            '青龙接口未找到该文件（常见原因：路径不在 /ql/scripts 目录）。\n\n'
            '可手动复制路径到 PC 端青龙面板查看。\n\n'
            '错误: ${r?.code ?? "-"} · ${r?.message ?? ""}\n'
            '响应: ${r?.bodyPreview ?? ""}',
            style: const TextStyle(fontSize: 12, color: Color(0xFF555555)),
          ),
        ),
      ),
      // 取消位 = 复制路径；关闭位 = 仅关闭
      cancelLabel: '复制路径',
      confirmLabel: '关闭',
    ).then((closed) async {
      if (closed == false && widget.path.isNotEmpty) {
        await Clipboard.setData(ClipboardData(text: widget.path));
      }
    });
  }

  Future<void> _copyPath() async {
    await Clipboard.setData(ClipboardData(text: widget.path));
    if (!mounted) return;
    Navigator.of(context).pop();
    '已复制路径到剪贴板'.toast();
  }

  // VoidCallback wrapper：忽略 _tryFetchImage 返回的 Future，规避类型推断问题
  void _onTapFetch() {
    _tryFetchImage();
  }

  // VoidCallback wrapper：忽略 _copyPath 返回的 Future
  void _onTapCopy() {
    _copyPath();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final bool isCyber = theme.themeMode == modeCyber;
    final Color descColor = theme.themeColor.descColor();
    final Color dividerColor =
        isCyber ? const Color(0x22FFFFFF) : const Color(0xFFE5E5EA);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: GlowSheetContainer(
          isCyber: isCyber,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DragHandle(isCyber: isCyber),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '选择操作',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight(ref.watch(textWeightProvider)),
                        color: theme.themeColor.titleColor(),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.path,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: descColor),
                    ),
                  ],
                ),
              ),
              Divider(height: 0.5, color: dividerColor),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: CupertinoActivityIndicator(),
                )
              else
                _actionRow('尝试拉取图片', _onTapFetch, dividerColor),
              _actionRow('复制路径', _onTapCopy, dividerColor),
              const SizedBox(height: 4),
            ],
          ),
        ),
      ),
    );
  }

  /// 操作行：不自动关闭弹层（具体动作自行 pop，避免重复 pop 页面）
  Widget _actionRow(String label, VoidCallback onTap, Color dividerColor) {
    final Color accent = ref.watch(themeProvider).primaryColor;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 54,
              width: double.infinity,
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 16,
                    color: accent,
                    fontFamily: 'MiSans',
                  ),
                ),
              ),
            ),
          ),
        ),
        Divider(height: 0.5, color: dividerColor),
      ],
    );
  }
}

// ============================================================
// Base64 图片行
// ============================================================
class _Base64ImageCard extends StatefulWidget {
  final Base64ImageLine line;

  const _Base64ImageCard({required this.line});

  @override
  State<_Base64ImageCard> createState() => _Base64ImageCardState();
}

class _Base64ImageCardState extends State<_Base64ImageCard> {
  Uint8List? _bytes;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tryDecode();
  }

  void _tryDecode() {
    try {
      final bytes = base64Decode(widget.line.base64);
      if (!mounted) return;
      setState(() => _bytes = bytes);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: _bytes == null
              ? null
              : () {
                  Navigator.of(context).push(
                    PageRouteBuilder(
                      opaque: false,
                      barrierColor: Colors.black87,
                      pageBuilder: (_, __, ___) => LogImagePreviewPage(
                        path: 'Base64 图片',
                        bytes: _bytes!,
                      ),
                    ),
                  );
                },
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A24),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: const Color(0xFF00CCCC).withValues(alpha: 0.4),
                width: 1,
              ),
            ),
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _bytes != null
                      ? Image.memory(_bytes!, fit: BoxFit.cover, gaplessPlayback: true)
                      : Center(
                          child: Icon(
                            _error != null
                                ? CupertinoIcons.exclamationmark_triangle
                                : CupertinoIcons.photo,
                            color: const Color(0xFF555555),
                            size: 22,
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Base64 内嵌图片',
                        style: TextStyle(
                          color: Color(0xFF00CCCC),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _error != null
                            ? '解码失败: $_error'
                            : '点击全屏预览 · ${(widget.line.base64.length / 1024).toStringAsFixed(1)} KB',
                        style: const TextStyle(
                          color: Color(0xFF8D8D8D),
                          fontSize: 11,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// ASCII 字符画行（qrcode-terminal 风格的 Unicode block 输出）
// ============================================================
class _AsciiArtCard extends StatelessWidget {
  final AsciiArtLine line;

  const _AsciiArtCard({required this.line});

  /// 渲染预览缩略图：取前 N 行显示，让用户能预览"是不是字符画"
  static const int _previewLines = 8;

  @override
  Widget build(BuildContext context) {
    final preview = line.lines.take(_previewLines).join('\n');
    final moreCount = line.lines.length - _previewLines;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            Navigator.of(context).push(
              PageRouteBuilder(
                opaque: false,
                barrierColor: Colors.black87,
                pageBuilder: (_, __, ___) => LogAsciiArtPreviewPage(
                  lines: line.lines,
                ),
              ),
            );
          },
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A24),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: const Color(0xFF00CCCC).withValues(alpha: 0.4),
                width: 1,
              ),
            ),
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  padding: const EdgeInsets.all(4),
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: Text(
                      preview,
                      style: const TextStyle(
                        color: Colors.black,
                        fontFamily: 'monospace',
                        fontSize: 6,
                        height: 1.0,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'ASCII 字符画',
                        style: TextStyle(
                          color: Color(0xFF00CCCC),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${line.lines.length} 行 · 宽 ${line.maxWidth} 字符'
                        '${moreCount > 0 ? " · 点击全屏查看" : ""}',
                        style: const TextStyle(
                          color: Color(0xFF8D8D8D),
                          fontSize: 11,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const Icon(
                  CupertinoIcons.chevron_right,
                  color: Color(0xFF8D8D8D),
                  size: 16,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
