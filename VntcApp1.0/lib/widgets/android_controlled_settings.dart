import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vnt_app/remote_assist/android_web_assist.dart';
import 'package:vnt_app/remote_assist/remote_assist_constants.dart';
import 'package:vnt_app/remote_assist/remote_assist_manager.dart';
import 'package:vnt_app/remote_assist/remote_assist_models.dart';
import 'package:vnt_app/utils/toast_utils.dart';
import 'package:vnt_app/widgets/mobile_a_surface.dart';

Future<void> showAndroidControlledSettings(BuildContext context) =>
    showMobileASheet<void>(context,
        builder: (_) => const _ControlledSettings());

class AndroidRemoteSetupNotice extends StatefulWidget {
  const AndroidRemoteSetupNotice({super.key, required this.health});
  final RemoteAssistHealthStatus health;

  @override
  State<AndroidRemoteSetupNotice> createState() =>
      _AndroidRemoteSetupNoticeState();
}

class _AndroidRemoteSetupNoticeState extends State<AndroidRemoteSetupNotice> {
  static const _seenKey = 'android.remoteAssist.setupNoticeSeen';
  bool _firstVisit = false;

  @override
  void initState() {
    super.initState();
    _readFirstVisit();
    unawaited(RemoteAssistManager.instance.refresh(silent: true));
  }

  Future<void> _readFirstVisit() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || prefs.getBool(_seenKey) == true) return;
    setState(() => _firstVisit = true);
    await prefs.setBool(_seenKey, true);
  }

  String _guidance(RemoteAssistHealthStatus health, bool ready) {
    if (!health.isAndroid) return '在本机检查屏幕共享、无障碍输入和受控服务。';
    if (!health.accessibilitySettingEnabled) {
      return '开启 VNTC 无障碍输入服务后，对方才能点击或滑动本机屏幕。';
    }
    if (!health.accessibilityPermissionGranted) return '无障碍开关已开启，正在等待系统连接输入服务。';
    if (!health.screenCapturePermissionGranted) return '在本机确认屏幕录制，才能向对方共享画面。';
    if (!ready) return '请检查本机受控服务是否已经启动并就绪。';
    return '可在右上角的选项中查看本机共享和输入权限。';
  }

  @override
  Widget build(BuildContext context) {
    final health = widget.health;
    final ready = health.permissionsReady &&
        health.controlledServiceRunning &&
        health.portListening &&
        health.isAndroid;
    if (ready && !_firstVisit) return const SizedBox.shrink();
    return Card(
        child: ListTile(
      title: Text(ready ? '本机远控已就绪' : '配置本机远控'),
      subtitle: Text(_guidance(health, ready)),
      trailing: TextButton(
          child: const Text('进入设置'),
          onPressed: () async {
            await showAndroidControlledSettings(context);
            if (mounted) setState(() => _firstVisit = false);
          }),
    ));
  }
}

Future<void> toggleRemoteControlledService(BuildContext context) async {
  final manager = RemoteAssistManager.instance;
  final shouldStop = manager.health.controlledServiceRunning;
  try {
    if (shouldStop) {
      await manager.stopControlledService();
    } else {
      await manager.startControlledService();
    }
    if (!context.mounted) {
      return;
    }
    showTopToast(
      context,
      shouldStop ? '已停止受控服务' : '已启动受控服务',
      isSuccess: true,
    );
  } catch (error) {
    if (!context.mounted) {
      return;
    }
    showTopToast(
      context,
      shouldStop ? '停止受控服务失败: $error' : '启动受控服务失败: $error',
      isSuccess: false,
    );
  }
}

class _ControlledSettings extends StatefulWidget {
  const _ControlledSettings();

  @override
  State<_ControlledSettings> createState() => _ControlledSettingsState();
}

class _ControlledSettingsState extends State<_ControlledSettings> {
  final _manager = RemoteAssistManager.instance;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  void _refresh() => unawaited(_manager.refresh(silent: true));

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MobileASheet(
        title: '远控配置',
        child: ListenableBuilder(
            listenable: _manager,
            builder: (context, _) {
              final status = _manager.health;
              Widget permission(String name, bool granted, VoidCallback? action,
                      {String? detail}) =>
                  ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(name),
                      subtitle: detail == null ? null : Text(detail),
                      trailing: TextButton(
                          onPressed: action,
                          child: Text(granted ? '已授权' : '设置')));
              return ListView(shrinkWrap: true, children: [
                permission(
                    '无障碍控制',
                    status.accessibilitySettingEnabled,
                    status.accessibilityPermissionGranted
                        ? null
                        : () => _manager.openSystemSettings(
                            RemoteAssistConstants.androidSettingsAccessibility),
                    detail: status.accessibilitySettingEnabled &&
                            !status.accessibilityPermissionGranted
                        ? '已开启，等待系统绑定输入服务'
                        : '开启 VNTC 的远程协助输入服务'),
                permission(
                    '屏幕录制',
                    status.screenCapturePermissionGranted,
                    status.screenCapturePermissionGranted
                        ? null
                        : () => _manager.requestPermission(RemoteAssistConstants
                            .androidPermissionScreenCapture)),
                if (!status.vntConnected) const Text('双方接入同一 VNT 网络后即可远程连接。'),
                FilledButton(
                    onPressed: status.controlledServiceRunning ||
                            status.canStartControlledService
                        ? () => toggleRemoteControlledService(context)
                        : null,
                    child: Text(
                        status.controlledServiceRunning ? '停止受控服务' : '启动受控服务')),
                const Text(
                    '录屏会话有效时，已授权的原生远程连接可尝试唤醒熄屏设备。遇到安全锁屏需在本机解锁；系统结束录屏后需重新确认共享。'),
                permission(
                    '通知权限',
                    status.notificationPermissionGranted,
                    () => _manager.requestPermission(
                        RemoteAssistConstants.androidPermissionNotification)),
                permission(
                    '悬浮窗',
                    status.overlayPermissionGranted,
                    () => _manager.openSystemSettings(
                        RemoteAssistConstants.androidSettingsOverlay)),
                permission(
                    '电池优化白名单',
                    status.batteryOptimizationIgnored,
                    () => _manager.openSystemSettings(RemoteAssistConstants
                        .androidSettingsBatteryOptimization)),
                if (status.localVirtualIps.isNotEmpty)
                  Text('本机虚拟 IP  ${status.localVirtualIps.join('、')}'),
                for (final issue in status.issues) Text(issue),
                _webInviteControls(status),
              ]);
            }));
  }

  Widget _webInviteControls(RemoteAssistHealthStatus status) {
    return ValueListenableBuilder<AndroidWebAssist?>(
      valueListenable: AndroidWebAssist.current,
      builder: (context, session, _) {
        if (session != null) {
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('网页协助邀请'),
            subtitle: const Text('同一 VNT 网络的浏览器可凭链接控制本机，有效期 10 分钟。'),
            trailing: Wrap(children: [
              IconButton(
                tooltip: '查看邀请二维码',
                icon: const Icon(Icons.qr_code),
                onPressed: () => _showWebInvite(context, session),
              ),
              IconButton(
                  tooltip: '结束网页协助',
                  icon: const Icon(Icons.stop_circle_outlined),
                  onPressed: session.end),
            ]),
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('网页协助'),
              subtitle:
                  Text('连接可信 VNT 网络并启动受控服务后，可邀请 iPhone、安卓或电脑浏览器查看和操作本机。')),
          for (final address in status.localVirtualIps)
            OutlinedButton.icon(
              icon: const Icon(Icons.link),
              label: Text(status.localVirtualIps.length > 1
                  ? '生成邀请 · $address'
                  : '生成网页协助邀请'),
              onPressed: status.screenCapturePermissionGranted &&
                      status.accessibilityPermissionGranted
                  ? () async {
                      try {
                        await AndroidWebAssist.open(address);
                      } catch (error) {
                        if (context.mounted) {
                          showTopToast(context, '创建网页邀请失败：$error',
                              isSuccess: false);
                        }
                      }
                    }
                  : null,
            ),
        ]);
      },
    );
  }

  Future<void> _showWebInvite(BuildContext context, AndroidWebAssist session) {
    final url = session.invite.toString();
    return showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('扫码打开网页协助'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox.square(
              dimension: 192,
              child: QrImageView(data: url, backgroundColor: Colors.white),
            ),
            const SizedBox(height: 12),
            SelectableText(url),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog), child: const Text('关闭')),
          FilledButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: url));
                if (dialog.mounted) Navigator.pop(dialog);
                if (context.mounted) showTopToast(context, '已复制网页协助邀请');
              },
              child: const Text('复制链接')),
        ],
      ),
    );
  }
}
