import 'dart:convert';

import 'package:qinglong_app/base/http/http.dart';

/// 目录分页接口（青龙 2.25+ `/logs/entries`、`/scripts/entries`）统一拉取工具。
///
/// 接口返回 `{data:[{title,parent,key,type:'file'|'directory',isLeaf,size?}],
/// next, versions}`，每次最多 50 条，`next` 为下一页游标（首字符 0=目录 / 1=文件）。
/// 日志页与脚本树共用本工具，把同一目录的所有分页一次性拉完并扁平返回。
typedef DirectoryEntriesFetcher =
    Future<HttpResponse<String>> Function({
      String path,
      String? after,
      String search,
      bool? folders,
    });

class DirectoryEntriesResult {
  final List<Map<String, dynamic>> rows;
  final String? error;

  const DirectoryEntriesResult(this.rows, this.error);
}

/// 拉取 [path] 目录的全部分页条目（自动沿 next 游标翻页）。
/// 失败时返回已拿到的条目与错误文案（error 非空）。
Future<DirectoryEntriesResult> fetchAllDirectoryEntries(
  DirectoryEntriesFetcher fetcher, {
  String path = '',
  int maxPages = 200,
}) async {
  final List<Map<String, dynamic>> all = [];
  String? after;
  for (int page = 0; page < maxPages; page++) {
    final res = await fetcher(path: path, after: after);
    if (!res.success) {
      return DirectoryEntriesResult(all, res.message ?? '加载失败');
    }
    try {
      final dynamic decoded = jsonDecode(res.bean ?? '');
      if (decoded is List) {
        // 兼容只取到 data 数组、没有游标的响应：按最后一页处理
        all.addAll(
          decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)),
        );
        return DirectoryEntriesResult(all, null);
      }
      if (decoded is! Map) break;
      final dynamic data = decoded['data'];
      if (data is List) {
        all.addAll(
          data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)),
        );
      }
      final String? next = decoded['next']?.toString();
      if (next == null || next.isEmpty) {
        return DirectoryEntriesResult(all, null);
      }
      after = next;
    } catch (_) {
      return DirectoryEntriesResult(all, '数据解析失败');
    }
  }
  return DirectoryEntriesResult(all, null);
}
