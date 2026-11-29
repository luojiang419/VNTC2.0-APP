import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vnt_app/services/macos_vnt_service.dart';

void main() {
  group('macOS Unix Socket service', () {
    late Directory directory;
    late ServerSocket server;
    late String path;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('vnt-ipc-');
      path = '${directory.path}/service.sock';
      server = await ServerSocket.bind(
        InternetAddress(path, type: InternetAddressType.unix),
        0,
      );
    });
    tearDown(() async {
      await server.close();
      await directory.delete(recursive: true);
    });

    test('reads a response split across socket frames', () async {
      server.listen((socket) async {
        final line = await socket
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .first;
        final request = jsonDecode(line) as Map;
        expect(request['command'], 'status');
        socket.write('{"id":"test","ok":true,');
        await socket.flush();
        socket.write('"result":{"virtualIp":"10.10.10.4"}}\n');
        await socket.flush();
        socket.destroy();
      });
      final response = await MacosVntService.sendRequest(path, {
        'id': 'test',
        'command': 'status',
        'configKey': 'office',
      });
      expect(response['virtualIp'], '10.10.10.4');
    });

    test('returns a native connection failure to the caller', () async {
      server.listen((socket) async {
        await socket.first;
        socket
            .write('{"id":"test","ok":false,"error":"registration failed"}\n');
        await socket.flush();
        socket.destroy();
      });
      await expectLater(
          MacosVntService.sendRequest(path, {
            'id': 'test',
            'command': 'start',
          }),
          throwsA(isA<StateError>()
              .having((e) => e.message, 'message', 'registration failed')));
    });
  }, skip: Platform.isWindows ? 'Unix Socket 在目标 Mac 执行' : false);
}
