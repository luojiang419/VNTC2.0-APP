# Android 多服务器连接开发与验收

[CODEX_LONG_TASK_CONTINUE_V3]

记录日期为 2026-12-02。按用户要求暂停开发，在新设备继续。当前结论是 Android 已能一次授权后同时注册两台独立 VNTS 服务器，模拟器仪表盘显示两条活动连接。同一系统 VPN 已加载两套虚拟地址和路由。下一步优先验收双向数据面及逐条断开。

## 源码与换机恢复

- 应用子目录是 `VntcApp1.0`，接力分支是 `codex/android-multi-server`。该分支在基线 `8e0deb2` 上包含 Android 修改、测试、实验脚本和接力文档。新设备克隆仓库后直接切换到接力分支。

```powershell
git clone --branch codex/android-multi-server https://github.com/luojiang419/VNTC2.0-APP.git
cd VNTC2.0-APP
git status --short --branch
```

- 已有克隆可执行 `git fetch origin`，再从 `origin/codex/android-multi-server` 切出接力分支。
- 原机的离线接力包在 `release/android/multi-server-handoff/android-multi-source.zip`，保留提交前的 `base.bundle`、`working-tree.patch` 和实验脚本原稿。使用 GitHub 分支接力时可直接从该分支继续验收。
- 原有关键 Android 源码备份在本机 `VntcApp1.0/backup/v162/`。已构建的 ARM64 调试 APK 在 `VntcApp1.0/build/app/outputs/flutter-apk/app-debug.apk`，可另行复制到新设备安装复测。此 APK 为 160,809,346 字节，SHA-256 为 `C976D7C3F24B72844FA684622666A93723A0493768EEADBA6EF5A95ABCEE08AE`。

## 当前实现

| 文件 | 已实现 |
| --- | --- |
| `android/app/src/main/java/top/wherewego/vnt_app/MainActivity.java`、`FlutterMethodChannel.java` | 将 Android VPN 授权与数据端点的添加、移除分开。每次原生操作独立返回结果，Dart 合并同时发起的授权请求。 |
| `android/app/src/main/java/top/wherewego/vnt_app/vpn/MyVpnService.java` | 一个 Android 前台 VPN 服务管理多个组网。由同一工作线程更新 TUN 地址及路由，按活动配置的最小值设置 MTU，支持移除某个组网和清空全部组网。系统撤销 VPN 授权时通知 Flutter 停止连接。 |
| `android/app/src/main/java/top/wherewego/vnt_app/vpn/DeviceConfig.java`、`VpnPacketRouter.java` | 每个 Rust 核心使用独立 UNIX 数据报端点，同一个系统 TUN 按目标地址的最长前缀分发。当前规则会拒绝重复虚拟 IP、重叠虚拟网段、重复路由和会覆盖另一配置虚拟网段的更具体路由。 |
| `android/app/src/main/java/top/wherewego/vnt_app/vpn/VpnSourceTranslation.java` | Android VPN 策略路由实测会给 B 网段选用 A 的虚拟地址。已实现按所选组网修正源地址，并按流恢复回包目标地址。当前实现覆盖 TCP、UDP 和 ICMP Echo，按需更新 IPv4 与 TCP/UDP 校验和。 |
| `lib/vnt/vnt_manager.dart` | Android 启用多配置连接。每个 `VntBox` 保存其原生端点 ID。单条断开只移除该端点，全部断开清空系统 VPN。磁贴、通知及小组件使用活动组网和节点总数。 |
| `lib/pages/dashboard_page.dart`、`lib/pages/main_navigation_shell.dart`、`lib/widgets/dashboard_config_panel.dart` | 继续使用仪表盘「连接全部配置」和配置列表的单条连接入口；批量断开使用 `removeAll()`；同步更新单连接模式提示。 |
| `test/vnt_manager_connection_listener_test.dart` | 更新 Android 平台能力测试，并增加并发共享一次 VPN 授权、独立端点 ID 和单条移除的桥接测试。 |

Rust bridge 签名和生成文件沿用原实现。 `android/gradle.properties` 中两项 Kotlin DSL 开关由 Flutter 3.44.2 的构建迁移自动写入，当前补丁保留这两项以复现已验证构建。应用正式版本保持 4.8.43。

## 已实际验证

- Flutter 相关测试共 36 项通过，覆盖连接管理、仪表盘、iOS 现有连接、平台构建约束和配置兼容。对修改的 Dart 文件执行 `dart analyze`，无问题。使用 Android API 36 的 `android.jar` 对 VPN 转发和地址转换类执行了 `javac` 检查，完整 ARM64 调试 APK 编译及安装成功。
- 新建独立 Android AVD `VNT_Multi_Server_Test`，使用 Android 15 / API 35 Google APIs x86_64 系统镜像，设备为 `emulator-5556`。该镜像的 native bridge 能运行 ARM64 调试 APK。
- 新建两台 Hyper-V Generation 2 虚拟机 `vnt-android-linux-a`、`vnt-android-linux-b`。两台系统为 Debian 12.15，使用专用内部交换机 `VNT-Android-Multi-Test`。两台 Linux 上的独立 VNTS 2.0 实例完成启动，各自运行 Linux VNT 客户端和 HTTP 测试服务。Android 已能通过物理地址访问两个 Linux HTTP 服务。
- 在 Android 仪表盘点击「连接全部配置」，系统出现一次 VPN 授权弹窗。授权后仪表盘实际显示「VNTS-A 等 2 个配置」「2 个活动连接」。两台 Linux 的 VNTS 日志分别确认 Android 注册成功，Rust 日志记录两条 QUIC 会话。
- Android 实测只有一个系统 TUN `tun1`，拥有 `10.84.10.8/24` 和 `10.84.20.8/24`，并安装了表中的四条路由。对 `10.84.20.5` 执行 `ip route get`，Android 内核显示其选择了 `10.84.10.8` 作为源地址。这确认了地址转换的需求，应用内回包转换仍需以实际流量验收。

| 配置 | 服务器与端口 | Android 虚拟 IP | Linux 节点 | 外部网段和 HTTP 目标 |
| --- | --- | --- | --- | --- |
| VNTS-A | `quic://192.168.171.21:29982` | `10.84.10.8/24` | `10.84.10.5` | `172.21.30.0/24`，`172.21.30.5:18081` |
| VNTS-B | `quic://192.168.171.22:29983` | `10.84.20.8/24` | `10.84.20.5` | `172.21.31.0/24`，`172.21.31.5:18081` |
| VNTS-C，冲突用例 | `quic://192.168.171.21:29984` | `10.84.10.9/24` | 无 | 与 A 的虚拟网段重复，第三个 VNTS 实例已启动；Android 冲突行为待测。 |

## 新设备验收顺序

1. 恢复源码后配置 Flutter 3.44.2、JDK 17、Android SDK 平台 36、NDK `28.2.13676358` 和 Rust 1.95.0。Debug 构建使用 `flutter build apk --debug --target-platform android-arm64 --no-pub`。Cargokit 在本机实际编译了 `armv7-linux-androideabi`、`aarch64-linux-android`、`x86_64-linux-android`、`i686-linux-android` 四个目标。新环境可能需要先下载依赖和 Rust targets。
2. 新建 Android API 35 AVD 和两台隔离的 Linux 虚拟机。在新设备安装 Python 3.10 或更高版本及 `pycdlib`。实验脚本位于 `VntcApp1.0/scripts/android_multi_server/`。在 `VntcApp1.0/temp/android-multi-linux-vms/` 生成实验专用的 SSH 密钥对 `lab_ed25519`，也可用 `VNT_ANDROID_MULTI_LAB_DIR` 指定实验目录。从仓库根目录运行 `python VntcApp1.0/scripts/android_multi_server/android_multi_linux_vms.py` 生成两份 NoCloud seed ISO。虚拟机的网卡 MAC 地址需与脚本一致。原机使用各自的差分 VHDX，父盘是 `D:\tmp\vnt-p2p-lab-20261118\debian-base.vhdx`。
3. 核对两台实验虚拟机的 SSH 主机公钥，将其加入实验目录中的 `known_hosts`，再运行 `python VntcApp1.0/scripts/android_multi_server/android_multi_deploy.py`。服务器二进制及 Linux 客户端包默认取自仓库根目录的 `dist/releases`，可用 `VNT_ANDROID_MULTI_DIST_DIR` 指定其他根目录。默认相对路径分别是 `v4.8.41/linux-server-inspection/vnts2-4.8.41-linux-x86_64/vnts2` 和 `v4.8.43-local/VNTC_Linux_WebUI_4.8.43_ubuntu24.04_x86_64.tar.gz`。Linux VM 上分别核对 `systemctl is-active vnts-test vntc-test vnt-http`、`ip -br -4 a` 和端口。原机物理网络是 `192.168.171.0/24`，Windows 网桥是 `192.168.171.1`。
4. 安装 APK 后，从仓库根目录运行 `python VntcApp1.0/scripts/android_multi_server/android_multi_emulator.py seed 2`。该命令会覆盖测试 App 的偏好配置。先确认目标是干净的测试 AVD，用 `ANDROID_SERIAL` 指定设备序列号，默认是 `emulator-5556`。可用 `ANDROID_HOME` 或 `ANDROID_ADB` 指定 SDK 或 adb 路径。启动后点「连接全部配置」，同意一次系统 VPN 授权，确认两条当前活动连接。
5. **暂停时的下一步。** 保持 A、B 同时在线，执行下列命令。应能访问 A、B 两组网关和 Linux 节点，并从两条虚拟网路及两条外部网段取得 HTTP 响应。之前的 HTTP 200 仅来自 `192.168.171.21/22` 的物理连接，用来验证实验环境。

```powershell
adb -s emulator-5556 shell 'for ip in 10.84.10.1 10.84.20.1 10.84.10.5 10.84.20.5; do ping -c 3 -W 2 "$ip"; done'
adb -s emulator-5556 shell 'for ip in 10.84.10.5 10.84.20.5 172.21.30.5 172.21.31.5; do echo "$ip"; printf "GET / HTTP/1.0\r\n\r\n" | nc -w 3 "$ip" 18081 | head -1; done'
```

6. 从配置列表单独断开 A，确认 B 仍显示在线，仍能 ping 网关并访问 HTTP，且 Android 路由中只剩 B 的网段。恢复 A 后测试相反方向。再走仪表盘「断开全部连接」，检查活动连接数和系统 TUN 都已清空。
7. A、B 正常运行时单独尝试连接重叠网段 VNTS-C，确认界面说明冲突且 A、B 仍能传输。补测两个组网的 UDP 回显、并发连接时拒绝授权、服务撤销授权以及切换系统 TUN 时已有 TCP 会话是否持续。涉及故障时先取 `adb logcat -s MyVpnService VpnPacketRouter flutter`、Rust 日志和两侧 Linux 日志。
8. 补齐数据面验收后更新本文档，再检查 diff 和本地提交。当前只有调试 APK，正式签名 APK 和 Android 真机验收仍待完成。

## 本机证据和环境状态

- `temp/android-multi-build-final.log` 末尾为 `BUILD SUCCESSFUL`， `temp/android-multi-flutter-tests.log` 末尾为 `+36: All tests passed!`。
- 模拟器上可用 `adb -s emulator-5556 shell run-as top.wherewego.vnt_app tail -60 app_flutter/logs/vnt-core.log` 读取调试 APK 的核心日志。Linux 端可用 `sudo journalctl -u vnts-test --no-pager` 按各自服务查看注册。
- 交接时两台 Linux 实验虚拟机和独立 Android 模拟器仍在原设备运行。恢复开发可重新搭建实验环境。虚拟磁盘、差分父盘、私钥和日志均在本机测试目录。
