import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:vnt_app/network_config.dart';
import 'package:vnt_app/services/vnt_service_client.dart';
import 'package:vnt_app/src/rust/api/vnt_api.dart';
import 'package:vnt_app/utils/ip_utils.dart';

import 'vnt_service_connection.dart';

Map<String, dynamic> buildIosVntConfiguration(NetworkConfig config) => {
      'tap': false,
      'token': config.token,
      'device_id': config.deviceID,
      'name': config.deviceName,
      'server_address_str': config.v2CompatibleServerList.join('\n'),
      'name_servers': config.dns,
      'stun_server': config.effectiveUdpStun,
      'in_ips': config.inIps.map((value) {
        final route = IpUtils.parseInIpString(value);
        return [route.$1, route.$2, route.$3];
      }).toList(),
      'out_ips': config.outIps.map((value) {
        final route = IpUtils.parseOutIpString(value);
        return [route.$1, route.$2];
      }).toList(),
      'password': config.groupPassword.isEmpty ? null : config.groupPassword,
      'mtu': config.mtu == 0 ? null : config.mtu,
      'ip': config.virtualIPv4.isEmpty ? null : config.virtualIPv4,
      'no_proxy': config.coreNoProxy,
      'server_encrypt': config.isServerEncrypted,
      'cipher_model': config.bridgeCipherModelPayload,
      'finger': config.dataFingerprintVerification,
      'punch_model': config.punchModel,
      'ports': config.ports.isEmpty ? null : config.ports,
      'first_latency': config.firstLatency,
      'device_name': null,
      'use_channel_type': config.coreUseChannelType,
      'packet_loss_rate': config.simulatedPacketLossRate == 0
          ? null
          : config.simulatedPacketLossRate,
      'packet_delay': config.simulatedLatency,
      'port_mapping_list': config.portMappings,
      'compressor': config.coreCompressor,
      'allow_wire_guard': config.allowWg,
      'local_dev': config.bridgeLocalIpv4,
      'disable_relay': config.disableRelay,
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
