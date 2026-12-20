import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/utils/crypto_utils.dart';

/// 备份文件加密（App 配置备份 / WebDAV 备份共用）。
void main() {
  Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

  Future<Exception> decryptError(Uint8List container, String passphrase) async {
    try {
      await CryptoUtils.decryptBytes(container, passphrase);
    } on Exception catch (e) {
      return e;
    }
    fail('预期抛出 Exception');
  }

  group('字节加解密', () {
    test('同一口令可还原明文', () async {
      final plain = bytes('青龙面板 backup ✓ — 含中文与符号');
      final container = await CryptoUtils.encryptBytes(plain, '口令-123');
      expect(await CryptoUtils.decryptBytes(container, '口令-123'), plain);
    });

    test('空内容也能往返', () async {
      final container = await CryptoUtils.encryptBytes(Uint8List(0), 'p');
      expect(await CryptoUtils.decryptBytes(container, 'p'), isEmpty);
    });

    test('容器带 QLWBK 魔数与版本号 1', () async {
      final container = await CryptoUtils.encryptBytes(bytes('hello'), 'p');
      expect(String.fromCharCodes(container.sublist(0, 5)), 'QLWBK');
      expect(container[5], 1);
    });

    test('同一明文两次加密的密文不同（随机盐与 IV）', () async {
      final a = await CryptoUtils.encryptBytes(bytes('same'), 'p');
      final b = await CryptoUtils.encryptBytes(bytes('same'), 'p');
      expect(a, isNot(equals(b)));
    });

    test('口令错误时解密失败且提示口令错误', () async {
      final container = await CryptoUtils.encryptBytes(bytes('secret'), 'right');
      final error = await decryptError(container, 'wrong');
      expect(error.toString(), contains('解密失败'));
    });

    test('密文被篡改时认证失败', () async {
      final container = await CryptoUtils.encryptBytes(bytes('secret'), 'p');
      container[container.length - 1] ^= 0xFF;
      final error = await decryptError(container, 'p');
      expect(error.toString(), contains('解密失败'));
    });
  });

  group('容器校验', () {
    test('不是本应用生成的文件', () async {
      final error = await decryptError(Uint8List(64), 'p');
      expect(error.toString(), contains('不是本应用生成的备份文件'));
    });

    test('文件过短视为损坏', () async {
      final error = await decryptError(Uint8List(10), 'p');
      expect(error.toString(), contains('备份文件已损坏'));
    });

    test('不支持的容器版本', () async {
      final container = await CryptoUtils.encryptBytes(bytes('x'), 'p');
      container[5] = 9;
      final error = await decryptError(container, 'p');
      expect(error.toString(), contains('不支持的备份版本'));
    });
  });
}
