import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:qinglong_app/base/multi_account_userinfo_viewmodel.dart';
import 'package:qinglong_app/base/sp_const.dart';
import 'package:qinglong_app/base/userinfo_viewmodel.dart';
import 'package:qinglong_app/main.dart';
import 'package:qinglong_app/utils/crypto_utils.dart';
import 'package:qinglong_app/utils/sp_utils.dart';

/// App 级配置备份：账号连接信息 + 本地界面设置（主题/壁纸/字体/模糊等）。
///
/// 与青龙面板数据无关，因此**未登录状态也能导出/导入**，用于换签名、
/// 换机或重装后快速恢复。备份内容整体走 AES-GCM 加密（口令由用户设置）。
class AppConfigBackup {
  static const String kind = "qinglong_app_config";
  static const int version = 1;

  /// 壁纸配置在 SharedPreferences 中的键（与 WallpaperService 保持一致）
  static const String wallpaperPrefKey = "wallpaper_config_v1";

  /// 全局设置白名单：只收界面/行为偏好，不收临时状态、AI 会话、京东 Cookie 等。
  static const List<String> _globalKeys = [
    spThemeStyle,
    spThemeFollowSystem,
    spTextScaleFactor,
    spTextFontWeight,
    spPrimaryTextColor,
    spSecondaryTextColor,
    spShowLine,
    spShowWrap,
    spUseWebCodeEditor,
    spAutoShowLog,
    spLogAutoJump2Bottom,
    spAndroidKeyboardError,
    spSingleInstance,
    spClassicPageTransition,
    spBgBlurSigma,
    spBlurEffect,
    spCardBlurSigma,
    spCardSolidOpacity,
    spCardSolidColor,
    spOpenAuth,
    spVIP,
    spVIPLOGO,
    spLocalBackUpFileExperiedTime,
    spWebDavUrl,
    spWebDavUser,
    spWebDavPassword,
    spWebDavDir,
    spWebDavEncryptPass,
    spWebDavAuto,
    wallpaperPrefKey,
    spWebDavAllowSelfSigned,
  ];

  /// 账号槽位级设置，实际 key 形如 `${base}_$index`。
  static const List<String> _accountScopedBases = [
    spICloud,
    spEnvBackTime,
    spSubscribeBackTime,
    spConfigBackTime,
    spWebDavAuto,
    spWebDavLastBackTime,
    spWebDavLastAutoBackTime,
  ];

  static bool _isAccountScoped(String key) {
    for (final base in _accountScopedBases) {
      final prefix = "${base}_";
      if (!key.startsWith(prefix)) continue;
      final suffix = key.substring(prefix.length);
      if (suffix.isNotEmpty && int.tryParse(suffix) != null) return true;
    }
    return false;
  }

  /// AI 助手：模型配置、场景授权、MCP、会话记录与设备口令都在 agent_ 前缀下。
  /// 其中 API Key 由设备口令加密，设备口令一起备份才能在新安装上解密。
  static bool _isAgentKey(String key) => key.startsWith("agent_");

  /// 京东助手：账号、面板绑定、Cookie/Token 都在 jdck_ 前缀下。
  static bool _isJdckKey(String key) => key.startsWith("jdck_");

  static Map<String, dynamic> _encodeValue(Object? value) {
    if (value is bool) return {"t": "b", "v": value};
    if (value is int) return {"t": "i", "v": value};
    if (value is double) return {"t": "d", "v": value};
    if (value is List<String>) return {"t": "ls", "v": value};
    return {"t": "s", "v": value?.toString() ?? ""};
  }

  static Future<void> _applyValue(String key, Map item) async {
    final type = item["t"];
    final value = item["v"];
    switch (type) {
      case "b":
        if (value is bool) await SpUtil.putBool(key, value);
        break;
      case "i":
        if (value is num) await SpUtil.putInt(key, value.toInt());
        break;
      case "d":
        if (value is num) await SpUtil.putDouble(key, value.toDouble());
        break;
      case "ls":
        if (value is List) {
          await SpUtil.putStringList(
            key,
            value.map((e) => e.toString()).toList(),
          );
        }
        break;
      default:
        if (value != null) await SpUtil.putString(key, value.toString());
    }
  }

  /// 汇总当前 App 配置（账号 + 设置 + 本地壁纸文件）。
  static Future<Map<String, dynamic>> collect() async {
    final settings = <String, Map<String, dynamic>>{};
    final keys = SpUtil.getKeys() ?? <String>{};
    for (final key in keys) {
      if (_globalKeys.contains(key) ||
          _isAccountScoped(key) ||
          _isAgentKey(key) ||
          _isJdckKey(key)) {
        settings[key] = _encodeValue(SpUtil.getDynamic(key));
      }
    }

    // 本地壁纸是文件（docs/wallpapers/xxx），只存配置会导致重装后图片丢失
    String? wallpaperPath;
    String? wallpaperData;
    try {
      final raw = SpUtil.getString(wallpaperPrefKey);
      if (raw.isNotEmpty) {
        final cfg = jsonDecode(raw);
        if (cfg is Map && cfg["type"] == "local") {
          final rel = cfg["localPath"]?.toString() ?? "";
          if (rel.isNotEmpty) {
            final docs = await getApplicationDocumentsDirectory();
            final file = File("${docs.path}/$rel");
            if (await file.exists()) {
              wallpaperPath = rel;
              wallpaperData = base64Encode(await file.readAsBytes());
            }
          }
        }
      }
    } catch (_) {
      // 壁纸读取失败不影响其余配置备份
    }

    List<dynamic> history = [];
    List<dynamic> tokens = [];
    try {
      final h = jsonDecode(SpUtil.getString(spLoginHistory, defValue: "[]"));
      if (h is List) history = h;
    } catch (_) {}
    try {
      final t = jsonDecode(SpUtil.getString(spTokenBeanList, defValue: "[]"));
      if (t is List) tokens = t;
    } catch (_) {}

    return {
      "kind": kind,
      "v": version,
      "createdAt": DateTime.now().toIso8601String(),
      "accounts": {"history": history, "tokens": tokens},
      "settings": settings,
      "wallpaper":
          wallpaperPath == null
              ? null
              : {"path": wallpaperPath, "data": wallpaperData},
    };
  }

  /// 生成加密备份字节（文件名由 [suggestFileName] 提供，交给系统另存为）。
  static Future<Uint8List> exportBytes(String password) async {
    final payload = await collect();
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    return CryptoUtils.encryptBytes(plain, password);
  }

  static String suggestFileName() {
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r"[:.]"), "-")
        .split("+")
        .first;
    return "qinglong_app_config_$stamp.qlbak";
  }

  /// 非 Android 平台兜底：写入临时目录，供系统分享面板另存。
  static Future<File> writeTempFile(Uint8List bytes, String name) async {
    final dir = await getTemporaryDirectory();
    final file = File("${dir.path}/$name");
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// 从加密文件恢复。口令错误或文件损坏时抛异常。
  static Future<void> restoreFromFile(String path, String password) async {
    final bytes = await File(path).readAsBytes();
    final plain = await CryptoUtils.decryptBytes(bytes, password);
    final decoded = jsonDecode(utf8.decode(plain));
    if (decoded is! Map<String, dynamic> || decoded["kind"] != kind) {
      throw Exception("不是 App 配置备份文件");
    }

    final settings = decoded["settings"];
    if (settings is Map) {
      for (final entry in settings.entries) {
        final item = entry.value;
        if (item is Map) {
          await _applyValue(entry.key.toString(), item);
        }
      }
    }

    final wallpaper = decoded["wallpaper"];
    if (wallpaper is Map && wallpaper["data"] != null) {
      try {
        final docs = await getApplicationDocumentsDirectory();
        final target = File("${docs.path}/${wallpaper["path"]}");
        await target.parent.create(recursive: true);
        await target.writeAsBytes(
          base64Decode(wallpaper["data"].toString()),
          flush: true,
        );
      } catch (_) {}
    }

    _restoreAccounts(decoded["accounts"]);

    // 刷新内存中的账号列表，登录页无需重启即可看到恢复的账号
    try {
      getIt<MultiAccountUserInfoViewModel>().reload();
    } catch (_) {}
  }

  /// 账号按 host 合并，避免覆盖当前已有账号。
  /// 备份里没有账号时不做任何写入，防止空备份把现有账号清空。
  static void _restoreAccounts(dynamic accounts) {
    if (accounts is! Map) return;
    final vm = getIt<MultiAccountUserInfoViewModel>();

    final history = accounts["history"];
    if (history is List) {
      for (final item in history) {
        if (item is! Map) continue;
        try {
          final bean = UserInfoBean.fromJson(Map<String, dynamic>.from(item));
          if (bean.host == null) continue;
          if (!vm.historyAccounts.any((e) => e.host == bean.host)) {
            vm.save2HistoryAccount(bean);
          }
        } catch (_) {}
      }
    }

    final tokens = accounts["tokens"];
    if (tokens is List && tokens.isNotEmpty) {
      final merged = <TokenBean>[...vm.tokenBeans];
      var added = false;
      for (final item in tokens) {
        if (item is! Map) continue;
        try {
          final bean = TokenBean.fromJson(Map<String, dynamic>.from(item));
          if (bean.host == null || bean.token == null) continue;
          if (!merged.any((e) => e.host == bean.host)) {
            merged.add(bean);
            added = true;
          }
        } catch (_) {}
      }
      if (added) vm.resetTokenBeans(merged);
    }
  }
}
