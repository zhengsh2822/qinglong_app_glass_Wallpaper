import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/confirm_dialog.dart';
import 'package:qinglong_app/base/ui/glass_card.dart';
import 'package:qinglong_app/base/ui/tag_chip.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'package:qinglong_app/utils/utils.dart';

import 'appkey_page.dart';
import 'appkey_viewmodel.dart';

class AppKeyDetailDetailPage extends ConsumerStatefulWidget {
  final Map<String, dynamic> bean;

  const AppKeyDetailDetailPage(this.bean, {super.key});

  @override
  ConsumerState<AppKeyDetailDetailPage> createState() => _TaskDetailPageState();
}

class _TaskDetailPageState extends ConsumerState<AppKeyDetailDetailPage> {
  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: QlAppBar(
        canBack: true,
        backCall: () {
          Navigator.of(context).pop();
        },
        title: widget.bean["name"] ?? "",
      ),
      body: GlassPageBackground(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              AppKeyDetailCell(
                title: 'Client ID	',
                desc: widget.bean >> "client_id",
              ),
              const SizedBox(height: 5),
              AppKeyDetailCell(
                title: 'Client Secret	',
                obtext: true,
                desc: widget.bean >> "client_secret",
              ),
              const SizedBox(height: 5),
              Padding(
                padding: const EdgeInsets.only(top: 10, right: 10, bottom: 10),
                child: Text(
                  "权限",
                  style: TextStyle(
                    color: ref.watch(themeProvider).themeColor.titleColor(),
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Material(
                color: Colors.transparent,
                child: Wrap(
                  runSpacing: 5,
                  spacing: 5,
                  children:
                      AppKeyViewModel.getScopeNames(
                        (widget.bean["scopes"] as List<dynamic>?),
                      ).map((e) => TagChip(label: e)).toList(),
                ),
              ),
              const Spacer(),
              // 青龙 2.25+：system 为面板内置应用，服务端禁止删除（403）
              if (widget.bean["name"] != "system")
                Center(
                  child: SizedBox(
                    width: MediaQuery.of(context).size.width - 80,
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      alignment: Alignment.center,
                      color: Colors.red,
                      child: const Text(
                        "删 除",
                        style: TextStyle(fontSize: 16, color: Colors.white),
                      ),
                      onPressed: () {
                        _del(context, ref);
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _del(BuildContext context1, WidgetRef ref) {
    showConfirmDialog(
      context1,
      title: "确认删除",
      content: "确认删除应用 ${widget.bean["name"] ?? ""} 吗",
      danger: true,
    ).then((confirmed) {
      if (!context1.mounted) return;
      if (confirmed != true) return;
      EasyLoading.show(status: "删除中");
      ref
          .read(
            SingleAccountPageState.ofAppKeyProvider(context1)(
              getProviderName(context1),
            ),
          )
          .delAppKey(context1, getAppKeyId(widget.bean))
          .then((value) {
            EasyLoading.dismiss();
            if (!context1.mounted) return;
            Navigator.of(context1).pop(true);
          })
          .catchError((_, __) {
            EasyLoading.dismiss();
          });
    });
  }
}

class AppKeyDetailCell extends ConsumerWidget {
  final String title;
  final String? desc;
  final Widget? icon;
  final bool hideDivide;
  final bool obtext;

  const AppKeyDetailCell({
    super.key,
    required this.title,
    this.desc,
    this.icon,
    this.hideDivide = false,
    this.obtext = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 10, right: 10, bottom: 10),
          child: Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  color: ref.watch(themeProvider).themeColor.titleColor(),
                  fontSize: 16,
                ),
              ),
              const SizedBox(width: 30),
              desc != null
                  ? Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: desc ?? ''));
                        "已复制到剪切板".toast();
                      },
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          obtext ? "*******" : desc!,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color:
                                ref.watch(themeProvider).themeColor.descColor(),
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  )
                  : Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: icon!,
                    ),
                  ),
            ],
          ),
        ),
        hideDivide ? const SizedBox.shrink() : const Divider(height: 1),
      ],
    );
  }
}

extension DynamicEmptyHandle on Map<String, dynamic> {
  String operator >>(Object key) {
    if (containsKey(key)) {
      dynamic value = this[key];
      if (value != null) {
        if (value is String) {
          if (value.isNotEmpty) {
            return value;
          }
        } else {
          return value.toString();
        }
      }
    }
    return "- -";
  }

  String operator >>>(Object key) {
    if (containsKey(key)) {
      dynamic value = this[key];
      if (value != null) {
        if (value is String) {
          if (value.isNotEmpty) {
            return value;
          }
        } else {
          return value.toString();
        }
      }
    }
    return "";
  }
}
