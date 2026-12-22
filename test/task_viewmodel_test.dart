import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/base/base_viewmodel.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/http/url.dart';
import 'package:qinglong_app/base/userinfo_viewmodel.dart';
import 'package:qinglong_app/main.dart';
import 'package:qinglong_app/module/home/system_bean.dart';
import 'package:qinglong_app/module/task/task_viewmodel.dart';

/// 任务列表加载（TaskViewModel）：失败原因要带到失败页上；加载途中被新一轮
/// 加载取代时，旧一轮的结果丢弃（如面板证书被允许后重新拉取）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const slotName = '0';
  late _Panel panel;

  setUp(() {
    panel = _Panel();
    getIt
      ..registerSingleton<Http>(panel, instanceName: slotName)
      ..registerSingleton<UserInfoViewModel>(
        UserInfoViewModel(),
        instanceName: slotName,
      )
      ..registerSingleton<Url>(Url(0), instanceName: slotName)
      ..registerSingleton<SystemBean>(
        SystemBean(version: '2.17.11'),
        instanceName: slotName,
      );
  });

  tearDown(() {
    getIt
      ..unregister<Http>(instanceName: slotName)
      ..unregister<UserInfoViewModel>(instanceName: slotName)
      ..unregister<Url>(instanceName: slotName)
      ..unregister<SystemBean>(instanceName: slotName);
  });

  test('接口失败：失败态带上接口返回的原因', () async {
    panel.firstError = '证书校验失败：请在登录页勾选「允许自签证书」后重试';

    final vm = TaskViewModel();
    await vm.loadData(_ctx);

    expect(vm.currentState, PageState.failed);
    expect(vm.failReason, '证书校验失败：请在登录页勾选「允许自签证书」后重试');
  });

  test('接口失败且没有提示：兜底为「加载失败」', () async {
    panel.firstError = '';

    final vm = TaskViewModel();
    await vm.loadData(_ctx);

    expect(vm.currentState, PageState.failed);
    expect(vm.failReason, '加载失败');
  });

  test('加载成功：进入内容态', () async {
    final vm = TaskViewModel();
    await vm.loadData(_ctx);

    expect(vm.currentState, PageState.content);
    expect(vm.list.single.name, 'a.js');
  });

  test('加载途中被新一轮加载取代：旧一轮的失败不覆盖新一轮的结果', () async {
    final gate = Completer<void>();
    panel.firstGate = gate;
    panel.firstError = '证书校验失败';

    final vm = TaskViewModel();
    final first = vm.loadData(_ctx);
    final second = vm.loadData(_ctx);
    await second;

    gate.complete();
    await first;

    expect(vm.currentState, PageState.content);
    expect(vm.list.single.name, 'a.js');
  });
}

final _okBody = jsonEncode(<String, Object?>{
  'code': 200,
  'data': <Map<String, Object?>>[
    <String, Object?>{
      'id': 1,
      'name': 'a.js',
      'command': 'node a.js',
      'schedule': '0 8 * * *',
      'status': 1,
    },
  ],
});

/// 假面板：第一次请求可以卡住 / 失败，其余请求返回一条任务。
class _Panel extends Http {
  _Panel() : super('http://panel.test', 0);

  Completer<void>? firstGate;
  String? firstError;
  int calls = 0;

  @override
  Future<HttpResponse<T>> get<T>(
    String uri,
    Map<String, String?>? json, {
    bool compute = true,
    String serializationName = "data",
    bool useCache = true,
    Duration? ttl,
    bool reloginRetry = false,
    bool wholeResponse = false,
  }) async {
    final bool first = ++calls == 1;
    if (first && firstGate != null) await firstGate!.future;
    if (first && firstError != null) {
      return HttpResponse<T>(success: false, message: firstError, code: -1);
    }
    return Http.decodeResponse<T>(
      Response<dynamic>(
        requestOptions: RequestOptions(path: uri),
        statusCode: 200,
        data: _okBody,
      ),
      serializationName,
      compute,
    );
  }
}

/// 只需要「已挂载」和「找不到账号页面」两件事的上下文。
class _Ctx implements BuildContext {
  @override
  bool get mounted => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

final BuildContext _ctx = _Ctx();
