
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../app_colors.dart';
import 'app_corner.dart';

/// 全屏图片预览（路径行 / Base64 行共用）
class LogImagePreviewPage extends StatelessWidget {
  final String path;
  final Uint8List bytes;

  const LogImagePreviewPage({
    super.key,
    required this.path,
    required this.bytes,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).maybePop(),
        child: SafeArea(
          child: Stack(
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: ShapeDecoration(
                    color: Colors.white,
                    shape: appCornerBorder(radius: 16),
                    shadows: const [
                      BoxShadow(
                        color: Color(0x66000000),
                        blurRadius: 24,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: 320,
                          maxHeight: 380,
                        ),
                        child: InteractiveViewer(
                          minScale: 1,
                          maxScale: 4,
                          child: Image.memory(
                            bytes,
                            fit: BoxFit.contain,
                            // 像素级缩放：二维码等小图保持锐利可扫（默认插值会糊）
                            filterQuality: FilterQuality.none,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: 320,
                        child: Text(
                          path,
                          style: const TextStyle(
                            color: Color(0xFF333333),
                            fontSize: 12,
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            color: const Color(0xFFF0F0F0),
                            borderRadius: BorderRadius.circular(8),
                            onPressed: () async {
                              await Clipboard.setData(ClipboardData(text: path));
                              if (!context.mounted) return;
                              final messenger = ScaffoldMessenger.maybeOf(context);
                              if (messenger != null) {
                                messenger.showSnackBar(const SnackBar(
                                  content: Text('已复制路径'),
                                  duration: Duration(seconds: 1),
                                  behavior: SnackBarBehavior.floating,
                                ));
                              }
                            },
                            child: const Text(
                              '复制路径',
                              style: TextStyle(
                                color: Color(0xFF333333),
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            color: AppColors.danger,
                            borderRadius: BorderRadius.circular(8),
                            onPressed: () => Navigator.of(context).maybePop(),
                            child: const Text(
                              '关闭',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      color: Color(0x33FFFFFF),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      CupertinoIcons.clear,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
