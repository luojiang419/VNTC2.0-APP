import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vnt_app/src/rust/api/vnt_api.dart';
import 'package:vnt_app/vnt/vnt_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('VntManager 连接变化监听器可以添加、去重和移除', () {
    final manager = VntManager();
    var calls = 0;

    void listener() {
      calls += 1;
    }

    manager.addConnectionListener(listener);
    manager.addConnectionListener(listener);
    manager.debugNotifyConnectionsChanged();

    expect(calls, 1);

    manager.removeConnectionListener(listener);
    manager.debugNotifyConnectionsChanged();

    expect(calls, 1);
  });

  test('VntManager 连接变化通知会触达所有监听器', () {
    final manager = VntManager();
    var firstCalls = 0;
    var secondCalls = 0;

    void firstListener() {
      firstCalls += 1;
    }

    void secondListener() {
      secondCalls += 1;
    }

    manager.addConnectionListener(firstListener);
    manager.addConnectionListener(secondListener);
    manager.debugNotifyConnectionsChanged();

    expect(firstCalls, 1);
    expect(secondCalls, 1);

    manager.removeConnectionListener(firstListener);
    manager.debugNotifyConnectionsChanged();

    expect(firstCalls, 1);
    expect(secondCalls, 2);
  });

  test('VntConnectionGate 会阻止同配置重复创建', () {
    final gate = VntConnectionGate();

    expect(gate.begin('config-a'), isTrue);
    expect(gate.begin('config-a'), isFalse);
    expect(gate.isCreating, isTrue);
    expect(gate.isCreatingKey('config-a'), isTrue);

    expect(gate.finish('config-a'), isTrue);
    expect(gate.isCreating, isFalse);
    expect(gate.begin('config-a'), isTrue);
  });

  test('VntConnectionGate 允许不同配置并发创建且状态互不干扰', () {
    final gate = VntConnectionGate();

    expect(gate.begin('config-a'), isTrue);
    expect(gate.begin('config-b'), isTrue);
    expect(gate.isCreatingKey('config-a'), isTrue);
    expect(gate.isCreatingKey('config-b'), isTrue);

    expect(gate.finish('config-a'), isTrue);
    expect(gate.isCreatingKey('config-a'), isFalse);
    expect(gate.isCreatingKey('config-b'), isTrue);
    expect(gate.finish('config-b'), isTrue);
    expect(gate.isCreating, isFalse);
  });

  test('VntManager 启用 Android 多连接并保留 iOS 单连接', () {
    expect(
      VntManager.supportsMultipleForPlatform(TargetPlatform.android),
      isTrue,
    );
    expect(
      VntManager.supportsMultipleForPlatform(TargetPlatform.iOS),
      isFalse,
    );
    expect(
      VntManager.supportsMultipleForPlatform(TargetPlatform.windows),
      isTrue,
    );
  });

  test('并发连接共用一次 VPN 授权，各自取得独立的数据端点', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final permission = Completer<bool>();
    final requests = <MethodCall>[];
    messenger.setMockMethodCallHandler(VntAppCall.channel, (call) async {
      requests.add(call);
      switch (call.method) {
        case 'prepareVpn':
          return permission.future;
        case 'addVpnNetwork':
          return (call.arguments as Map)['id'];
        case 'removeVpnNetwork':
          return null;
        default:
          throw MissingPluginException(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(
          VntAppCall.channel,
          null,
        ));
    const device = RustDeviceConfig(
      virtualIp: '10.84.10.2',
      virtualNetmask: '255.255.255.0',
      virtualGateway: '10.84.10.1',
      virtualNetwork: '10.84.10.0',
      externalRoute: [],
    );
    final first = VntAppCall.nextVpnId();
    final second = VntAppCall.nextVpnId();
    final connecting = Future.wait([
      VntAppCall.addVpnNetwork(first, 'A', device, 1400),
      VntAppCall.addVpnNetwork(second, 'B', device, 1400),
    ]);
    expect(requests.map((call) => call.method), ['prepareVpn']);

    permission.complete(true);
    expect(await connecting, [first, second]);
    expect(requests.skip(1).map((call) => call.method),
        ['addVpnNetwork', 'addVpnNetwork']);
    expect(requests.skip(1).map((call) => (call.arguments as Map)['name']),
        ['A', 'B']);

    await VntAppCall.removeVpnNetwork(first);
    expect(requests.last.method, 'removeVpnNetwork');
    expect(requests.last.arguments, first);
  });

  test('VntConnectionGate 会让创建完成前的取消生效', () {
    final gate = VntConnectionGate();

    expect(gate.begin('config-a'), isTrue);
    gate.cancel('config-a');

    expect(gate.finish('config-a'), isFalse);
    expect(gate.isCreating, isFalse);
    expect(gate.isCreatingKey('config-a'), isFalse);
  });

  test('VntConnectionGate 创建失败会清理 pending 状态', () {
    final gate = VntConnectionGate();

    expect(gate.begin('config-a'), isTrue);
    gate.cancel('config-a');
    gate.fail('config-a');

    expect(gate.isCreating, isFalse);
    expect(gate.begin('config-a'), isTrue);
    expect(gate.finish('config-a'), isTrue);
  });
}
