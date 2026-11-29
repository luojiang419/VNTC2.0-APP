# Mac 真机部署 4.8.43

[CODEX_LONG_TASK_CONTINUE_V3]

更新日期：2026-11-29。状态：已完成编译、安装、启动、组网验证及本次缓存清理。

后续“每次启动提权”和托盘问题已完成新一轮修复：当前安装版使用 root 后台组网服务、普通用户 GUI，并支持“退出软件 / 最小化到托盘”及设置中的“默认关闭行为”。最新包与验证记录见 [Mac后台服务与托盘修复](Mac后台服务与托盘修复.md)。下文原 root GUI、安装包大小和校验值是此前部署的历史记录。

## 追加：访问密码错误修复

用户追加反馈 `-34018 / A required entitlement isn't present` 后，已将 macOS 密码缓存明确配置为系统文件式加密钥匙串，修正当前 ad-hoc 独立分发包使用默认 Data Protection Keychain 的权限问题。实际 Flutter Release Runner 完成两次进程启动测试，访问密码与对端密码的保存、读取、更新、删除和跨进程持久化全部通过；测试结束恢复原缓存，没有更改 RustDesk 原密码。

修复版仍为 `4.8.43+40843`，已重新编译打包并替换 `/Applications/vnt_app.app`，安装前后签名完整性校验通过，DMG 内部校验及两端 SHA-256 一致。新安装包替换同名本地产物，大小 `47,804,330` 字节，SHA-256：`03b3e8135ef13fc8e0d54db5906bc86334d0e895e0f04e3bd1b086eff888d173`。Windows 留存仍位于 `dist/mac-local/v4.8.43/`，新增密码测试日志与修复版构建日志。

Mac 曾系统重启，虚拟地址重新分配：本轮修复验证时 Mac 为 `10.10.10.4`，Windows 为 `10.10.10.3`；下文初次部署的 `.3/.4` 是当时的历史值。替换后 Windows 到 Mac 5/5、Mac 到 Windows 3/3、Mac 到公司台式机 3/3 ping 均成功，零丢包。首轮替换后延迟约 73–101ms，以实际路线为准，不沿用初次部署的低于 1ms 结果。

配置名称“办公组网”、设备名称“mac开发服务器”及独立设备身份保持原配置。后续应用重启、iOS 最终构建与本轮缓存清理进度统一保存在 `iOS编译与联网验证4.8.43.md`；之后只使用直接 SSH，不再依赖 UU。

## 初次部署交付记录

- Mac 已安装 `/Applications/vnt_app.app`，版本 `4.8.43`、构建号 `40843`、架构 `x86_64`。应用以 UID 0 运行，能够创建虚拟网卡。
- 配置名称“办公组网”，设备名称“mac开发服务器”，服务器和组网参数沿用 Windows 默认配置，Mac 设备身份独立生成。自动连接已开启。
- Mac 虚拟 IP 为 `10.10.10.3`；本机 Windows 为 `10.10.10.4`，公司台式机为 `10.10.10.2`。
- 主应用 Release 编译成功；安装前后 `codesign --verify --deep --strict` 通过，安装脚本退出码 0，DMG 内部校验和 SHA-256 均通过。
- 应用重启测试没有重新导入配置，重启后自动恢复连接。Mac 到 Windows 3/3 ping 成功；Windows 到 Mac 5/5 成功；清理缓存后 Windows 到 Mac 再测 5/5 成功、延迟低于 1ms，Windows 只读 IPC 显示两个对端均 Online、`directPeerCount=2`、`relayPeerCount=0`。
- Mac 到公司台式机 5/5 ping 成功，零丢包，平均 66.222ms。本轮验证范围为安装、启动、配置持久化、自动连接与组网数据通信。
- 清理脚本退出码 0，删除了合计 `7,099,544,871` 字节（约 7.10GB / 6.61GiB）的中间文件与下载缓存；该数字是删除文件的逻辑大小，不等同于 APFS 实时可用空间变化。删除项目 build、.dart_tool、Pods、ephemeral、重复 dist、下载分片/归档、新建 Cargo 缓存及临时配置副本。保留 SDK、源码、安装程序和实际运行配置。
- 最终 DMG：`/Users/a001/Developer/builds/vnt-4.8.43/VNT_App_4.8.43_macOS.dmg`，`47,810,719` 字节，SHA-256 为 `8939b567a0f06d8f0e886afe23111a712240850c48e6efa14b7cbd68318cd973`。
- Windows 留存：`dist/mac-local/v4.8.43/`，包含同一 DMG、校验文件、编译/安装日志、验证报告、ping 记录和清理报告；这些产物均被 Git 忽略。
- Mac 默认 Rust 已设为 1.95.0，并安装 rust-src、rustfmt；原 Flutter 3.50.1 保留，VNT 使用独立 Flutter 3.44.2。管理员密码仅从用户提供的文档读取并用于系统授权，没有写入聊天、日志、项目文档或 Git；没有保留 SSH 登录公钥。

## 目标

将当前 Windows 工作区的 4.8.43 客户端传输至已连接的 Mac mini，在 Mac 自动配置编译环境、编译安装、启动并连接与 Windows 默认配置相同的服务器。配置名称为“办公组网”，设备名称为“mac开发服务器”。完成后清理本次构建缓存和传输临时文件。

## 源码与环境

- 源提交：`bc015c0`，版本 `4.8.43+40843`；本轮交付分支 `codex/deploy-mac-v4.8.43`。不向 GitHub 推送源码。
- 两端源码归档 SHA-256 一致：`e5e16f9629c08d39e657ca4d83fb4c4972275cd338ed7564a9c211376991213d`。
- Mac：UU 设备 `aeawwcwe6ubkjntk`，用户 `a001`，Intel x86_64，macOS 14.8.9，Xcode 16.2。
- 通过 UU 会话 `codex-vnt-4843` 操作。遵循此前不保留 SSH 登录密钥的偏好，临时加入的公钥已撤回，authorized_keys 已确认 0 字节。
- 保留 Mac 已有 Flutter 3.50.1；单独准备 CI 使用的 Flutter 3.44.2 和脚本基线 Rust 1.88.0，复用已有 CocoaPods 1.16.2。主客户端实际由 `rust/cargokit.yaml` 锁定 Rust 1.95.0，Cargokit 已自动安装并使用该工具链构建。
- 源码目录：`~/Developer/projects/vnt-4.8.43/VntcApp1.0`。
- 过程日志与交付产物目录：`~/Developer/builds/vnt-4.8.43`。
- 当前 4.8.43 发布清单没有 macOS 包。本次从源码编译主客户端，复用已发布的 4.8.42 macOS 远程协助运行时；原 DMG SHA-256 已核对为 `f7de5b19bc9b486d34804ba4679db65a187113ddbfeab210c48e19e8f2390c77`。已用 Git diff 确认 4.8.42 发布源 `a8adacf` 到本轮 `bc015c0` 的 `vntcrustdesk-src`、macOS 运行时编译脚本、`packages/flutter_hbb`、`lib/remote_assist` 均没有变更。

## 当前进度

- [x] 核对本地 Git、版本、Mac 目标与既有环境。
- [x] 核对 Windows 默认配置和服务器；组网凭据仅用于运行配置，不写入文档或 Git。
- [x] 传输源码归档与经过校验的运行时安装包。
- [x] Rust 1.88.0、rust-src、rustfmt 安装完成；Flutter 3.44.2 官方 SHA-256 校验并解压完成。
- [x] `flutter pub get --enforce-lockfile` 通过；CocoaPods 原生依赖安装通过。
- [x] 完成 Release 编译及 DMG 校验。
- [x] 安装至 `/Applications/vnt_app.app`，设置独立设备身份、配置名称和设备名称。
- [x] 启动并验证虚拟网卡、服务器连接、与 Windows 节点和公司台式机的通信。
- [x] 清理本次编译缓存与临时传输文件，保留源码、安装包、运行配置和验证记录。

## 恢复入口

本轮已经完成，没有待续步骤。UU 终端会话名 `codex-vnt-4843`，Mac 过程记录在 `~/Developer/builds/vnt-4.8.43/`。当前实际配置保存在系统用户偏好域 `top.wherewego.vntApp`；临时配置导入文件已清理。以后从“应用程序”启动 VNT 时，沿用客户端原生管理员授权流程。自动连接已经验证；本次没有新增开机启动服务，也没有执行整机重启测试。

## 本轮环境修复

- Flutter 下载索引使用 Mac 先前保留的官方记录。3.44.2 Intel SDK SHA-256 为 `024d4e941ceb7c09fd9036e025c71bb8ce7e90eb2956fa8041a3260169aa2478`，采用 32 段、16 路下载并完成整体校验；首次错误路径返回 404 后已纠正，没有重复下载完成的数据。
- Git 归档中的 Shell 文件包含 CRLF，导致 `set -euo pipefail` 报错。在 Mac 源码副本统一 `.sh` 为 LF 后继续；保留 Windows 工作区原文件。
- 打包脚本预加载 `logger` 会激活系统 Ruby 的 logger 1.3.0，与 Mac 已有 Bundler 环境锁定的 logger 1.7.0 冲突。调整 Mac `~/.local/bin/pod` 的 `RUBYOPT`，仅加载原有 `ruby-sdk.rb`，让 Bundler 加载其锁定版本。`RUBYOPT=-rlogger pod --version` 返回 1.16.2，随后实际 `pod install` 成功。
- Mac 源码副本沿用 CI 的 tun-rs `size_of` 导入与 video_player_avfoundation `TargetConditionals.h` 兼容处理。
- Mac 用户偏好已导入并读回确认：配置名称“办公组网”、设备名称“mac开发服务器”、自动连接为 true；设备身份独立生成。管理员运行域在实际启动时同步导入，并通过不重新导入配置的应用重启验证。
- 首次管理员脚本中的 `nohup` 在无控制终端环境退出，错误为 `can't detach from console`。改为明确重定向输入输出后直接后台启动，应用成功运行，后续重启和联网验证通过。
