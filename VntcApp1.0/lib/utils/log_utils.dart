import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:vnt_app/utils/runtime_storage_paths.dart';

/// 日志路径工具类
/// 统一管理日志目录路径，确保核心写入和页面读取使用相同的路径
class LogUtils {
  /// 获取日���目录路径
  ///
  /// 不同平台的日志目录：
  /// - Android/iOS: 应用文档目录/logs
  /// - macOS: 用户应用支持目录/logs
  /// - Windows/Linux: 当前目录/logs
  static Future<String> getLogDirectory() async {
    if (Platform.isAndroid || Platform.isIOS) {
      // 移动平台：使用应用文档目录
      final appDocDir = await getApplicationDocumentsDirectory();
      return '${appDocDir.path}/logs';
    } else if (Platform.isMacOS) {
      final supportDirectory = await getApplicationSupportDirectory();
      return '${supportDirectory.path}/logs';
    } else if (Platform.isWindows) {
      return RuntimeStoragePaths.resolveLogsDirectoryPathSync();
    } else {
      // Windows/Linux 桌面平台：使用当前目录
      return 'logs';
    }
  }
}
