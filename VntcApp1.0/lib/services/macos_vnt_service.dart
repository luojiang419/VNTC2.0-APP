import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

/// 特权仅用于安装 root 持有的 launchd 服务；GUI 始终使用登录用户身份。
class MacosVntService {
  static const buildId = 'mac-service-v2';
  static final MacosVntService instance = MacosVntService();
  String? _socketPath;

  Future<String> get socketPath async {
    if (_socketPath != null) return _socketPath!;
    final uid = await Process.run('/usr/bin/id', ['-u']);
    return _socketPath ??=
        '/var/run/top.wherewego.vnt-${uid.stdout.toString().trim()}.sock';
  }

  Future<void> ensureInstalled() async {
    try {
      final response = await request('ping');
      if (response['buildId'] == buildId) return;
    } on SocketException {
      // 首次使用时安装服务；后续启动直接使用已安装服务。
    }
    final contents = File(Platform.resolvedExecutable).parent.parent.path;
    final script = '$contents/Resources/service/install_macos_service.sh';
    final uid =
        (await Process.run('/usr/bin/id', ['-u'])).stdout.toString().trim();
    final shellCommand = "/bin/bash '${script.replaceAll("'", "'\\''")}' $uid";
    final appleScript = 'do shell script ${jsonEncode(shellCommand)} '
        'with administrator privileges '
        'with prompt "安装 VNT 组网后台服务，之后启动无需重复授权。"';
    final result = await Process.run('/usr/bin/osascript', ['-e', appleScript]);
    if (result.exitCode != 0) {
      throw StateError('VNT 后台服务安装失败：${result.stderr}');
    }
    for (var attempt = 0; attempt < 50; attempt++) {
      try {
        final response = await request('ping');
        if (response['buildId'] == buildId) return;
      } on SocketException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    throw StateError('VNT 后台服务未启动，请检查安装日志');
  }

  Future<Map<String, dynamic>> request(
    String command, {
    String? configKey,
    Map<String, dynamic>? configuration,
    Map<String, dynamic>? startupConfigurations,
  }) async {
    return sendRequest(await socketPath, {
      'id': const Uuid().v4(),
      'command': command,
      if (configKey != null) 'configKey': configKey,
      if (configuration != null) 'configuration': configuration,
      if (startupConfigurations != null)
        'startupConfigurations': startupConfigurations,
    });
  }

  static Future<Map<String, dynamic>> sendRequest(
    String path,
    Map<String, dynamic> request,
  ) async {
    final socket = await Socket.connect(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
      timeout: const Duration(seconds: 3),
    );
    try {
      socket.write('${jsonEncode(request)}\n');
      await socket.flush();
      final line = await socket
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(seconds: 90));
      final response = jsonDecode(line) as Map<String, dynamic>;
      if (response['id'] != request['id']) throw StateError('VNT 服务响应不匹配');
      if (response['ok'] != true) throw StateError('${response['error']}');
      return Map<String, dynamic>.from(response['result'] as Map);
    } finally {
      socket.destroy();
    }
  }
}
