import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/module/home/system_bean.dart';
import 'package:qinglong_app/module/task/task_bean.dart';

/// 统一响应解码（Http.decodeResponse）：所有面板接口的返回值都经过它。
///
/// needRelogin 只表示「重建连接 + 静默刷新 + 重试一次」；
/// authFailed 才表示登录态确实失效（会弹重新登录）。
void main() {
  Response<dynamic> res(String path, int? status, dynamic data) =>
      Response<dynamic>(
        requestOptions: RequestOptions(path: path),
        statusCode: status,
        data: data,
      );

  HttpResponse<T> decode<T>(String path, dynamic data, {String name = 'data'}) =>
      Http.decodeResponse<T>(res(path, 200, data), name, true);

  group('成功响应', () {
    test('data 为对象时反序列化为对应 bean', () {
      final r = decode<SystemBean>(
        '/api/system',
        '{"code":200,"data":{"version":"2.17.11"}}',
      );
      expect(r.success, isTrue);
      expect(r.code, 200);
      expect(r.bean?.version, '2.17.11');
      expect(r.needRelogin, isFalse);
      expect(r.authFailed, isFalse);
    });

    test('T=String 且 data 是字符串时原样返回', () {
      final r = decode<String>('/api/logs/detail', '{"code":200,"data":"hello"}');
      expect(r.bean, 'hello');
    });

    test('T=String 且 data 是对象时转成 JSON 文本', () {
      final r = decode<String>(
        '/api/dashboard/overview',
        '{"code":200,"data":{"running":1,"idle":2}}',
      );
      expect(r.bean, '{"running":1,"idle":2}');
    });

    test('T=List 时逐项反序列化', () {
      final r = decode<List<TaskBean>>(
        '/api/crons',
        '{"code":200,"data":[{"id":1,"name":"a.js"},{"id":2,"name":"b.js"}]}',
      );
      expect(r.bean?.length, 2);
      expect(r.bean?.first.id, 1);
      expect(r.bean?.last.name, 'b.js');
    });

    test('data 缺失或为 null 时按成功返回且 bean 为空', () {
      final missing = decode<String>('/api/x', '{"code":200}');
      expect(missing.success, isTrue);
      expect(missing.bean, isNull);
      final nul = decode<String>('/api/x', '{"code":200,"data":null}');
      expect(nul.success, isTrue);
      expect(nul.bean, isNull);
    });

    test('T=NullResponse 时忽略 data 内容', () {
      final r = decode<NullResponse>('/api/crons/run', '{"code":200,"data":{}}');
      expect(r.success, isTrue);
    });

    test('已解码的 Map 可直接传入', () {
      final r = Http.decodeResponse<String>(
        res('/api/system', 200, {'code': 200, 'data': 'ok'}),
        'data',
        true,
      );
      expect(r.bean, 'ok');
    });

    test('serializationName 可切换到其它字段', () {
      final r = decode<List<TaskBean>>(
        '/api/logs',
        '{"code":200,"dirs":[{"name":"a"}]}',
        name: 'dirs',
      );
      expect(r.success, isTrue);
    });
  });

  group('业务码失败', () {
    test('code 非 200 时返回失败并透传 message', () {
      final r = decode<String>('/api/envs', '{"code":400,"message":"参数错误"}');
      expect(r.success, isFalse);
      expect(r.code, 400);
      expect(r.message, '参数错误');
      expect(r.needRelogin, isFalse);
      expect(r.authFailed, isFalse);
    });

    test('message 缺失时使用兜底文案', () {
      final r = decode<String>('/api/envs', '{"code":403}');
      expect(r.message, '请求失败');
    });

    test('底层库报错原文被替换为友好提示', () {
      final r = decode<String>(
        '/api/scripts',
        '{"code":500,"message":"com.google.gson.stream.JsonReader error"}',
      );
      expect(r.message, '服务器响应异常，请检查面板服务状态');
    });
  });

  group('空响应', () {
    test('空字符串按空数据返回，不触发重登', () {
      final r = decode<String>('/api/logs/detail', '');
      expect(r.success, isTrue);
      expect(r.code, 200);
      expect(r.bean, isNull);
      expect(r.needRelogin, isFalse);
      expect(r.authFailed, isFalse);
    });

    test('纯空白同样按空数据返回', () {
      final r = decode<String>('/api/logs/detail', '\n');
      expect(r.success, isTrue);
      expect(r.needRelogin, isFalse);
    });
  });

  group('HTML 与异常格式', () {
    const html = '<!DOCTYPE html><html><head><script src="index.js"></script>';

    test('API 路径返回 HTML：接口不存在，不触发重登', () {
      final r = decode<String>('/api/logs/detail', html);
      expect(r.success, isFalse);
      expect(r.code, 404);
      expect(r.message, contains('接口不存在'));
      expect(r.needRelogin, isFalse);
    });

    test('API 路径（/open 前缀）返回 HTML 同样按接口不存在处理', () {
      final r = decode<String>('/open/logs/detail', html);
      expect(r.code, 404);
      expect(r.needRelogin, isFalse);
    });

    test('非 API 路径返回 HTML 视为登录页，标记重登', () {
      final r = decode<String>('/login', html);
      expect(r.success, isFalse);
      expect(r.message, '登录已过期，请重新登录');
      expect(r.needRelogin, isTrue);
      expect(r.authFailed, isFalse);
    });

    test('非 JSON 非 HTML 内容标记重登', () {
      final r = decode<String>('/api/crons', 'not json at all');
      expect(r.success, isFalse);
      expect(r.message, '服务器响应格式异常');
      expect(r.needRelogin, isTrue);
    });

    test('纯数组不是标准信封，标记重登', () {
      final r = decode<String>('/api/crons', '[1,2,3]');
      expect(r.success, isFalse);
      expect(r.message, '服务器响应格式异常');
      expect(r.needRelogin, isTrue);
    });
  });

  group('HTTP 状态码非 200', () {
    test('保留响应体里的附加字段', () {
      final r = Http.decodeResponse<String>(
        res(
          '/api/scripts',
          413,
          '{"code":413,"message":"too large","historyUnavailable":true,"currentHash":"abc"}',
        ),
        'data',
        true,
      );
      expect(r.success, isFalse);
      expect(r.code, 413);
      expect(r.message, 'too large');
      expect(r.extra?['historyUnavailable'], isTrue);
      expect(r.extra?['currentHash'], 'abc');
    });

    test('响应体不是 JSON 时 message 回退为状态说明', () {
      final r = Http.decodeResponse<String>(
        res('/api/system', 502, '<html>bad gateway</html>'),
        'data',
        true,
      );
      expect(r.success, isFalse);
      expect(r.code, 502);
      expect(r.needRelogin, isFalse);
    });
  });
}
