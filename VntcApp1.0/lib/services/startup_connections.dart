import 'package:vnt_app/network_config.dart';

/// 自动连接目标独立于仪表盘默认配置；选择全部不丢失单配置选择。
List<NetworkConfig> selectStartupConnections(
  List<NetworkConfig> configs, {
  required String? defaultKey,
  required bool all,
}) =>
    all
        ? List<NetworkConfig>.of(configs)
        : configs.where((config) => config.itemKey == defaultKey).toList();
