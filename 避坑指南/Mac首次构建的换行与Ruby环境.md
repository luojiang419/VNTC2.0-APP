# Mac 首次构建的换行与 Ruby 环境

## Shell 归档换行

表现：Windows 工作区通过 Git 归档传到 Mac 后，执行 `scripts/export_macos_package.sh`，在第二行报 `set: pipefail: invalid option name`。

根因：归档中的脚本保留 CRLF，Bash 将行尾回车作为参数的一部分读取。

解决：在 Mac 的项目副本中将 `.sh` 文件的 `\r\n` 转成 `\n`，保留文件原权限。不要重新下载 SDK 或清空已解析的依赖。

验证：本次转换后打包脚本通过初始化、依赖解析，进入 CocoaPods 安装与 Xcode 原生构建。

## Bundler 与预加载 logger 冲突

表现：交互终端 `pod --version` 正常，但 VNT 打包脚本中 Flutter 报 CocoaPods installed but broken。用 `RUBYOPT=-rlogger pod --version` 可复现。

根因：Mac 的 CocoaPods 使用 Bundler 隔离环境，Gemfile 锁定 logger 1.7.0；打包脚本设置 `RUBYOPT=-rlogger`，在 Bundler 初始化前激活系统 Ruby 自带的 logger 1.3.0，导致 Gem::LoadError。

解决：这台 Mac 的 `~/.local/bin/pod` 入口在调用 Bundler 前设置 `RUBYOPT="-r$HOME/.local/share/cocoapods/ruby-sdk.rb"`，保留已有 Ruby SDK 头文件修正，由 Bundler 加载锁定的 logger。不要为此重装系统 Ruby 或清理全部 gem。

验证：`RUBYOPT=-rlogger pod --version` 返回 1.16.2；本次 macOS Release 的实际 `pod install` 成功，随后进入 Xcode 构建。

## Rust 版本以客户端自身配置为准

工作流环境变量 `RUST_VERSION=1.88.0` 不能代表主客户端实际编译版本。当前 `VntcApp1.0/rust/cargokit.yaml` 为 Debug、Release 明确指定 1.95.0，Cargokit 会自动安装并用该版本调用 Cargo。检查进程和配置确认实际工具链，避免仅依据 CI 顶层变量判断环境已全部就绪。

本轮完整部署记录见 `VntcApp1.0/Mac真机部署4.8.43.md`。

## 管理员启动脚本避免无终端的 nohup

表现：通过 AppleScript 管理员授权调用脚本，脚本返回已创建 PID，但应用立即退出，日志只有 `nohup: can't detach from console: Inappropriate ioctl for device`。

根因：管理员脚本没有可用的控制终端，macOS 的 `nohup` 在该执行上下文无法完成控制台脱离；成功创建后台 PID 不代表应用已启动。

解决：在非交互脚本中用应用可执行文件加后台 `&` 启动，并明确将标准输入接到 `/dev/null`、标准输出和错误输出接到日志文件。实际启动前先设置运行目录，避免配置与日志落到错误位置。

验证：移除该启动包装中的 `nohup` 后，实际进程以 UID 0 持续运行；客户端界面显示已连接，Windows 端识别正确设备名称，虚拟网段双向 ping 通过。应用重启后没有重新导入配置，仍能自动连接并通过双向通信验证。
