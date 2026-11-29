import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:vnt_app/network_config.dart';
import 'package:vnt_app/services/vnt_service_client.dart';
import 'package:vnt_app/src/rust/api/vnt_api.dart';
import 'native_vnt_configuration.dart';

import 'vnt_service_connection.dart';

Map<String, dynamic> buildIosVntConfiguration(NetworkConfig config) => {
      ...buildNativeVntConfiguration(config),
      'device_name': null,
    };

/// iOS 的网络核心运行在 Packet Tunnel 扩展中，界面读取扩展快照。
class IosVntConnection extends VntServiceConnection {
  IosVntConnection._(
    VntServiceStatus status,
    NetworkConfig config,
    this._uiCall,
    this._onConnectionChanged,
  ) : super(status, config, () async {
          await _channel.invokeMethod<void>('stopVPN');
        });

  static const _channel = MethodChannel('top.wherewego.vntApp/vpn');
  final SendPort _uiCall;
  final VoidCallback? _onConnectionChanged;
  Timer? _pollTimer;

  static Future<IosVntConnection> create(
    NetworkConfig config,
    SendPort uiCall, {
    VoidCallback? onConnectionChanged,
  }) async {
    final response = await _channel.invokeMapMethod<String, dynamic>(
      'startNetwork',
      {
        'configName': config.configName,
        'configKey': config.itemKey,
        'configuration': jsonEncode(buildIosVntConfiguration(config)),
      },
    );
    final connection = IosVntConnection._(
      VntServiceStatus.fromJson(response!),
      config,
      uiCall,
      onConnectionChanged,
    );
    connection._pollTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(connection.refreshStatus()),
    );
    uiCall.send('success');
    return connection;
  }

  Future<void> refreshStatus() async {
    try {
      final response = await _channel.invokeMapMethod<String, dynamic>(
        'getNetworkStatus',
      );
      final status = VntServiceStatus.fromJson(response!);
      update(status, networkConfig);
      if (!status.isConnected) {
        _pollTimer?.cancel();
        _uiCall.send('stop');
      }
    } catch (error) {
      _pollTimer?.cancel();
      detach();
      _uiCall.send(RustErrorInfo(code: RustErrorType.unknown, msg: '$error'));
    }
    _onConnectionChanged?.call();
  }

  @override
  Future<void> close() async {
    _pollTimer?.cancel();
    await super.close();
    detach();
    _onConnectionChanged?.call();
  }
}
