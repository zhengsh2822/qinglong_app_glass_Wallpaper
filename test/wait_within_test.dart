import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/base/wait_within.dart';

void main() {
  test('取版本号先完成：立即放行，不会等到上限', () async {
    final Completer<void> fetch = Completer<void>();
    final Stopwatch watch = Stopwatch()..start();

    final Future<void> gate = waitWithin(
      fetch.future,
      const Duration(seconds: 30),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    fetch.complete();
    await gate;

    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
  });

  test('取版本号迟迟不返回：到上限就放行', () async {
    final Completer<void> fetch = Completer<void>();
    final Stopwatch watch = Stopwatch()..start();

    await waitWithin(fetch.future, const Duration(milliseconds: 150));

    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(140));
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    // 放行不等于取消：取版本号的请求还在跑，之后完成也不出事
    fetch.complete();
  });

  test('取版本号出错：照样放行，不把错误抛给重试', () async {
    final Stopwatch watch = Stopwatch()..start();

    await waitWithin(
      Future<void>.error(StateError('boom')),
      const Duration(seconds: 30),
    );

    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
  });

  test('到上限放行后请求才失败：不出未处理异常', () async {
    final Completer<void> fetch = Completer<void>();

    await waitWithin(fetch.future, const Duration(milliseconds: 100));
    // 此后再抛错：onError 已挂上，不会变成未处理的异步错误
    fetch.completeError(StateError('late boom'));
    await Future<void>.delayed(Duration.zero);
  });
}
