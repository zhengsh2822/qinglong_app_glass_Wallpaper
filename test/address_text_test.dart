import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/utils/address_text.dart';

/// 带路径的地址只规范协议头（normalizeUrlScheme）。
void main() {
  group('协议头', () {
    test('全角字符、全角斜杠、大写都能识别', () {
      expect(
        normalizeUrlScheme('ｈｔｔｐｓ：／／dav.example.com/dav/'),
        'https://dav.example.com/dav/',
      );
      expect(
        normalizeUrlScheme('HTTPS://Example.com/Path'),
        'https://Example.com/Path',
      );
      expect(normalizeUrlScheme('ＨＴＴＰ：//nas.local:5006'), 'http://nas.local:5006');
    });

    test('路径里的全角字符原样保留', () {
      expect(
        normalizeUrlScheme('https：//dav.example.com/备份。2026/Ａ'),
        'https://dav.example.com/备份。2026/Ａ',
      );
    });

    test('主机里的全角字符也转半角（中文输入法打出的域名）', () {
      expect(
        normalizeUrlScheme('https：／／ｄａｖ。example。com：５００６/dav'),
        'https://dav.example.com:5006/dav',
      );
    });

    test('没有协议头时只去首尾空白', () {
      expect(normalizeUrlScheme('  api.openai.com/v1 '), 'api.openai.com/v1');
      expect(normalizeUrlScheme(''), '');
    });

    test('开头不是协议头的不动', () {
      expect(normalizeUrlScheme('ab//cd'), 'ab//cd');
      expect(normalizeUrlScheme('verylongname://x'), 'verylongname://x');
    });
  });

  group('全角转半角', () {
    test('全角 ASCII 与句号', () {
      expect(toHalfWidth('：０１２７。Ａｂ'), ':0127.Ab');
    });

    test('没有全角字符时返回原字符串', () {
      expect(toHalfWidth('abc-123'), 'abc-123');
    });
  });
}
