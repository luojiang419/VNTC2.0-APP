# macOS 独立分发应用的钥匙串访问

## 表现

本地 ad-hoc 签名的 VNT macOS 4.8.43 设置远程访问密码时报 `PlatformException`，系统状态 `-34018`，提示 `A required entitlement isn't present`。远控运行时设置已先执行，随后 Flutter 密码缓存写入失败。

## 根因与适用范围

项目使用 `flutter_secure_storage 9.2.4` / `flutter_secure_storage_macos 3.1.3`，默认 macOS 选项 `useDataProtectionKeyChain: true`。当前独立分发安装没有可用于该钥匙串的签名权限，签名完整性校验通过也不等于具备钥匙串权限。

Apple 文档还说明 Data Protection Keychain 仅适用于用户登录上下文。VNT 为创建 TUN 以管理员身份运行，远程 SSH 的执行上下文不能替代桌面登录上下文；原生探针中普通 SSH 使用传统钥匙串仍返回 `-25308`，经 `launchctl asuser 501` 的 GUI 上下文则成功。

## 处理

对 macOS 显式使用 `MacOsOptions(useDataProtectionKeyChain: false)`，继续调用系统加密的文件式钥匙串。本项目没有跨应用共享密码的需求；不添加伪造的 Team ID、明文文件回退或忽略错误。Android 与 iOS 保持各自已有存储选项。

该参数名来自当前锁定的插件版本。更新插件时应依据新版本 API 和实际 Keychain 查询实现核对，不能直接复制其他主版本参数名。

## 实际验证

2026-11-29 在目标 macOS 14.8.9 真机：

- `Security.framework` 探针复现默认模式添加返回 `-34018`。
- UID 0 GUI 上下文中传统模式添加、读取、更新、删除均返回 0，值比较相等。
- 从实际 Pub 缓存编译 `FlutterSecureStorage.swift` 原插件，实现跨两个独立进程的写入、读取、更新、删除，全部通过。
- Windows 密码存储既有回归 5/5，通过相关 Dart 静态分析。

生产 Runner 重新编译和安装结果见 `VntcApp1.0/iOS编译与联网验证4.8.43.md` 中同步修复记录。

## 参考

- [Apple TN3137：On Mac keychain APIs and implementations](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains)
- [flutter_secure_storage 官方说明](https://github.com/juliansteenbakker/flutter_secure_storage/blob/develop/flutter_secure_storage/README.md)
