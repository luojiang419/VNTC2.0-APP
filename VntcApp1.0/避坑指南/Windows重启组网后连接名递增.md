# Windows 重启组网后连接名递增

## 表现与根因

同一组网配置反复启停后，Windows 可能显示带递增后缀的网络连接，组网通信仍然正常。旧的 Windows 建卡逻辑向 Wintun 提供了网卡名，却省略了请求的 GUID。Wintun 每次新建网卡时由系统随机选择 GUID，Windows 网络位置感知服务（NLA）会据此生成新的网络记录。

## 修复

在 `vnt-core/src/tun/general.rs` 的 Windows 分支，将最终的 `VNT-App-TUN-…` 名称按 ASCII 转为小写，以其 SHA-256 摘要前 16 字节构造 UUIDv8，再通过 `DeviceBuilder::device_guid` 传入。名称前缀、大小写规则和摘要算法共同决定已发布的网卡身份。后续版本需要沿用这套映射。各组网配置可以同时使用各自的网卡。

## 验证

从项目的 `rust` 目录，在 Windows x64 管理员 PowerShell 中运行：

```powershell
$env:PATH = (Resolve-Path ../windows/dlls/amd64).Path + ';' + $env:PATH
cargo test --locked -p vnt-core --lib windows_tun_tests -- --include-ignored
```

本次实测两项通过。单元测试固定默认网卡的预期 GUID，并检查名称大小写与不同配置的映射。驱动测试使用独立名称 `VNT-App-TUN-guid-regression`，连续三次创建并关闭网卡，每次按接口索引读取 Windows 的 `InterfaceGuid`，核对实际 GUID 与连接名。
