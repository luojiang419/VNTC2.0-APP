import 'package:vnt_app/network_config.dart';
import 'package:vnt_app/utils/ip_utils.dart';

Map<String, dynamic> buildNativeVntConfiguration(NetworkConfig config) => {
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
      'device_name': config.virtualNetworkCardName.isEmpty
          ? null
          : config.virtualNetworkCardName,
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
