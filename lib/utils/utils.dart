import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:intl/intl.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/utils/address_text.dart';
import 'package:qinglong_app/utils/sp_utils.dart';

import '../main.dart';

class Utils {
  static void hideKeyBoard(BuildContext context) {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  /// 规范化面板地址输入（登录页域名框等 host 入口共用）
  ///
  /// - 无 scheme 时自动补 `http://`
  /// - 中文输入法打出的全角字符转成半角：`https：//127。0。0。1：5700` →
  ///   `https://127.0.0.1:5700`（不转的话识别不出 https，还会被当成没写协议头）
  /// - 协议头大小写不敏感：`HTTPS://` 同样按 https 处理
  /// - 去掉结尾多余的 `/`（避免与相对路径拼接出现 `//`）
  /// - 裸 IPv6 字面量自动补方括号：`240e:1a2b::1:5700` → `http://[240e:1a2b::1]:5700`
  ///   URI 语法要求 IPv6 必须用 `[]` 包裹，否则 `Uri.parse` 会把最后一个冒号后的内容
  ///   当成端口并抛 `FormatException: Invalid port`，导致登录直接失败。
  /// 返回可直接作为 Dio baseUrl 使用的地址；空输入原样返回。
  static String normalizeHost(String raw) {
    final String input = toHalfWidth(raw).trim();
    if (input.isEmpty) return input;
    var host = input;

    String scheme = "http://";
    if (host.length >= 8 &&
        host.substring(0, 8).toLowerCase() == "https://") {
      scheme = "https://";
      host = host.substring(8);
    } else if (host.length >= 7 &&
        host.substring(0, 7).toLowerCase() == "http://") {
      host = host.substring(7);
    }

    while (host.endsWith("/")) {
      host = host.substring(0, host.length - 1);
    }
    // 只有协议头：原样返回（半角化后的输入）
    if (host.isEmpty) return input;

    return "$scheme${_wrapIpv6IfNeeded(host)}";
  }

  /// 裸 IPv6 字面量补方括号；域名 / IPv4 + 端口不受影响
  ///
  /// 判定依据：域名或 IPv4 加端口只有 1 个冒号，IPv6 至少 2 个；
  /// 末段是纯数字且其前缀不以 `:` 结尾（`240e::1` 这类结尾冒号属于地址本体）时才视为端口。
  static String _wrapIpv6IfNeeded(String host) {
    if (host.startsWith("[")) return host;
    if (":".allMatches(host).length < 2) return host;

    final int lastColon = host.lastIndexOf(":");
    final String tail = host.substring(lastColon + 1);
    final String prefix = host.substring(0, lastColon);
    final bool tailIsPort =
        tail.isNotEmpty && int.tryParse(tail) != null && !prefix.endsWith(":");
    final String ip = tailIsPort ? prefix : host;
    return "[$ip]${tailIsPort ? ":$tail" : ""}";
  }

  static String formatGMTTime(String gmtTime) {
    // "Wed Jan 12 2022 20:33:39 GMT+0800 (中国标准时间)"
    try {
      if (gmtTime.isEmpty) return "-";
      List<String> splitedStr = gmtTime.split(" ");

      int year = int.parse(splitedStr[3]);
      String time = splitedStr[4];
      List<String> splitedTime = time.split(":");
      int hour = int.parse(splitedTime[0]);
      int min = int.parse(splitedTime[1]);
      int second = int.parse(splitedTime[2]);

      int day = int.parse(splitedStr[2]);

      String month = "01";

      switch (splitedStr[1]) {
        case "Jan":
          month = "01";
          break;
        case "Feb":
          month = "02";
          break;
        case "Mar":
          month = "03";
          break;
        case "Apr":
          month = "04";
          break;
        case "May":
          month = "05";
          break;
        case "Jun":
          month = "06";
          break;
        case "Jul":
          month = "07";
          break;
        case "Aug":
          month = "08";
          break;
        case "Sep":
          month = "09";
          break;
        case "Oct":
          month = "10";
          break;
        case "Nov":
          month = "11";
          break;
        case "Dec":
          month = "12";
          break;
      }

      var date = DateTime(year, int.parse(month), day, hour, min, second);

      return formatMessageTime(date.millisecondsSinceEpoch);
    } catch (e) {
      return "-";
    }
  }

  static String formatTime2(String? time) {
    try {
      if (time == null || time.isEmpty) {
        return "--";
      }
      return formatMessageTime(DateTime.parse(time).millisecondsSinceEpoch);
    } catch (e) {
      logger.e(e);
    }
    return '--';
  }

  static String formatMessageTime(int time) {
    if (time == 0) {
      return "-";
    }
    DateTime current = DateTime.now();
    DateTime chatTime;
    if (time.toString().length == 10) {
      chatTime = DateTime.fromMillisecondsSinceEpoch(time * 1000);
    } else {
      chatTime = DateTime.fromMillisecondsSinceEpoch(time);
    }

    if (current.year == chatTime.year) {
      if (chatTime.month != current.month) {
        return DateFormat("M/d H:mm").format(chatTime);
      } else {
        if (current.day == chatTime.day) {
          if (chatTime.hour <= 12) {
            return DateFormat("上午 H:mm").format(chatTime);
          } else {
            return DateFormat("下午 H:mm").format(chatTime);
          }
        } else if (chatTime.day == current.day - 1) {
          return DateFormat("昨天 H:mm").format(chatTime);
        } else {
          return DateFormat("M/d H:mm").format(chatTime);
        }
      }
    } else {
      return DateFormat("yyyy/M/d HH:mm").format(chatTime);
    }
  }

  /// 毫秒时间戳（或数字字符串）→ 完整本地时间 `yyyy-MM-dd HH:mm:ss`。
  /// 用于青龙 2.25 调度诊断类时间（触发记录、调度异常、调度统计）；
  /// 缺失/非法/<=0 返回 [fallback]。
  static String formatTimestampMs(dynamic value, {String fallback = '-'}) {
    if (value == null) return fallback;
    final int? ms =
        value is num ? value.toInt() : int.tryParse(value.toString());
    if (ms == null || ms <= 0) return fallback;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  /// 毫秒时间戳（或数字字符串）→ 本地时钟 `HH:mm:ss`（调度统计「从 xx 起统计」）。
  static String formatClockMs(dynamic value, {String fallback = '—'}) {
    if (value == null) return fallback;
    final int? ms =
        value is num ? value.toInt() : int.tryParse(value.toString());
    if (ms == null || ms <= 0) return fallback;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  /// 账号级 SharedPreferences key：同一偏好按账号槽位隔离，互不覆盖。
  static String accountSpKey(String base, int index) => '${base}_$index';

  /// 读账号级 bool：账号 key 未写过时回退旧全局值（升级兼容）。
  static bool accountSpBool(String base, int index, {bool defValue = false}) {
    final String key = accountSpKey(base, index);
    if (SpUtil.haveKey(key)) return SpUtil.getBool(key, defValue: defValue);
    return SpUtil.getBool(base, defValue: defValue);
  }

  /// 读账号级 string：账号 key 未写过时回退旧全局值（升级兼容）。
  static String accountSpString(
    String base,
    int index, {
    String defValue = '',
  }) {
    final String key = accountSpKey(base, index);
    if (SpUtil.haveKey(key)) return SpUtil.getString(key, defValue: defValue);
    return SpUtil.getString(base, defValue: defValue);
  }
}

String getProviderName(BuildContext context) {
  return SingleAccountPageState.ofUserInfo(context).host ?? "";
}
