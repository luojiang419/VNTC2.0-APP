# Mac 开机自启与多服务器

[CODEX_LONG_TASK_CONTINUE_V3]

2026-11-29。分支 `codex/macos-startup-multi-network`，基于 `853388e`。仅本地 Git，不推送 GitHub；必要原源码备份 `backup/v116/`。

## 目标

核对并完成 Mac 开机自启、自动连接，可选择某个配置或全部配置；选择全部时自动连接多个服务器。保留已完成的后台服务免重复授权、关闭行为和菜单栏托盘功能。

## 实现

- 原来仅 root 后台服务 RunAtLoad，GUI 没有 Mac 登录自启入口。原服务恢复的是最后活动配置，退出 GUI 会清空活动列表，不能替代明确的开机策略。
- 新增登录用户 LaunchAgent 管理，不使用 sudoers 或存储管理员密码。GUI 登录时启动；组网服务按独立 startup.json 恢复配置，可在登录前工作。
- 自动连接选择支持单配置或全部配置，不把“全部”伪装成默认配置 UUID，仪表盘单配置默认值保留。
- 自动连接开关、自启开关、目标及配置列表变化将同步 root 服务开机策略；退出 GUI 或手动断开不清除下次开机的选择。
- Mac 保留“办公组网”，并使用独立 Mac 设备身份导入 Windows 已配置的 B（quic://8.148.12.14:29872），两台服务器已同时连接成功，未提交组网凭据。
- FileVault 为 Off，未开启自动登录；后台开机组网和用户登录后 GUI 启动分别实现。

## 完成情况

- [x] 必要逻辑测试。
- [x] Mac 原生界面及打包编译。
- [x] 安装 v2 服务及 GUI，设置并验证开机策略。
- [x] 两台真实服务器的单选/全部连接验证。
- [x] 登录启动任务全新加载及实际系统启动后台联网验收。
- [x] 缓存清理、产物归档、更新本文档。
- [x] 本地提交（分支 `codex/macos-startup-multi-network`，提交编号以 Git 日志为准；未推送 GitHub）。

## 恢复

使用 `tmp/mac-deploy-4843/ssh_run.py`、`sftp_files.py`、sudo helper，凭据仅从用户原文件读取。Mac 源码 `~/Developer/projects/vnt-4.8.43/VntcApp1.0`；本轮日志将放 `~/Developer/builds/vnt-mac-startup-4.8.43`。上轮缓存已清，不重装 Xcode/Flutter/Rust。

## 已验证与过程记录

- Windows 本地：新增目标选择与 LaunchAgent 内容测试 4/4，通过现有仪表盘/iOS 连接回归后共 11/11；常规/极简 UI 与关闭行为另 16/16。受影响 Dart 文件分析 0 问题。
- Mac：Rust 服务测试 2/2 通过，验证关闭开机策略后不恢复旧活动配置、手动断开保留下次开机选择。目标选择、Unix Socket、菜单构建时序回归共 7/7 通过。
- Mac 编译后台入口 PID 34951，日志 `build-status.log`、`test-startup-service.log`、`test-startup-dart.log`、`build-app.log`。源码已同步，当前进入 GUI / Rust 原生编译。
- Mac 当前 FileVault Off，未设置 autoLoginUser；系统启动后的后台组网与登录后的 GUI 启动须分别验收，不设置自动登录、不保存登录密码。
- 服务器 B 私有传输副本为 `private-b-config.json`，已限制为 0600，仅用于导入运行配置，交付清理时删除。其设备 UUID、配置 UUID 与 Windows 分离。

## 本轮实机验收（2026-11-29）

- Mac 原生 Release 和 DMG 构建成功。应用已安装到 `/Applications/vnt_app.app`，后台服务标识 `mac-service-v2`，版本保持 `4.8.43`；应用深度签名校验、DMG 完整性与 SHA-256 校验均通过。
- 实际在设置界面开启“开机自启”，下拉菜单已可选择“办公组网”“B”“全部配置”。“全部配置”策略实际保存 2 项；单选“办公组网”保存 1 项；关闭自动连接保存 0 项。
- 每次从菜单栏正常退出 GUI，再用 launchd 重新启动 root 服务，确认没有 `vnt_app` 进程时：全部模式两条连接均 `connected`；单选模式仅办公组网 `connected`；关闭自动连接没有恢复任何旧活动连接。
- 全部模式：办公组网获得 `10.10.10.4`，服务器 B 获得 `10.26.0.2`。Mac 到办公组网现有电脑 `10.10.10.2` 和 B 网关 `10.26.0.1` 各 ping 3 次，均为 0% 丢包。B 的连接快照为 `tcp://8.148.12.14:29872`，办公组网为 QUIC。
- LaunchAgent plist 校验通过；全新加载 `gui/501/top.wherewego.vnt.autostart` 后由 launchd 自动启动 `/Applications/vnt_app.app/Contents/MacOS/vnt_app`，进程属于用户 501。GUI 接管现有两条服务连接，仪表盘显示“2 个活动连接”，未启动第二个 root 核心服务。
- 最终恢复“开机自启=true、自动连接=true、全部配置=true”。2026-11-29 10:30:41 实际系统重启，启动 19 秒后 SSH 可达；`who` 无用户，只有 root 后台服务（PID 266），没有 GUI 进程。两条连接均 `connected`、无错误、虚拟 IP 保持不变；重启后均使用 QUIC。再次 ping 办公电脑与 B 网关，各 3/3 成功，0% 丢包。
- 此次重启后 Mac 停在登录界面。未修改系统自动登录设置，也未自动输入登录密码；GUI 自动启动已通过前述 LaunchAgent 全新加载验收，本次重启后的实际桌面登录画面未验收。
- DMG：`~/Developer/builds/vnt-mac-startup-4.8.43/VNT_App_4.8.43_macOS.dmg`；SHA-256：`2c4c232fd494fbf3fedee8f59dce3168004a9168b92e9f694c237707cbf61aed`。
- 实机证据：同一任务目录的 `verified-all-without-gui.json`、`verified-single-without-gui.json`、`verified-disabled-without-gui.json`、`status-login-agent.json` 和构建/测试日志。不提交运行配置或私有偏好备份。
- 安装包及四份精简验证 JSON 已取回本地 `VntcApp1.0/release/macos/startup-4.8.43/`。Mac 清理可再生编译目录、重复 dist 和私有配置传输副本，共 3,238,826,458 字节（约 3.02 GiB）；已安装程序、实际组网配置、工具链、安装包和日志保留。清理后应用签名与归档 DMG 校验再次通过。

## 后续使用

设置 → 应用：开启“开机自启”“自动连接”，在“自动连接配置”选择某个配置或“全部配置”。全部模式读取现有配置列表，新建、修改或删除配置时同步更新下次开机策略；改变选择不会强制中断当前会话，下次启动按新选择连接。退出软件或手动断开不会清除下次开机策略。
