import 'dart:async';

/// 等待 [fetch]，但最多等 [cap]：到点先放行（不取消 [fetch]，它完成后自然生效）。
///
/// 用于页面「重试」前重取面板版本号：网络已恢复时请求很快返回，正常等它；
/// 面板不可达（丢包要等连接超时，一次请求就是几十秒）时到点先放行页面
/// 重试，不让「重试」被拖成两倍时长。[fetch] 出错也照样放行，不向上抛。
Future<void> waitWithin(Future<void> fetch, Duration cap) {
  final Completer<void> completer = Completer<void>();
  late final Timer timer;
  void done() {
    timer.cancel();
    if (!completer.isCompleted) completer.complete();
  }

  timer = Timer(cap, done);
  fetch.then((_) => done(), onError: (Object _, StackTrace _) => done());
  return completer.future;
}
