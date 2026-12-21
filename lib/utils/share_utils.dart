import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'package:share_plus/share_plus.dart';

class ShareUtils {
  /// 单次 Intent EXTRA_TEXT 的安全上限。
  ///
  /// Android Binder 事务上限约 1MB，超大文本（几 MB 的日志/脚本）放进 Intent 会抛
  /// TransactionTooLargeException，分享面板直接不弹出（表现为点击无响应），
  /// 因此超过阈值改为按文件分享。
  static const int _inlineLimitBytes = 64 * 1024;

  /// 分享纯文本：小文本走系统文本分享，超大文本自动降级为文件分享。
  static Future<void> share(
    String text, {
    String? fileName,
    String subject = '青龙面板日志',
  }) async {
    if (text.isEmpty) return;
    if (utf8.encode(text).length > _inlineLimitBytes) {
      await shareFileText(text, fileName: fileName, subject: subject);
      return;
    }
    try {
      await SharePlus.instance.share(
        ShareParams(text: text, subject: subject),
      );
    } catch (e) {
      '分享失败: $e'.toast();
    }
  }

  /// 以文件形式分享文本内容（脚本等），始终不受 Intent 大小限制。
  static Future<void> shareFileText(
    String text, {
    String? fileName,
    String subject = '青龙面板日志',
  }) async {
    if (text.isEmpty) return;
    try {
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}${Platform.pathSeparator}${_safeFileName(fileName)}',
      );
      await file.writeAsString(text, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/plain')],
          subject: subject,
        ),
      );
    } catch (e) {
      '分享失败: $e'.toast();
    }
  }

  static String _safeFileName(String? fileName) {
    final String raw = (fileName ?? '').trim().replaceAll(
      RegExp(r'[\\/:*?"<>|]'),
      '_',
    );
    final String base =
        raw.isEmpty
            ? 'qinglong_share_${DateTime.now().millisecondsSinceEpoch}.txt'
            : raw;
    // 保留原扩展名（如 .js / .py）；无扩展名时补 .txt
    final bool hasExtension = RegExp(r'\.[A-Za-z0-9]{1,8}$').hasMatch(base);
    return hasExtension ? base : '$base.txt';
  }

  static Future<void> shareApp() async {
    const String shareText =
        '分享一款好用的青龙客户端，快去点击下面的链接地址下载吧 https://github.com/zhengsh2822/qinglong_app_glass_Wallpaper/releases';
    await SharePlus.instance.share(
        ShareParams(text: shareText, subject: '青龙客户端'),
      );
  }
}
