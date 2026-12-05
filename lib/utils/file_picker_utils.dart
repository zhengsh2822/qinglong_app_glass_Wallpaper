import 'package:flutter/services.dart';

class FilePickerResult {
  final String? path;
  final String? name;

  FilePickerResult({this.path, this.name});
}

class FilePickerUtils {
  static const MethodChannel _channel = MethodChannel('com.qlapp.qinglong_app/file_picker');

  static Future<FilePickerResult?> pickFile() async {
    try {
      final result = await _channel.invokeMethod('pickFile');
      if (result != null && result is Map) {
        return FilePickerResult(
          path: result['path'] as String?,
          name: result['name'] as String?,
        );
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  /// 调用系统「另存为」，由用户选择保存位置。
  /// 返回 saved / canceled / error / unsupported（非 Android 平台）。
  static Future<String> saveFile({
    required String name,
    required Uint8List bytes,
  }) async {
    try {
      final String? result = await _channel.invokeMethod<String>(
        'saveFile',
        {'name': name, 'bytes': bytes},
      );
      return result ?? 'error';
    } on MissingPluginException {
      return 'unsupported';
    } catch (_) {
      return 'error';
    }
  }
}
