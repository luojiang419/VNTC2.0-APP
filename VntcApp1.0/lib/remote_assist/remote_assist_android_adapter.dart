import 'android_web_assist.dart';
import 'controller_mobile/embedded_remote_assist_launcher.dart';
import 'remote_assist_android_bridge.dart';
import 'remote_assist_constants.dart';
import 'remote_assist_android_runtime.dart';
import 'remote_assist_models.dart';
import 'remote_assist_platform_adapter.dart';

class RemoteAssistAndroidAdapter extends RemoteAssistPlatformAdapter {
  RemoteAssistAndroidAdapter({
    RemoteAssistAndroidBridge? bridge,
    RemoteAssistAndroidRuntime? runtime,
  })  : _bridge = bridge ?? RemoteAssistAndroidBridge.instance,
        _runtime = runtime ?? RemoteAssistAndroidRuntime.instance;

  final RemoteAssistAndroidBridge _bridge;
  final RemoteAssistAndroidRuntime _runtime;

  @override
  RemoteAssistPlatform get platform => RemoteAssistPlatform.android;

  @override
  List<String> get supportedRoles => const <String>[
        RemoteAssistConstants.capabilityController,
        RemoteAssistConstants.capabilityControlled,
      ];

  @override
  List<String> get presenceCapabilities => const <String>[
        RemoteAssistConstants.capabilityAndroid,
        RemoteAssistConstants.capabilityController,
        RemoteAssistConstants.capabilityControlled,
      ];

  @override
  bool get supportsAccessPasswordRead => true;

  @override
  Future<void> refreshState() async {
    await _runtime.refreshState();
  }

  @override
  Future<String> resolveVersion() async {
    return (await _bridge.getStatus()).runtimeVersion;
  }

  @override
  Future<RemoteAssistHealthStatus> collectStatus({
    required bool vntConnected,
    required List<String> localVirtualIps,
    required List<String> networkCidrs,
    required bool presenceRunning,
  }) async {
    final status = await _bridge.getStatus();
    final issues = <String>[];
    final web = AndroidWebAssist.current.value;
    if (web != null &&
        (!status.screenCapturePermissionGranted ||
            !localVirtualIps.contains(web.address))) {
      await web.end();
    }

    if (!vntConnected) {
      issues.add('当前未连接任何虚拟网络');
    }
    if (!status.notificationPermissionGranted) {
      issues.add('建议授予通知权限，便于查看远程协助前台运行状态（不阻断基础远控）');
    }
    if (!status.controllerAvailable) {
      issues.add('当前安装包未包含适用于本机架构的内置控制端，无法在本机直接发起远程协助');
    }
    if (!status.screenCapturePermissionGranted) {
      if (status.screenCaptureRequestPending) {
        issues.add('正在等待用户确认屏幕录制授权');
      } else if (status.screenCaptureState == 'stopped') {
        issues.add('屏幕共享已结束。请在本机解锁后重新授权屏幕录制。');
      } else if (status.screenCaptureError.isNotEmpty) {
        issues.add('屏幕录制不可用：${status.screenCaptureError}');
      } else {
        issues.add('未建立有效的屏幕录制会话，其他设备无法查看本机屏幕');
      }
    }
    if (!status.accessibilityPermissionGranted) {
      issues.add(
        status.accessibilitySettingEnabled
            ? '无障碍已开启，正在等待 Android 连接输入服务'
            : '请在系统无障碍设置中开启「VNTC APP2.0 远程协助输入服务」',
      );
    }
    if (status.inputDispatchState == 'failed') {
      issues.add(
        status.inputDispatchError.isEmpty
            ? '最近一次远程输入被系统拒绝'
            : '最近一次远程输入失败：${status.inputDispatchError}',
      );
    }
    if (!status.overlayPermissionGranted) {
      issues.add('建议授予悬浮窗权限，便于展示远控运行状态（不阻断基础远控）');
    }
    if (!status.batteryOptimizationIgnored) {
      issues.add('建议关闭电池优化，避免受控服务在后台被系统回收');
    }
    if (!status.controlledServiceRunning) {
      issues.add('受控服务未启动，当前设备尚不能被其他设备控制');
    }

    return RemoteAssistHealthStatus(
      supported: true,
      platform: platform,
      supportedRoles: supportedRoles,
      vntConnected: vntConnected,
      runtimeAvailable: status.runtimeAvailable,
      serviceInstalled: status.serviceInstalled,
      serviceRunning: status.controlledServiceRunning,
      portListening: status.listenerReady,
      firewallTcpRulePresent: true,
      firewallUdpRulePresent: true,
      firewallSyncSucceeded: true,
      presenceRunning: presenceRunning,
      hasAdminPrivileges: false,
      managedInstall: true,
      bundledInstallerAvailable: false,
      bundledBootstrapAvailable: false,
      localVirtualIps: localVirtualIps,
      networkCidrs: networkCidrs,
      executablePath: 'Android 内置远控组件',
      runtimeVersion: status.runtimeVersion,
      controllerAvailable: status.controllerAvailable,
      controlledServiceRunning: status.controlledServiceRunning,
      notificationPermissionGranted: status.notificationPermissionGranted,
      screenCapturePermissionGranted: status.screenCapturePermissionGranted,
      screenCaptureActive: status.screenCaptureActive,
      screenCaptureState: status.screenCaptureState,
      screenCaptureError: status.screenCaptureError,
      accessibilityPermissionGranted: status.accessibilityPermissionGranted,
      accessibilitySettingEnabled: status.accessibilitySettingEnabled,
      inputDispatchState: status.inputDispatchState,
      lastInputDispatchAtEpochMs: status.lastInputDispatchAtEpochMs,
      inputDispatchError: status.inputDispatchError,
      overlayPermissionGranted: status.overlayPermissionGranted,
      batteryOptimizationIgnored: status.batteryOptimizationIgnored,
      issues: issues,
    );
  }

  @override
  Future<void> launchController(
    String virtualIp, {
    String? password,
  }) async {
    final status = await _bridge.getStatus();
    if (!status.controllerAvailable) {
      throw StateError('当前设备架构未包含内置远控控制端，请改用已包含 arm64 控制端的安装包');
    }
    await EmbeddedRemoteAssistLauncher.launch(
      virtualIp: virtualIp,
      password: password,
    );
  }

  @override
  Future<void> configureAccessPassword(String password) async {
    await _runtime.configureAccessPassword(password);
  }

  @override
  Future<String> loadAccessPassword() {
    return _runtime.loadAccessPassword();
  }

  @override
  Future<void> repair({
    required List<String> remoteCidrs,
  }) async {
    await refreshState();
  }

  @override
  Future<void> requestPermission(String permission) async {
    await _bridge.requestPermission(permission);
  }

  @override
  Future<void> openSystemSettings(String section) async {
    await _bridge.openSystemSettings(section);
  }

  @override
  Future<void> startControlledService() async {
    await _runtime.startControlledService();
  }

  @override
  Future<void> stopControlledService() async {
    await AndroidWebAssist.current.value?.end();
    await _runtime.stopControlledService();
  }
}
