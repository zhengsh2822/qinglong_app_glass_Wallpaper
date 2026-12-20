import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/app_colors.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/sp_const.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/app_corner.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_background.dart';
import 'package:qinglong_app/base/ui/glass_card.dart';
import 'package:qinglong_app/base/ui/glass_text_field.dart';
import 'package:qinglong_app/base/ui/keyboard_inset.dart';
import 'package:qinglong_app/base/ui/loading_widget.dart';
import 'package:qinglong_app/base/ui/optimized_frosted_glass.dart';
import 'package:qinglong_app/base/ui/selector_card.dart';
import 'package:qinglong_app/base/ui/selectable_chip.dart';
import 'package:qinglong_app/module/subscribe/add_subscribe_page.dart';
import 'package:qinglong_app/utils/address_text.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'package:qinglong_app/utils/sp_utils.dart';

import '../base/commit_button.dart';

/// 面板侧按网址使用的通知字段。只对这些字段做地址规范化：
/// token、密钥、账号这类值里冒号前后的字母大小写是有意义的，不能动。
const Set<String> _urlKeys = <String>{
  'gotifyUrl',
  'goCqHttpBotUrl',
  'chatUrl',
  'barkPush',
  'telegramBotApiHost',
  'ntfyUrl',
  'pushMeUrl',
  'openiLinkHubUrl',
  'chronocatURL',
  'webhookUrl',
  'opushUrl',
};

/// 通知字段提交前的处理：网址字段里中文输入法打出的全角标点
/// （`https：//…`）转成半角，其余字段原样提交。
String normalizePushValue(String key, String value) =>
    _urlKeys.contains(key) ? normalizeUrlScheme(value) : value;

class PushSettingPage extends ConsumerStatefulWidget {
  const PushSettingPage({super.key});

  @override
  ConsumerState<PushSettingPage> createState() => _PushSettingPageState();
}

class _PushSettingPageState extends ConsumerState<PushSettingPage> {
  List<PushBean> list = [];

  PushBean? current;

  bool loading = true;

  @override
  void initState() {
    initData();
    super.initState();
    onLazyLoad();
  }

  @override
  Widget build(BuildContext context) {
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    final Widget scaffold = Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      appBar: QlAppBar(
        title: "通知设置",
        actions: [
          CommitButton(
            onTap: () {
              commit();
            },
          ),
        ],
      ),
      body: KeyboardAvoidingView(child: GlassPageBackground(
        child:
            loading
                ? const Center(child: LoadingWidget())
                : SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 10,
                    ),
                    child: SafeArea(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(height: 10),
                          // 通知方式选择 — 统一卡内展开选择器（SelectorCard
                          // 架构）：AnimatedSize 无痕展开 + 箭头旋转 + 选中即收起，
                          // 透明背景由外层毛玻璃卡壳提供底色圆角。
                          OptimizedFrostedGlass(
                            sigma: SpUtil.getDouble(
                              spCardBlurSigma,
                              defValue: 4,
                            ),
                            borderRadius: BorderRadius.circular(18),
                            child: Container(
                              decoration: ShapeDecoration(
                                color: Colors.transparent,
                                shape: appCornerBorder(
                                  radius: 18,
                                  side: BorderSide(
                                    color: CyberColors.cardStroke,
                                    width: 1,
                                  ),
                                ),
                              ),
                              child: SelectorCard(
                                title:
                                    current != null
                                        ? getNameByKey(current!.name)
                                        : "请选择",
                                subtitle: "通知方式",
                                collapseOnSelect: true,
                                items:
                                    list
                                        .map(
                                          (bean) => SelectorCardItem(
                                            title: getNameByKey(bean.name),
                                            subtitle:
                                                bean.children.isEmpty
                                                    ? "已关闭通知"
                                                    : "${bean.children.length} 项配置",
                                            selected: current?.key == bean.key,
                                            onTap: () {
                                              setState(() {
                                                current = bean;
                                              });
                                            },
                                          ),
                                        )
                                        .toList(),
                              ),
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children:
                                current?.children
                                    .map(
                                      (e) => Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const SizedBox(height: 15),
                                          TitleWidget(
                                            e.key,
                                            required: e.required,
                                          ),
                                          const SizedBox(height: 10),
                                          if (e.options != null &&
                                              e.options!.isNotEmpty)
                                            // 选项型字段（如 aibotkType /
                                            // webhookMethod）：自绘单选 chip，
                                            // 选中值写入同一 controller 提交
                                            Wrap(
                                              spacing: 10,
                                              runSpacing: 10,
                                              children:
                                                  e.options!
                                                      .map(
                                                        (opt) => SelectableChip(
                                                          label: opt.label,
                                                          selected:
                                                              e
                                                                      .controller
                                                                      .text ==
                                                                  opt.value,
                                                          onToggle: (_) {
                                                            setState(() {
                                                              e.controller.text =
                                                                  e.controller
                                                                              .text ==
                                                                          opt
                                                                              .value
                                                                      ? ''
                                                                      : opt.value;
                                                            });
                                                          },
                                                        ),
                                                      )
                                                      .toList(),
                                            )
                                          else
                                            GlassTextField(
                                              controller: e.controller,
                                              hintText: "请输入${e.key}",
                                              style: TextStyle(
                                                fontSize: 14,
                                                color:
                                                    isCyber
                                                        ? CyberColors.titleWhite
                                                        : null,
                                                fontFamily: 'MiSans',
                                              ),
                                            ),
                                          const SizedBox(height: 10),
                                          Text(
                                            e.name,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color:
                                                  ref
                                                      .watch(themeProvider)
                                                      .themeColor
                                                      .descColor(),
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                    .toList() ??
                                [],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
      )),
    );
    return isCyber ? CyberBackground(child: scaffold) : scaffold;
  }

  void initData() {
    var pushSetting = {
      "gotify": [
        {
          "label": 'gotifyUrl',
          "tip": 'gotify的url地址,例如 https://push.example.de:8080',
          "required": true,
        },
        {"label": 'gotifyToken', "tip": 'gotify的消息应用token码', "required": true},
        {"label": 'gotifyPriority', "tip": '推送消息的优先级'},
      ],
      "ntfy": [
        {
          "label": 'ntfyUrl',
          "tip": 'ntfy的url地址，例如 https://ntfy.sh',
          "required": true,
        },
        {"label": 'ntfyTopic', "tip": 'ntfy应用topic', "required": true},
        {"label": 'ntfyPriority', "tip": '推送消息的优先级'},
        {"label": 'ntfyToken', "tip": 'ntfy应用token'},
        {"label": 'ntfyUsername', "tip": 'ntfy应用用户名'},
        {"label": 'ntfyPassword', "tip": 'ntfy应用密码'},
        {"label": 'ntfyActions', "tip": 'ntfy用户动作'},
      ],
      "goCqHttpBot": [
        {
          "label": 'goCqHttpBotUrl',
          "tip":
              '推送到个人QQ: http://127.0.0.1/send_private_msg，群：http://127.0.0.1/send_group_msg',
          "required": true,
        },
        {"label": 'goCqHttpBotToken', "tip": '访问密钥', "required": true},
        {
          "label": 'goCqHttpBotQq',
          "tip":
              '如果GOBOT_URL设置 /send_private_msg 则需要填入 user_id=个人QQ 相反如果是 /send_group_msg 则需要填入 group_id=QQ群',
          "required": true,
        },
      ],
      "serverChan": [
        {
          "label": 'serverChanKey',
          // 2.25 起按密钥前缀分流 Max（scx-）/ SC3（sctp）/ Turbo，格式错误会直接报错
          "tip": 'Server酱 SendKey（支持 Turbo / SC3 / Server酱³ Max）',
          "required": true,
        },
      ],
      "pushDeer": [
        {
          "label": 'pushDeerKey',
          "tip": 'PushDeer的Key，https://github.com/easychen/pushdeer',
          "required": true,
        },
      ],
      "bark": [
        {
          "label": 'barkPush',
          "tip": 'Bark的信息IP/设备码，例如：https://api.day.app/XXXXXXXX',
          "required": true,
        },
        {"label": 'barkIcon', "tip": 'BARK推送图标,自定义推送图标 (需iOS15或以上才能显示)'},
        {"label": 'barkSound', "tip": 'BARK推送铃声,铃声列表去APP查看复制填写'},
        {"label": 'barkGroup', "tip": 'BARK推送消息的分组, 默认为qinglong'},
      ],
      "telegramBot": [
        {
          "label": 'telegramBotToken',
          "tip":
              'telegram机器人的token，例如：1077xxx4424:AAFjv0FcqxxxxxxgEMGfi22B4yh15R5uw',
          "required": true,
        },
        {
          "label": 'telegramBotUserId',
          "tip": 'telegram用户的id，例如：129xxx206',
          "required": true,
        },
        {"label": 'telegramBotProxyHost', "tip": '代理IP'},
        {"label": 'telegramBotProxyPort', "tip": '代理端口'},
        {
          "label": 'telegramBotProxyAuth',
          "tip": 'telegram代理配置认证参数, 用户名与密码用英文冒号连接 user:password',
        },
        {
          "label": 'telegramBotApiHost',
          "tip": 'telegram api自建的反向代理地址，默认tg官方api',
        },
      ],
      "dingtalkBot": [
        {
          "label": 'dingtalkBotToken',
          "tip":
              '钉钉机器人webhook token，例如：5a544165465465645d0f31dca676e7bd07415asdasd',
          "required": true,
        },
        {
          "label": 'dingtalkBotSecret',
          "tip": '密钥，机器人安全设置页面，加签一栏下面显示的SEC开头的字符串',
        },
      ],
      "weWorkBot": [
        {
          "label": 'weWorkBotKey',
          "tip":
              '企业微信机器人的 webhook(详见文档 https://work.weixin.qq.com/api/doc/90000/90136/91770)，例如：693a91f6-7xxx-4bc4-97a0-0ec2sifa5aaa',
          "required": true,
        },
      ],
      "weWorkApp": [
        {
          "label": 'weWorkAppKey',
          "tip":
              'corpid,corpsecret,touser(注:多个成员ID使用|隔开),agentid,消息类型(选填,不填默认文本消息类型) 注意用,号隔开(英文输入法的逗号)，例如：wwcfrs,B-76WERQ,qinglong,1000001,2COat',
          "required": true,
        },
      ],
      "aibotk": [
        {
          "label": 'aibotkKey',
          "tip":
              '密钥key，智能微秘书个人中心获取apikey，申请地址：https://wechat.aibotk.com/signup?from=ql',
          "required": true,
        },
        {
          "label": 'aibotkType',
          "tip": '发送的目标，群组或者好友',
          "required": true,
          "options": [
            {"label": '群聊', "value": 'room'},
            {"label": '好友', "value": 'contact'},
          ],
        },
        {
          "label": 'aibotkName',
          "tip":
              '要发送的用户昵称或群名，如果目标是群，需要填群名，如果目标是好友，需要填好友昵称',
          "required": true,
        },
      ],
      "iGot": [
        {
          "label": 'iGotPushKey',
          "tip": 'iGot的信息推送key，例如：https://push.hellyw.com/XXXXXXXX',
          "required": true,
        },
      ],
      "pushPlus": [
        {
          "label": 'pushPlusToken',
          "tip":
              '微信扫码登录后一对一推送或一对多推送下面的token(您的Token)，不提供PUSH_PLUS_USER则默认为一对一推送',
          "required": true,
        },
        {
          "label": 'pushPlusUser',
          "tip":
              '一对多推送的“群组编码”（一对多推送下面->您的群组(如无则新建)->群组编码，如果您是创建群组人。也需点击“查看二维码”扫描绑定，否则不能接受群组消息推送）',
        },
      ],
      "wePlusBot": [
        {
          "label": 'wePlusBotToken',
          "tip":
              '用户令牌，扫描登录后 我的—>设置->令牌 中获取，参考 https://www.weplusbot.com/',
          "required": true,
        },
        {"label": 'wePlusBotReceiver', "tip": '消息接收人'},
        {
          "label": 'wePlusBotVersion',
          "tip": '调用版本；专业版填写pro，个人版填写personal，为空默认使用专业版',
        },
      ],
      "wxPusherBot": [
        {
          "label": 'wxPusherBotAppToken',
          "tip": 'wxPusherBot的appToken',
          "required": true,
        },
        {"label": 'wxPusherBotTopicIds', "tip": 'wxPusherBot的topicIds'},
        {"label": 'wxPusherBotUids', "tip": 'wxPusherBot的uids'},
      ],
      "wxPusherSpt": [
        {
          "label": 'wxPusherSptList',
          "tip": 'wxPusherSpt的SPT',
          "required": true,
        },
      ],
      "openiLink": [
        {
          "label": 'openiLinkAppToken',
          "tip":
              'OpeniLink的app_token，在OpeniLink Hub后台安装App后获取，参考 https://openilink.com/docs/hub/apps',
          "required": true,
        },
        {
          "label": 'openiLinkHubUrl',
          "tip":
              'OpeniLink Hub地址，默认为 https://hub.openilink.com，自建Hub时填写自己的地址',
        },
        {
          "label": 'openiLinkContextToken',
          "tip": 'OpeniLink的context_token，用于标识消息会话上下文，可从消息事件中获取',
        },
      ],
      "wpush": [
        {
          "label": 'wpushApiKey',
          "tip":
              'WPUSH的API Key，在 https://wpush.cn/settings 获取，参考 https://wpush.cn/docs',
          "required": true,
        },
        {
          "label": 'wpushChannel',
          "tip":
              '推送渠道，支持 wechat/app/sms/mail/webhook/dingtalk/feishu/wechat_work/clawbot/qqbot，默认 wechat',
        },
        {
          "label": 'wpushTopicCode',
          "tip": '可选，Topic 广播编码；填写后按 Topic 推送，参考 https://wpush.cn/docs',
        },
      ],
      // 青龙 2.25 新增通知渠道：opushKey 支持推送 key 或完整推送地址
      "opush": [
        {
          "label": 'opushKey',
          "tip":
              'Opush 的推送 key 或完整推送地址，在 Opush App 或 https://app.opu.sh 获取，例如：https://opu.sh/XXXXXXXX',
          "required": true,
        },
        {"label": 'opushGroup', "tip": 'Opush 推送消息的分组，可选'},
        {
          "label": 'opushLevel',
          "tip": 'Opush 推送消息的级别：active、timeSensitive、passive、critical，默认 active',
        },
        {"label": 'opushUrl', "tip": 'Opush 推送消息的跳转 URL，可选'},
      ],
      "chat": [
        {"label": 'chatUrl', "tip": 'chat的url地址', "required": true},
        {"label": 'chatToken', "tip": 'chat的token码', "required": true},
      ],
      "email": [
        {
          "label": 'emailService',
          "tip":
              '邮箱服务名称，比如126、163、Gmail、QQ等，支持列表https://nodemailer.com/smtp/well-known/',
          "required": true,
        },
        {"label": 'emailUser', "tip": '邮箱地址', "required": true},
        {"label": 'emailPass', "tip": '邮箱SMTP授权码', "required": true},
      ],
      "lark": [
        {
          "label": 'larkKey',
          "tip": '飞书群组机器人：https://www.feishu.cn/hc/zh-CN/articles/360024984973',
          "required": true,
        },
        {
          "label": 'larkSecret',
          "tip": '飞书群组机器人加签密钥，安全设置中开启签名校验后获得',
        },
      ],
      "pushMe": [
        {
          "label": 'pushMeKey',
          "tip": 'PushMe的Key，https://push.i-i.me/',
          "required": true,
        },
        {
          "label": 'pushMeUrl',
          "tip":
              '自建的PushMeServer消息接口地址，例如：http://127.0.0.1:3010，不填则使用官方消息接口',
        },
      ],
      "chronocat": [
        {
          "label": 'chronocatURL',
          "tip":
              'Chronocat Red 服务的连接地址 https://chronocat.vercel.app/install/docker/official/',
          "required": true,
        },
        {
          "label": 'chronocatQQ',
          "tip":
              '个人:user_id=个人QQ 群则填入group_id=QQ群 多个用英文;隔开同时支持个人和群 如：user_id=xxx;group_id=xxxx;group_id=xxxxx',
          "required": true,
        },
        {
          "label": 'chronocatToken',
          "tip": 'docker安装在持久化config目录下的chronocat.yml文件可找到',
          "required": true,
        },
      ],
      "webhook": [
        {
          "label": 'webhookMethod',
          "tip": '请求方法',
          "required": true,
          "options": [
            {"label": 'GET', "value": 'GET'},
            {"label": 'POST', "value": 'POST'},
            {"label": 'PUT', "value": 'PUT'},
          ],
        },
        {
          "label": 'webhookContentType',
          "tip": '请求头Content-Type',
          "required": true,
          "options": [
            {"label": 'text/plain', "value": 'text/plain'},
            {"label": 'application/json', "value": 'application/json'},
            {"label": 'multipart/form-data', "value": 'multipart/form-data'},
            {
              "label": 'application/x-www-form-urlencoded',
              "value": 'application/x-www-form-urlencoded',
            },
          ],
        },
        {
          "label": 'webhookUrl',
          "tip":
              '请求链接以http或者https开头。url或者body中必须包含\$title，\$content可选，对应api内容的位置',
          "required": true,
        },
        {
          "label": 'webhookHeaders',
          "tip": '请求头格式Custom-Header1: Header1，多个换行分割',
        },
        {
          "label": 'webhookBody',
          "tip": '请求体格式key1: value1，多个换行分割。url或者body中必须包含\$title，\$content可选，对应api内容的位置',
        },
      ],
      "已关闭": [],
    };

    for (var entry in pushSetting.entries) {
      list.add(
        PushBean(
          entry.key,
          entry.key,
          entry.value
              .map(
                (e) => PushChildBean(
                  e["label"].toString(),
                  e["tip"].toString(),
                  (e["required"] ?? false) as bool,
                  options: _parseOptions(e["options"]),
                ),
              )
              .toList(),
        ),
      );
    }
  }

  /// 字段的选项定义（仅选项型字段有）：
  /// `[{label, value}, ...]` → `[PushOption(label, value), ...]`
  static List<PushOption>? _parseOptions(dynamic raw) {
    if (raw is! List) return null;
    final result = <PushOption>[];
    for (final item in raw) {
      if (item is Map && item['value'] != null) {
        result.add(
          PushOption(
            item['label']?.toString() ?? item['value'].toString(),
            item['value'].toString(),
          ),
        );
      }
    }
    return result.isEmpty ? null : result;
  }

  void onLazyLoad() async {
    var response = await SingleAccountPageState.ofApi(context).getNotifcation();

    if (response.success) {
      String result = response.bean ?? "{}";
      Map<String, dynamic> json = jsonDecode(result);

      if (json.isEmpty) {
        current = list.last;
        setState(() {
          loading = false;
        });
        return;
      }
      String? type = json["type"];
      if (type == null || type.isEmpty) {
        current = list.last;
        setState(() {
          loading = false;
        });
        return;
      }

      int index = list.indexWhere((element) => element.key == type);
      if (index < 0) {
        setState(() {
          loading = false;
        });
        return;
      }

      for (var element in list[index].children) {
        element.controller.text = json[element.key]?.toString() ?? "";
      }
      current = list[index];
      setState(() {
        loading = false;
      });
    }
  }

  @override
  void dispose() {
    for (var push in list) {
      for (var child in push.children) {
        child.controller.dispose();
      }
    }
    super.dispose();
  }

  void commit() async {
    if (current == null || current!.key == "已关闭") {
      EasyLoading.show(status: "提交中");

      var response = await SingleAccountPageState.ofApi(
        context,
      ).updateNotifcation({});
      EasyLoading.dismiss();
      if (!mounted) return;
      if (response.success) {
        "设置成功".toast();
        // 设置类页面保存后留在本页，方便连续调整，不强制返回
      } else {
        response.message?.toast();
      }
      return;
    }
    int? index = current?.children.indexWhere(
      (element) => element.controller.text.isEmpty && element.required == true,
    );
    index ??= -1;
    if (index >= 0) {
      ("${current?.children[index].key}为必填项").toast();
      return;
    }

    EasyLoading.show(status: "提交中");

    Map<String, dynamic> params = {};

    params["type"] = current!.key.toString();
    params.addAll(current!.children2Json());
    var response = await SingleAccountPageState.ofApi(
      context,
    ).updateNotifcation(params);
    EasyLoading.dismiss();
    if (!mounted) return;
    if (response.success) {
      "设置成功".toast();
      // 设置类页面保存后留在本页，不强制返回
    } else {
      response.message?.toast();
    }
  }
}

class PushBean {
  String key;
  String name;
  List<PushChildBean> children;

  PushBean(this.key, this.name, this.children);

  Map<String, dynamic> children2Json() {
    Map<String, dynamic> data = {};

    for (var e in children) {
      data[e.key] = e.controller.text.isEmpty
          ? ''
          : normalizePushValue(e.key, e.controller.text.toString());
    }
    return data;
  }
}

/// 选项型通知字段的取值（如 aibotk 的 room/contact）
class PushOption {
  final String label;
  final String value;

  const PushOption(this.label, this.value);
}

class PushChildBean {
  String key;
  String name;
  bool required;

  /// 非空时为选项型字段：界面显示自绘单选 chip，选中值写入 controller
  List<PushOption>? options;
  TextEditingController controller = TextEditingController();

  PushChildBean(this.key, this.name, this.required, {this.options});
}

String getNameByKey(String key) {
  if (key == "gotify") {
    return "gotify";
  } else if (key == "ntfy") {
    return "Ntfy";
  } else if (key == "goCqHttpBot") {
    return "goCqHttpBot";
  } else if (key == "serverChan") {
    return "server酱";
  } else if (key == "pushDeer") {
    return "PushDeer";
  } else if (key == "bark") {
    return "Bark";
  } else if (key == "telegramBot") {
    return "Telegram机器人";
  } else if (key == "dingtalkBot") {
    return "钉钉机器人";
  } else if (key == "weWorkBot") {
    return "企业微信机器人";
  } else if (key == "weWorkApp") {
    return "企业微信应用";
  } else if (key == "aibotk") {
    return "智能微秘书";
  } else if (key == "iGot") {
    return "IGot";
  } else if (key == "pushPlus") {
    return "PushPlus";
  } else if (key == "wePlusBot") {
    return "微加机器人";
  } else if (key == "wxPusherBot") {
    return "wxPusher";
  } else if (key == "wxPusherSpt") {
    return "wxPusher(极简推送SPT)";
  } else if (key == "openiLink") {
    return "OpeniLink";
  } else if (key == "wpush") {
    return "WPUSH";
  } else if (key == "opush") {
    return "Opush";
  } else if (key == "chat") {
    return "群晖chat";
  } else if (key == "email") {
    return "邮箱";
  } else if (key == "lark") {
    return "飞书机器人";
  } else if (key == "pushMe") {
    return "PushMe";
  } else if (key == "chronocat") {
    return "Chronocat";
  } else if (key == "webhook") {
    return "自定义通知";
  }

  return "已关闭";
}
