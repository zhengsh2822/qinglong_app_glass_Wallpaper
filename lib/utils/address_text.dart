/// 地址输入的文本规范化。
///
/// 纯 Dart、不依赖 Flutter：登录页面板地址、WebDAV 地址、脚本下载地址、
/// AI 接口地址共用同一份实现。
library;

/// 全角转半角：全角 ASCII（ＡＺａｚ０９：／ 等）和句号「。」。
///
/// 中文输入法在中文标点模式下，手输的 `https://127.0.0.1:5700` 会变成
/// `https：//127。0。0。1：5700`，不转的话识别不出协议头。
String toHalfWidth(String text) {
  final List<int> units = text.codeUnits;
  bool fullWidth(int c) => c == 0x3002 || (c >= 0xFF01 && c <= 0xFF5E);
  if (!units.any(fullWidth)) return text;
  return String.fromCharCodes(
    units.map((c) {
      if (c == 0x3002) return 0x2E; // 。→ .
      if (c >= 0xFF01 && c <= 0xFF5E) return c - 0xFEE0;
      return c;
    }),
  );
}

/// 规范化地址开头的协议头和主机：全角转半角、协议头转小写、全角斜杠转半角。
/// 协议头和主机之外的路径部分原样保留（路径里可能合法地出现全角字符）。
///
/// 给带路径的完整地址用；整体转换见 `Utils.normalizeHost`（面板地址没有路径）。
String normalizeUrlScheme(String url) {
  final String text = url.trim();
  final int colon = text.indexOf(RegExp('[:：]'));
  // 协议头最长 7 个字符（https）；再长说明开头不是协议头
  if (colon <= 0 || colon > 7) return text;
  final String scheme = toHalfWidth(text.substring(0, colon)).toLowerCase();
  if (!RegExp(r'^[a-z][a-z0-9+.\-]*$').hasMatch(scheme)) return text;

  String rest = text.substring(colon + 1);
  if (rest.startsWith('／／')) rest = '//${rest.substring(2)}';
  if (!rest.startsWith('//')) return '$scheme:$rest';

  final int pathStart = rest.indexOf('/', 2);
  final String host = toHalfWidth(
    pathStart < 0 ? rest : rest.substring(0, pathStart),
  );
  final String path = pathStart < 0 ? '' : rest.substring(pathStart);
  return '$scheme:$host$path';
}
