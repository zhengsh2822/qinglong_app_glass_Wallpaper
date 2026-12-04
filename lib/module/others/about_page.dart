import 'dart:io';

import 'package:dio/dio.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/http/system_proxy.dart';
import 'package:qinglong_app/base/ui/confirm_dialog.dart';
import 'package:qinglong_app/base/ui/wallpaper_page_route.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/module/others/update/panel_upgrade_page.dart';
import 'package:qinglong_app/base/sp_const.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/app_corner.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_background.dart';
import 'package:qinglong_app/base/ui/lazy_load_state.dart';
import 'package:qinglong_app/utils/share_utils.dart';
import 'package:qinglong_app/base/ui/qlvisible.dart';
import 'package:qinglong_app/base/ui/settings_widgets.dart';
import 'package:qinglong_app/module/home/system_bean.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'package:qinglong_app/utils/sp_utils.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../main.dart';

class AboutPage extends ConsumerStatefulWidget {
  const AboutPage({super.key});

  @override
  ConsumerState createState() => _AboutPageState();

  /// 检查新版安装包（顶层入口，供 app 启动主动提醒复用）。
  /// [autoRemind] = true 时同一 release 只提醒一次，不重复打扰。
  static Future<void> checkGithubUpdate(
    BuildContext context, {
    bool autoRemind = false,
  }) {
    return _AboutPageState.checkGithubUpdate(context, autoRemind: autoRemind);
  }
}

class _AboutPageState extends ConsumerState<AboutPage>
    with LazyLoadState<AboutPage> {
  String desc = "";
  String versionCode = "";

  /// 全局字重（build 顶部统一 watch，供标题/按钮使用）
  FontWeight _globalFw = FontWeight.w400;

  @override
  void initState() {
    super.initState();
    getInfo();
  }

  @override
  Widget build(BuildContext context) {
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    // 标题字重跟随全局粗细调节
    _globalFw = FontWeight(ref.watch(textWeightProvider));
    SystemBean? systemBean;

    try {
      systemBean = getIt<SystemBean>(
        instanceName:
            (SingleAccountPageState.of(context)?.index ?? 0).toString(),
      );
    } catch (e) {
      systemBean = SystemBean(version: "2.10.13", fromAutoGet: false);
    }
    final Widget scaffold = Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.transparent,
      appBar: QlAppBar(canBack: true, title: "关于软件"),
      body: SingleChildScrollView(
        child: SizedBox(
          width: MediaQuery.of(context).size.width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: MediaQuery.of(context).size.height / 25),
              Center(
                child: ClipPath(
                  clipper: ShapeBorderClipper(
                    shape: appCornerBorder(radius: 18),
                  ),
                  child: Image.asset("assets/images/ql.png", height: 60),
                ),
              ),
              const SizedBox(height: 15),
              Center(
                child: Text(
                  "青龙客户端",
                  style: TextStyle(
                    fontWeight: _globalFw,
                    color: ref.watch(themeProvider).themeColor.titleColor(),
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Center(
                child: Text(
                  "基于青龙开源项目打造的第三方${getPlatformName()}客户端",
                  style: TextStyle(
                    color: ref.watch(themeProvider).themeColor.descColor(),
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(height: 30),
              SettingsCard(
                child: Column(
                  children: [
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        customBorder: appCornerBorder(
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(18),
                            topRight: Radius.circular(18),
                          ),
                        ),
                        onTap: () => checkGithubUpdate(context),
                        child: Padding(
                          padding: const EdgeInsets.only(
                            left: 15,
                            right: 15,
                            top: 10,
                            bottom: 10,
                          ),
                          child: Row(
                            children: [
                              Text(
                                "版本",
                                style: TextStyle(
                                  color:
                                      ref
                                          .watch(themeProvider)
                                          .themeColor
                                          .titleColor(),
                                  fontSize: 16,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                "$desc ($versionCode)",
                                style: TextStyle(
                                  color:
                                      ref
                                          .watch(themeProvider)
                                          .themeColor
                                          .descColor(),
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(width: 5),
                              // 小刷新图标提示：点击检测 GitHub 新版安装包
                              Icon(
                                CupertinoIcons.refresh,
                                size: 14,
                                color:
                                    ref
                                        .watch(themeProvider)
                                        .themeColor
                                        .descColor(),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Divider(indent: 15, height: 1),
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        customBorder: appCornerBorder(
                          borderRadius: const BorderRadius.only(
                            bottomLeft: Radius.circular(18),
                            bottomRight: Radius.circular(18),
                          ),
                        ),
                        onTap: () {
                          _checkUpdate();
                        },
                        child: Padding(
                          padding: const EdgeInsets.only(
                            left: 15,
                            right: 15,
                            bottom: 10,
                            top: 10,
                          ),
                          child: Row(
                            children: [
                              Text(
                                "青龙服务端",
                                style: TextStyle(
                                  color:
                                      ref
                                          .watch(themeProvider)
                                          .themeColor
                                          .titleColor(),
                                  fontSize: 16,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                "${systemBean.version}",
                                style: TextStyle(
                                  color:
                                      ref
                                          .watch(themeProvider)
                                          .themeColor
                                          .descColor(),
                                  fontSize: 16,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),
              const SectionHeader(
                title: "主要改进",
                padding: EdgeInsets.symmetric(horizontal: 30),
              ),
              const SizedBox(height: 10),
              SettingsCard(
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 15,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: Text(
                    "基于 ayoulx/qinglong-app 二次开发：\n"
                    "· 全局可更换壁纸 + 液态玻璃 / 胶囊 Tab / G2 圆角\n"
                    "· 多账号与 AI 会话隔离\n"
                    "· 仪表盘对齐 Web 端\n"
                    "· AI 助手（内置 / 远程 + MCP）\n"
                    "· 脚本历史版本、多定时规则\n"
                    "· 日志增强 + 统一选择菜单\n"
                    "· 本地 / WebDAV / iCloud 备份\n"
                    "· 沉浸式适配 + 金标联盟机制\n"
                    "· Flutter 3.47.9 升级\n",
                    style: TextStyle(
                      color: ref.watch(themeProvider).customPrimaryTextColor,
                      fontSize: 13,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 30),
              const SectionHeader(
                title: "反馈",
                padding: EdgeInsets.symmetric(horizontal: 30),
              ),
              const SizedBox(height: 10),
              SettingsCard(
                child: Column(
                  children: [
                    QlVisible(
                      childReplace: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          customBorder: appCornerBorder(
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(18),
                              topRight: Radius.circular(18),
                            ),
                          ),
                          onTap: () async {
                            try {
                              await launchUrl(
                                Uri.tryParse(
                                  "https://github.com/zhengsh2822/qinglong_app_glass_Wallpaper/releases",
                                )!,
                              );
                            } catch (e) {
                              logger.e(e);
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 10,
                              horizontal: 15,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  CupertinoIcons.cloud_download,
                                  color: ref.watch(themeProvider).primaryColor,
                                  size: 20,
                                ),
                                const SizedBox(width: 15),
                                Text(
                                  "下载地址",
                                  style: TextStyle(
                                    color:
                                        ref
                                            .watch(themeProvider)
                                            .themeColor
                                            .titleColor(),
                                    fontSize: 16,
                                  ),
                                ),
                                const Spacer(),
                                const SizedBox(width: 5),
                                Icon(
                                  CupertinoIcons.right_chevron,
                                  size: 16,
                                  color:
                                      ref
                                          .watch(themeProvider)
                                          .themeColor
                                          .descColor(),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          customBorder: appCornerBorder(
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(18),
                              topRight: Radius.circular(18),
                            ),
                          ),
                          onTap: () async {},
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 10,
                              horizontal: 15,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  CupertinoIcons.heart,
                                  color: ref.watch(themeProvider).primaryColor,
                                  size: 20,
                                ),
                                const SizedBox(width: 15),
                                Text(
                                  "在 App Store 评分",
                                  style: TextStyle(
                                    color:
                                        ref
                                            .watch(themeProvider)
                                            .themeColor
                                            .titleColor(),
                                    fontSize: 16,
                                  ),
                                ),
                                const Spacer(),
                                Icon(
                                  CupertinoIcons.right_chevron,
                                  size: 16,
                                  color:
                                      ref
                                          .watch(themeProvider)
                                          .themeColor
                                          .descColor(),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Divider(indent: 50, height: 1),
                    SettingsTapRow(
                      icon: CupertinoIcons.shield,
                      title: "用户协议",
                      onTap: () {
                        _launchURL("https://newtab.work/PrivacyPolicy.html");
                      },
                    ),
                    const Divider(indent: 50, height: 1),
                    SettingsTapRow(
                      icon: CupertinoIcons.paperplane,
                      title: "App更新通知",
                      onTap: () {
                        _launchURL("https://t.me/qinglongapp");
                      },
                    ),
                    const Divider(indent: 50, height: 1),
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        customBorder: appCornerBorder(
                          borderRadius: const BorderRadius.only(
                            bottomLeft: Radius.circular(18),
                            bottomRight: Radius.circular(18),
                          ),
                        ),
                        onTap: () {
                          if (Platform.isAndroid) {
                            ShareUtils.shareApp();
                          } else {
                            ShareUtils.shareApp();
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 15,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                CupertinoIcons.share,
                                color: ref.watch(themeProvider).primaryColor,
                                size: 20,
                              ),
                              const SizedBox(width: 15),
                              Text(
                                "分享App",
                                style: TextStyle(
                                  color:
                                      ref
                                          .watch(themeProvider)
                                          .themeColor
                                          .titleColor(),
                                  fontSize: 16,
                                ),
                              ),
                              const Spacer(),
                              Icon(
                                CupertinoIcons.right_chevron,
                                size: 16,
                                color:
                                    ref
                                        .watch(themeProvider)
                                        .themeColor
                                        .descColor(),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),
              Center(
                child: Text(
                  "APP不会收集任何关于您的信息,使用前请仔细阅读用户协议",
                  style: TextStyle(
                    color: ref.watch(themeProvider).themeColor.descColor(),
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(height: 15),
            ],
          ),
        ),
      ),
    );
    return isCyber ? CyberBackground(child: scaffold) : scaffold;
  }

  void _launchURL(String url) async {
    try {
      await launchUrl(Uri.tryParse(url.trimLeft())!);
    } catch (e) {
      logger.e(e);
    }
  }

  void getInfo() async {
    String version = "3.0.0";
    versionCode = "300";
    desc = version;
    setState(() {});
  }

  @override
  void onLazyLoad() {}

  void _checkUpdate() async {
    var response = await SingleAccountPageState.ofApi(context).checkUpdate();
    if (!mounted) return;
    if (response.success) {
      if (response.bean?.hasNewVersion ?? false) {
        // 2.24.0 起面板升级任务化（下载暂存→校验依赖→重启应用，失败可回退）；
        // 旧版 ql update 流程曾因依赖未装完导致面板起不来，应用内升级只对 2.24.0+ 开放
        final String index =
            (SingleAccountPageState.of(context)?.index ?? 0).toString();
        final bool upgradeSupported =
            getIt<SystemBean>(instanceName: index).isUpperVersion2_24_0();

        final String content =
            upgradeSupported
                ? "${response.bean?.lastLog ?? ''}\n\n"
                    "将采用 2.24.0+ 安全升级流程：自动下载校验并准备依赖后，"
                    "由你确认重启面板应用更新；升级过程不影响环境变量、任务、脚本等数据。"
                : "${response.bean?.lastLog ?? ''}\n\n"
                    "当前面板版本低于 2.24.0，暂不支持应用内安全升级"
                    "（旧版更新流程易出现依赖未装完导致面板无法启动）。\n"
                    "请先在服务器/网页端手动升级面板到 2.24.0 及以上。";

        final dynamic confirmed = await showConfirmDialog(
          context,
          title: "青龙服务端发现新版本 ${response.bean?.lastVersion}",
          content: content,
          confirmLabel: upgradeSupported ? "立即更新" : "知道了",
          cancelLabel: upgradeSupported ? "稍后再说" : "关闭",
        );

        if (confirmed == true && upgradeSupported && mounted) {
          Navigator.of(context).push(
            WallpaperPageRoute(
              builder:
                  (context) => PanelUpgradePage(
                    targetVersion: response.bean?.lastVersion,
                  ),
            ),
          );
        }
      } else {
        "已经是新版本".toast();
      }
    }
  }

  /// 获取新版安装包信息：GitHub Releases latest 与本地已装安装包对比。
  /// 构建版本号固定不变（3.0.0+300），仅靠序号/时间判断是否有新安装包；
  /// 用户主动点击"版本"行时检测；[autoRemind] 为 true 时供 app 启动主动提醒。
  ///
  /// 判定规则（序号优先，时间兜底）：
  /// 1. 序号可比（GitHub 附件名与本地 LOCAL_BUILD_NO 均带序号）：GitHub 序号必须
  ///    严格大于本地构建序号才算新版；相等即同一包（解决"先构建安装、
  ///    后上传 GitHub"场景的误报，也保证"装上最新包后不再提示"）
  /// 2. 序号不可比（任一方无序号）：退回附件上传时间对比，需晚于本地构建时间
  ///    LOCAL_BUILD_TIME。
  ///
  /// 新版判定只与"本地当前安装包"（构建注入序号/时间）比较，不再使用
  /// "点击过获取"作为已确认基准，因此点"获取安装包"跳转 GitHub 不会
  /// 被当成已是最新；只要本地还没装上 GitHub 的新包，刷新就始终能提醒。
  ///
  /// [autoRemind] = true（冷启动主动提醒）：
  /// - 命中新版本且该版本未提醒过（[spGithubLastRemindTime]/[spGithubLastRemindNo]）
  ///   才弹窗；弹窗后记录"已提醒"，同一版本不再重复打扰
  /// - "已是最新"/网络异常时静默，不 toast
  static Future<void> checkGithubUpdate(
    BuildContext context, {
    bool autoRemind = false,
  }) async {
    const String releaseUrl =
        'https://github.com/zhengsh2822/qinglong_app_glass_Wallpaper/releases/latest';
    // iOS 跳过安装包版本检测：云构建 IPA 未注入 LOCAL_BUILD_NO/LOCAL_BUILD_TIME，
    // 本地无比对基准会恒判有新版；且 IPA 靠手动下载安装，App 内无法得知已装包序号。
    // 冷启动静默跳过；关于页手动刷新改为直接打开 GitHub release 页由用户自行查看。
    if (Platform.isIOS) {
      if (!autoRemind) {
        try {
          await launchUrl(Uri.parse(releaseUrl));
        } catch (e) {
          logger.e(e);
        }
      }
      return;
    }
    try {
      // GitHub API 走系统代理（Clash 等"系统代理"模式）：
      // Dart HttpClient 默认不读系统 HTTP 代理，直连在代理开启时反而失败
      final Dio dio = await SystemProxy.createDio();
      final resp = await dio.get(
        'https://api.github.com/repos/zhengsh2822/qinglong_app_glass_Wallpaper/releases/latest',
        options: Options(
          headers: {
            'Accept': 'application/vnd.github+json',
            'User-Agent': 'qinglong-app',
          },
          receiveTimeout: const Duration(seconds: 10),
          sendTimeout: const Duration(seconds: 10),
        ),
      );
      if (!context.mounted) return;
      if (resp.statusCode != 200 || resp.data is! Map) {
        // 主动提醒模式下静默（不 toast），避免每次启动打扰
        if (!autoRemind) "获取更新信息失败".toast();
        return;
      }
      final data = resp.data as Map;
      // 版本号固定不变，只能靠时间判断；
      // 上传新安装包时常替换同一 release 的附件（asset），release 的 published_at 不会更新，
      // 因此必须取 APK 附件的最新上传时间（updated_at）作为版本时间，否则永远检测不到新包。
      // 只认 .apk 附件：iOS 云构建 IPA 与 APK 同挂一个 release 且上传更晚，
      // 不过滤会选中 IPA（解析不出序号、时间必晚于本地构建）导致恒判有新版。
      DateTime? publishedAt;
      String? assetName;
      final assets = data['assets'];
      if (assets is List) {
        for (final a in assets) {
          if (a is Map) {
            final name = a['name']?.toString() ?? '';
            if (!name.toLowerCase().endsWith('.apk')) continue;
            final t = DateTime.tryParse(a['updated_at']?.toString() ?? '');
            if (t != null && (publishedAt == null || t.isAfter(publishedAt))) {
              publishedAt = t;
              assetName = name;
            }
          }
        }
      }
      publishedAt ??= DateTime.tryParse(data['published_at']?.toString() ?? '');
      if (publishedAt == null) {
        // 主动提醒模式下静默（不 toast），避免每次启动打扰
        if (!autoRemind) "获取更新信息失败".toast();
        return;
      }
      // 闭包内引用需要 final 局部变量（可空类型无法在闭包中窄化）
      final DateTime releaseTime = publishedAt;
      final int latestEpoch = releaseTime.millisecondsSinceEpoch;
      // 从附件文件名解析安装包序号（qinglong_app_glass_Wallpaper_v3.0.0_release_N.apk → N），
      // 无序号（旧命名）记为 0，交由时间戳判断兜底
      int githubNo = 0;
      if (assetName != null) {
        final m = RegExp(r'_(\d+)\.apk$').firstMatch(assetName);
        if (m != null) {
          githubNo = int.tryParse(m.group(1) ?? '') ?? 0;
        }
      }
      // 新版判定只与"本地当前安装包"（构建注入序号/时间）比较，不再使用
      // "点击过获取"作为已确认基准：点跳转 GitHub 不会当成已是最新，
      // 只要本地还没装上 GitHub 的新包，手动刷新就始终能提醒
      // 构建时注入的本地构建时间戳 LOCAL_BUILD_TIME（epoch，0 表示未注入不参与比较）
      // 兼容秒/毫秒两种单位：毫秒时间戳为 13 位（≥1e11），秒为 10 位（<1e11），
      // 若传入的是秒则自动放大 1000 倍，避免与 GitHub updated_at 毫秒对比失效
      final localBuildRaw =
          int.tryParse(const String.fromEnvironment('LOCAL_BUILD_TIME')) ?? 0;
      final int localBuildAt =
          localBuildRaw > 0 && localBuildRaw < 100000000000
              ? localBuildRaw * 1000
              : localBuildRaw;
      // 构建时注入的本地安装包序号 LOCAL_BUILD_NO（0 表示未注入不参与比较）
      final int localBuildNo =
          int.tryParse(const String.fromEnvironment('LOCAL_BUILD_NO')) ?? 0;
      // 序号可比（GitHub 与本地均带序号）时以序号为准：
      // GitHub 序号必须严格大于本地构建序号才算新版，等于即本地已装上该包
      //（解决"先本地构建安装、后上传 GitHub"场景的误报，也保证装上新包后不再提示）
      final bool canCompareNo = githubNo > 0 && localBuildNo > 0;
      final bool newByNo = canCompareNo && githubNo > localBuildNo;
      // 时间基准：仅在序号无法比较（GitHub 或本地无序号）时兜底
      final bool newByTime =
          !canCompareNo && (localBuildAt == 0 || latestEpoch > localBuildAt);
      if (!newByTime && !newByNo) {
        // 主动提醒模式下静默（不 toast），避免每次启动打扰
        if (!autoRemind) "已是最新安装包".toast();
        return;
      }

      // 冷启动主动提醒：同一版本只提醒一次——命中新版本即记录"已提醒"，
      // 下次启动不再重复提醒该版本（用户选"稍后"或"获取安装包"都一样）
      if (autoRemind) {
        final remindAt = SpUtil.getInt(spGithubLastRemindTime, defValue: 0);
        final remindNo = SpUtil.getInt(spGithubLastRemindNo, defValue: 0);
        // 序号路径：GitHub 序号 <= 已提醒序号，说明该版本已提醒过
        // 时间路径：附件时间 <= 已提醒时间，说明该版本已提醒过
        if ((newByNo && remindNo >= githubNo) ||
            (newByTime && remindAt >= latestEpoch)) {
          return;
        }
        SpUtil.putInt(spGithubLastRemindTime, latestEpoch);
        if (githubNo > 0) {
          SpUtil.putInt(spGithubLastRemindNo, githubNo);
        }
      }
      final name =
          (data['name']?.toString().isNotEmpty ?? false)
              ? data['name'].toString()
              : (data['tag_name']?.toString() ?? '新版本');
      final body = (data['body']?.toString() ?? '').trim();
      final local = releaseTime.toLocal();
      final timeStr =
          '${local.year}-${local.month.toString().padLeft(2, '0')}-'
          '${local.day.toString().padLeft(2, '0')} '
          '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
      final content =
          '名称：$name\n发布时间：$timeStr\n${body.length > 200 ? '${body.substring(0, 200)}...' : body}';

      // 点击"获取安装包"跳转 GitHub 下载；不写任何"已确认"状态，
      // 只要本地没装上新包，之后手动刷新/冷启动仍能继续提醒
      void openGithub() {
        launchUrl(Uri.parse(releaseUrl));
      }

      // 三模式通用 frosted glass 弹窗（赛博/毛玻璃/默认统一走新 UI）
      if (!context.mounted) return;
      showConfirmDialog(
        context,
        title: "发现新版安装包",
        content: content,
        cancelLabel: "稍后",
        confirmLabel: "获取安装包",
      ).then((confirmed) {
        if (confirmed == true) openGithub();
      });
    } catch (e) {
      // 主动提醒模式下网络异常静默，不 toast
      if (!autoRemind) "网络异常，无法获取更新信息".toast();
    }
  }
}

String getPlatformName() {
  if (Platform.isAndroid) {
    return "Android";
  }
  return "iOS";
}
