import 'dart:convert';
import 'dart:io';

class MacosStartupManager {
  static const label = 'top.wherewego.vnt.autostart';
  File get _agent =>
      File('${Platform.environment['HOME']}/Library/LaunchAgents/$label.plist');

  Future<bool> isEnabled() async {
    if (!await _agent.exists()) return false;
    final uid =
        (await Process.run('/usr/bin/id', ['-u'])).stdout.toString().trim();
    final disabled =
        await Process.run('/bin/launchctl', ['print-disabled', 'gui/$uid']);
    return !disabled.stdout.toString().contains('"$label" => true');
  }

  Future<void> setEnabled(bool enabled, {required bool silentStart}) async {
    final uid =
        (await Process.run('/usr/bin/id', ['-u'])).stdout.toString().trim();
    if (enabled) {
      await _agent.parent.create(recursive: true);
      await _agent.writeAsString(
          buildLaunchAgent(
            executable: Platform.resolvedExecutable,
            silentStart: silentStart,
          ),
          flush: true);
    } else if (await _agent.exists()) {
      await _agent.delete();
    }
    // 当前界面继续运行，LaunchAgent 在下次登录时启动，避免重复打开界面。
    final result = await Process.run(
        '/bin/launchctl', [enabled ? 'enable' : 'disable', 'gui/$uid/$label']);
    if (result.exitCode != 0) {
      throw StateError('设置 Mac 登录自启失败：${result.stderr}');
    }
  }

  static String buildLaunchAgent(
      {required String executable, required bool silentStart}) {
    const escape = HtmlEscape(HtmlEscapeMode.element);
    return '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$label</string>
<key>ProgramArguments</key><array><string>${escape.convert(executable)}</string>${silentStart ? '<string>--silent</string>' : ''}</array>
<key>RunAtLoad</key><true/>
<key>LimitLoadToSessionType</key><string>Aqua</string>
</dict></plist>
''';
  }
}
