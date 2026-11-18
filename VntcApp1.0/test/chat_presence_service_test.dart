import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vnt_app/chat/chat_constants.dart';
import 'package:vnt_app/chat/chat_models.dart';
import 'package:vnt_app/chat/chat_presence_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('在线状态报文声明聊天端口并兼容旧版缺省字段', () {
    const announcement = ChatPresenceAnnouncement(
      hallId: 'hall:test',
      hallTitle: '测试大厅',
      displayName: '本机',
      virtualIp: '10.0.0.2',
      rooms: <ChatRoomDescriptor>[],
      sentAtEpochMs: 1717286400000,
      transportPort: ChatConstants.transportPort,
    );

    expect(
      ChatPresenceAnnouncement.fromJson(announcement.toJson()).transportPort,
      ChatConstants.transportPort,
    );
    final legacyPacket = Map<String, dynamic>.from(announcement.toJson())
      ..remove('transportPort');
    expect(
      ChatPresenceAnnouncement.fromJson(legacyPacket).transportPort,
      isNull,
    );
  });

  test('在线状态 UDP 接收有效报文并拒绝地址不一致的声明', () async {
    final service = ChatPresenceService(listenPort: 0);
    final received = Completer<Map<String, ChatPresenceAnnouncement>>();
    RawDatagramSocket? sender;

    try {
      await service.updateContexts(
        contexts: const <ChatPresenceContext>[
          ChatPresenceContext(
            hallId: 'hall:test',
            hallTitle: '测试大厅',
            displayName: '本机',
            virtualIp: '127.0.0.2',
            peerVirtualIps: <String>[],
            rooms: <ChatRoomDescriptor>[],
          ),
        ],
        onSnapshot: (snapshot) {
          if (snapshot.isNotEmpty && !received.isCompleted) {
            received.complete(snapshot);
          }
        },
        transportPort: null,
      );
      final port = service.listeningPort;
      expect(port, isNotNull);

      sender = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
      final packet = ChatPresenceAnnouncement(
        hallId: 'hall:test',
        hallTitle: '测试大厅',
        displayName: '伪造节点',
        virtualIp: '10.0.0.9',
        rooms: const <ChatRoomDescriptor>[],
        sentAtEpochMs: DateTime.now().millisecondsSinceEpoch,
        transportPort: ChatConstants.legacyTransportPort,
      ).toJson();
      sender.send(
        utf8.encode(jsonEncode(packet)),
        InternetAddress.loopbackIPv4,
        port!,
      );

      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(received.isCompleted, isFalse);

      packet['virtualIp'] = InternetAddress.loopbackIPv4.address;
      sender.send(
        utf8.encode(jsonEncode(packet)),
        InternetAddress.loopbackIPv4,
        port,
      );
      final snapshot =
          await received.future.timeout(const Duration(seconds: 3));
      expect(snapshot.values.single.virtualIp, '127.0.0.1');
      expect(
        snapshot.values.single.transportPort,
        ChatConstants.legacyTransportPort,
      );
    } finally {
      sender?.close();
      await service.stop();
    }
  });
}
