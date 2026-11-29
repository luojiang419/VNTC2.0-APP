import 'package:flutter_test/flutter_test.dart';
import 'package:vnt_app/network_config.dart';
import 'package:vnt_app/services/startup_connections.dart';
import 'package:vnt_app/services/macos_startup_manager.dart';

void main() {
  final configs = [
    NetworkConfig.fromJson({
      'itemKey': 'a',
      'config_name': '办公组网',
      'server_address': 'quic://a.example:2225',
      'device_id': 'mac-a'
    }),
    NetworkConfig.fromJson({
      'itemKey': 'b',
      'config_name': 'B',
      'server_address': 'quic://b.example:29872',
      'device_id': 'mac-b'
    }),
  ];
  test('单配置只选中指定服务器', () {
    final selected =
        selectStartupConnections(configs, defaultKey: 'b', all: false);
    expect(selected.single, same(configs[1]));
  });
  test('全部模式保留所有服务器及各自设备身份，无需默认配置', () {
    final selected =
        selectStartupConnections(configs, defaultKey: null, all: true);
    expect(selected, orderedEquals(configs));
    expect(selected.map((c) => c.deviceID), ['mac-a', 'mac-b']);
    selected.clear();
    expect(configs, hasLength(2));
  });
  test('不存在的单配置不会悄悄连接其他服务器', () {
    expect(selectStartupConnections(configs, defaultKey: 'deleted', all: false),
        isEmpty);
  });
  test('登录自启使用独立参数并转义应用路径', () {
    final plist = MacosStartupManager.buildLaunchAgent(
        executable: '/Applications/VNT & Tools/vnt_app', silentStart: true);
    expect(plist,
        contains('<string>/Applications/VNT &amp; Tools/vnt_app</string>'));
    expect(plist, contains('<string>--silent</string>'));
    expect(plist, contains('<key>RunAtLoad</key><true/>'));
    expect(plist, isNot(contains('<key>KeepAlive</key>')));
  });
}
