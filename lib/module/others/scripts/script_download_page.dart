import 'dart:io';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qinglong_app/base/commit_button.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/ui/glass_card.dart';
import 'package:qinglong_app/base/ui/keyboard_inset.dart';
import 'package:qinglong_app/module/subscribe/add_subscribe_page.dart';
import 'package:path/path.dart';
import 'package:qinglong_app/utils/address_text.dart';
import 'package:qinglong_app/utils/download_dir_utils.dart';
import 'package:qinglong_app/utils/extension.dart';
import 'package:qinglong_app/base/ui/copyable_selectable_text.dart';


class ScriptDownloadPage extends ConsumerStatefulWidget {
  const ScriptDownloadPage({super.key});

  @override
  ConsumerState<ScriptDownloadPage> createState() => _ScriptDownloadPageState();
}

class _ScriptDownloadPageState extends ConsumerState<ScriptDownloadPage> {
  late TextEditingController controller;

  @override
  void initState() {
    controller = TextEditingController(text: "");
    super.initState();
    focusNode.requestFocus();
  }

  FocusNode focusNode = FocusNode();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        appBar: QlAppBar(
          canBack: true,
          actions: [
            CommitButton(
              title: "下载",
              onTap: () {
                download(context);
              },
            ),
          ],
          title: "远程地址",
        ),
        body: KeyboardAvoidingView(child: GlassPageBackground(
          child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const TitleWidget("远程地址"),
              const SizedBox(height: 15),
              TextField(
                contextMenuBuilder: copyableEditableTextMenu,
                focusNode: focusNode,
                controller: controller,
                maxLines: 3,
                minLines: 1,
                decoration: const InputDecoration(hintText: "请输入远程地址"),
                autofocus: false,
              ),
            ],
          ),
        ),
        )),
      ),
    );
  }

  void download(BuildContext context) async {
    if (controller.text.isEmpty) {
      "请输入远程地址".toast();
      return;
    }
    // 规范协议头：中文输入法可能打出「ｈｔｔｐｓ：//」或大写
    final String url = normalizeUrlScheme(controller.text);
    if (!url.startsWith("http")) {
      "请输入合法的远程地址".toast();
      return;
    }
    EasyLoading.show(status: "下载中");
    try {
      var dio = Dio(
        BaseOptions(
          connectTimeout: Duration(milliseconds: 50000),
          receiveTimeout: Duration(milliseconds: 50000),
          sendTimeout: Duration(milliseconds: 50000),
          contentType: "application/json",
        ),
      );
      var response = await dio.get(url);
      EasyLoading.dismiss();
      if (response.statusCode == 200) {
        final path = await _localPath;
        String fileName = basename(url);
        File f = File(
          '$path/${DateTime.now().millisecondsSinceEpoch}_$fileName',
        );
        if (f.existsSync()) {
          f.deleteSync();
        }
        await f.writeAsString(response.data.toString());
        if (!context.mounted) return;
        Navigator.of(context).pop({"path": f.path, "name": fileName});
      } else {
        response.statusMessage?.toast();
      }
    } catch (e) {
      EasyLoading.dismiss();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    focusNode.dispose();
    super.dispose();
  }

  Future<String> get _localPath async {
    // Android 落到系统 Download/qinglong，文件管理器可见；不可写或非 Android 回退应用缓存目录
    final Directory? pub = await resolveAndroidScriptDownloadDirectory();
    if (pub != null) {
      return pub.path;
    }
    final directory = await getTemporaryDirectory();
    return directory.path;
  }
}
