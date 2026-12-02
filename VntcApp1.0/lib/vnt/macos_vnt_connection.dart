import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:vnt_app/network_config.dart';
import 'package:vnt_app/services/macos_vnt_service.dart';
import 'package:vnt_app/services/vnt_service_client.dart';
import 'package:vnt_app/src/rust/api/vnt_api.dart';

import 'native_vnt_configuration.dart';
import 'vnt_service_connection.dart';

class MacosVntConnection extends VntServiceConnection {
  MacosVntConnection._(VntServiceStatus status, NetworkConfig config,
      this._uiCall, this._onConnectionChanged)
      : super(status, config, () async {
          await MacosVntService.instance
              .request('stop', configKey: config.itemKey);
        });

  final SendPort _uiCall;
  final VoidCallback? _onConnectionChanged;
  Timer? _pollTimer;
  bool _refreshing = false;
  bool _closed = false;

  @override
  bool isClosed() => _closed;

  static Future<MacosVntConnection> create(
      NetworkConfig config, SendPort uiCall,
      {VoidCallback? onConnectionChanged}) async {
    final status = await MacosVntService.instance.request('start',
        configKey: config.itemKey,
        configuration: buildNativeVntConfiguration(config));
    final connection = MacosVntConnection._(
        VntServiceStatus.fromJson(status), config, uiCall, onConnectionChanged);
    connection._pollTimer = Timer.periodic(const Duration(seconds: 2),
        (_) => unawaited(connection.refreshStatus()));
    uiCall.send('success');
    return connection;
  }

  Future<void> refreshStatus() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final response = await MacosVntService.instance
          .request('status', configKey: networkConfig.itemKey);
      update(VntServiceStatus.fromJson(response), networkConfig);
      if (response['connectionState'] == 'disconnected') {
        _closed = true;
        _pollTimer?.cancel();
        _uiCall.send('stop');
      }
    } catch (error) {
      _closed = true;
      _pollTimer?.cancel();
      detach();
      _uiCall.send(RustErrorInfo(code: RustErrorType.unknown, msg: '$error'));
    } finally {
      _refreshing = false;
      _onConnectionChanged?.call();
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    _pollTimer?.cancel();
    await super.close();
    detach();
    _onConnectionChanged?.call();
  }
}
