# iOS 4.8.43 编译与联网验证

[CODEX_LONG_TASK_CONTINUE_V3]

更新日期：2026-11-29。状态：Mac 远程密码错误已修复并重新安装、联网复验通过；最终 iPhoneOS 无签名 Release 与模拟器包均编译完成，模拟器已安装运行。本轮缓存清理与产物归档完成。模拟器系统 VPN 返回 IPC failed，实际 VPN 通信验收未通过；用户当前不便连接 iPhone，真机验证待设备接入。

## 目标与授权

在已部署 Mac 客户端的同一台 Intel Mac 上，编译 iOS 4.8.43 并实际启动、连接当前办公组网，修复本轮构建和连接问题直到可验证交付。自动配置必要环境，完成后清理本次缓存。用户要求仅使用直接 SSH，不依赖 UU。管理员密码从用户提供的本机文档读取，只用于认证，不写入日志或 Git。仅本地 Git，不推送 GitHub。

## 已确认

- Windows 工作分支：`codex/deploy-ios-v4.8.43`；源应用提交 `bc015c0`，版本 `4.8.43+40843`。Mac 版已完成记录在 `Mac真机部署4.8.43.md`，交付记录提交 `443d207`。
- Mac 直接 SSH：`a001@192.168.100.123:22`。本轮曾暂时不可达，随后 SSH 检查发现 Mac 已重启，2026-11-29 01:30 时 uptime 约 2 分钟、没有 GUI 用户登录；先前 Mac 应用 PID 已随整机重启退出。
- Xcode 16.2，iPhoneOS 18.2 SDK、iPhoneSimulator 18.2 SDK 已存在。
- iOS 18.2 Simulator Runtime `22C150` 为 Available，已有 iPhone 16 Pro、iPhone 16、iPhone SE 等模拟器，初始均 Shutdown。
- `xcrun devicectl list devices` 返回 `No devices found`；`security find-identity -v -p codesigning` 返回 `0 valid identities found`。已向用户询问可用开发者签名与 iPhone 条件，等待答复；继续先完成无签名和模拟器构建。
- 使用独立 Flutter 3.44.2、Rust 1.95.0；复用 Mac 版修正后的 CocoaPods 入口。Mac 源码目录 `/Users/a001/Developer/projects/vnt-4.8.43/VntcApp1.0`。
- iOS 过程目录 `/Users/a001/Developer/builds/vnt-ios-4.8.43`；当前日志 `build-device.log`。首次无签名 Release 构建已启动，入口 `build-ios.sh`。

## 当前步骤

- [x] 直接 SSH 认证并确认 SDK、模拟器、真机和证书状态。
- [x] 完成 iPhoneOS arm64 无签名 Release 编译，修复实际构建错误。
- [x] 完成 Intel iOS 模拟器编译与实际启动，检查界面和配置。
- [x] 核对并修复 iOS 主界面、扩展、Rust 配置与状态连接链路。
- [ ] 完成 iOS 真实服务器注册及虚拟网段通信验收（模拟器系统 VPN IPC 失败，待真机）。
- [ ] 在可用签名与 iPhone 上完成安装、VPN 系统授权、数据通信及重连验证。
- [x] 清理本次中间文件，保存产物与验证记录。
- [x] 本地提交本轮独立修改；不推送 GitHub。

## 已定位并修复的原始代码问题

- Flutter 的通用 VntBox 仍为 iOS 调用与桌面相同的 `vntInit`；Rust 通用 `start_network` 的非 Android 分支直接创建 TUN。现有 iOS Network Extension 另有独立 FFI 入口，需要核对主界面是否实际接入该通道。
- Dart 通用 VPN MethodChannel 为 `top.wherewego.vnt/vpn` / `startVpn`，Swift 当前注册的是 `top.wherewego.vntApp/vpn` / `startVPN`。
- Swift VPNManager 和 PacketTunnelProvider 仍含固定 `10.26.0.2` 及默认路由/私网排除设置；应以服务器真实分配网段为准，不能以系统 VPN 状态代替组网成功。
- Xcode 项目已包含 VntTunnelExtension target，但主应用的 CODE_SIGN_ENTITLEMENTS 接线与实际包内 Extension、Rust 链接仍需通过构建检查。

## 本轮已实现与验证

- 修改前备份在 `backup/v114/`，仅保存本轮涉及的原源码。
- 新增 `IosVntConnection`，iOS 主界面经 `top.wherewego.vntApp/vpn` 调用 `startNetwork` / `getNetworkStatus`，读取扩展真实快照；其他平台保留原连接工厂。复用现有系统连接快照模型，移除了管理器必须强转本地 VntBox 的限制。
- 向扩展传递完整组网参数，包括设备身份、服务器、口令、加密、STUN 和导出路由；Rust VntConfig 增加 JSON 反序列化，iOS FFI 增加配置启动、状态快照和字符串释放入口。
- 扩展先向系统申请 utun，注册成功后依据服务器实际分配的地址、掩码和路由设置网络，清除旧的固定 10.26.0.2 与全私网排除方式；Rust 使用 dup 后的 fd 副本，系统保留原 packetFlow fd。
- 主应用在 VPN 扩展真正完成启动后返回连接成功；系统断开或启动错误会传回界面。补齐 Runner 三个构建配置的主应用 entitlements 接线。
- Windows Flutter 3.44.2：5 项新增 iOS 协议/状态测试和 11 项现有连接回归测试，共 16/16 通过。相关 Dart 文件分析 0 问题；全量分析曾发现 1 个新增多余 import，已修正并通过受影响文件复检。
- `cargo check --locked` 通过，存在原有 flutter_rust_bridge cfg 和 dead_code 警告；该结果不代表 iOS 条件模块已经通过原生构建。
- Mac 离线严格依赖解析通过，实际 `pod install` 通过（60.7s），已进入 Xcode / Rust arm64 原生编译；iPhone 16 Pro 模拟器已开始启动。
- 主机日志存在 01:27、01:29、05:47 的系统内核崩溃记录，panic 均包含 `watchdogd exited`，06:01 检查时 uptime 约 14 分钟。尚未确定系统根因，没有禁用 watchdog 或修改系统安全配置。首次构建进程已随重启消失；当前重新启动的构建使用保留的 Pub 缓存进行离线解析，避免重新等待网络。
- 原生构建发现 Runner 两个 Flutter Run Script 硬编码不存在的 `/Applications/Xcode-16.2.0.app`。已移除硬编码，继承实际选中的 Xcode；重新构建 76.9 秒成功，生成 `build/ios/iphoneos/Runner.app`（46.5MB），包含 `PlugIns/VntTunnelExtension.appex`。
- 无签名安装归档已生成于 Mac `~/Developer/builds/vnt-ios-4.8.43/VNT_App_4.8.43_iOS_unsigned.ipa`，并生成 SHA-256；无签名归档不能直接安装真实 iPhone。
- 模拟器 iPhone 16 Pro（`6ED74751-FFFD-464F-B8BF-2383B3AF2044`）已启动。当前 `build-simulator.log` 为实际 debug 编译日志。
- 首轮模拟器原生构建 436.4 秒成功；已实际安装并启动 Runner，界面正常显示仪表盘，私有配置中“办公组网”和自动连接均已读入。系统 VPN 调用实际返回 `NEConfigurationErrorDomain Code=11 "IPC failed"`，没有建立 VPN，不能当作联网验收通过。
- 实际运行还发现主导航与配置列表各有一条旧 iOS 专用连接路径，仅传服务器、token、名称，绕开 VntManager。已移除这两个旧入口，统一使用平台连接工厂；断开、在线判断也读取同一管理器，以免界面使用 `_selectedConfig` 误判连接成功。两个页面 Dart 分析无问题，相关 iOS、仪表盘、常规/极简界面测试共 21/21 通过；需要重新构建并运行最终产物。
- 当前按顺序执行 Mac 修复版构建，再重建最终 iPhoneOS 与模拟器包，避免不同 Flutter 目标同时改写同一工作区的生成配置。日志为 `build-mac-password-fix.log`、`build-device-final.log`、`build-simulator-final.log`。
- 包内检查确认 Runner 与扩展均为 arm64，Rust 框架包含三个新增 iOS C 符号，扩展通过 `@rpath` 链接包内框架。另发现扩展原始 Info.plist 版本固定为 `1.0/1`，已接入 Flutter 生成的版本变量，使后续主应用与扩展版本一致；最终重建后须核对实际值。
- 用户确认有开发者账号与 iPhone，但当前不方便连接手机，要求先运行模拟器。已明确告知：模拟器界面运行成功，但系统 VPN 返回 IPC failed，真机通信仍待实际 iPhone 接入；不再等待本轮插手机或宣称真机通过。

## Mac 远程访问密码修复

- 用户截图错误 `PlatformException ... -34018 ... A required entitlement isn't present`。当前插件 `flutter_secure_storage_macos 3.1.3` 默认使用 Data Protection Keychain；本地 ad-hoc 安装包没有其所需签名身份，使用管理员运行时也需核对登录上下文。
- 真实 Swift Security.framework 探针在该机复现：默认模式添加返回 `-34018`。在 UID 0 的 GUI 登录上下文下，系统传统 Keychain 添加、读取、更新、删除均返回 0；普通 SSH 非 GUI 上下文返回 `-25308`。因此验证必须使用与桌面运行一致的登录上下文。
- `remote_assist_password_store.dart` 显式设置 `MacOsOptions(useDataProtectionKeyChain: false)`，继续使用系统加密钥匙串，不引入明文文件存储或吞错逻辑。
- 从该 Mac 实际 Pub 缓存编译原插件实现，UID 0 GUI 上下文中两个独立进程完成保存、重启读取、更新与删除，均通过。Windows 原有 5 项密码存储回归测试通过。
- 实际 Flutter Release Runner 使用相同密码存储类完成两次独立启动测试：访问密码和对端密码保存/读取、退出进程后的持久化、更新、删除全部通过，报告包含 `FLUTTER_KEYCHAIN_WRITE_PASS` 与 `FLUTTER_KEYCHAIN_RESTART_UPDATE_DELETE_PASS`。测试结束已恢复原访问密码缓存与对端缓存，没有修改 RustDesk 原有访问密码。
- 通过应用原有的 AppleScript 管理员授权方式核实，实际启动 HOME 为 `/Users/a001`，与通过测试的用户钥匙串环境一致。密码仅经 stdin 传入授权进程，未进入参数、日志或源码。
- 生产 Release 已重新编译、导出 DMG 并替换 `/Applications/vnt_app.app`；安装前后 `codesign --verify --deep --strict` 通过，DMG 内部 CRC 与两端 SHA-256 通过。新 DMG `47,804,330` 字节，SHA-256 `03b3e8135ef13fc8e0d54db5906bc86334d0e895e0f04e3bd1b086eff888d173`。
- 修复版应用再次退出并启动，没有重新导入配置，自动恢复“办公组网”与“mac开发服务器”。最终复验 Windows 到 Mac 5/5 成功、平均约 3ms，Mac 到 Windows 3/3、Mac 到公司台式机 3/3，均零丢包。当前 Mac `10.10.10.4`，Windows `10.10.10.3`；IP 来自实际运行状态，区别于初次部署的历史分配。
- Mac 修复已本地提交 `c51ae2f`，没有推送 GitHub。`dist/mac-local/v4.8.43/` 已留存新 DMG、校验、Flutter 密码测试日志、原生编译日志、替换后运行/重启通信记录。

## 最终 iOS 产物与实际运行

- 最终 iPhoneOS Release 构建 72.6 秒通过，模拟器 debug 构建 47.0 秒通过。主应用与扩展的实际包内版本均为 `4.8.43 / 40843`，不是仅项目文件中的声明值。
- `VNT_App_4.8.43_iOS_unsigned.ipa`：`19,508,330` 字节，SHA-256 `bf6d5cef4425f71a4ee15f935a72be99a8f9f066275ebd0ea0c1e8e6d0650376`。包内含 arm64 Runner、Packet Tunnel 扩展及带三个新增 C 入口的 Rust 框架；未签名，未安装真实 iPhone。
- `VNT_App_4.8.43_iOS_Simulator.zip`：`104,056,877` 字节，SHA-256 `a85aa10fa1cd45dd03e5f783e96638b8f3c3fb18bd9e22dfc271df6403826d22`。已安装到 iPhone 16 Pro / iOS 18.2 模拟器并实际运行，应用配置为“办公组网”，设备名“iOS验证设备”，自动连接为 true。
- 最终运行日志确认使用 VntManager 新通道，06:43:46 返回 `PlatformException(VPN_ERROR, IPC failed)`；系统日志为 `NEConfigurationErrorDomain Code=11`。没有再走旧的 iOS UI 专用入口，界面没有假报已连接。该结果代表模拟器界面和连接错误路径可运行，不代表实际 VPN 或组网通信通过。
- 产物、两端校验、构建日志、运行截图、脱敏运行记录保存于 Windows `dist/ios-local/v4.8.43/` 和 Mac `~/Developer/builds/vnt-ios-4.8.43/`。

## 清理与最终状态

- 本轮删除 `12,486,798,948` 字节（约 12.49GB / 11.63GiB）的可再生中间文件：项目 build、.dart_tool、两平台 Pods/ephemeral、指定项目 Xcode DerivedData、重复 dist、测试 Runner、未压缩 IPA 目录及私有配置传输副本。统计是文件逻辑大小，不等同 APFS 实时释放量。
- 保留 Xcode、Flutter、Rust、Simulator Runtime、源码、已安装 Mac 应用、已安装模拟器应用、实际运行配置及最终 DMG/IPA/模拟器归档。
- 清理后 Mac 应用 PID 19065 / UID 0、模拟器应用 PID 20585 / UID 501 仍运行，iPhone 16 Pro 仍 Booted。Mac `authorized_keys` 确认 0 字节；未保留 SSH 登录密钥。
- 代码与记录均位于本地分支 `codex/deploy-ios-v4.8.43`；Mac 密码修复提交 `c51ae2f`。本轮没有 GitHub push。

## 恢复入口

Windows SSH/SFTP 临时工具位于 `tmp/mac-deploy-4843/ssh_run.py` 与 `sftp_files.py`，凭据从用户原始文档读取；任务脚本不含密码。用户方便时连接、信任并解锁 iPhone，在 Xcode 登录开发者账号，先检查设备、可用 Team 与 Network Extension 签名能力，再完成签名安装、真实注册、双向通信、断开重连与锁屏后台验收。不要重装已就绪的 Xcode、Flutter 或 Simulator Runtime，不重做已完成的 Mac 修复和模拟器 UI 阶段；以最终产物与 `build-device-final.log` / `build-simulator-final.log` 为准。
