import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 被控手机主动创建的单次邀请，仅监听用户选定的 VNT 地址。
class AndroidWebAssist {
  static final current = ValueNotifier<AndroidWebAssist?>(null);
  static const _channel =
      MethodChannel('top.wherewego.vnt/remote_assist_android');
  static bool _opening = false;

  AndroidWebAssist._(this._server, this._id, this._token, this._page);
  final HttpServer _server;
  final String _id;
  final String _token;
  final String _page;
  Timer? _expiry;
  WebSocket? _client;
  bool _ended = false;

  String get address => _server.address.address;
  Uri get invite => Uri(
      scheme: 'http',
      host: address,
      port: _server.port,
      path: '/',
      fragment: _token);

  static Future<void> open(String address) async {
    if (_opening || current.value != null) return;
    _opening = true;
    HttpServer? server;
    try {
      final page = await rootBundle.loadString('assets/web_assist.html');
      server = await HttpServer.bind(InternetAddress(address), 0);
      final id = (await _channel.invokeMethod<String>('beginWebCapture'))!;
      final random = Random.secure();
      final token =
          base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
      final session = AndroidWebAssist._(server, id, token, page);
      current.value = session;
      session._expiry = Timer(const Duration(minutes: 10), session.end);
      server.listen(session._request, onError: (_) => session.end());
    } catch (_) {
      await server?.close(force: true);
      rethrow;
    } finally {
      _opening = false;
    }
  }

  Future<void> _request(HttpRequest request) async {
    try {
      final response = request.response;
      response.headers.set('Cache-Control', 'no-store');
      response.headers.set('Referrer-Policy', 'no-referrer');
      response.headers.set('X-Frame-Options', 'DENY');
      if (request.method == 'GET' && request.uri.path == '/') {
        response.headers.contentType = ContentType.html;
        response.write(_page);
      } else if (request.uri.path == '/control' &&
          WebSocketTransformer.isUpgradeRequest(request) &&
          request.headers.value('origin') == 'http://${invite.authority}' &&
          request.headers.value('host') == invite.authority) {
        final socket = await WebSocketTransformer.upgrade(request,
            compression: CompressionOptions.compressionOff);
        await _serve(socket);
        return;
      } else {
        response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    } on IOException {
      // 浏览器可能在页面或连接升级响应前退出。
    }
  }

  Future<void> _serve(WebSocket socket) async {
    final input = StreamIterator(socket);
    try {
      final hasToken =
          await input.moveNext().timeout(const Duration(seconds: 5));
      if (!hasToken || input.current != _token || _ended || _client != null) {
        await socket.close(1008, '邀请无效或已使用');
        return;
      }
      _client = socket;
      await _channel.invokeMethod<void>('activateWebCapture', {'id': _id});
      socket.add('ready');
      while (!_ended && await input.moveNext()) {
        final message = input.current;
        if (message == 'frame') {
          final bytes =
              await _channel.invokeMethod<Uint8List>('webFrame', {'id': _id});
          if (!_ended) socket.add(bytes ?? 'waiting');
        } else if (message is String && message.length < 256) {
          final gesture = jsonDecode(message);
          if (gesture is! List || gesture.length != 5 || gesture.last is! int) {
            break;
          }
          final points =
              gesture.take(4).cast<num>().map((n) => n.toDouble()).toList();
          final sent = await _channel.invokeMethod<bool>('webGesture',
              {'id': _id, 'points': points, 'duration': gesture.last});
          if (sent != true && !_ended) socket.add('input-failed');
        } else {
          break;
        }
      }
    } catch (_) {
      await socket.close(1008, '连接已结束，请在被控手机重新邀请');
    } finally {
      await input.cancel();
      if (identical(_client, socket)) await end();
    }
  }

  Future<void> end() async {
    if (_ended) return;
    _ended = true;
    _expiry?.cancel();
    try {
      await _channel.invokeMethod<void>('endWebCapture', {'id': _id});
    } finally {
      if (identical(current.value, this)) current.value = null;
      await _server.close(force: true);
      await _client?.close(1000, '网页协助已结束');
    }
  }
}
