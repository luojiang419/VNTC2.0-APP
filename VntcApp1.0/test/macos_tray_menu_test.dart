import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:system_tray/system_tray.dart';
import 'package:vnt_app/system_tray_manager.dart';

class _Tray extends SystemTray {
  bool bound = false;

  @override
  Future<void> setContextMenu(Menu menu) async {
    bound = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('托盘等待原生菜单创建完成后再绑定', () async {
    SharedPreferences.setMockInitialValues({'flutter.data-key': <String>[]});
    const channel = MethodChannel('flutter/system_tray/menu_manager');
    final nativeCreation = Completer<bool>();
    final creationStarted = Completer<void>();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) {
      if (call.method == 'CreateContextMenu') {
        creationStarted.complete();
        return nativeCreation.future;
      }
      throw StateError('Unexpected ${call.method}');
    });
    final tray = _Tray();
    final manager = SystemTrayManager()..initialize(tray);
    try {
      final update = manager.updateMenu();
      await creationStarted.future;
      await Future<void>.delayed(Duration.zero);
      expect(tray.bound, isFalse);
      nativeCreation.complete(true);
      await update;
      expect(tray.bound, isTrue);
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
  }, skip: Platform.isWindows ? '使用 Mac SharedPreferences 后端执行' : false);
}
