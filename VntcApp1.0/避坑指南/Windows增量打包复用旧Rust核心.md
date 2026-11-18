# Windows 增量打包复用旧 Rust 核心

## 表现与根因

Windows 构建和打包都能成功，安装包版本也已更新，但 ZIP 和安装器载荷内的 `rust_lib_vnt_app.dll` 仍来自旧构建。CMake 原先监控 `rust/src`，其 vendored 路径指向 `rust/vendor`。项目实际使用的是同级 `vendor/`，修改其中的 Rust 源码或 Protobuf 定义时没有触发插件 DLL 重新打包。

## 处理与核验

把 `vnt-core` 和 `tun-rs` 的实际源码、构建脚本和依赖清单加入 CMake 依赖。在生成便携包前校验 Flutter 输出 DLL 和 Cargo Release DLL 的 SHA-256。两者不同时，打包中止。

4.8.43 重打包后，已核对 ZIP 和安装器暂存载荷内的 Rust DLL、系统服务程序与同次 Cargo 构建逐字节一致。两个二进制都包含新增的 P2P 自适应探测实现。便携包 CRC、安装包和便携包 SHA-256 均通过验收。
