import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';
import 'package:vnt_app/theme/app_theme.dart';
import 'package:vnt_app/theme/app_theme_tokens.dart';
import 'package:vnt_app/theme/theme_provider.dart';
import 'package:vnt_app/app_version.dart';
import 'package:vnt_app/app_experience_mode.dart';
import 'package:vnt_app/network_config.dart';
import 'package:vnt_app/network_config_input_page.dart';
import 'package:vnt_app/data_persistence.dart';
import 'package:vnt_app/pages/dashboard_page.dart';
import 'package:vnt_app/pages/link_status_page.dart';
import 'package:vnt_app/pages/config_list_page.dart';
import 'package:vnt_app/pages/settings_page.dart';
import 'package:vnt_app/pages/about_page.dart';
import 'package:vnt_app/pages/remote_assist_page.dart';
import 'package:vnt_app/pages/chat_page.dart';
import 'package:vnt_app/pages/compact_chat_page.dart';
import 'package:vnt_app/pages/mobile_config_import.dart';
import 'package:vnt_app/widgets/mobile_a_surface.dart';
import 'package:vnt_app/widgets/mobile_a_options.dart';
import 'package:vnt_app/remote_assist/remote_assist_constants.dart';
import 'package:vnt_app/screenshot/system_screenshot_service.dart';
import 'package:vnt_app/vnt/vnt_manager.dart';
import 'package:vnt_app/utils/toast_utils.dart';
import 'package:vnt_app/utils/responsive_utils.dart';
import 'package:vnt_app/utils/dashboard_window_sizing.dart';
import 'package:vnt_app/utils/desktop_window_constraints.dart';
import 'dart:isolate';
import 'package:vnt_app/src/rust/api/vnt_api.dart';
import 'package:vnt_app/widgets/custom_title_bar.dart';
import 'package:vnt_app/widgets/dashboard_config_panel.dart';
import 'package:vnt_app/system_tray_manager.dart';
import 'package:vnt_app/services/startup_connections.dart';

/// 主导航框架 - 响应式布局，支持侧边栏和底部导航
class MainNavigationShell extends StatefulWidget {
  final VoidCallback? onThemeChanged;

  const MainNavigationShell({
    super.key,
    this.onThemeChanged,
  });

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  int _selectedIndex = 0;
  NetworkConfig? _selectedConfig;
  VoidCallback? _refreshConfigList;
  VoidCallback? _refreshSettings;
  Future<void> Function()? _importSingleConfig;
  Future<void> Function(NetworkConfig)? _exportSingleConfig;
  int _configRevision = 0;
  final AppExperiencePreferences _experiencePreferences =
      AppExperiencePreferences();
  AppExperienceMode _experienceMode = AppExperienceMode.regular;
  StreamSubscription<ScreenshotCaptureResult>? _screenshotCaptureSubscription;

  bool get _mobile => Platform.isAndroid || Platform.isIOS;

  bool get _showChatPage => true;
  bool get _showRemoteAssistPage =>
      !Platform.isAndroid || RemoteAssistConstants.androidRemoteAssistEnabled;
  bool get _includeRemoteAssistPage =>
      _showRemoteAssistPage || !_experienceMode.isProfessional;
  bool get _showAboutPage => AppVersion.showAboutPage;

  List<_NavItem> get _navItems => [
        const _NavItem(
            icon: Icons.dashboard_outlined,
            activeIcon: Icons.dashboard,
            label: '仪表盘',
            mobileLabel: '总览'),
        const _NavItem(
            icon: Icons.link_outlined,
            activeIcon: Icons.link,
            label: '链接状态',
            mobileLabel: '链接'),
        if (_showChatPage)
          const _NavItem(
              icon: Icons.forum_outlined,
              activeIcon: Icons.forum,
              label: '聊天室',
              mobileLabel: '聊天'),
        if (_showRemoteAssistPage)
          const _NavItem(
              icon: Icons.support_agent_outlined,
              activeIcon: Icons.support_agent,
              label: '远程协助',
              mobileLabel: '协助'),
        const _NavItem(
            icon: Icons.folder_outlined, activeIcon: Icons.folder, label: '配置'),
        const _NavItem(
            icon: Icons.settings_outlined,
            activeIcon: Icons.settings,
            label: '设置'),
        if (_showAboutPage)
          const _NavItem(
              icon: Icons.info_outline, activeIcon: Icons.info, label: '关于'),
      ];

  int get _configIndex {
    var index = 2;
    if (_showChatPage) {
      index += 1;
    }
    if (_includeRemoteAssistPage) {
      index += 1;
    }
    return index;
  }

  int get _settingsIndex => _configIndex + 1;

  int get _chatIndex => _mobile ? 1 : 2;

  int get _remoteAssistIndex => _chatIndex + (_showChatPage ? 1 : 0);

  @override
  void initState() {
    super.initState();
    _initializeScreenshotShortcut();
    _loadExperienceMode();
    _autoConnect();
  }

  Future<void> _initializeScreenshotShortcut() async {
    final screenshotService = SystemScreenshotService.instance;
    _screenshotCaptureSubscription =
        screenshotService.shortcutCaptures.listen((result) {
      if (!mounted) {
        return;
      }
      if (result.isCanceled) {
        return;
      } else if (result.isSuccess) {
        showTopToast(
          context,
          '截图已保存到 ${result.filePath}',
          isSuccess: true,
        );
      } else {
        showTopToast(context, '截图失败: ${result.error}', isSuccess: false);
      }
    });
    try {
      await screenshotService.initialize();
    } catch (error) {
      debugPrint('初始化截图快捷键失败: $error');
    }
  }

  @override
  void dispose() {
    unawaited(_screenshotCaptureSubscription?.cancel());
    super.dispose();
  }

  Future<void> _loadExperienceMode() async {
    final mode = await _experiencePreferences.loadMode();
    if (!mounted) {
      return;
    }
    setState(() {
      _experienceMode = mode;
      if (!mode.isProfessional) {
        _selectedIndex = 0;
      }
    });
    await _applyExperienceWindowProfile(
      mode,
      resizeRegular: !mode.isProfessional,
    );
  }

  Future<void> _changeProfessionalMode(bool enableProfessionalMode) async {
    if (enableProfessionalMode &&
        !_experienceMode.isProfessional &&
        !Platform.isAndroid &&
        !Platform.isIOS) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('切换到专业模式'),
          content: const Text(
            '除非你知道自己在做什么，否则最纯粹的虚拟组网体验更适合你',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('保持极简模式'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('进入专业模式'),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        return;
      }
    }

    final mode = enableProfessionalMode
        ? AppExperienceMode.professional
        : AppExperienceMode.regular;
    await _experiencePreferences.saveMode(mode);
    if (!mounted) {
      return;
    }
    setState(() {
      _experienceMode = mode;
      _selectedIndex = 0;
    });
    await _applyExperienceWindowProfile(
      mode,
      resizeRegular: !mode.isProfessional,
    );
  }

  Future<void> _applyExperienceWindowProfile(
    AppExperienceMode mode, {
    bool resizeRegular = false,
  }) async {
    if (!Platform.isWindows) {
      return;
    }

    try {
      if (mode.isProfessional) {
        await DesktopWindowConstraints.setMinimumSize(
          DashboardWindowSizing.professionalMinimumSize,
        );
        final currentSize = await windowManager.getSize();
        if (currentSize.width <
                DashboardWindowSizing.professionalMinimumSize.width ||
            currentSize.height <
                DashboardWindowSizing.professionalMinimumSize.height) {
          final display = await _getCurrentWindowDisplay();
          await _setWindowSizeOnDisplay(
            DashboardWindowSizing.professionalPreferredSize,
            display,
          );
        }
        return;
      }

      await DesktopWindowConstraints.setMinimumSize(
        DashboardWindowSizing.regularMinimumSize,
      );
      if (resizeRegular) {
        final configs = await DataPersistence().loadData();
        if (configs.isNotEmpty) {
          await _resizeRegularDashboardWindow();
        }
      }
    } catch (error) {
      debugPrint('应用仪表盘窗口尺寸失败: $error');
    }
  }

  Future<void> _resizeRegularDashboardWindow() async {
    if (!Platform.isWindows) {
      return;
    }

    try {
      final display = await _getCurrentWindowDisplay();
      final targetSize = DashboardWindowSizing.regularSizeForDisplay(
        display.size,
        scaleFactor: display.scaleFactor,
      );
      await DesktopWindowConstraints.setMinimumSize(
        DashboardWindowSizing.regularMinimumSize,
      );
      await _setWindowSizeOnDisplay(targetSize, display);
    } catch (error) {
      debugPrint('调整常规仪表盘窗口尺寸失败: $error');
    }
  }

  Future<Display> _getCurrentWindowDisplay() async {
    final primaryDisplay = await screenRetriever.getPrimaryDisplay();
    final displays = await screenRetriever.getAllDisplays();
    final windowCenter = (await windowManager.getBounds()).center;

    return displays.firstWhere(
      (display) {
        final position = display.visiblePosition ?? Offset.zero;
        final size = display.visibleSize ?? display.size;
        return Rect.fromLTWH(
          position.dx,
          position.dy,
          size.width,
          size.height,
        ).contains(windowCenter);
      },
      orElse: () => primaryDisplay,
    );
  }

  Future<void> _setWindowSizeOnDisplay(Size size, Display display) async {
    final visiblePosition = display.visiblePosition ?? Offset.zero;
    final visibleSize = display.visibleSize ?? display.size;
    final position = Offset(
      visiblePosition.dx + (visibleSize.width - size.width) / 2,
      visiblePosition.dy + (visibleSize.height - size.height) / 2,
    );

    await windowManager.setBounds(
      null,
      position: position,
      size: size,
      animate: true,
    );
    final dataPersistence = DataPersistence();
    await dataPersistence.saveWindowSize(size);
    await dataPersistence.saveWindowPosition(position);
  }

  /// 自动连接逻辑
  Future<void> _autoConnect() async {
    final dataPersistence = DataPersistence();

    if (vntManager.systemServiceModeActive) {
      return;
    }

    // 检查是否从磁贴启动（仅 Android）
    bool isTileStart = false;
    if (Platform.isAndroid) {
      try {
        isTileStart = await VntAppCall.isTileStart();
      } catch (e) {
        debugPrint('检查磁贴启动状态失败: $e');
      }
    }

    // 如果不是从磁贴启动，检查自动连接设置
    if (!isTileStart) {
      final autoConnect = await dataPersistence.loadAutoConnect() ?? false;
      if (!autoConnect) return;
    }

    // 确定要连接的配置key
    String? targetKey;

    // 如果是从磁贴启动，先检查是否有磁贴配置key（长按磁贴选择的配置）
    if (isTileStart && Platform.isAndroid) {
      try {
        targetKey = await VntAppCall.getTileConfigKey();
        if (targetKey != null && targetKey.isNotEmpty) {
          debugPrint('从磁贴获取到选择的配置key: $targetKey');
        }
      } catch (e) {
        debugPrint('获取磁贴配置key失败: $e');
      }
    }

    // 如果没有磁贴配置key，使用默认配置
    final connectAll =
        !isTileStart && await dataPersistence.loadAutoConnectAll();
    if ((targetKey == null || targetKey.isEmpty) && !connectAll) {
      targetKey = await dataPersistence.loadDefaultKey();
      debugPrint('使用默认配置key: $targetKey');
    }

    if ((targetKey == null || targetKey.isEmpty) && !connectAll) {
      // 如果是从磁贴启动但没有配置，提示用户
      if (isTileStart && mounted) {
        showTopToast(context, '请先在配置页面设置默认配置', isSuccess: false);
      }
      return;
    }

    final configs = await dataPersistence.loadData();
    final targets = selectStartupConnections(configs,
        defaultKey: targetKey, all: connectAll);
    if (targets.isEmpty) {
      if (isTileStart && mounted) {
        showTopToast(context, '配置不存在，请重新设置', isSuccess: false);
      }
      return;
    }

    // 直接连接选中的配置
    if (mounted) {
      await Future.wait(targets.map((config) =>
          _connectToConfigDirectly(config, showProgressDialog: false)));
    }
  }

  Future<void> _editDefaultConfigFromDashboard() async {
    final dataPersistence = DataPersistence();
    final defaultKey = await dataPersistence.loadDefaultKey();
    final configs = await dataPersistence.loadData();
    final config =
        configs.where((item) => item.itemKey == defaultKey).firstOrNull;
    if (!mounted) {
      return;
    }
    if (config == null) {
      setState(() => _selectedIndex = _configIndex);
      showTopToast(context, '默认配置不存在，请在配置页面重新选择', isSuccess: false);
      return;
    }
    await _editConfigFromDashboard(config);
  }

  Future<NetworkConfig?> _openConfigEditor(NetworkConfig? config) async {
    if (_mobile) {
      return showMobileASheet<NetworkConfig>(
        context,
        maxWidth: 520,
        builder: (_) => NetworkConfigInputPage(config: config, mobileA: true),
      );
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return showDialog<NetworkConfig>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.all(context.spacingMedium),
        child: Container(
          constraints: BoxConstraints(
            maxWidth: context.w(600),
            maxHeight: context.w(800),
          ),
          decoration: BoxDecoration(
            color: isDark
                ? AppTheme.darkCardBackground
                : AppTheme.lightCardBackground,
            borderRadius: BorderRadius.circular(context.dialogRadius),
          ),
          clipBehavior: Clip.antiAlias,
          child: NetworkConfigInputPage(config: config),
        ),
      ),
    );
  }

  Future<void> _createConfigFromDashboard() async {
    final result = await _openConfigEditor(null);
    if (result == null || !mounted) {
      return;
    }

    final dataPersistence = DataPersistence();
    final configs = await dataPersistence.loadData();
    final wasEmpty = configs.isEmpty;
    configs.add(result);
    await dataPersistence.saveData(configs);
    if (!mounted) {
      return;
    }
    _notifyConfigDataChanged();
    if (wasEmpty && !_experienceMode.isProfessional) {
      await _resizeRegularDashboardWindow();
    }
    VntAppCall.updateWidgetAndTile(false);
    await SystemTrayManager().updateMenu();
    if (mounted) {
      showTopToast(context, '配置“${result.configName}”已添加', isSuccess: true);
    }
  }

  Future<void> _importConfigFromDashboard() async {
    if (_mobile) {
      if (await importMobileConfig(context) && mounted) {
        _notifyConfigDataChanged();
      }
      return;
    }
    final importConfig = _importSingleConfig;
    if (importConfig == null) {
      showTopToast(context, '配置导入功能正在初始化，请稍后重试', isSuccess: false);
      return;
    }
    await importConfig();
  }

  Future<NetworkConfig?> _editConfigFromDashboard(
    NetworkConfig config,
  ) async {
    if (vntManager.hasConnectionItem(config.itemKey)) {
      showTopToast(context, '连接中的配置不能修改，请先断开连接', isSuccess: false);
      return null;
    }

    final dataPersistence = DataPersistence();
    final configs = await dataPersistence.loadData();
    final configIndex = configs.indexWhere(
      (item) => item.itemKey == config.itemKey,
    );
    if (!mounted) {
      return null;
    }
    if (configIndex < 0) {
      showTopToast(context, '配置不存在，请刷新后重试', isSuccess: false);
      return null;
    }

    final result = await _openConfigEditor(config);
    if (result == null || !mounted) {
      return null;
    }

    configs[configIndex] = result;
    await dataPersistence.saveData(configs);
    if (!mounted) {
      return null;
    }
    _notifyConfigDataChanged();
    VntAppCall.updateWidgetAndTile(false);
    await SystemTrayManager().updateMenu();
    if (!mounted) {
      return null;
    }
    showTopToast(context, '配置“${result.configName}”已更新', isSuccess: true);
    return result;
  }

  void _notifyConfigDataChanged() {
    if (mounted) {
      setState(() => _configRevision += 1);
    }
    _refreshConfigList?.call();
    _refreshSettings?.call();
  }

  /// 直接连接到指定配置（不跳转页面）
  Future<DashboardConfigActionResult> _connectToConfigDirectly(
    NetworkConfig config, {
    bool showProgressDialog = true,
    bool showImmediateResult = true,
  }) async {
    if (vntManager.hasConnectionItem(config.itemKey)) {
      if (mounted && showImmediateResult) {
        showTopToast(context, '[${config.configName}] 已连接', isSuccess: true);
      }
      return DashboardConfigActionResult.success(
        '[${config.configName}] 已连接',
      );
    }

    if (vntManager.isConnectingItem(config.itemKey)) {
      final message = '[${config.configName}] 正在连接中';
      if (mounted && showImmediateResult) {
        showTopToast(context, message, isSuccess: false);
      }
      return DashboardConfigActionResult.failure(message);
    }

    final activeConfig = vntManager.getOne()?.networkConfig;
    if (!vntManager.supportMultiple() &&
        activeConfig != null &&
        activeConfig.itemKey != config.itemKey) {
      final message = '当前连接模式一次只能连接一个配置，请先断开“${activeConfig.configName}”';
      if (mounted && showImmediateResult) {
        showTopToast(context, message, isSuccess: false);
      }
      return DashboardConfigActionResult.failure(message);
    }

    if (vntManager.systemServiceModeActive) {
      try {
        await vntManager.connectWithSystemService(config);
        final message = '[${config.configName}] 已交由系统服务连接';
        if (mounted && showImmediateResult) {
          showTopToast(context, message, isSuccess: true);
        }
        return DashboardConfigActionResult.success(message);
      } catch (error) {
        final message = '[${config.configName}] 系统服务连接失败：$error';
        if (mounted && showImmediateResult) {
          showTopToast(context, message, isSuccess: false);
        }
        return DashboardConfigActionResult.failure(message);
      }
    }

    // 通过平台连接工厂启动组网
    // 显示连接中对话框
    BuildContext? dialogContext;
    bool dialogOpen = false;

    void closeDialog() {
      if (!dialogOpen) return;
      dialogOpen = false;
      if (dialogContext != null && Navigator.of(dialogContext!).canPop()) {
        Navigator.of(dialogContext!).pop();
      } else {
        // dialog 还未 build 完，延迟一帧再关
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (dialogContext != null && Navigator.of(dialogContext!).canPop()) {
            Navigator.of(dialogContext!).pop();
          }
        });
      }
    }

    if (mounted && showProgressDialog) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final primaryColor = Theme.of(context).primaryColor;
      dialogOpen = true;
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (BuildContext ctx) {
          dialogContext = ctx;
          return Dialog(
            backgroundColor: isDark
                ? AppTheme.darkCardBackground
                : AppTheme.lightCardBackground,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: primaryColor),
                  const SizedBox(height: 20),
                  Text(
                    '正在连接 ${config.configName} ...',
                    style: TextStyle(
                      color: isDark
                          ? AppTheme.darkTextPrimary
                          : AppTheme.lightTextPrimary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton(
                    onPressed: () {
                      vntManager.remove(config.itemKey);
                      closeDialog();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.errorColor,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('取消'),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    final receivePort = ReceivePort();
    bool onece = true;

    receivePort.listen((msg) async {
      if (!mounted) return;

      if (msg is String) {
        if (msg == 'success') {
          if (onece) {
            onece = false;
            closeDialog(); // 关闭连接中对话框
            setState(() {
              _selectedConfig = config;
            });
            if (showImmediateResult) {
              showTopToast(context, '[${config.configName}] 连接成功',
                  isSuccess: true);
            }
            // 连接成功，更新磁贴和小组件状态
            if (Platform.isAndroid) {
              VntAppCall.updateWidgetAndTile(true);
            }
            // 更新系统托盘
            await SystemTrayManager().updateMenu();
            await SystemTrayManager().updateTooltip();
          } else {
            // 重连成功（onece 已经是 false，说明之前已经连接过）
            showTopToast(context, '[${config.configName}] 已重新连接到服务器',
                isSuccess: true);
          }
        } else if (msg == 'stop') {
          vntManager.remove(config.itemKey);
          if (onece) {
            onece = false;
            closeDialog(); // 关闭连接中对话框
          }
          // 统一显示"服务已停止"提示
          showTopToast(context, '[${config.configName}] 服务已停止',
              isSuccess: false);
          // 服务停止，更新磁贴和小组件状态
          if (Platform.isAndroid) {
            VntAppCall.updateWidgetAndTile(vntManager.hasConnection());
          }
          // 更新系统托盘
          await SystemTrayManager().updateMenu();
          await SystemTrayManager().updateTooltip();
        }
      } else if (msg is RustErrorInfo) {
        // Disconnect 和 Warn 类型不销毁连接，Rust 层会自动重连
        if (msg.code == RustErrorType.disconnect ||
            msg.code == RustErrorType.warn) {
          if (onece) {
            onece = false;
            closeDialog(); // 关闭连接中对话框
          }
          _handleConnectionError(msg, config.configName);
          return;
        }

        // 其他致命错误才销毁连接
        if (onece) {
          onece = false;
          closeDialog(); // 关闭连接中对话框
          vntManager.remove(config.itemKey);
        }
        _handleConnectionError(msg, config.configName);
        // 连接错误，更新磁贴和小组件状态
        if (Platform.isAndroid) {
          VntAppCall.updateWidgetAndTile(vntManager.hasConnection());
        }
        // 更新系统托盘
        await SystemTrayManager().updateMenu();
        await SystemTrayManager().updateTooltip();
      } else if (msg is RustConnectInfo) {
        // 移除 60 次限制，持续重连直到成功或手动停止
        // if (onece && msg.count > BigInt.from(60)) {
        //   onece = false;
        //   Navigator.of(context).pop(); // 关闭连接中对话框
        //   vntManager.remove(config.itemKey);
        //   showTopToast(context, '[${config.configName}] 连接超时 ${msg.address}', isSuccess: false);
        //   // 连接超时，更新磁贴和小组件状态
        //   if (Platform.isAndroid) {
        //     VntAppCall.updateWidgetAndTile(vntManager.hasConnection());
        //   }
        //   // 更新系统托盘
        //   await SystemTrayManager().updateMenu();
        //   await SystemTrayManager().updateTooltip();
        // }
      }
    });

    try {
      await vntManager.create(config, receivePort.sendPort);
    } catch (e) {
      debugPrint('dart catch e: $e');
      final message = '[${config.configName}] 连接失败：$e';
      if (mounted) {
        closeDialog(); // 关闭连接中对话框
        if (showImmediateResult) {
          showTopToast(context, message, isSuccess: false);
        }
      }
      return DashboardConfigActionResult.failure(message);
    }
    return DashboardConfigActionResult.success(
      '[${config.configName}] 已发起连接',
    );
  }

  /// 处理连接错误
  void _handleConnectionError(RustErrorInfo errorInfo, String configName) {
    String errorMessage;
    switch (errorInfo.code) {
      case RustErrorType.tokenError:
        errorMessage = '[$configName] Token错误';
        break;
      case RustErrorType.disconnect:
        errorMessage = '[$configName] 与服务器发生断连，正在尝试重连...';
        break;
      case RustErrorType.addressExhausted:
        errorMessage = '[$configName] 地址已用尽';
        break;
      case RustErrorType.ipAlreadyExists:
        errorMessage = '[$configName] IP已存在';
        break;
      case RustErrorType.invalidIp:
        errorMessage = '[$configName] 无效的IP';
        break;
      case RustErrorType.localIpExists:
        errorMessage = '[$configName] 本地IP已存在';
        break;
      case RustErrorType.failedToCreateDevice:
        errorMessage = Platform.isAndroid
            ? '[$configName] VPN 启动失败'
            : '[$configName] 虚拟网卡创建失败';
        break;
      case RustErrorType.warn:
        errorMessage = '[$configName] 警告';
        break;
      default:
        errorMessage = '[$configName] 未知错误';
    }

    if (errorInfo.msg != null && errorInfo.msg!.isNotEmpty) {
      errorMessage += ': ${errorInfo.msg}';
    }

    if (mounted) {
      showTopToast(context, errorMessage, isSuccess: false);
    }
  }

  Future<DashboardConfigActionResult> _disconnectDashboardConfig(
    NetworkConfig config,
  ) async {
    try {
      await vntManager.remove(config.itemKey);
      if (mounted && _selectedConfig?.itemKey == config.itemKey) {
        setState(() => _selectedConfig = null);
      }
      await SystemTrayManager().updateMenu();
      await SystemTrayManager().updateTooltip();
      return DashboardConfigActionResult.success(
        '[${config.configName}] 已断开',
      );
    } catch (error) {
      return DashboardConfigActionResult.failure(
        '[${config.configName}] 断开失败：$error',
      );
    }
  }

  Future<DashboardBatchConnectResult> _connectAllDashboardConfigs(
    List<NetworkConfig> configs,
  ) async {
    final connectedCount = configs
        .where((config) => vntManager.hasConnectionItem(config.itemKey))
        .length;
    final pending = configs
        .where((config) => !vntManager.hasConnectionItem(config.itemKey))
        .toList(growable: false);
    if (pending.isEmpty) {
      return DashboardBatchConnectResult(
        requestedCount: configs.length,
        startedCount: 0,
        alreadyConnectedCount: connectedCount,
      );
    }

    if (!vntManager.supportMultiple()) {
      final activeConfig = vntManager.getOne()?.networkConfig;
      if (activeConfig != null) {
        return DashboardBatchConnectResult(
          requestedCount: configs.length,
          startedCount: 0,
          alreadyConnectedCount: connectedCount == 0 ? 1 : connectedCount,
          platformLimited: true,
        );
      }

      final defaultKey = await DataPersistence().loadDefaultKey();
      final target =
          pending.where((config) => config.itemKey == defaultKey).firstOrNull ??
              pending.first;
      final result = await _connectToConfigDirectly(
        target,
        showProgressDialog: false,
        showImmediateResult: false,
      );
      return DashboardBatchConnectResult(
        requestedCount: configs.length,
        startedCount: result.isSuccess ? 1 : 0,
        alreadyConnectedCount: connectedCount,
        platformLimited: configs.length > 1,
        failures: result.isSuccess
            ? const {}
            : <String, String>{target.configName: result.message},
      );
    }

    final results = await Future.wait(
      pending.map(
        (config) async => MapEntry(
          config,
          await _connectToConfigDirectly(
            config,
            showProgressDialog: false,
            showImmediateResult: false,
          ),
        ),
      ),
      eagerError: false,
    );
    final failures = <String, String>{};
    var startedCount = 0;
    for (final entry in results) {
      if (entry.value.isSuccess) {
        startedCount += 1;
      } else {
        failures[entry.key.configName] = entry.value.message;
      }
    }
    if (mounted) {
      setState(() {});
    }
    return DashboardBatchConnectResult(
      requestedCount: configs.length,
      startedCount: startedCount,
      alreadyConnectedCount: connectedCount,
      failures: failures,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.of(context).size.width;
    final isWideScreen = screenWidth > 800;
    final isMediumScreen = screenWidth > 600 && screenWidth <= 800;
    final showProfessionalNavigation =
        !_mobile && _experienceMode.isProfessional;
    final useProfessionalBottomDock =
        showProfessionalNavigation && !isWideScreen && !isMediumScreen;
    final useCompactModeDock = !showProfessionalNavigation;

    // 设置状态栏颜色以适配当前主题（仅移动端）
    if (Platform.isAndroid || Platform.isIOS) {
      SystemChrome.setSystemUIOverlayStyle(
        SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        ),
      );
    }

    return Scaffold(
      extendBody: useProfessionalBottomDock,
      backgroundColor: context.themeTokens.canvas,
      body: Column(
        children: [
          // 自定义标题栏（桌面平台）
          if (Platform.isWindows || Platform.isMacOS || Platform.isLinux)
            const CustomTitleBar(),

          // 主内容区域
          Expanded(
            child: Row(
              children: [
                // 侧边导航栏（宽屏显示）
                if (showProfessionalNavigation &&
                    (isWideScreen || isMediumScreen))
                  _buildSideNavigation(isDark, isWideScreen),

                // 主内容区域
                Expanded(
                  child: _mobile ? _buildMobilePages() : _buildPageContent(),
                ),
              ],
            ),
          ),
        ],
      ),
      // 底部导航栏（窄屏显示）
      bottomNavigationBar: useCompactModeDock
          ? _buildCompactModeDock(isDark)
          : useProfessionalBottomDock
              ? _buildBottomNavigation(isDark)
              : null,
    );
  }

  Widget _buildCompactModeDock(bool isDark) {
    final mobile = Platform.isAndroid || Platform.isIOS;
    final destinations = <_CompactNavDestination>[
      const _CompactNavDestination(
        index: 0,
        icon: Icons.hub_outlined,
        activeIcon: Icons.hub_rounded,
        label: '组网',
      ),
      _CompactNavDestination(
        index: _chatIndex,
        icon: Icons.chat_bubble_outline_rounded,
        activeIcon: Icons.chat_bubble_rounded,
        label: '聊天',
      ),
      _CompactNavDestination(
        index: _remoteAssistIndex,
        icon: Icons.desktop_windows_outlined,
        activeIcon: Icons.desktop_windows_rounded,
        label: '远程',
      ),
    ];
    final primaryColor = mobile
        ? (isDark ? const Color(0xFF206E64) : const Color(0xFF087F73))
        : Theme.of(context).primaryColor;
    final tokens = context.themeTokens;
    final windowWidth = MediaQuery.sizeOf(context).width;
    final compact = windowWidth < 520;
    final inactiveColor =
        isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary;

    final dock = Container(
      key: const ValueKey('compact-mode-bottom-dock'),
      constraints: mobile ? null : const BoxConstraints(maxWidth: 420),
      margin: mobile
          ? null
          : EdgeInsets.fromLTRB(
              compact ? 12 : 20,
              0,
              compact ? 12 : 20,
              compact ? 10 : 14,
            ),
      padding: EdgeInsets.all(mobile
          ? 4
          : compact
              ? 6
              : 8),
      decoration: mobile
          ? null
          : BoxDecoration(
              color: tokens.navigation.withValues(alpha: 0.96),
              borderRadius: BorderRadius.circular(compact ? 24 : 28),
              border: Border.all(color: tokens.outline),
              boxShadow: [
                BoxShadow(
                  color: tokens.shadow,
                  blurRadius: 26,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
      child: Row(
        mainAxisSize: mobile ? MainAxisSize.max : MainAxisSize.min,
        children: destinations.map((destination) {
          final selected = _selectedIndex == destination.index;
          return Expanded(
            child: Semantics(
              button: true,
              selected: selected,
              label: destination.label,
              child: InkWell(
                key: ValueKey('compact-dock-${destination.label}'),
                onTap: () => setState(
                  () => _selectedIndex = destination.index,
                ),
                borderRadius: BorderRadius.circular(compact ? 18 : 20),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  constraints: mobile
                      ? const BoxConstraints(minHeight: 44)
                      : const BoxConstraints(minWidth: 88),
                  padding: EdgeInsets.symmetric(
                    horizontal: mobile
                        ? 4
                        : compact
                            ? 12
                            : 18,
                    vertical: mobile
                        ? 4
                        : compact
                            ? 7
                            : 9,
                  ),
                  decoration: BoxDecoration(
                    gradient: selected
                        ? LinearGradient(
                            colors: [
                              primaryColor,
                              primaryColor.withValues(alpha: 0.82),
                            ],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          )
                        : null,
                    borderRadius: BorderRadius.circular(compact ? 18 : 20),
                    boxShadow: selected
                        ? [
                            BoxShadow(
                              color: primaryColor.withValues(alpha: 0.24),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ]
                        : null,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        selected ? destination.activeIcon : destination.icon,
                        color: selected ? Colors.white : inactiveColor,
                        size: compact ? 20 : 22,
                      ),
                      SizedBox(height: compact ? 2 : 4),
                      Text(
                        destination.label,
                        style: TextStyle(
                          fontSize: mobile
                              ? 12
                              : compact
                                  ? 10
                                  : 11,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected ? Colors.white : inactiveColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(growable: false),
      ),
    );
    return mobile
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: tokens.navigation,
              border: Border(top: BorderSide(color: tokens.outline)),
            ),
            child: SafeArea(top: false, child: dock),
          )
        : SafeArea(top: false, child: Center(heightFactor: 1, child: dock));
  }

  Widget _buildSideNavigation(bool isDark, bool isExpanded) {
    final primaryColor = Theme.of(context).primaryColor;
    final screenHeight = MediaQuery.of(context).size.height;

    // 根据屏幕高度自动缩放所有尺寸，避免太小或太大出现滚动
    // 基准高度：700px，高度越小缩放比例越小，高度越大缩放比例越大
    double heightScale;
    if (screenHeight >= 900) {
      heightScale = 1.2; // 超大屏幕：放大20%
    } else if (screenHeight >= 700) {
      heightScale = 1.0; // 标准屏幕：100%
    } else if (screenHeight >= 600) {
      heightScale = 0.85; // 中等屏幕：缩小15%
    } else if (screenHeight >= 500) {
      heightScale = 0.75; // 小屏幕：缩小25%
    } else {
      heightScale = 0.65; // 超小屏幕：缩小35%
    }

    // 根据屏幕高度动态调整导航栏宽度
    final sideNavWidth = 100.0 * heightScale;

    // 所有尺寸都基于高度缩放比例
    final logoPadding = 14.0 * heightScale;
    final logoSize = 48.0 * heightScale;
    final logoRadius = 12.0 * heightScale;
    final logoIconSize = 28.0 * heightScale;
    final logoSpacing = 8.0 * heightScale;
    final logoFontSize = 14.0 * heightScale;
    final navSpacing = 20.0 * heightScale;
    final navItemPadding = 8.0 * heightScale;
    final navItemVerticalPadding = 12.0 * heightScale;
    final navIconSize = 24.0 * heightScale;
    final navFontSize = 12.0 * heightScale;
    final navItemSpacing = 4.0 * heightScale;
    final navItemBottomMargin = 8.0 * heightScale;
    final themeTogglePadding = 8.0 * heightScale;
    final themeToggleVerticalPadding = 12.0 * heightScale;
    final bottomSpacing = 14.0 * heightScale;
    final tokens = context.themeTokens;

    return Container(
      width: sideNavWidth,
      decoration: BoxDecoration(
        color: tokens.navigation,
        border: Border(right: BorderSide(color: tokens.outline)),
        boxShadow: [
          BoxShadow(
            color: tokens.shadow,
            blurRadius: 20,
            offset: const Offset(6, 0),
          ),
        ],
      ),
      child: SafeArea(
        child: Column(
          children: [
            // Logo 区域
            Container(
              padding: EdgeInsets.all(logoPadding),
              child: Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(logoRadius),
                    child: Image.asset(
                      'assets/ic_launcher.png',
                      width: logoSize,
                      height: logoSize,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                        // 如果图片加载失败，显示默认图标
                        return Container(
                          width: logoSize,
                          height: logoSize,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                primaryColor,
                                primaryColor.withValues(alpha: 0.7)
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(logoRadius),
                          ),
                          child: Icon(
                            Icons.hub,
                            color: Colors.white,
                            size: logoIconSize,
                          ),
                        );
                      },
                    ),
                  ),
                  SizedBox(height: logoSpacing),
                  Text(
                    AppVersion.productName,
                    style: TextStyle(
                      fontSize: logoFontSize,
                      fontWeight: FontWeight.bold,
                      color: isDark
                          ? AppTheme.darkTextPrimary
                          : AppTheme.lightTextPrimary,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: navSpacing),

            // 导航项
            Expanded(
              child: ListView.builder(
                padding: EdgeInsets.symmetric(horizontal: navItemPadding),
                itemCount: _navItems.length,
                itemBuilder: (context, index) {
                  final isSelected = _selectedIndex == index;
                  final item = _navItems[index];

                  return Padding(
                    padding: EdgeInsets.only(bottom: navItemBottomMargin),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => setState(() => _selectedIndex = index),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: navItemPadding,
                            vertical: navItemVerticalPadding,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? primaryColor.withValues(alpha: 0.12)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            border: isSelected
                                ? Border.all(
                                    color: primaryColor.withValues(alpha: 0.34))
                                : null,
                            boxShadow: isSelected
                                ? [
                                    BoxShadow(
                                      color: tokens.glow,
                                      blurRadius: 18,
                                      spreadRadius: -5,
                                    ),
                                  ]
                                : null,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isSelected ? item.activeIcon : item.icon,
                                color: isSelected
                                    ? primaryColor
                                    : (isDark
                                        ? AppTheme.darkTextSecondary
                                        : AppTheme.lightTextSecondary),
                                size: navIconSize,
                              ),
                              SizedBox(height: navItemSpacing),
                              Text(
                                item.label,
                                style: TextStyle(
                                  fontSize: navFontSize,
                                  fontWeight: isSelected
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                  color: isSelected
                                      ? primaryColor
                                      : (isDark
                                          ? AppTheme.darkTextPrimary
                                          : AppTheme.lightTextPrimary),
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            // 底部主题切换
            Padding(
              padding: EdgeInsets.symmetric(horizontal: themeTogglePadding),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () {
                    final themeProvider = ThemeProvider.of(context);
                    if (themeProvider != null) {
                      themeProvider.setThemeMode(
                        isDark ? ThemeMode.light : ThemeMode.dark,
                      );
                    }
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: themeTogglePadding,
                      vertical: themeToggleVerticalPadding,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.surfaceRaised,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: tokens.outline),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isDark ? Icons.light_mode : Icons.dark_mode,
                          color: isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                          size: navIconSize,
                        ),
                        SizedBox(height: navItemSpacing),
                        Text(
                          isDark ? '日间' : '暗黑',
                          style: TextStyle(
                            fontSize: navFontSize,
                            color: isDark
                                ? AppTheme.darkTextPrimary
                                : AppTheme.lightTextPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(height: bottomSpacing),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomNavigation(bool isDark) {
    final primaryColor = Theme.of(context).primaryColor;
    final tokens = context.themeTokens;
    final screenWidth = MediaQuery.of(context).size.width;
    final isCompact = screenWidth < 390;
    final dockHorizontalPadding = isCompact ? 10.0 : 14.0;
    final dockBottomPadding = isCompact ? 10.0 : 12.0;
    final dockRadius = isCompact ? 24.0 : 28.0;
    final itemRadius = isCompact ? 18.0 : 20.0;
    final itemSpacing = isCompact ? 4.0 : 6.0;
    final itemVerticalPadding = isCompact ? 7.0 : 9.0;
    final iconSize = isCompact ? 20.0 : 22.0;
    final labelSize = isCompact ? 10.0 : 11.0;
    final inactiveColor =
        isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          dockHorizontalPadding,
          0,
          dockHorizontalPadding,
          dockBottomPadding,
        ),
        child: Container(
          padding: EdgeInsets.all(isCompact ? 6.0 : 8.0),
          decoration: BoxDecoration(
            color: tokens.navigation.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(dockRadius),
            border: Border.all(color: tokens.outline),
            boxShadow: [
              BoxShadow(
                color: tokens.shadow,
                blurRadius: 26,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: List.generate(_navItems.length, (index) {
              final item = _navItems[index];
              final isSelected = _selectedIndex == index;

              return Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: itemSpacing / 2),
                  child: Semantics(
                    button: true,
                    selected: isSelected,
                    label: item.label,
                    child: InkWell(
                      onTap: () => setState(() => _selectedIndex = index),
                      borderRadius: BorderRadius.circular(itemRadius),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? 2.0 : 4.0,
                          vertical: itemVerticalPadding,
                        ),
                        decoration: BoxDecoration(
                          gradient: isSelected
                              ? LinearGradient(
                                  colors: [
                                    primaryColor,
                                    primaryColor.withValues(alpha: 0.82),
                                  ],
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                )
                              : null,
                          color: isSelected ? null : Colors.transparent,
                          borderRadius: BorderRadius.circular(itemRadius),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: primaryColor.withValues(alpha: 0.24),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ]
                              : null,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isSelected ? item.activeIcon : item.icon,
                              color: isSelected ? Colors.white : inactiveColor,
                              size: iconSize,
                            ),
                            SizedBox(height: isCompact ? 2.0 : 4.0),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                item.dockLabel,
                                maxLines: 1,
                                overflow: TextOverflow.fade,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: labelSize,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color:
                                      isSelected ? Colors.white : inactiveColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

  Widget _mobileOptions() => MobileAOptions(
        professional: _experienceMode.isProfessional,
        onModeChanged: _changeProfessionalMode,
      );

  Widget _buildMobilePages() => IndexedStack(
        key: const ValueKey('mobile-a-pages'),
        index: _selectedIndex,
        children: [
          _buildDashboard(),
          CompactChatPage(
            professional: _experienceMode.isProfessional,
            mobileActive: _selectedIndex == _chatIndex,
            mobileOptions: _mobileOptions(),
            onOpenGroups: () => setState(() => _selectedIndex = 0),
          ),
          RemoteAssistPage(
            compactMode: !_experienceMode.isProfessional,
            mobileModeChanged: _changeProfessionalMode,
            mobileActive: _selectedIndex == _remoteAssistIndex,
          ),
        ],
      );

  Widget _buildDashboard() => DashboardPage(
        configRevision: _configRevision,
        onEditDefaultConfig: _editDefaultConfigFromDashboard,
        onEditConfig: _editConfigFromDashboard,
        onCreateConfig: _createConfigFromDashboard,
        onImportConfig: _importConfigFromDashboard,
        onExportConfig: _mobile
            ? (config) => exportMobileConfig(context, config)
            : (config) async => await _exportSingleConfig?.call(config),
        isProfessionalMode: _experienceMode.isProfessional,
        onProfessionalModeChanged: _changeProfessionalMode,
        mobileOptions: _mobile ? _mobileOptions() : null,
        onConnectConfig: (config) => _connectToConfigDirectly(
          config,
          showProgressDialog: false,
          showImmediateResult: false,
        ),
        onDisconnectConfig: _disconnectDashboardConfig,
        isConfigConnected: (config) =>
            vntManager.hasConnectionItem(config.itemKey),
        onConnectAll: _connectAllDashboardConfigs,
        onConfigsChanged: _notifyConfigDataChanged,
        onNavigateToSettings: _mobile
            ? null
            : () => setState(() => _selectedIndex = _settingsIndex),
        onDisconnect: () async {
          await vntManager.removeAll();

          if (mounted) {
            setState(() => _selectedConfig = null);
          }

          // 更新系统托盘
          await SystemTrayManager().updateMenu();
          await SystemTrayManager().updateTooltip();
        },
        onConnect: _mobile
            ? null
            : () async {
                // 尝试连接默认配置
                debugPrint('Dashboard onConnect called');
                final dataPersistence = DataPersistence();
                final defaultKey = await dataPersistence.loadDefaultKey();
                debugPrint('Default key: $defaultKey');
                if (defaultKey != null && defaultKey.isNotEmpty) {
                  final configs = await dataPersistence.loadData();
                  final config =
                      configs.where((c) => c.itemKey == defaultKey).firstOrNull;
                  debugPrint('Found config: ${config?.configName}');
                  if (config != null) {
                    // 直接连接，不跳转页面
                    debugPrint(
                        'Connecting to default config: ${config.configName}');
                    _connectToConfigDirectly(config);
                    return;
                  }
                }
                // 没有默认配置，跳转到配置页面
                debugPrint(
                    'No default config found, navigating to config page');
                setState(() => _selectedIndex = _configIndex);
              },
      );

  Widget _buildPageContent() {
    final themeProvider = ThemeProvider.of(context);

    // 使用 IndexedStack 保持页面状态，避免切换时重建页面
    return IndexedStack(
      index: _selectedIndex,
      children: [
        // 0: 仪表盘
        _buildDashboard(),
        // 1: 链接状态
        LinkStatusPage(
          selectedConfig: _selectedConfig,
          onDisconnect: _selectedConfig != null
              ? () async {
                  setState(() => _selectedConfig = null);
                }
              : null,
        ),
        if (_showChatPage)
          _experienceMode.isProfessional
              ? const ChatPage()
              : const CompactChatPage(),
        if (_includeRemoteAssistPage)
          RemoteAssistPage(compactMode: !_experienceMode.isProfessional),
        // 配置
        ConfigListPage(
          onConfigSelected: (config) {
            setState(() {
              _selectedConfig = config;
              _selectedIndex = 0; // 连接成功后回到仪表盘
            });
          },
          onRefreshCallback: (callback) {
            _refreshConfigList = callback;
          },
          onImportCallback: (callback) {
            _importSingleConfig = callback;
          },
          onExportCallback: (callback) {
            _exportSingleConfig = callback;
          },
          onDataChanged: () {
            // 当配置数据改变时，刷新设置页面
            if (mounted) {
              setState(() => _configRevision += 1);
            }
            _refreshSettings?.call();
          },
        ),
        // 5: 设置
        SettingsPage(
          themeMode: themeProvider?.themeMode ?? ThemeMode.system,
          isProfessionalMode: _experienceMode.isProfessional,
          onBack: _experienceMode.isProfessional
              ? null
              : () => setState(() => _selectedIndex = 0),
          onThemeModeChanged: (mode) {
            themeProvider?.setThemeMode(mode);
          },
          onDataChanged: () {
            // 当设置页面的数据改变时，刷新配置列表
            if (mounted) {
              setState(() => _configRevision += 1);
            }
            _refreshConfigList?.call();
          },
          onRefreshCallback: (callback) {
            _refreshSettings = callback;
          },
        ),
        if (_showAboutPage) const AboutPage(),
      ],
    );
  }
}

/// 导航项数据类
class _NavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final String? mobileLabel;

  String get dockLabel => mobileLabel ?? label;

  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.mobileLabel,
  });
}

class _CompactNavDestination {
  const _CompactNavDestination({
    required this.index,
    required this.icon,
    required this.activeIcon,
    required this.label,
  });

  final int index;
  final IconData icon;
  final IconData activeIcon;
  final String label;
}
