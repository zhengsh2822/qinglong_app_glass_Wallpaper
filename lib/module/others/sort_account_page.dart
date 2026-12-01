import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/multi_account_userinfo_viewmodel.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/app_colors.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/confirm_dialog.dart';
import 'package:qinglong_app/base/ui/elastic_reorder_list.dart';
import 'package:qinglong_app/base/ui/spring_scroll_view.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_background.dart';
import 'package:qinglong_app/base/ui/glass_card.dart';
import 'package:qinglong_app/base/userinfo_viewmodel.dart';

import '../../base/commit_button.dart';
import '../../main.dart';

class SortAccountPage extends ConsumerStatefulWidget {
  const SortAccountPage({super.key});

  @override
  ConsumerState<SortAccountPage> createState() => _ChangeAccountPageState();
}

class _ChangeAccountPageState extends ConsumerState<SortAccountPage> {
  List<TokenBean> list = [];

  @override
  void initState() {
    try {
      String json = jsonEncode(
        getIt<MultiAccountUserInfoViewModel>().tokenBeans,
      );
      list.addAll(
        (jsonDecode(json) as List).map((e) => TokenBean.fromJson(e)).toList(),
      );
    } catch (e) { /* ignore: failure is non-critical */ }

    super.initState();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    final Widget scaffold = Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      appBar: QlAppBar(
        title: "账号排序",
        actions: [
          CommitButton(
            title: "保存",
            onTap: () {
              getIt<MultiAccountUserInfoViewModel>().resetTokenBeans(list);
              final bool isCyber =
                  ref.read(themeProvider).themeMode == modeCyber;
              if (isCyber) {
                showConfirmDialog(
                  context,
                  title: '保存成功',
                  content: '重启APP后,新的顺序开始生效',
                  confirmLabel: '知道了',
                  danger: false,
                ).then((confirmed) {
                  // 原代码仅关闭弹窗，无额外操作
                });
                return;
              }
              showCupertinoDialog(
                useRootNavigator: false,
                context: context,
                builder:
                    (context) => CupertinoAlertDialog(
                      title: const Text("保存成功"),
                      content: const Text("重启APP后,新的顺序开始生效"),
                      actions: [
                        CupertinoDialogAction(
                          child: Text(
                            "知道了",
                            style: TextStyle(
                              color: ref.watch(themeProvider).primaryColor,
                            ),
                          ),
                          onPressed: () async {
                            Navigator.of(context).pop();
                          },
                        ),
                      ],
                    ),
              );
            },
          ),
        ],
      ),
      // 弹性重排列表：长按 320ms 抓取（抓取放大 + 邻卡弹性让位 + 落位回弹）
      body: SpringScrollView(
        padding: const EdgeInsets.only(top: 10),
        child: ElasticReorderList<TokenBean>(
          items: list,
        // key 唯一性：多个账号登录同一 host 或存在未登录账号时 host 可能
        // 重复，ValueKey(e.host) 会撞 key → 用 ObjectKey(e)（对象引用唯一，
        // 重排时引用不变，key 稳定）
        itemKey: (TokenBean e) => ObjectKey(e),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        autoScroll: false,
        itemBuilder: (context, e, index) {
          return GlassListItemCard(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            sigma: 10,
            child: buildCell(e),
          );
        },
        onReorder: (int oldIndex, int newIndex) {
          setState(() {
            //交换数据
            if (newIndex > oldIndex) {
              newIndex -= 1;
            }
            final TokenBean item = list.removeAt(oldIndex);
            list.insert(newIndex, item);
          });
        },
        ),
      ),
    );
    return isCyber ? CyberBackground(child: scaffold) : scaffold;
  }

  Widget buildCell(TokenBean model) {
    Widget child = ListTile(
      title: Text(
        model.host ?? "",
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: ref.watch(themeProvider).themeColor.titleColor(),
        ),
      ),
      subtitle: Text(
        model.alias ?? "",
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: ref.watch(themeProvider).themeColor.descColor(),
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 15),
      minVerticalPadding: 10,
      trailing:
          (model.token != null && model.token!.isNotEmpty)
              ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: ref.watch(themeProvider).primaryColor,
                    width: 1,
                  ),
                ),
                child: Text(
                  "已登录",
                  style: TextStyle(
                    color: ref.watch(themeProvider).primaryColor,
                    fontSize: 12,
                  ),
                ),
              )
              : Container(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: AppColors.danger, width: 1),
                ),
                child: const Text(
                  "未登录",
                  style: TextStyle(color: AppColors.danger, fontSize: 12),
                ),
              ),
    );
    if (model.host == null || model.host!.isEmpty) {
      return child;
    }

    return child;
  }
}
