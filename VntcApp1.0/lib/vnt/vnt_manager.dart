import 'dart:async';
import 'vnt_connection.dart';
import 'vnt_service_connection.dart';
import 'ios_vnt_connection.dart';
export 'vnt_connection.dart';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data' hide Uint64List;
import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show Uint64List;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vnt_app/network_config.dart';
import 'package:vnt_app/src/rust/api/vnt_api.dart';
import 'package:vnt_app/utils/ip_utils.dart';
import 'package:vnt_app/data_persistence.dart';
import 'package:vnt_app/services/vnt_service_client.dart';

/// macOS 权限管理器
class MacOSPrivilegeManager {
  /// 检查当前进程是否有 root 权限
  static Future<bool> hasRootPrivilege() async {
    if (!Platform.isMacOS) return true;

    try {
      // 尝试执行一个需要 root 权限���命令来检测
      final result = await Process.run('id', ['-u']);
      final uid = int.tryParse(result.stdout.toString().trim()) ?? -1;
      return uid == 0; // uid 0 表示 root
    } catch (e) {
      return false;
    }
  }

  /// 使用 osascript 以管理员权限重新启动 app
  /// [showPrompt] 是否显示友好的提示信息
  static Future<bool> restartWithPrivilege({bool showPrompt = false}) async {
    if (!Platform.isMacOS) return false;

    try {
      // 获取当前 app 的路径
      final executablePath = Platform.resolvedExecutable;
      // 获取 .app bundle 的路径
      // 例如：/Applications/vnt_app.app/Contents/MacOS/vnt_app
      // 需要提取到：/Applications/vnt_app.app
      final appBundlePath = _getAppBundlePath(executablePath);

      if (appBundlePath == null) {
        return false;
      }

      // 构建 AppleScript 脚本
      // 如果需要显示提示，添加友好的提示信息
      String script;
      if (showPrompt) {
        script = '''
tell application "System Events"
    display dialog "VNT 需要管理员权限来创建虚拟网络设备。\\n\\n授权后将自动重启应用。" buttons {"取消", "授权"} default button "授权" with icon caution
    if button returned of result is "授权" then
        do shell script "\\"$executablePath\\" > /dev/null 2>&1 &" with administrator privileges
    end if
end tell
''';
      } else {
        // 直接请求权限，不显示额外提示
        script =
            'do shell script "\\"$executablePath\\" > /dev/null 2>&1 &" with administrator privileges';
      }

      final result = await Process.run('osascript', ['-e', script]);

      if (result.exitCode == 0) {
        // 延迟退出当前 app，给新 app 启动的时间
        Future.delayed(const Duration(milliseconds: 500), () {
          exit(0);
        });
        return true;
      } else {
        return false;
      }
    } catch (e) {
      return false;
    }
  }

  /// 从可执行文件路径提取 .app bundle 路径
  static String? _getAppBundlePath(String executablePath) {
    // 例如：/Applications/vnt_app.app/Contents/MacOS/vnt_app
    // 需要提取：/Applications/vnt_app.app

    final contentsIndex = executablePath.indexOf('/Contents/MacOS/');
    if (contentsIndex == -1) {
      return null;
    }

    return '${executablePath.substring(0, contentsIndex)}.app';
  }

  /// 启动时检查并请求权限（用于 app 启动时调用）
  /// 返回 true 表示需要重启（已经开始重启流程）
  /// 返回 false 表示不需要重启（已有权限或不是 macOS）
  static Future<bool> checkAndRequestPrivilegeOnStartup() async {
    if (!Platform.isMacOS) return false;

    final hasPrivilege = await hasRootPrivilege();
    if (hasPrivilege) {
      return false;
    }

    // 启动时直接请求权限，不显示额外提示（系统会显示标准的密码框）
    return await restartWithPrivilege(showPrompt: false);
  }

  /// 连接时检查权限（用于连接 VPN 时调用，作为兜底检查）
  /// 返回 true 表示需要重启（已经开始重启流程）
  /// 返回 false 表示不需要重启（已有权限或不是 macOS）
  static Future<bool> checkAndRequestPrivilege() async {
    if (!Platform.isMacOS) return false;

    final hasPrivilege = await hasRootPrivilege();
    if (hasPrivilege) {
      debugPrint('✓ 已有管理员权限');
      return false;
    }

    return await restartWithPrivilege(showPrompt: false);
  }
}

final VntManager vntManager = VntManager();

class VntBox extends VntConnection {
  final VntApi vntApi;
  final VntConfig vntConfig;
  @override
  final NetworkConfig networkConfig;
  VntBox({
    required this.vntApi,
    required this.vntConfig,
    required this.networkConfig,
  });
  static Future<VntBox> create(
    NetworkConfig config,
    SendPort uiCall, {
    VoidCallback? onConnectionChanged,
  }) async {
    final compatibleServerList = config.v2CompatibleServerList;
    final compatibleServerAddress = compatibleServerList.isNotEmpty
        ? compatibleServerList.join('\n')
        : config.v2CompatiblePrimaryServerAddress;
    var vntConfig = VntConfig(
        tap: false,
        token: config.token,
        deviceId: config.deviceID,
        name: config.deviceName,
        serverAddressStr: compatibleServerAddress,
        nameServers: config.dns,
        stunServer: config.effectiveUdpStun,
        inIps: config.inIps.map((v) => IpUtils.parseInIpString(v)).toList(),
        outIps: config.outIps.map((v) => IpUtils.parseOutIpString(v)).toList(),
        password: config.groupPassword.isEmpty ? null : config.groupPassword,
        mtu: config.mtu == 0 ? null : config.mtu,
        ip: config.virtualIPv4.isEmpty ? null : config.virtualIPv4,
        noProxy: config.coreNoProxy,
        serverEncrypt: config.isServerEncrypted,
        cipherModel: config.bridgeCipherModelPayload,
        finger: config.dataFingerprintVerification,
        punchModel: config.punchModel,
        ports: config.ports.isEmpty ? null : Uint16List.fromList(config.ports),
        firstLatency: config.firstLatency,
        deviceName:
            (Platform.isAndroid || config.virtualNetworkCardName.isEmpty)
                ? null
                : config.virtualNetworkCardName,
        useChannelType: config.coreUseChannelType,
        packetLossRate: config.simulatedPacketLossRate == 0
            ? null
            : config.simulatedPacketLossRate,
        packetDelay: config.simulatedLatency,
        portMappingList: config.portMappings,
        compressor: config.coreCompressor,
        allowWireGuard: config.allowWg,
        localDev: config.bridgeLocalIpv4,
        disableRelay: config.disableRelay);
    var vntCall = VntApiCallback(successFn: () {
      uiCall.send('success');
      onConnectionChanged?.call();
    }, createTunFn: (info) {
      // uiCall.send(info);
    }, connectFn: (info) {
      uiCall.send(info);
    }, handshakeFn: (info) {
      // uiCall.send(info);
      return true;
    }, registerFn: (info) {
      // uiCall.send(info);
      return true;
    }, generateTunFn: (info) async {
      //创建vpn
      try {
        int fd = await VntAppCall.startVpn(info, vntConfig.mtu ?? 1400);
        return fd;
      } catch (e) {
        debugPrint('创建vpn异常 $e');
        onConnectionChanged?.call();
        uiCall.send('stop');
        return 0;
      }
    }, peerClientListFn: (info) {
      // uiCall.send(info);
    }, errorFn: (info) {
      debugPrint('服务异常 类型 ${info.code.name} ${info.msg ?? ''}');
      uiCall.send(info);
      if (info.code != RustErrorType.warn) {
        onConnectionChanged?.call();
      }
    }, stopFn: () {
      uiCall.send('stop');
      onConnectionChanged?.call();
    });
    var vntApi = await vntInit(vntConfig: vntConfig, call: vntCall);

    return VntBox(vntApi: vntApi, vntConfig: vntConfig, networkConfig: config);
  }

  @override
  Future<void> close() async {
    vntApi.stop();
    if (Platform.isAndroid) {
      await VntAppCall.stopVpn();
    }
  }

  @override
  bool isClosed() {
    return vntApi.isStopped();
  }

  @override
  NetworkConfig? getNetConfig() {
    return networkConfig;
  }

  @override
  Map<String, dynamic> currentDevice() {
    var currentDevice = vntApi.currentDevice();

    var natInfo = vntApi.natInfo();
    return {
      'virtualIp': currentDevice.virtualIp,
      'virtualNetmask': currentDevice.virtualNetmask,
      'virtualGateway': currentDevice.virtualGateway,
      'virtualNetwork': currentDevice.virtualNetwork,
      'broadcastIp': currentDevice.broadcastIp,
      'connectServer': currentDevice.connectServer,
      'status': currentDevice.status,
      'publicIps': natInfo.publicIps,
      'natType': natInfo.natType,
      'localIpv4': natInfo.localIpv4,
      'ipv6': natInfo.ipv6,
      'p2pDiagnostics': p2pDiagnostics(),
    };
  }

  @override
  Map<String, dynamic> p2pDiagnostics() {
    final diagnostics = vntApi.p2PDiagnostics();
    return {
      'state': diagnostics.state,
      'reason': diagnostics.reason,
      'connectedServer': diagnostics.connectedServer,
      'natState': diagnostics.natState,
      'natType': diagnostics.natType,
      'publicIps': diagnostics.publicIps,
      'onlinePeerCount': diagnostics.onlinePeerCount,
      'directPeerCount': diagnostics.directPeerCount,
      'relayPeerCount': diagnostics.relayPeerCount,
      'routePeerCount': diagnostics.routePeerCount,
    };
  }

  @override
  List<RustPeerClientInfo> peerDeviceList() {
    return vntApi.deviceList();
  }

  @override
  List<(String, List<RustRoute>)> routeList() {
    return vntApi.routeList();
  }

  @override
  RustRoute? route(String ip) {
    return vntApi.route(ip: ip);
  }

  @override
  RustNatInfo? peerNatInfo(String ip) {
    return vntApi.peerNatInfo(ip: ip);
  }

  @override
  String downStream() {
    return vntApi.downStream();
  }

  @override
  String upStream() {
    return vntApi.upStream();
  }

  @override
  List<(String, BigInt, BigInt)> streamAll() => vntApi.streamAll();
  @override
  Uint64List upStreamLine({required String ip}) => vntApi.upStreamLine(ip: ip);
  @override
  Uint64List downStreamLine({required String ip}) =>
      vntApi.downStreamLine(ip: ip);
  @override
  String ipUpStreamTotal({required String ip}) =>
      vntApi.ipUpStreamTotal(ip: ip);
  @override
  String ipDownStreamTotal({required String ip}) =>
      vntApi.ipDownStreamTotal(ip: ip);
}

typedef VntBoxFactory = Future<VntConnection> Function(
  NetworkConfig config,
  SendPort uiCall, {
  VoidCallback? onConnectionChanged,
});

@visibleForTesting
class VntConnectionGate {
  final Set<String> _creating = <String>{};
  final Set<String> _cancelled = <String>{};

  bool begin(String key) {
    if (_creating.contains(key)) {
      return false;
    }
    _creating.add(key);
    _cancelled.remove(key);
    return true;
  }

  void cancel(String key) {
    if (_creating.contains(key)) {
      _cancelled.add(key);
    }
  }

  bool finish(String key) {
    _creating.remove(key);
    return !_cancelled.remove(key);
  }

  void fail(String key) {
    _creating.remove(key);
    _cancelled.remove(key);
  }

  bool get isCreating => _creating.isNotEmpty;

  @visibleForTesting
  bool isCreatingKey(String key) {
    return _creating.contains(key);
  }
}

Future<VntConnection> _createPlatformConnection(
  NetworkConfig config,
  SendPort uiCall, {
  VoidCallback? onConnectionChanged,
}) =>
    Platform.isIOS
        ? IosVntConnection.create(config, uiCall,
            onConnectionChanged: onConnectionChanged)
        : VntBox.create(config, uiCall,
            onConnectionChanged: onConnectionChanged);

class VntManager {
  VntManager({VntBoxFactory? boxFactory, VntServiceClient? serviceClient})
      : _boxFactory = boxFactory ?? _createPlatformConnection,
        _serviceClient = serviceClient ?? VntServiceClient();

  HashMap<String, VntConnection> map = HashMap();
  bool connecting = false;
  final VntBoxFactory _boxFactory;
  final Map<String, Future<VntConnection>> _pendingCreates =
      <String, Future<VntConnection>>{};
  final VntConnectionGate _connectionGate = VntConnectionGate();
  // 记录主动断开连接的配置key，避免显示"服务已停止"提示
  final Set<String> _manualDisconnecting = {};
  final List<VoidCallback> _connectionListeners = <VoidCallback>[];
  final VntServiceClient _serviceClient;
  bool _serviceRefreshInProgress = false;
  Timer? _servicePollTimer;
  VntServiceStatus? _serviceStatus;
  bool _systemServiceModeActive = false;

  bool get systemServiceModeActive => _systemServiceModeActive;
  VntServiceStatus? get serviceStatus => _serviceStatus;

  Future<bool> initializeSystemServiceMode() async {
    if (!Platform.isWindows || !await _serviceClient.isAvailable()) {
      return false;
    }
    _systemServiceModeActive = true;
    await refreshSystemServiceStatus();
    _servicePollTimer ??= Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(refreshSystemServiceStatus()),
    );
    return true;
  }

  Future<void> refreshSystemServiceStatus() async {
    if (!_systemServiceModeActive || _serviceRefreshInProgress) {
      return;
    }
    _serviceRefreshInProgress = true;
    try {
      final next = await _serviceClient.getStatus();
      final configs = await DataPersistence().loadData();
      applySystemServiceStatus(next, configs);
    } catch (error) {
      debugPrint('读取 VNT 系统服务状态失败: $error');
    } finally {
      _serviceRefreshInProgress = false;
    }
  }

  /// 保留对象身份，节点上下线只更新快照，避免重置聊天和流量历史。
  @visibleForTesting
  void applySystemServiceStatus(
      VntServiceStatus status, List<NetworkConfig> configs) {
    _systemServiceModeActive = true;
    _serviceStatus = status;
    map.removeWhere((key, value) {
      if (value is VntServiceConnection &&
          (!status.isConnected ||
              key != status.configKey ||
              !configs.any((c) => c.itemKey == key))) {
        value.detach();
        return true;
      }
      return false;
    });
    if (status.isConnected) {
      final config =
          configs.where((c) => c.itemKey == status.configKey).firstOrNull;
      if (config != null) {
        final existing = map[status.configKey];
        if (existing is VntServiceConnection) {
          existing.update(status, config);
        } else {
          map[status.configKey] = VntServiceConnection(
              status, config, () => remove(status.configKey));
        }
      }
    }
    _notifyConnectionsChanged();
  }

  Future<void> connectWithSystemService(NetworkConfig config) async {
    if (!_systemServiceModeActive) {
      throw StateError('VNT 系统服务未运行');
    }
    final synchronized =
        await DataPersistence().setWindowsServiceConnectionPreference(
      defaultConfigKey: config.itemKey,
      autoConnect: true,
    );
    if (!synchronized) {
      throw StateError('系统服务配置同步失败');
    }
    await _serviceClient.reload();
    await refreshSystemServiceStatus();
  }

  // 判断设备是否在线 - 不区分大小写，去掉空格和换行
  bool _isDeviceOnline(String status) {
    return status.trim().toLowerCase() == 'online';
  }

  /// 标记为主动断开连接
  void markManualDisconnect(String key) {
    _manualDisconnecting.add(key);
  }

  /// 检查是否为主动断开连接
  bool isManualDisconnect(String key) {
    return _manualDisconnecting.contains(key);
  }

  /// 清除主动断开标记
  void clearManualDisconnect(String key) {
    _manualDisconnecting.remove(key);
  }

  void addConnectionListener(VoidCallback listener) {
    if (_connectionListeners.contains(listener)) {
      return;
    }
    _connectionListeners.add(listener);
  }

  void removeConnectionListener(VoidCallback listener) {
    _connectionListeners.remove(listener);
  }

  @visibleForTesting
  void debugNotifyConnectionsChanged() {
    _notifyConnectionsChanged();
  }

  void _notifyConnectionsChanged() {
    for (final listener in List<VoidCallback>.from(_connectionListeners)) {
      listener();
    }
  }

  Future<VntConnection> create(NetworkConfig config, SendPort uiCall) {
    if (_systemServiceModeActive) {
      return Future<VntConnection>.error(
        StateError('系统服务模式不允许创建第二套本地 VNT 连接'),
      );
    }
    var key = config.itemKey;
    final existing = get(key);
    if (existing != null) {
      return Future.value(existing);
    }
    final pending = _pendingCreates[key];
    if (pending != null) {
      return pending;
    }

    if (!supportMultiple()) {
      _removeClosedConnections();
      final activeEntry = map.entries
          .where((entry) => entry.key != key && !entry.value.isClosed())
          .firstOrNull;
      if (activeEntry != null) {
        return Future<VntConnection>.error(
          StateError(
            '移动端仅支持一个 VPN 通道，请先断开“${activeEntry.value.networkConfig.configName}”',
          ),
        );
      }
      final pendingKey = _pendingCreates.keys
          .where((pendingKey) => pendingKey != key)
          .firstOrNull;
      if (pendingKey != null) {
        return Future<VntConnection>.error(
          StateError('移动端已有其他 VPN 配置正在连接，请稍后重试'),
        );
      }
    }

    _connectionGate.begin(key);
    final completer = Completer<VntConnection>();
    _pendingCreates[key] = completer.future;
    _refreshConnectingState();

    unawaited(
      _createAndTrack(key, config, uiCall).then<void>(
        completer.complete,
        onError: completer.completeError,
      ),
    );
    return completer.future;
  }

  Future<VntConnection> _createAndTrack(
    String key,
    NetworkConfig config,
    SendPort uiCall,
  ) async {
    try {
      final existing = get(key);
      if (existing != null) {
        return existing;
      }

      final vntBox = await _createBox(config, uiCall);
      if (!_connectionGate.finish(key)) {
        await vntBox.close();
        throw StateError('连接已取消: $key');
      }

      final active = get(key);
      if (active != null) {
        await vntBox.close();
        return active;
      }

      map[key] = vntBox;
      _notifyConnectionsChanged();
      return vntBox;
    } catch (_) {
      _connectionGate.fail(key);
      rethrow;
    } finally {
      _pendingCreates.remove(key);
      _refreshConnectingState();
    }
  }

  Future<VntConnection> _createBox(
      NetworkConfig config, SendPort uiCall) async {
    // macOS 权限检查：如果没有权限，请求重新启动
    if (Platform.isMacOS) {
      final needsRestart =
          await MacOSPrivilegeManager.checkAndRequestPrivilege();
      if (needsRestart) {
        // 已经开始重启流程，抛出异常通知 UI
        throw Exception('需要管理员权限，app 正在重新启动...');
      }
    }

    return _boxFactory(
      config,
      uiCall,
      onConnectionChanged: _notifyConnectionsChanged,
    );
  }

  void _refreshConnectingState() {
    connecting = _connectionGate.isCreating;
  }

  VntConnection? get(String key) {
    var vntBox = map[key];
    if (vntBox != null && !vntBox.isClosed()) {
      return vntBox;
    }
    return null;
  }

  Future<void> remove(String key) async {
    if (_systemServiceModeActive && _serviceStatus?.configKey == key) {
      await DataPersistence().setWindowsServiceConnectionPreference(
        defaultConfigKey: key,
        autoConnect: false,
      );
      await _serviceClient.reload();
      await refreshSystemServiceStatus();
      return;
    }
    final hadPendingCreate = _pendingCreates.containsKey(key);
    if (hadPendingCreate) {
      _connectionGate.cancel(key);
    }
    var vnt = map.remove(key);
    if (vnt != null) {
      await vnt.close();
    }
    if (vnt != null || hadPendingCreate) {
      _notifyConnectionsChanged();
    }
    // 更新磁贴和小组件状态
    if (Platform.isAndroid) {
      VntAppCall.updateWidgetAndTile(hasConnection());
    }
  }

  Future<void> removeAll() async {
    if (_systemServiceModeActive) {
      await DataPersistence().setWindowsServiceConnectionPreference(
        defaultConfigKey: _serviceStatus?.configKey ?? '',
        autoConnect: false,
      );
      await _serviceClient.reload();
      await refreshSystemServiceStatus();
      return;
    }
    for (final key in _pendingCreates.keys.toList()) {
      _connectionGate.cancel(key);
    }
    for (var element in map.entries) {
      await element.value.close();
    }
    map.clear();
    _notifyConnectionsChanged();
    // 更新磁贴和小组件状态
    if (Platform.isAndroid) {
      VntAppCall.updateWidgetAndTile(false);
    }
  }

  bool hasConnectionItem(String key) {
    if (_systemServiceModeActive) {
      return _serviceStatus?.isConnected == true &&
          _serviceStatus?.configKey == key;
    }
    var vntBox = map[key];
    return vntBox != null && !vntBox.isClosed();
  }

  bool isConnecting() {
    if (_systemServiceModeActive) {
      return _serviceStatus?.connectionState == 'connecting' ||
          _serviceStatus?.connectionState == 'retrying' ||
          _serviceStatus?.connectionState == 'reloading';
    }
    return connecting;
  }

  bool isConnectingItem(String key) {
    if (_systemServiceModeActive) {
      return _serviceStatus?.configKey == key && isConnecting();
    }
    return _connectionGate.isCreatingKey(key);
  }

  bool hasConnection() {
    if (_systemServiceModeActive) {
      return _serviceStatus?.isConnected == true;
    }
    if (map.isEmpty) {
      return false;
    }
    _removeClosedConnections();
    return map.isNotEmpty;
  }

  int size() {
    if (_systemServiceModeActive) {
      return hasConnection() ? 1 : 0;
    }
    _removeClosedConnections();
    return map.length;
  }

  void _removeClosedConnections() {
    final before = map.length;
    map.removeWhere((key, val) => val.isClosed());
    if (map.length != before) {
      scheduleMicrotask(_notifyConnectionsChanged);
    }
  }

  @visibleForTesting
  static bool supportsMultipleForPlatform(TargetPlatform platform) {
    return platform != TargetPlatform.android && platform != TargetPlatform.iOS;
  }

  bool supportMultiple() {
    if (_systemServiceModeActive) {
      return false;
    }
    if (Platform.isAndroid) {
      return supportsMultipleForPlatform(TargetPlatform.android);
    }
    if (Platform.isIOS) {
      return supportsMultipleForPlatform(TargetPlatform.iOS);
    }
    return true;
  }

  VntConnection? getOne() {
    if (map.isEmpty) {
      return null;
    }
    return map.entries.first.value;
  }
}

typedef StartCallback = Future<void> Function(String? configKey);

class VntAppCall {
  static MethodChannel channel = const MethodChannel('top.wherewego.vnt/vpn');
  static StartCallback startCall = (String? configKey) async {};
  static void setStartCall(StartCallback startCall) {
    VntAppCall.startCall = startCall;
  }

  static void init() {
    channel.setMethodCallHandler((MethodCall call) async {
      switch (call.method) {
        case 'stopVnt':
          await vntManager.removeAll();
          break;
        case 'startVnt':
          // 获取可选的配置key参数
          String? configKey = call.arguments as String?;
          await startCall(configKey);
          return vntManager.hasConnection();
        case 'isRunning':
          debugPrint("isRunning ${vntManager.hasConnection()}");
          return vntManager.hasConnection();
        case 'getDeviceInfo':
          // 获取设备信息：在线数量、离线数量、配置名称
          return _getDeviceInfo();
        default:
          throw PlatformException(
            code: 'Unimplemented',
            details: 'methodName is not implemented',
          );
      }
    });
  }

  /// 获取设备信息
  static Map<String, dynamic> _getDeviceInfo() {
    var vntBox = vntManager.getOne();
    if (vntBox == null) {
      return {
        'isConnected': false,
        'configName': '',
        'onlineCount': 0,
        'offlineCount': 0,
      };
    }

    var deviceList = vntBox.peerDeviceList();
    int onlineCount = 0;
    int offlineCount = 0;

    for (var device in deviceList) {
      if (vntManager._isDeviceOnline(device.status)) {
        onlineCount++;
      } else {
        offlineCount++;
      }
    }

    var networkConfig = vntBox.getNetConfig();
    String configName = networkConfig?.configName ?? '未知配置';

    return {
      'isConnected': true,
      'configName': configName,
      'onlineCount': onlineCount,
      'offlineCount': offlineCount,
    };
  }

  static Future<int> startVpn(RustDeviceConfig info, int mtu) async {
    return await VntAppCall.channel
        .invokeMethod('startVpn', rustDeviceConfigToMap(info, mtu));
  }

  static Future<void> moveTaskToBack() async {
    return await VntAppCall.channel.invokeMethod('moveTaskToBack');
  }

  static Future<bool> isTileStart() async {
    return await VntAppCall.channel.invokeMethod('isTileStart');
  }

  static Future<String?> getTileConfigKey() async {
    return await VntAppCall.channel.invokeMethod('getTileConfigKey');
  }

  static Future<void> stopVpn() async {
    return await VntAppCall.channel.invokeMethod('stopVpn');
  }

  static Future<bool> protectVpnSocketFd(int fd) async {
    return await VntAppCall.channel.invokeMethod(
          'protectVpnSocketFd',
          <String, dynamic>{'fd': fd},
        ) ??
        false;
  }

  /// 更新磁贴和小组件状态（仅 iOS/Android）
  /// @param isConnected 是否已连接
  static Future<void> updateWidgetAndTile(bool isConnected) async {
    if (!Platform.isIOS && !Platform.isAndroid) return;
    try {
      await VntAppCall.channel.invokeMethod('updateWidgetAndTile', {
        'isConnected': isConnected,
      });
      debugPrint('已通知更新磁贴和小组件状态: isConnected=$isConnected');
    } catch (e) {
      debugPrint('更新磁贴和小组件状态失败: $e');
    }
  }

  static Map<String, dynamic> rustDeviceConfigToMap(
      RustDeviceConfig deviceConfig, int mtu) {
    return {
      'virtualIp': deviceConfig.virtualIp,
      'virtualNetmask': deviceConfig.virtualNetmask,
      'virtualGateway': deviceConfig.virtualGateway,
      'mtu': mtu,
      'externalRoute': deviceConfig.externalRoute.map((v) {
        return {
          'destination': v.$1,
          'netmask': v.$2,
        };
      }).toList(),
    };
  }
}
