import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qinglong_app/base/http/http.dart';
import 'package:qinglong_app/base/http/entries_loader.dart';
import 'package:qinglong_app/base/ql_app_bar.dart';
import 'package:qinglong_app/base/routes.dart';
import 'package:qinglong_app/base/single_account_page.dart';
import 'package:qinglong_app/base/theme.dart';
import 'package:qinglong_app/base/ui/confirm_dialog.dart';
import 'package:qinglong_app/base/ui/cyber/cyber_background.dart';
import 'package:qinglong_app/base/ui/floating_search_bar_area.dart';
import 'package:qinglong_app/base/ui/glass_card.dart';
import 'package:qinglong_app/base/ui/lazy_load_state.dart';
import 'package:qinglong_app/base/ui/loading_widget.dart';
import 'package:qinglong_app/base/ui/tree/models/script_data.dart';
import 'package:qinglong_app/module/others/scripts/folder_add_page.dart';
import 'package:qinglong_app/module/others/scripts/script_upload_page.dart';
import 'package:qinglong_app/utils/extension.dart';

import '../../../base/cupertino_sheet.dart';
import '../../../base/ui/tree/tree_view.dart';
import '../../../base/ui/tree/tree_view_controller.dart';
import '../../../main.dart';
import '../../home/system_bean.dart';
import 'package:qinglong_app/base/ui/content_entrance.dart';
import 'package:qinglong_app/base/ui/wallpaper_page_route.dart';

class ScriptPage extends ConsumerStatefulWidget {
  const ScriptPage({super.key});

  @override
  ConsumerState<ScriptPage> createState() => _ScriptPageState();
}

class _ScriptPageState extends ConsumerState<ScriptPage>
    with LazyLoadState<ScriptPage> {
  List<ScriptData> list = [];

  bool get _is25 => SingleAccountPageState.isPanel25(context);

  /// 青龙 2.25+：脚本目录分页（/scripts/entries），目录首次展开时懒加载子项
  final Set<String> _loadedScriptDirs = {};

  String? path;

  ScrollController controller = ScrollController();
  TextEditingController searchText = TextEditingController();
  Timer? _searchDebounce;

  bool buttonshow = false;

  void scrollToTop() {
    controller.animateTo(
      0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.linear,
    );
  }

  @override
  void initState() {
    super.initState();
    controller.addListener(floatingButtonVisibility);
    searchText.addListener(() {
      _searchDebounce?.cancel();
      _searchDebounce = Timer(const Duration(milliseconds: 300), () {
        _applySearch();
      });
    });
  }

  void floatingButtonVisibility() {
    double y = controller.offset;
    if (y > 500) {
      if (buttonshow == true) return;
      setState(() {
        buttonshow = true;
      });
    } else {
      if (buttonshow == false) return;
      setState(() {
        buttonshow = false;
      });
    }
  }

  late TreeViewController _treeViewController;

  @override
  Widget build(BuildContext context) {
    final bool isCyber = ref.read(themeProvider).themeMode == modeCyber;
    final scaffold = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanDown: (_) {
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: Visibility(
          visible: buttonshow,
          child: FloatingActionButton(
            mini: true,
            onPressed: () {
              scrollToTop();
            },
            elevation: 2,
            child: const Icon(CupertinoIcons.up_arrow),
          ),
        ),
        appBar: QlAppBar(
          canBack: true,
          backCall: () {
            Navigator.of(context).pop();
          },
          title: "脚本管理",
          actions: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                showMoreOperate(context, [
                  CupertinoSheer(
                    title: "新增文件",
                    onTap: () {
                      addScript();
                    },
                  ),
                  addDivider(),
                  CupertinoSheer(
                    title: "新增文件夹",
                    onTap: () {
                      SystemBean? systemBean;
                      try {
                        systemBean = getIt<SystemBean>(
                          instanceName:
                              (SingleAccountPageState.of(context)?.index ?? 0)
                                  .toString(),
                        );
                      } catch (e) {
                        systemBean = SystemBean(
                          version: "2.10.13",
                          fromAutoGet: false,
                        );
                      }
                      if (!systemBean.isUpperVersion2_14_5()) {
                        "该功能仅支持v2.14.5及以上版本".toast();
                        return;
                      }
                      addFloder();
                    },
                  ),
                ]);
              },
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 15),
                child: Center(child: Icon(CupertinoIcons.add, size: 24)),
              ),
            ),
          ],
        ),
        body: GlassPageBackground(
          // 内容首现柔和进场：数据到位后淡入+上移，不再直接闪现
          child:
              list.isEmpty
                  ? const Center(child: LoadingWidget())
                  : ContentEntrance(
                    child: FloatingSearchBarArea(
                      controller: searchText,
                      listView: RefreshIndicator(
                        color: Theme.of(context).primaryColor,
                        onRefresh: () async {
                          await loadData();
                          return Future.value();
                        },
                        child: TreeView(
                          // ⑨ 悬浮搜索框：顶部间距 64 放在列表内部（滚动时被内容填充，无背景色块）
                          padding: const EdgeInsets.only(top: 64),
                          controller: _treeViewController,
                          onExpansionChanged: (key, state) {
                            ScriptData? node = _treeViewController.getNode(key);
                            if (node != null) {
                              List<ScriptData> updated = _treeViewController
                                  .updateNode(
                                    key,
                                    node.copyWith(expanded: !node.expanded),
                                  );
                              setState(() {
                                _treeViewController = _treeViewController
                                    .copyWith(children: updated);
                              });
                              // 2.25+：目录子项按需懒加载（entries 分页）
                              if (!node.expanded &&
                                  _is25 &&
                                  node.isParent &&
                                  node.children.isEmpty &&
                                  !_loadedScriptDirs.contains(key)) {
                                _loadScriptChildren(key);
                              }
                            }
                          },
                          onDeleteSelfClick: (ScriptData data) {
                            showConfirmDialog(
                              context,
                              title: "确认删除",
                              content: "确认删除吗",
                              danger: true,
                            ).then((confirmed) {
                              if (confirmed != true) return;
                              deleteFold(data);
                            });
                          },
                          onNodeTap: (key) {
                            ScriptData? selectedNode = _treeViewController
                                .getNode(key);
                            String? path = selectedNode?.parent;
                            if (path == null || path.isEmpty) {
                              // For root-level files, extract path from key (e.g., "repo/file.js" -> "repo")
                              String nodeKey = selectedNode?.key ?? "";
                              int lastSlash = nodeKey.lastIndexOf('/');
                              if (lastSlash > 0) {
                                path = nodeKey.substring(0, lastSlash);
                              }
                            }
                            Navigator.of(context)
                                .pushNamed(
                                  Routes.routeScriptDetail,
                                  arguments: {
                                    "title": selectedNode?.title,
                                    "path": path,
                                  },
                                )
                                .then((value) {
                                  if (value != null && value == true) {
                                    loadData();
                                  }
                                });
                          },
                        ),
                      ),
                    ),
                  ),
        ),
      ),
    );
    return isCyber ? CyberBackground(child: scaffold) : scaffold;
  }

  Future<void> loadData() async {
    late List<ScriptData> data;
    if (_is25) {
      // 青龙 2.25+：脚本目录改走 /scripts/entries 分页接口；首屏只拉根目录，
      // 各子目录首次展开时按需加载（_loadScriptChildren）
      final result = await fetchAllDirectoryEntries(
        SingleAccountPageState.ofApi(context).scriptsEntries,
      );
      if (!mounted) return;
      if (result.error != null && result.rows.isEmpty) {
        result.error!.toast();
        return;
      }
      data = result.rows.map((r) => ScriptData.fromMap(r)).toList();
      _loadedScriptDirs.clear();
    } else {
      HttpResponse<List<ScriptData>> response =
          await SingleAccountPageState.ofApi(context).scripts();
      if (response.success) {
        data = response.bean ?? <ScriptData>[];
      } else {
        response.message?.toast();
        return;
      }
    }
    if (data.isEmpty) {
      "暂无数据".toast();
    }
    list.clear();
    data.removeWhere(
      (element) =>
          element.title == "node_modules" ||
          element.title == "__pycache__" ||
          element.title == ".git" ||
          element.title.endsWith(".pyc"),
    );
    _filterCacheFiles(data);
    list.addAll(data);
    _treeViewController = TreeViewController(children: list);
    setState(() {});
  }

  /// 展开目录时懒加载其直接子项（青龙 2.25+ /scripts/entries 分页）
  Future<void> _loadScriptChildren(String key) async {
    if (_loadedScriptDirs.contains(key)) return;
    _loadedScriptDirs.add(key);
    final result = await fetchAllDirectoryEntries(
      SingleAccountPageState.ofApi(context).scriptsEntries,
      path: key,
    );
    if (!mounted) return;
    if (result.error != null && result.rows.isEmpty) {
      _loadedScriptDirs.remove(key);
      result.error!.toast();
      return;
    }
    List<ScriptData> children =
        result.rows.map((r) => ScriptData.fromMap(r)).toList();
    children.removeWhere(
      (element) =>
          element.title == "node_modules" ||
          element.title == "__pycache__" ||
          element.title == ".git" ||
          element.title.endsWith(".pyc"),
    );
    _filterCacheFiles(children);
    final ScriptData? current = _treeViewController.getNode(key);
    if (current == null) return;
    final List<ScriptData> updated = _treeViewController.updateNode(
      key,
      current.copyWith(children: children),
    );
    setState(() {
      _treeViewController = _treeViewController.copyWith(children: updated);
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    searchText.dispose();
    controller.dispose();
    super.dispose();
  }

  /// 递归过滤子目录中的 __pycache__、.git 和 .pyc 文件
  void _filterCacheFiles(List<ScriptData>? items) {
    if (items == null || items.isEmpty) return;
    items.removeWhere(
      (element) =>
          element.title == "__pycache__" ||
          element.title == ".git" ||
          element.title.endsWith(".pyc"),
    );
    for (var item in items) {
      _filterCacheFiles(item.children);
    }
  }

  /// 应用搜索过滤
  void _applySearch() {
    String query = searchText.text.trim();
    if (query.isEmpty) {
      _treeViewController = TreeViewController(children: list);
    } else {
      List<ScriptData> filtered = _filterTree(list, query.toLowerCase());
      _treeViewController = TreeViewController(children: filtered);
    }
    setState(() {});
  }

  /// 递归过滤树节点：保留标题匹配的文件，以及包含匹配子节点的目录
  List<ScriptData> _filterTree(List<ScriptData> nodes, String query) {
    List<ScriptData> result = [];
    for (var node in nodes) {
      bool titleMatches = node.title.toLowerCase().contains(query);
      if (node.isParent) {
        List<ScriptData> filteredChildren = _filterTree(node.children, query);
        if (titleMatches || filteredChildren.isNotEmpty) {
          result.add(node.copyWith(children: filteredChildren, expanded: true));
        }
      } else {
        if (titleMatches) {
          result.add(node);
        }
      }
    }
    return result;
  }

  @override
  void onLazyLoad() {
    loadData();
  }

  String scriptPath = "";

  void addScript() {
    Navigator.of(context)
        .push(
          WallpaperPageRoute(builder: (context) => const ScriptUploadPage()),
        )
        .then((value) {
          if (value != null && value == true) {
            loadData();
          }
        });
  }

  void addFloder() {
    Navigator.of(context)
        .push(WallpaperPageRoute(builder: (context) => const FloderAddPage()))
        .then((value) {
          if (value != null && value == true) {
            loadData();
          }
        });
  }

  void deleteFold(ScriptData item) async {
    SystemBean? systemBean;

    try {
      systemBean = getIt<SystemBean>(
        instanceName:
            (SingleAccountPageState.of(context)?.index ?? 0).toString(),
      );
    } catch (e) {
      systemBean = SystemBean(version: "2.10.13", fromAutoGet: false);
    }
    if ((item.children.isNotEmpty) && !systemBean.isUpperVersion2_14_5()) {
      "该功能仅支持v2.14.5及以上版本".toast();
      return;
    }

    EasyLoading.show(status: "删除中...");
    if (!mounted) return;
    final api = SingleAccountPageState.ofApi(context);
    var temp =
        (item.type == "directory")
            ? await api.delScriptFold(item.title, item.parent)
            : (systemBean.isUpperVersion2_14_5()
                ? await api.delScriptNewVersion(item.title, item.parent)
                : await api.delScript(item.title, item.parent));
    EasyLoading.dismiss();
    if (temp.success) {
      "已删除".toast();
      await loadData();
    } else {
      temp.message?.toast();
    }
  }
}
