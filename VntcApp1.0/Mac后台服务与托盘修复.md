# Mac 后台服务与托盘修复

[CODEX_LONG_TASK_CONTINUE_V3]

2026-11-29。分支 `codex/macos-service-and-tray`，基于 `e437591`。本地 Git，不推送 GitHub。原文件必要备份 `backup/v115/`。

## 目标

用户要求解决每次启动都输入管理员密码，以及缺少菜单栏托盘、关闭窗口后后台运行的问题。实现一次授权安装 launchd 特权组网服务，Flutter 界面使用普通登录用户运行；保留 Mac 原有多配置能力。恢复原生最小化/缩放按钮，关闭动作支持托盘，托盘可显示主界面、连接、断开、退出。追加要求：关闭行为选择菜单提供“退出软件 / 最小化到托盘”，设置增加“默认关闭行为”，可选每次询问、退出软件、最小化到托盘。

## 已定位

- `main.dart` 每次启动主动调用 `MacOSPrivilegeManager`，通过 `osascript ... with administrator privileges` 重启整个 GUI 为 root，连接时还有重复权限检查。
- `MainFlutterWindow.swift` 显式隐藏黄色、绿色窗口按钮；`main.dart` 再次禁用最小化与最大化。
- `main.dart` 对 macOS 关闭按钮单独显示“由于安全限制无法最小化”的退出确认，绕开已存在的跨平台托盘关闭设置。
- 已有菜单栏托盘实现，需要恢复普通用户进程的 Dock/菜单栏窗口行为并实测。

## 当前步骤

- [x] 特权组网服务及每用户 Unix Socket 通信已实现，Mac Release 原生编译通过。
- [x] 一次授权安装/升级与卸载脚本，打包包含服务已实现。
- [x] 普通用户 GUI 与后台组网连接、真实快照已接入，待真机运行验收。
- [x] 恢复最小化/缩放、关闭到菜单栏托盘及恢复窗口已实现，待真机交互验收。
- [x] 本地测试、Mac 编译安装、无重复密码重启、托盘/窗口与通信验证。
- [x] 缓存清理与交付归档。
- [x] 本地提交。

## 恢复

直接密码 SSH `a001@192.168.100.123`；沿用 `tmp/mac-deploy-4843/ssh_run.py`、`sftp_files.py` 与 sudo helper，密码只从用户原文档读取用于认证，不输出。Mac 源目录 `~/Developer/projects/vnt-4.8.43/VntcApp1.0`，独立 Flutter 3.44.2 与 Rust 1.95.0 已安装。上轮已清构建缓存，勿重装 SDK。iOS 真机因用户暂不方便连接而待续，本轮不要求插手机。

## 实现与已验证

- 新增独立 Rust `vnt_macos_service`，仅启用 `macos-service-host` 的 Mac 构建包含服务模块。Unix Socket `/var/run/top.wherewego.vnt-<uid>.sock` 限授权用户读写，模式 0600；安装后二进制由 root 持有、普通用户不可改写。组网配置存于 root 专属目录 `/Library/Application Support/VNTC/Service`，模式 0700，不写日志。
- 服务支持多个配置 start/status/stop，向界面提供现有 VntServiceConnection 所需的真实节点、路由、流量和诊断快照；活动配置持久化，服务重启后恢复。GUI 使用普通用户权限，不再整个进程提权。
- 首次安装/升级通过系统标准管理员授权；launchd 安装到 `/Library/LaunchDaemons/top.wherewego.vnt.core.plist`。首次迁移旧 root 用户数据与偏好，原数据保留；按用户追加要求，关闭行为首次设为“每次询问”，可在选择框记住选择，也可在设置中修改。之后启动只检查服务协议版本，不重复授权。
- 清除 Mac 专属的“无法最小化”弹窗与按钮禁用。原生黄色按钮最小化到 Dock；关闭到托盘时窗口隐藏并切换 accessory 策略，从 Dock 移除、保留顶部菜单栏图标；“显示主界面”恢复 regular 策略和窗口焦点。
- 原 `/tmp/vnt_app/logs` 由 root 创建，不适合普通用户运行；界面日志改到用户 Application Support，组网服务日志保留在 root 服务目录。
- 19 项现有连接、iOS 协议、服务快照、关闭行为和 Windows 服务打包回归通过。受影响 Dart 静态分析 0 问题。特权服务实际 `cargo build --release --locked` 在 Mac 通过（4 分 40 秒），仍有原有 25 项 FRB cfg / dead_code 警告。
- Mac 原生 Unix Socket 测试 2/2 通过，Rust 停止单配置不丢其他配置且不返回口令的测试 1/1 通过。追加关闭设置修改后，关闭行为与常规/极简 UI 回归 16/16 通过。
- 设置页面原来只允许 Windows/Linux 显示关闭默认动作，现已覆盖 macOS；标签改为“默认关闭行为”。从关闭选择框记住选择后，已打开的设置页同步更新。Mac 的“退出软件”明确结束 GUI，“最小化到托盘”仅隐藏，保留组网连接。
- Mac 构建过程目录 `~/Developer/builds/vnt-mac-service-4.8.43`，初次日志 `build-service.log` / `build-app.log`，最终构建日志见下文。目标 Mac 的 Unix Socket 分片响应/错误传播测试及服务配置隔离测试已完成。
- 首次完整安装已成功：root 组网服务 PID 11896，普通用户 GUI PID 11950；Socket UID 501 / 0600，服务二进制 root / 0755，launchd 状态 running。GUI 从用户偏好加载原“办公组网”，服务注册到原服务器并分配 `10.10.10.4`；Windows 到 Mac ping 5/5 通过。
- 实际原生按钮验证：AX 最小化后 `AXMinimized=1`、恢复后 `AXMinimized=0`。关闭选择框以键盘选择“最小化到托盘”后，日志记录“隐藏到托盘”，应用 activationPolicy 为 accessory（值 1），窗口消失但菜单栏图标和组网服务仍存在。
- 验收发现原托盘插件仅依赖 `NSApp.currentEvent` 的鼠标回调再经 Flutter 弹菜单，辅助功能激活无法弹出菜单。已将 `system_tray 2.0.3` 放入 `packages/system_tray`，仅修改 Mac 原生菜单绑定为 NSStatusItem 常驻 NSMenu，保留 LICENSE 和未修改的 Windows/Linux 源码。依赖锁只变更该包为本地路径；中间日志 `build-tray-final.log`，最终产物以 `build-menu-order.log` 为准。

## 最终运行验收

- 已修正另一处实际时序错误：`updateMenu` 原先未等待 `menu.buildFrom`，绑定时原生菜单尚未注册；现在先等待构建，再绑定。新增异步回归测试人为延迟原生菜单创建，验证完成前不绑定，目标 Mac 1/1 通过。Windows/Linux/Dart 插件功能代码保持上游原版；引入文件时只清除了 Linux CMake 和三份文档的原有多余空白，只有 Mac Tray.swift 包含插件功能修改。
- 最终产物日志为 `build-menu-order.log` / `build-menu-order-status.log`，标记 `MAC_MENU_ORDER_BUILD_COMPLETE`。版本仍为 `4.8.43+40843`，安装前后签名完整性与 DMG 校验通过。
- 最终 root 服务 PID 32650、普通用户 GUI PID 33448。实测从菜单栏“退出”后 GUI 进程消失；再从“应用程序”打开，服务 PID 与可执行文件修改时间均未变化，未重装服务，未出现 osascript / SecurityAgent 认证进程，GUI 仍为 UID 501，并自动恢复组网。
- 设置页实际可见“默认关闭行为”，选项为“每次询问 / 最小化到托盘 / 退出软件”。通过界面将默认值改为“退出软件”，系统偏好写为 true；点击红色关闭按钮 GUI 确实退出，重开后仍读到 true。再将默认值改为“最小化到托盘”，写为 false，关闭后隐藏。最终保留“每次询问”，用户可自行选择默认动作。
- 最终关闭选择框的实际辅助功能树包含“关闭行为”、“请选择退出软件或最小化到托盘，最小化后组网继续运行。”、“记住此操作”、“最小化到托盘”和“退出软件”；不再出现旧的“由于 macOS 安全限制，应用无法最小化”提示。实际选择托盘后 activationPolicy=accessory、窗口隐藏；点击菜单栏“显示主界面”恢复为 regular、窗口重新出现，均以新进程查询确认。
- 隐藏期间与恢复后服务均 connected。Mac 虚拟 IP `10.10.10.4`，Windows `10.10.10.3`。最终 Mac 到 Windows 3/3、Mac 到公司台式机 3/3 ping 成功、零丢包；延迟随当前直连/中继路径变化，不沿用旧部署结果。
- 安装包 `51,883,167` 字节，SHA-256 `9d61550d5d398a2b610cebfdf984423b050eec0f57b3a1f172d6e9858a28e9a7`。Mac 留存 `~/Developer/builds/vnt-mac-service-4.8.43/VNT_App_4.8.43_macOS.dmg`，Windows 留存 `dist/mac-local/v4.8.43-service-tray/`；两端校验一致。
- 验证记录包含最终菜单/关闭选择框日志、服务状态、原生测试与通信结果；不含管理员密码和组网口令。未进行整机重启测试；launchd 的开机恢复能力来自安装配置与活动配置加载实现，不能冒充已完成 OS 重启验收。

## 清理与交付状态

- 已删除本次项目 build、.dart_tool、macOS Pods/ephemeral、Rust target、重复 dist 和源码传输归档，逻辑大小合计 `3,299,066,098` 字节（约 3.30GB）。保留 SDK、源码、用户配置、实际安装的 GUI/服务与最终 DMG。
- 清理后 Windows 到 Mac 5/5 ping 成功、零丢包，平均约 8ms；服务和普通用户 GUI 仍在运行。主窗口保留在桌面，关闭默认值为“每次询问”。
- 本轮始终使用密码 SSH，没有新增 SSH 登录密钥，没有变更 sudoers 或关闭系统权限验证。检查时 authorized_keys 为 167 字节，属于本轮之外已有状态，未修改。
- 本轮代码与记录保存在本地分支 `codex/macos-service-and-tray`，不推送 GitHub。后续恢复优先读取本文件与最终验证日志，不重做已完成的安装和 GUI 交互验收。
