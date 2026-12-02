import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:vnt_app/remote_assist/android_web_assist.dart';
import 'package:vnt_app/remote_assist/remote_assist_constants.dart';
import 'package:vnt_app/remote_assist/remote_assist_manager.dart';
import 'package:vnt_app/remote_assist/remote_assist_models.dart';
import 'package:vnt_app/theme/app_theme.dart';
import 'package:vnt_app/theme/app_theme_tokens.dart';
import 'package:vnt_app/utils/responsive_utils.dart';
import 'package:vnt_app/utils/toast_utils.dart';
import 'package:vnt_app/widgets/mobile_route_badge.dart';
import 'package:vnt_app/widgets/mobile_a_surface.dart';
import 'package:vnt_app/widgets/mobile_a_options.dart';

int remotePeerColumnCount({
  required double width,
  required bool compactMode,
}) {
  if (compactMode) {
    return width >= 900 ? 2 : 1;
  }
  return width >= 1100
      ? 3
      : width >= 680
          ? 2
          : 1;
}

bool usesStackedRemotePeerCard(double width) => width < 480;

@visibleForTesting
String remoteAccessPasswordActionLabel(bool hasAccessPassword) {
  return hasAccessPassword ? '修改访问密码' : '设置访问密码';
}

@visibleForTesting
const String remoteAssistConnectHintText =
    '点击需要控制的设备，输入密码即可链接，或者不输入密码等待对方接受即可远程连接';

@visibleForTesting
const Color remoteAssistWindowsConnectButtonColor = Color(0xFF2563EB);

@visibleForTesting
ButtonStyle? remoteAssistConnectButtonStyle(TargetPlatform platform) {
  if (platform != TargetPlatform.windows) {
    return null;
  }
  return FilledButton.styleFrom(
    backgroundColor: remoteAssistWindowsConnectButtonColor,
    foregroundColor: Colors.white,
    disabledBackgroundColor: const Color(0xFF475569),
    disabledForegroundColor: const Color(0xFFCBD5E1),
    elevation: 4,
    shadowColor: const Color(0x992563EB),
  );
}

@visibleForTesting
class RemotePeerConnectRequest {
  const RemotePeerConnectRequest({
    required this.password,
    required this.rememberPassword,
    this.viaRequest = false,
  });

  final String password;
  final bool rememberPassword;
  final bool viaRequest;
}

class RemoteAssistPage extends StatefulWidget {
  const RemoteAssistPage({
    super.key,
    this.compactMode = false,
    this.mobileModeChanged,
  });

  final bool compactMode;
  final ValueChanged<bool>? mobileModeChanged;

  @override
  State<RemoteAssistPage> createState() => _RemoteAssistPageState();
}

class _RemoteAssistPageState extends State<RemoteAssistPage> {
  bool get _mobile =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
  final RemoteAssistManager _manager = RemoteAssistManager.instance;
  bool _hasAccessPassword = false;

  @override
  void initState() {
    super.initState();
    _manager.start();
    _manager.refresh();
    _refreshAccessPasswordState();
  }

  Future<void> _refreshAccessPasswordState() async {
    try {
      final password = await _manager.loadAccessPassword();
      if (mounted) {
        setState(() => _hasAccessPassword = password.isNotEmpty);
      }
    } catch (_) {
      // 运行时尚未完成初始化时保留“设置”状态，打开对话框时会再次读取。
    }
  }

  Future<void> _launchRemoteAssistForPeer(
    RemoteAssistPeer peer,
    String accessPassword,
  ) async {
    try {
      await _manager.launchController(
        peer.virtualIp,
        peerKey: peer.key,
        password: accessPassword.isEmpty ? null : accessPassword,
      );
      if (!mounted) {
        return;
      }
      showTopToast(
        context,
        accessPassword.isEmpty
            ? '已发起对 ${peer.displayName} 的远程协助，等待对方确认'
            : '正在使用访问密码连接 ${peer.displayName}',
        isSuccess: true,
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      showTopToast(context, '远程协助启动失败: $error', isSuccess: false);
    }
  }

  Future<void> _showPeerConnectDialog(RemoteAssistPeer peer) async {
    if (peer.isLinux) {
      return;
    }

    var savedPassword = '';
    try {
      savedPassword = await _manager.loadSavedPeerPassword(peer.key);
    } catch (error) {
      if (mounted) {
        showTopToast(context, '读取已保存密码失败: $error', isSuccess: false);
      }
    }
    if (!mounted) {
      return;
    }

    final controller = TextEditingController(text: savedPassword);
    var obscurePassword = true;
    var rememberPassword = savedPassword.isNotEmpty;
    var hasSavedPassword = savedPassword.isNotEmpty;
    try {
      final request = _mobile
          ? await _openMobilePeerSheet(
              peer, controller, savedPassword.isNotEmpty)
          : await showDialog<RemotePeerConnectRequest?>(
              context: context,
              builder: (dialogContext) => StatefulBuilder(
                builder: (context, setDialogState) => AlertDialog(
                  scrollable: _mobile,
                  title: Text('连接 ${peer.displayName}'),
                  content: ConstrainedBox(
                    constraints:
                        BoxConstraints(maxWidth: context.dialogMaxWidth),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          peer.virtualIp,
                          style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        SizedBox(height: context.spacingMedium),
                        TextField(
                          controller: controller,
                          autofocus: !_mobile,
                          obscureText: obscurePassword,
                          onSubmitted: (value) =>
                              Navigator.of(dialogContext).pop(
                            RemotePeerConnectRequest(
                              password: value,
                              rememberPassword: rememberPassword,
                            ),
                          ),
                          decoration: InputDecoration(
                            labelText: '访问密码',
                            hintText: '未设置密码时可留空',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              tooltip: obscurePassword ? '显示密码' : '隐藏密码',
                              onPressed: () => setDialogState(
                                () => obscurePassword = !obscurePassword,
                              ),
                              icon: Icon(
                                obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: rememberPassword,
                          onChanged: (value) => setDialogState(
                            () => rememberPassword = value ?? false,
                          ),
                          title: const Text('记住此设备密码'),
                          subtitle: Text(
                            hasSavedPassword
                                ? '已保存密码，可直接修改后连接'
                                : '密码将保存在系统安全凭据存储中',
                          ),
                          controlAffinity: ListTileControlAffinity.leading,
                        ),
                        if (hasSavedPassword)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () async {
                                try {
                                  await _manager
                                      .deleteSavedPeerPassword(peer.key);
                                  if (!dialogContext.mounted) {
                                    return;
                                  }
                                  controller.clear();
                                  setDialogState(() {
                                    hasSavedPassword = false;
                                    rememberPassword = false;
                                  });
                                } catch (error) {
                                  if (mounted) {
                                    showTopToast(
                                      context,
                                      '删除已保存密码失败: $error',
                                      isSuccess: false,
                                    );
                                  }
                                }
                              },
                              icon: const Icon(Icons.delete_outline),
                              label: const Text('删除已保存密码'),
                            ),
                          ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text('取消'),
                    ),
                    FilledButton.icon(
                      onPressed: () => Navigator.of(dialogContext).pop(
                        RemotePeerConnectRequest(
                          password: controller.text,
                          rememberPassword: rememberPassword,
                        ),
                      ),
                      style:
                          remoteAssistConnectButtonStyle(defaultTargetPlatform),
                      icon: const Icon(Icons.link),
                      label: const Text('连接'),
                    ),
                  ],
                ),
              ),
            );
      if (request == null || !mounted) {
        return;
      }

      if (request.viaRequest) {
        await _launchRemoteAssistForPeer(peer, '');
        return;
      }
      try {
        if (request.rememberPassword && request.password.isNotEmpty) {
          await _manager.savePeerPassword(peer.key, request.password);
        } else {
          await _manager.deleteSavedPeerPassword(peer.key);
        }
      } catch (error) {
        if (mounted) {
          showTopToast(context, '保存连接密码失败: $error', isSuccess: false);
        }
      }
      if (mounted) {
        await _launchRemoteAssistForPeer(peer, request.password);
      }
    } finally {
      controller.dispose();
    }
  }

  Future<RemotePeerConnectRequest?> _openMobilePeerSheet(
      RemoteAssistPeer peer, TextEditingController controller, bool saved) {
    var remember = saved;
    var showSaved = saved;
    final form = GlobalKey<FormState>();
    return showMobileASheet<RemotePeerConnectRequest>(
      context,
      builder: (sheetContext) => StatefulBuilder(
          builder: (context, update) => MobileASheet(
                title: peer.displayName,
                footer: Row(children: [
                  Expanded(
                      child: OutlinedButton(
                          onPressed: () => Navigator.pop(
                              sheetContext,
                              const RemotePeerConnectRequest(
                                  password: '',
                                  rememberPassword: false,
                                  viaRequest: true)),
                          child: const Text('请求协助'))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: FilledButton(
                          onPressed: () {
                            if (form.currentState!.validate()) {
                              Navigator.pop(
                                  sheetContext,
                                  RemotePeerConnectRequest(
                                      password: controller.text,
                                      rememberPassword: remember));
                            }
                          },
                          child: const Text('使用密码连接'))),
                ]),
                child: SingleChildScrollView(
                    child: Form(
                        key: form,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('所属组网'),
                                  subtitle: Text(peer.networkName),
                                  trailing: Text(peer.virtualIp)),
                              TextFormField(
                                  controller: controller,
                                  obscureText: true,
                                  decoration: const InputDecoration(
                                      labelText: '协助密码', hintText: '输入对方的协助密码'),
                                  validator: (value) =>
                                      value == null || value.isEmpty
                                          ? '请输入协助密码'
                                          : null),
                              CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  value: remember,
                                  title: const Text('记住此设备密码'),
                                  onChanged: (value) =>
                                      update(() => remember = value ?? false)),
                              if (showSaved)
                                TextButton(
                                    onPressed: () async {
                                      await _manager
                                          .deleteSavedPeerPassword(peer.key);
                                      if (!sheetContext.mounted) return;
                                      controller.clear();
                                      update(() {
                                        showSaved = false;
                                        remember = false;
                                      });
                                    },
                                    child: const Text('删除已保存密码')),
                            ]))),
              )),
    );
  }

  Future<void> _showAccessPasswordDialog() async {
    TextEditingController? controller;
    try {
      final savedPassword = await _manager.loadAccessPassword();
      if (!mounted) {
        return;
      }
      controller = TextEditingController(text: savedPassword);
      var obscurePassword = true;
      final password = await showDialog<String?>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(savedPassword.isEmpty ? '设置远程密码' : '修改远程密码'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '密码保存在 RustDesk 配置中。对方输入正确密码即可直接协助；清空后恢复为本机手动接受。',
                ),
                SizedBox(height: context.spacingMedium),
                TextField(
                  controller: controller,
                  obscureText: obscurePassword,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: '远程密码',
                    hintText: '留空表示清空密码',
                    suffixIcon: IconButton(
                      tooltip: obscurePassword ? '显示密码' : '隐藏密码',
                      onPressed: () => setDialogState(
                        () => obscurePassword = !obscurePassword,
                      ),
                      icon: Icon(
                        obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: !obscurePassword,
                  onChanged: (value) => setDialogState(
                    () => obscurePassword = !(value ?? false),
                  ),
                  title: const Text('显示密码'),
                  subtitle: const Text('忘记密码时可随时查看当前已保存内容'),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(controller!.text),
                child: Text(savedPassword.isEmpty ? '保存' : '确认修改'),
              ),
            ],
          ),
        ),
      );

      if (password == null) {
        return;
      }

      final normalizedPassword = password.trim();
      await _manager.configureAccessPassword(normalizedPassword);
      if (!mounted) {
        return;
      }
      setState(() => _hasAccessPassword = normalizedPassword.isNotEmpty);
      showTopToast(
        context,
        normalizedPassword.isEmpty
            ? '已清空远程密码，后续需要本机手动接受协助'
            : '已设置远程密码，后续可通过密码无人值守协助',
        isSuccess: true,
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      showTopToast(context, '远程密码设置失败: $error', isSuccess: false);
    } finally {
      controller?.dispose();
    }
  }

  Future<void> _toggleControlledService() async {
    final shouldStop = _manager.health.controlledServiceRunning;
    try {
      if (shouldStop) {
        await _manager.stopControlledService();
      } else {
        await _manager.startControlledService();
      }
      if (!mounted) {
        return;
      }
      showTopToast(
        context,
        shouldStop ? '已停止受控服务' : '已启动受控服务',
        isSuccess: true,
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      showTopToast(
        context,
        shouldStop ? '停止受控服务失败: $error' : '启动受控服务失败: $error',
        isSuccess: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: context.canvasBackground,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: _manager,
          builder: (context, _) {
            final health = _manager.health;
            final peers = _manager.peers
                .where((peer) => peer.isOnline)
                .toList(growable: false);
            final useAndroidLayout = health.isAndroid ||
                defaultTargetPlatform == TargetPlatform.android;
            if (_mobile) return _buildMobilePage(health, peers);
            return RefreshIndicator(
              onRefresh: () => _manager.refresh(),
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  widget.compactMode
                      ? context.spacingSmall
                      : context.spacingLarge,
                  widget.compactMode
                      ? context.spacingSmall
                      : context.spacingLarge,
                  widget.compactMode
                      ? context.spacingSmall
                      : context.spacingLarge,
                  widget.compactMode
                      ? context.spacingSmall
                      : context.spacingLarge,
                ),
                children: [
                  _buildHeader(isDark),
                  SizedBox(height: context.spacingMedium),
                  _buildConnectHintBanner(isDark),
                  SizedBox(height: context.spacingLarge),
                  if (useAndroidLayout) ...[
                    _buildPeerList(isDark, health, peers),
                    SizedBox(height: context.spacingLarge),
                    _buildAndroidControlledCard(isDark, health),
                    SizedBox(height: context.spacingLarge),
                    _buildAndroidPermissionCard(isDark, health),
                  ] else ...[
                    if (health.isMacOS) ...[
                      _buildMacosControlledCard(isDark, health),
                      SizedBox(height: context.spacingLarge),
                    ],
                    _buildPeerList(isDark, health, peers),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildMobilePage(
      RemoteAssistHealthStatus health, List<RemoteAssistPeer> peers) {
    final tokens = context.themeTokens;
    return RefreshIndicator(
      onRefresh: () => _manager.refresh(),
      child: ListView(
        key: const ValueKey('mobile-remote-assist'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        children: [
          MobileAHeader(
              title: '远程协助',
              icon: Icons.desktop_windows_outlined,
              options: widget.mobileModeChanged == null
                  ? null
                  : MobileAOptions(
                      professional: !widget.compactMode,
                      onModeChanged: widget.mobileModeChanged!,
                      onControlledSettings:
                          health.isAndroid && health.supportsControlledRole
                              ? _openMobileControlled
                              : null,
                    )),
          const SizedBox(height: 8),
          if (peers.isEmpty)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '连接组网后可查看在线设备。',
                  style: TextStyle(color: tokens.textSecondary),
                ))
          else
            LayoutBuilder(builder: (context, bounds) {
              final columns = (bounds.maxWidth / 290).floor().clamp(1, 4);
              final width = (bounds.maxWidth - (columns - 1) * 8) / columns;
              return Wrap(spacing: 8, runSpacing: 8, children: [
                for (final peer in peers)
                  SizedBox(
                      width: width, child: _buildMobilePeerCard(health, peer)),
              ]);
            }),
        ],
      ),
    );
  }

  void _openMobileControlled() {
    showMobileASheet<void>(context,
        builder: (_) => MobileASheet(
              title: '本机受控设置',
              child: AnimatedBuilder(
                  animation: _manager,
                  builder: (context, _) {
                    final status = _manager.health;
                    Widget permission(
                            String name, bool granted, VoidCallback? action) =>
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(name),
                          trailing: TextButton(
                              onPressed: action,
                              child: Text(granted ? '已授权' : '设置')),
                        );
                    return ListView(shrinkWrap: true, children: [
                      if (status.localVirtualIps.isNotEmpty)
                        Text('本机虚拟 IP  ${status.localVirtualIps.join('、')}'),
                      permission(
                          '通知权限',
                          status.notificationPermissionGranted,
                          () => _manager.requestPermission(RemoteAssistConstants
                              .androidPermissionNotification)),
                      permission(
                          '屏幕录制',
                          status.screenCapturePermissionGranted,
                          () => _manager.requestPermission(RemoteAssistConstants
                              .androidPermissionScreenCapture)),
                      permission(
                          '无障碍控制',
                          status.accessibilitySettingEnabled,
                          status.accessibilitySettingEnabled
                              ? null
                              : () => _manager.openSystemSettings(
                                  RemoteAssistConstants
                                      .androidSettingsAccessibility)),
                      permission(
                          '悬浮窗',
                          status.overlayPermissionGranted,
                          () => _manager.openSystemSettings(
                              RemoteAssistConstants.androidSettingsOverlay)),
                      permission(
                          '电池优化白名单',
                          status.batteryOptimizationIgnored,
                          () => _manager.openSystemSettings(
                              RemoteAssistConstants
                                  .androidSettingsBatteryOptimization)),
                      for (final issue in status.issues) Text(issue),
                      _webInviteControls(status),
                      FilledButton(
                          onPressed: status.controlledServiceRunning ||
                                  status.canStartControlledService
                              ? _toggleControlledService
                              : null,
                          child: Text(status.controlledServiceRunning
                              ? '停止受控服务'
                              : '启动受控服务')),
                    ]);
                  }),
            ));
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

  Widget _buildMobilePeerCard(
      RemoteAssistHealthStatus health, RemoteAssistPeer peer) {
    final tokens = context.themeTokens;
    final accent = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF9BE0CF)
        : const Color(0xFF09655D);
    final canConnect = health.canLaunch &&
        !peer.isLinux &&
        (!peer.hasRemoteAssistState || peer.remoteHostReady);
    return Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15),
          side: BorderSide(color: tokens.outline)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
          onTap: canConnect ? () => _showPeerConnectDialog(peer) : null,
          child: Column(children: [
            Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                          color: accent.withValues(alpha: .13),
                          borderRadius: BorderRadius.circular(10)),
                      child: Icon(Icons.desktop_windows_outlined,
                          color: accent, size: 20)),
                  const SizedBox(width: 9),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(peer.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                        Text('${peer.networkName} · ${peer.virtualIp}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11, color: tokens.textSecondary)),
                      ])),
                  if (canConnect) ...[
                    Text('连接',
                        style: TextStyle(
                            color: accent, fontWeight: FontWeight.w700)),
                    Icon(Icons.chevron_right, color: accent, size: 16)
                  ] else
                    const Text('不可协助', style: TextStyle(fontSize: 11)),
                ])),
            Divider(height: 1, color: tokens.outline),
            Container(
                color: tokens.canvas,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                child: Row(children: [
                  Icon(Icons.show_chart, size: 15, color: tokens.textSecondary),
                  const SizedBox(width: 5),
                  Expanded(
                      child: Text('延迟 ${mobileRouteLatency(peer.route)}',
                          style: TextStyle(
                              fontSize: 11, color: tokens.textSecondary))),
                  MobileRouteBadge(peer.route, detailed: true),
                ])),
          ])),
    );
  }

  Widget _buildHeader(bool isDark) {
    final primaryColor = Theme.of(context).primaryColor;
    return Row(
      children: [
        Container(
          width: context.iconXLarge,
          height: context.iconXLarge,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [primaryColor, primaryColor.withValues(alpha: 0.75)],
            ),
            borderRadius: BorderRadius.circular(context.cardRadius),
          ),
          child: Icon(
            Icons.support_agent,
            color: Colors.white,
            size: context.iconLarge,
          ),
        ),
        SizedBox(width: context.spacingMedium),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '远程协助',
                style: TextStyle(
                  fontSize: context.fontXLarge,
                  fontWeight: FontWeight.bold,
                  color: isDark
                      ? AppTheme.darkTextPrimary
                      : AppTheme.lightTextPrimary,
                ),
              ),
              Text(
                '基于 VNT 虚拟 IP 管理远程协助连接与受控服务状态',
                style: TextStyle(
                  fontSize: context.fontBody,
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: _showAccessPasswordDialog,
          child: Text(
            _hasAccessPassword ? '修改远程密码' : '设置远程密码',
          ),
        ),
        IconButton(
          onPressed: _manager.refreshing ? null : () => _manager.refresh(),
          tooltip: '刷新状态',
          icon: Icon(
            Icons.refresh,
            color:
                isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildConnectHintBanner(bool isDark) {
    final primaryColor = Theme.of(context).primaryColor;
    final backgroundColor = primaryColor.withValues(
      alpha: isDark ? 0.18 : 0.12,
    );
    return Container(
      padding: EdgeInsets.all(context.cardPadding),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(context.cardRadius),
        border: Border.all(
          color: primaryColor.withValues(alpha: isDark ? 0.45 : 0.28),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.tips_and_updates_outlined,
            color: primaryColor,
            size: context.iconMedium,
          ),
          SizedBox(width: context.spacingSmall),
          Expanded(
            child: Text(
              remoteAssistConnectHintText,
              style: TextStyle(
                fontSize: context.fontBody,
                fontWeight: FontWeight.w700,
                color: isDark
                    ? AppTheme.darkTextPrimary
                    : AppTheme.lightTextPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAndroidControlledCard(
    bool isDark,
    RemoteAssistHealthStatus health,
  ) {
    final primaryColor = Theme.of(context).primaryColor;
    return Container(
      padding: EdgeInsets.all(context.cardPadding),
      decoration: BoxDecoration(
        color:
            isDark ? AppTheme.darkCardBackground : AppTheme.lightCardBackground,
        borderRadius: BorderRadius.circular(context.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '让别人控制我',
            style: TextStyle(
              fontSize: context.fontLarge,
              fontWeight: FontWeight.w700,
              color:
                  isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
            ),
          ),
          SizedBox(height: context.spacingSmall),
          Text(
            health.supportsControlledRole
                ? '启动受控服务后，Windows 端可通过你的 VNT 虚拟 IP 发起协助。建议先完成下方全部权限。'
                : '当前版本先收口 Android 控制端链路，Android 作为受控端的真实 RustDesk host 会话尚未接入，因此这里仅保留状态预检，不再对外宣称可被控制。',
            style: TextStyle(
              fontSize: context.fontSmall,
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
            ),
          ),
          SizedBox(height: context.spacingMedium),
          _buildStatusLine(
            isDark,
            '本机虚拟 IP',
            health.localVirtualIps.isEmpty
                ? '--'
                : health.localVirtualIps.join(', '),
          ),
          _buildStatusLine(
            isDark,
            '虚拟网段',
            health.networkCidrs.isEmpty ? '--' : health.networkCidrs.join(', '),
          ),
          _buildStatusLine(
            isDark,
            '受控能力',
            health.supportsControlledRole
                ? (health.controlledReady ? '已就绪' : '未就绪')
                : '当前版本未开放',
          ),
          _buildStatusLine(
            isDark,
            '运行时版本',
            health.runtimeVersion.isEmpty ? '--' : health.runtimeVersion,
          ),
          SizedBox(height: context.spacingMedium),
          Wrap(
            spacing: context.spacingSmall,
            runSpacing: context.spacingSmall,
            children: [
              _buildChip(
                isDark,
                label: health.vntConnected ? 'VNT 已连接' : 'VNT 未连接',
                isActive: health.vntConnected,
              ),
              _buildChip(
                isDark,
                label: health.supportsControlledRole
                    ? (health.screenCapturePermissionGranted
                        ? '录屏已授权'
                        : '录屏未授权')
                    : '受控端暂未开放',
                isActive: health.supportsControlledRole
                    ? health.screenCapturePermissionGranted
                    : false,
              ),
              _buildChip(
                isDark,
                label: health.supportsControlledRole
                    ? (health.accessibilityPermissionGranted
                        ? '无障碍已连接'
                        : (health.accessibilitySettingEnabled
                            ? '无障碍已授权'
                            : '无障碍未开启'))
                    : '仅控制端已接入',
                isActive: health.supportsControlledRole
                    ? health.accessibilitySettingEnabled
                    : health.controllerReady,
              ),
            ],
          ),
          SizedBox(height: context.spacingMedium),
          if (!health.supportsControlledRole)
            _buildWarningBox(
              isDark,
              '这轮修复已停止把 Android 端误判为“可被控制”。在真正 host 链路接入前，Windows 或其他设备不会再被误导去连接当前 Android 端。',
            )
          else
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: health.controlledServiceRunning ||
                            health.canStartControlledService
                        ? _toggleControlledService
                        : null,
                    icon: Icon(
                      health.controlledServiceRunning
                          ? Icons.stop_circle_outlined
                          : Icons.play_circle_outline,
                    ),
                    label: Text(
                      health.controlledServiceRunning ? '停止受控服务' : '启动受控服务',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
                SizedBox(width: context.spacingSmall),
                OutlinedButton(
                  onPressed: _showAccessPasswordDialog,
                  child: Text(
                    remoteAccessPasswordActionLabel(_hasAccessPassword),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildAndroidPermissionCard(
    bool isDark,
    RemoteAssistHealthStatus health,
  ) {
    return Container(
      padding: EdgeInsets.all(context.cardPadding),
      decoration: BoxDecoration(
        color:
            isDark ? AppTheme.darkCardBackground : AppTheme.lightCardBackground,
        borderRadius: BorderRadius.circular(context.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '权限与系统',
            style: TextStyle(
              fontSize: context.fontLarge,
              fontWeight: FontWeight.w700,
              color:
                  isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
            ),
          ),
          SizedBox(height: context.spacingMedium),
          _buildPermissionTile(
            isDark,
            title: '通知权限',
            granted: health.notificationPermissionGranted,
            actionLabel: '打开',
            onTap: () => _manager.requestPermission(
              RemoteAssistConstants.androidPermissionNotification,
            ),
          ),
          _buildPermissionTile(
            isDark,
            title: '屏幕录制',
            granted: health.screenCapturePermissionGranted,
            actionLabel: '授权',
            onTap: () => _manager.requestPermission(
              RemoteAssistConstants.androidPermissionScreenCapture,
            ),
          ),
          _buildPermissionTile(
            isDark,
            title: '无障碍控制',
            granted: health.accessibilitySettingEnabled,
            actionLabel: health.accessibilitySettingEnabled ? '已授权' : '设置',
            onTap: health.accessibilitySettingEnabled
                ? null
                : () => _manager.openSystemSettings(
                      RemoteAssistConstants.androidSettingsAccessibility,
                    ),
          ),
          _buildPermissionTile(
            isDark,
            title: '悬浮窗',
            granted: health.overlayPermissionGranted,
            actionLabel: '设置',
            onTap: () => _manager.openSystemSettings(
              RemoteAssistConstants.androidSettingsOverlay,
            ),
          ),
          _buildPermissionTile(
            isDark,
            title: '电池优化白名单',
            granted: health.batteryOptimizationIgnored,
            actionLabel: '设置',
            onTap: () => _manager.openSystemSettings(
              RemoteAssistConstants.androidSettingsBatteryOptimization,
            ),
          ),
          if (health.issues.isNotEmpty) ...[
            SizedBox(height: context.spacingMedium),
            _buildWarningBox(isDark, health.issues.join('\n')),
          ],
        ],
      ),
    );
  }

  Widget _buildMacosControlledCard(
    bool isDark,
    RemoteAssistHealthStatus health,
  ) {
    final primaryColor = Theme.of(context).primaryColor;
    return Container(
      padding: EdgeInsets.all(context.cardPadding),
      decoration: BoxDecoration(
        color:
            isDark ? AppTheme.darkCardBackground : AppTheme.lightCardBackground,
        borderRadius: BorderRadius.circular(context.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '本机受控服务',
            style: TextStyle(
              fontSize: context.fontLarge,
              fontWeight: FontWeight.w700,
              color:
                  isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
            ),
          ),
          SizedBox(height: context.spacingSmall),
          Text(
            '启动内置 VNTC RustDesk 后，其他设备可通过你的 VNT 虚拟 IP 和 49999 端口发起远程协助。',
            style: TextStyle(
              fontSize: context.fontSmall,
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
            ),
          ),
          SizedBox(height: context.spacingMedium),
          _buildStatusLine(
            isDark,
            '组件状态',
            health.installationModeDescription,
          ),
          _buildStatusLine(
            isDark,
            '运行时版本',
            health.runtimeVersion.isEmpty ? '--' : health.runtimeVersion,
          ),
          _buildStatusLine(
            isDark,
            '本机虚拟 IP',
            health.localVirtualIps.isEmpty
                ? '--'
                : health.localVirtualIps.join(', '),
          ),
          _buildStatusLine(
            isDark,
            '受控监听',
            health.portListening ? '49999 已监听' : '49999 未监听',
          ),
          SizedBox(height: context.spacingMedium),
          Wrap(
            spacing: context.spacingSmall,
            runSpacing: context.spacingSmall,
            children: [
              _buildChip(
                isDark,
                label: health.vntConnected ? 'VNT 已连接' : 'VNT 未连接',
                isActive: health.vntConnected,
              ),
              _buildChip(
                isDark,
                label: health.runtimeAvailable ? '远控组件已找到' : '远控组件缺失',
                isActive: health.runtimeAvailable,
              ),
              _buildChip(
                isDark,
                label: health.controlledServiceRunning ? '受控服务运行中' : '受控服务未启动',
                isActive: health.controlledServiceRunning,
              ),
            ],
          ),
          SizedBox(height: context.spacingMedium),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: health.runtimeAvailable &&
                          (health.controlledServiceRunning ||
                              health.canStartControlledService)
                      ? _toggleControlledService
                      : null,
                  icon: Icon(
                    health.controlledServiceRunning
                        ? Icons.stop_circle_outlined
                        : Icons.play_circle_outline,
                  ),
                  label: Text(
                    health.controlledServiceRunning ? '停止受控服务' : '启动受控服务',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
              SizedBox(width: context.spacingSmall),
              OutlinedButton(
                onPressed:
                    health.runtimeAvailable ? _showAccessPasswordDialog : null,
                child: Text(
                  remoteAccessPasswordActionLabel(_hasAccessPassword),
                ),
              ),
            ],
          ),
          SizedBox(height: context.spacingMedium),
          Wrap(
            spacing: context.spacingSmall,
            runSpacing: context.spacingSmall,
            children: [
              OutlinedButton(
                onPressed: () => _manager.openSystemSettings(
                  RemoteAssistConstants.macosSettingsScreenRecording,
                ),
                child: const Text('屏幕录制权限'),
              ),
              OutlinedButton(
                onPressed: () => _manager.openSystemSettings(
                  RemoteAssistConstants.macosSettingsAccessibility,
                ),
                child: const Text('辅助功能权限'),
              ),
              OutlinedButton(
                onPressed: () => _manager.openSystemSettings(
                  RemoteAssistConstants.macosSettingsMicrophone,
                ),
                child: const Text('麦克风权限'),
              ),
            ],
          ),
          if (health.issues.isNotEmpty) ...[
            SizedBox(height: context.spacingMedium),
            _buildWarningBox(isDark, health.issues.join('\n')),
          ],
        ],
      ),
    );
  }

  Widget _buildPermissionTile(
    bool isDark, {
    required String title,
    required bool granted,
    required String actionLabel,
    required VoidCallback? onTap,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: context.spacingSmall),
      child: Container(
        padding: EdgeInsets.all(context.spacingMedium),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.04)
              : Colors.black.withValues(alpha: 0.02),
          borderRadius: BorderRadius.circular(context.cardRadius),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: context.fontMedium,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? AppTheme.darkTextPrimary
                          : AppTheme.lightTextPrimary,
                    ),
                  ),
                  SizedBox(height: context.spacingXXSmall),
                  Text(
                    granted ? '已完成' : '待处理',
                    style: TextStyle(
                      fontSize: context.fontSmall,
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(onPressed: onTap, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusLine(bool isDark, String label, String value) {
    return Padding(
      padding: EdgeInsets.only(bottom: context.spacingSmall),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: TextStyle(
                fontSize: context.fontSmall,
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
          ),
          SizedBox(width: context.spacingSmall),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: context.fontSmall,
                color: isDark
                    ? AppTheme.darkTextPrimary
                    : AppTheme.lightTextPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWarningBox(bool isDark, String text) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(context.spacingMedium),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(context.cardRadius),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: context.fontSmall,
          height: 1.45,
          color: Colors.orange[isDark ? 200 : 900],
        ),
      ),
    );
  }

  Widget _buildPeerList(
    bool isDark,
    RemoteAssistHealthStatus health,
    List<RemoteAssistPeer> peers,
  ) {
    return Container(
      padding: EdgeInsets.all(context.cardPadding),
      decoration: BoxDecoration(
        color:
            isDark ? AppTheme.darkCardBackground : AppTheme.lightCardBackground,
        borderRadius: BorderRadius.circular(context.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '在线用户',
                  style: TextStyle(
                    fontSize: context.fontLarge,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? AppTheme.darkTextPrimary
                        : AppTheme.lightTextPrimary,
                  ),
                ),
              ),
              _buildChip(
                isDark,
                label: '${peers.length} 台在线',
                isActive: peers.isNotEmpty,
              ),
            ],
          ),
          SizedBox(height: context.spacingMedium),
          if (peers.isEmpty)
            Text(
              '当前没有在线的远程协助目标。请先连接 VNT，并确认对端在线且已安装 vntcrustdesk。',
              style: TextStyle(
                fontSize: context.fontBody,
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = remotePeerColumnCount(
                  width: constraints.maxWidth,
                  compactMode: widget.compactMode,
                );
                final spacing = context.spacingSmall;
                final cardWidth =
                    (constraints.maxWidth - spacing * (columns - 1)) / columns;
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: peers
                      .map(
                        (peer) => SizedBox(
                          width: cardWidth,
                          child: _buildPeerCard(isDark, health, peer),
                        ),
                      )
                      .toList(growable: false),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildPeerCard(
    bool isDark,
    RemoteAssistHealthStatus health,
    RemoteAssistPeer peer,
  ) {
    final primaryColor = Theme.of(context).primaryColor;
    final canConnect = health.canLaunch &&
        !peer.isLinux &&
        (!peer.hasRemoteAssistState || peer.remoteHostReady);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: canConnect ? () => _showPeerConnectDialog(peer) : null,
        borderRadius: BorderRadius.circular(context.cardRadius),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stacked = usesStackedRemotePeerCard(constraints.maxWidth);
            return Container(
              padding: EdgeInsets.all(
                stacked ? context.spacingSmall : context.spacingMedium,
              ),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : Colors.black.withValues(alpha: 0.02),
                borderRadius: BorderRadius.circular(context.cardRadius),
                border: Border.all(
                  color: peer.isOnline
                      ? primaryColor.withValues(alpha: 0.25)
                      : Colors.grey.withValues(alpha: 0.25),
                ),
              ),
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _buildPeerAvatar(peer, compact: true),
                            SizedBox(width: context.spacingSmall),
                            Expanded(
                              child: _buildPeerIdentity(isDark, peer),
                            ),
                          ],
                        ),
                        SizedBox(height: context.spacingSmall),
                        Row(
                          children: [
                            _buildChip(
                              isDark,
                              label: peer.isOnline ? '在线' : '离线',
                              isActive: peer.isOnline,
                            ),
                            SizedBox(width: context.spacingSmall),
                            Expanded(
                              child: Text(
                                _buildPeerActionLabel(peer, health),
                                textAlign: TextAlign.right,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: context.fontXSmall,
                                  color: isDark
                                      ? AppTheme.darkTextSecondary
                                      : AppTheme.lightTextSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        _buildPeerAvatar(peer),
                        SizedBox(width: context.spacingMedium),
                        Expanded(child: _buildPeerIdentity(isDark, peer)),
                        SizedBox(width: context.spacingSmall),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            _buildChip(
                              isDark,
                              label: peer.isOnline ? '在线' : '离线',
                              isActive: peer.isOnline,
                            ),
                            SizedBox(height: context.spacingXXSmall),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 170),
                              child: Text(
                                _buildPeerActionLabel(peer, health),
                                textAlign: TextAlign.right,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: context.fontXSmall,
                                  color: isDark
                                      ? AppTheme.darkTextSecondary
                                      : AppTheme.lightTextSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildPeerAvatar(RemoteAssistPeer peer, {bool compact = false}) {
    final primaryColor = Theme.of(context).primaryColor;
    final size = compact ? context.iconLarge : context.iconXLarge;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: peer.isOnline
            ? primaryColor.withValues(alpha: 0.12)
            : Colors.grey.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(context.cardRadius),
      ),
      child: Icon(
        Icons.computer,
        color: peer.isOnline ? primaryColor : Colors.grey,
        size: compact ? context.iconSmall : context.iconMedium,
      ),
    );
  }

  Widget _buildPeerIdentity(bool isDark, RemoteAssistPeer peer) {
    final secondaryColor =
        isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          peer.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: context.fontMedium,
            fontWeight: FontWeight.w600,
            color:
                isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
          ),
        ),
        SizedBox(height: context.spacingXXSmall),
        Text(
          peer.virtualIp,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: context.fontSmall, color: secondaryColor),
        ),
        SizedBox(height: context.spacingXXSmall),
        Text(
          peer.networkName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: context.fontXSmall, color: secondaryColor),
        ),
        if (peer.hasPresence) ...[
          SizedBox(height: context.spacingXXSmall),
          Text(
            _buildPeerCapabilitySummary(peer),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                TextStyle(fontSize: context.fontXSmall, color: secondaryColor),
          ),
        ],
      ],
    );
  }

  String _buildPeerCapabilitySummary(RemoteAssistPeer peer) {
    final roles = <String>[];
    if (peer.canControlOthers) {
      roles.add('可发起控制');
    }
    if (peer.canBeControlled) {
      roles.add('可被控');
    }
    if (roles.isEmpty) {
      roles.add('能力未知');
    }
    return '${_platformLabel(peer.platform)} · ${roles.join(' / ')}';
  }

  String _buildPeerActionLabel(
    RemoteAssistPeer peer,
    RemoteAssistHealthStatus health,
  ) {
    if (peer.isLinux) {
      return 'Linux · 不支持远程协助';
    }
    if (!health.canLaunch) {
      return '${_platformLabel(peer.platform)} · 当前不可连接';
    }
    if (peer.hasRemoteAssistState && !peer.remoteHostReady) {
      return '${_platformLabel(peer.platform)} · 对方受控服务未就绪';
    }
    if (peer.remoteHostReady && !peer.remoteInputReady) {
      return '${_platformLabel(peer.platform)} · 可观看，控制未就绪';
    }
    return '${_platformLabel(peer.platform)} · 点击连接';
  }

  String _platformLabel(RemoteAssistPlatform platform) {
    switch (platform) {
      case RemoteAssistPlatform.windows:
        return 'Windows';
      case RemoteAssistPlatform.android:
        return 'Android';
      case RemoteAssistPlatform.macos:
        return 'macOS';
      case RemoteAssistPlatform.linux:
        return 'Linux';
      case RemoteAssistPlatform.unsupported:
        return '未知平台';
    }
  }

  Widget _buildChip(
    bool isDark, {
    required String label,
    required bool isActive,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: context.spacingSmall,
        vertical: context.spacingXXSmall,
      ),
      decoration: BoxDecoration(
        color: isActive
            ? Colors.green.withValues(alpha: 0.15)
            : Colors.grey.withValues(alpha: isDark ? 0.20 : 0.14),
        borderRadius: BorderRadius.circular(context.cardRadius),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: context.fontXSmall,
          fontWeight: FontWeight.w600,
          color: isActive
              ? Colors.green[800]
              : (isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary),
        ),
      ),
    );
  }
}
