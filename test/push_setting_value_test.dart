import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/module/push_setting_page.dart';

/// 通知设置提交前的字段处理：只动网址字段；token、密钥、账号里冒号前后的
/// 字母是有意义的，必须原样提交。
void main() {
  group('网址字段', () {
    test('全角标点转半角，协议头转小写', () {
      expect(
        normalizePushValue(
          'gotifyUrl',
          'ｈｔｔｐｓ：//ｐｕｓｈ。example。de：8080',
        ),
        'https://push.example.de:8080',
      );
      expect(
        normalizePushValue(
          'goCqHttpBotUrl',
          'HTTP://127.0.0.1/send_private_msg',
        ),
        'http://127.0.0.1/send_private_msg',
      );
      expect(normalizePushValue('chatUrl', 'https：//chat.local'), 'https://chat.local');
    });

    test('只填设备码或主机名时原样保留', () {
      expect(normalizePushValue('barkPush', 'AbC123'), 'AbC123');
      expect(
        normalizePushValue('telegramBotApiHost', 'api.telegram.org'),
        'api.telegram.org',
      );
    });
  });

  group('非网址字段一字不改', () {
    test('账号密码、token、key 里的冒号和大小写保持不变', () {
      expect(normalizePushValue('telegramBotProxyAuth', 'My:Pass'), 'My:Pass');
      expect(
        normalizePushValue('telegramBotToken', '10771234:AAFdqeXYz'),
        '10771234:AAFdqeXYz',
      );
      expect(
        normalizePushValue('weWorkBotKey', '693a91f6-7xxx-4bc4'),
        '693a91f6-7xxx-4bc4',
      );
      expect(normalizePushValue('iGotPushKey', 'ｈｔｔｐｓ：//x'), 'ｈｔｔｐｓ：//x');
    });
  });
}
