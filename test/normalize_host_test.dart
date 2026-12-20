import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/utils/utils.dart';

/// 面板地址归一化（Utils.normalizeHost）——所有 host 入口共用的唯一实现。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('补全协议与去尾部斜杠', () {
    test('无协议自动补 http://', () {
      expect(
        Utils.normalizeHost('192.168.31.109:5700'),
        'http://192.168.31.109:5700',
      );
    });

    test('保留 https://', () {
      expect(
        Utils.normalizeHost('https://ql.example.com'),
        'https://ql.example.com',
      );
    });

    test('去掉结尾的多个斜杠', () {
      expect(
        Utils.normalizeHost('http://ql.example.com//'),
        'http://ql.example.com',
      );
    });

    test('去掉首尾空白', () {
      expect(Utils.normalizeHost('  ql.example.com  '), 'http://ql.example.com');
    });

    test('带路径前缀的反代地址保留路径', () {
      expect(
        Utils.normalizeHost('https://example.com/ql/'),
        'https://example.com/ql',
      );
    });
  });

  group('空输入与极端输入', () {
    test('空字符串原样返回', () {
      expect(Utils.normalizeHost(''), '');
    });

    test('纯空白 trim 后为空', () {
      expect(Utils.normalizeHost('   '), '');
    });

    test('只有协议头时返回 trim 后的原值，不抛异常', () {
      expect(Utils.normalizeHost('http://'), 'http://');
    });
  });

  group('全角与大小写', () {
    test('中文输入法打出的全角标点（实测：ｈｔｔｐｓ：//127。0。0。1：8443）', () {
      expect(
        Utils.normalizeHost('https：//127。0。0。1：8443'),
        'https://127.0.0.1:8443',
      );
    });

    test('协议头、斜杠、数字全是全角', () {
      expect(
        Utils.normalizeHost('ｈｔｔｐｓ：／／127。0。0。1：8443／'),
        'https://127.0.0.1:8443',
      );
    });

    test('全角地址识别出 https（登录页据此显示「允许自签证书」）', () {
      expect(
        Utils.normalizeHost('ｈｔｔｐｓ：／／ｑｌ。ｅｘａｍｐｌｅ。ｃｏｍ'),
        startsWith('https://'),
      );
    });

    test('协议头大写不敏感', () {
      expect(Utils.normalizeHost('HTTPS://ql.example.com'), 'https://ql.example.com');
      expect(Utils.normalizeHost('Http://10.0.0.2:5700/'), 'http://10.0.0.2:5700');
    });

    test('全角的 IPv6 带端口也能补方括号', () {
      expect(
        Utils.normalizeHost('ｈｔｔｐ：／／240e：1a2b：：1：5700'),
        'http://[240e:1a2b::1]:5700',
      );
    });
  });

  group('IPv6', () {
    test('裸 IPv6 带端口自动补方括号', () {
      expect(
        Utils.normalizeHost('240e:1a2b::1:5700'),
        'http://[240e:1a2b::1]:5700',
      );
    });

    test('裸 IPv6 不带端口时整体加方括号', () {
      expect(
        Utils.normalizeHost('240e:1a2b::1'),
        'http://[240e:1a2b::1]',
      );
    });

    test('已带方括号不重复包裹', () {
      expect(
        Utils.normalizeHost('http://[240e:1a2b::1]:5700'),
        'http://[240e:1a2b::1]:5700',
      );
    });

    test('末段是数字但前缀以冒号结尾，属于地址本体而非端口', () {
      expect(Utils.normalizeHost('240e::5700'), 'http://[240e::5700]');
    });

    test('域名与 IPv4 带端口不受影响', () {
      expect(
        Utils.normalizeHost('ql.example.com:5700'),
        'http://ql.example.com:5700',
      );
      expect(
        Utils.normalizeHost('http://10.0.0.2:5700/'),
        'http://10.0.0.2:5700',
      );
    });
  });
}
