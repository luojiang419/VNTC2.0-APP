import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vnt_app/network_config.dart';
import 'package:vnt_app/services/vnt_service_client.dart';
import 'package:vnt_app/vnt/ios_vnt_connection.dart';
import 'package:vnt_app/vnt/vnt_manager.dart';
import 'package:vnt_app/vnt/vnt_service_connection.dart';

const channel = MethodChannel('top.wherewego.vntApp/vpn');

NetworkConfig config() => NetworkConfig.fromJson({
      'itemKey': 'ios-office',
      'config_name': '办公组网',
      'token': 'test-group',
      'name': 'iPhone 测试设备',
      'device_id': 'ios-unique-test',
      'server_address': 'quic://example.test:2225',
      'password': 'test-encryption-password',
      'cipher_model': 'xor',
      'out_ips': ['192.168.3.0/24'],
      'stun_server': ['stun.example.test'],
      'mtu': 1410,
    });

Map<String, dynamic> connectedStatus() => {
      'serviceState': 'running',
      'connectionState': 'connected',
      'virtualIp': '10.10.10.5',
      'connectTarget': 'quic://example.test:2225',
      'network': {
        'currentDevice': {'virtualIp': '10.10.10.5', 'status': 'Online'},
        'peers': [
          {'virtualIp': '10.10.10.4', 'name': 'Windows', 'status': 'Online'}
        ],
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('iOS configuration preserves server, encryption, identity and routes',
      () {
    final payload = buildIosVntConfiguration(config());
    expect(payload['server_address_str'], 'quic://example.test:2225');
    expect(payload['password'], 'test-encryption-password');
    expect(payload['device_id'], 'ios-unique-test');
    expect(payload['name'], 'iPhone 测试设备');
    expect(payload['out_ips'], [
      [3232236288, 4294967040]
    ]);
    expect(payload['stun_server'], ['stun.example.test']);
    final bridge = payload['cipher_model'] as String;
    expect(jsonDecode(bridge.split('=').last)['cipher_model'], 'xor');
    expect(payload['device_name'], isNull);
  });

  test('iOS starts through Network Extension and reads its real snapshot',
      () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'startNetwork' ? connectedStatus() : null;
    });
    final port = ReceivePort();
    final connection = await IosVntConnection.create(config(), port.sendPort);
    expect(calls.single.method, 'startNetwork');
    final args = Map<String, dynamic>.from(calls.single.arguments as Map);
    expect(args['configName'], '办公组网');
    expect(jsonDecode(args['configuration'])['password'],
        'test-encryption-password');
    expect(connection.currentDevice()['virtualIp'], '10.10.10.5');
    expect(connection.peerDeviceList().single.name, 'Windows');
    expect(connection.isClosed(), isFalse);
    await connection.close();
    expect(calls.last.method, 'stopVPN');
    expect(connection.isClosed(), isTrue);
    port.close();
  });

  test('VPN start failure is returned to the connection caller', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'VPN_ERROR', message: 'permission denied');
    });
    final port = ReceivePort();
    await expectLater(IosVntConnection.create(config(), port.sendPort),
        throwsA(isA<PlatformException>()));
    port.close();
  });

  test('system VPN disconnect is reflected in the GUI connection', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return call.method == 'startNetwork'
          ? connectedStatus()
          : {'serviceState': 'running', 'connectionState': 'disconnected'};
    });
    final port = ReceivePort();
    final connection = await IosVntConnection.create(config(), port.sendPort);
    await connection.refreshStatus();
    expect(connection.isClosed(), isTrue);
    await connection.close();
    port.close();
  });

  test('manager accepts a system connection without casting it to local VntBox',
      () async {
    final networkConfig = config();
    final connection = VntServiceConnection(
        VntServiceStatus.fromJson(connectedStatus()),
        networkConfig,
        () async {});
    final manager = VntManager(
        boxFactory: (config, port, {onConnectionChanged}) async => connection);
    final port = ReceivePort();
    expect(
        await manager.create(networkConfig, port.sendPort), same(connection));
    expect(
        await manager.create(networkConfig, port.sendPort), same(connection));
    await manager.removeAll();
    port.close();
  });
}
