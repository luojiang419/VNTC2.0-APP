# Windows 聊天室 TCP 端口被排除

## 表现与根因

聊天室提示“消息监听未就绪”，日志显示绑定 `0.0.0.0:61019` 返回 Winsock `10013`。运行 `netsh interface ipv4 show excludedportrange protocol=tcp` 可查看 Windows 的 TCP 排除范围。本机的范围 `61001–61100` 包含 `61019`，使用 Dart 的真实套接字复现了该错误。UDP `61018` 可独立正常监听。

## 修复

Windows 上的聊天传输优先监听 TCP `61019`，绑定失败时尝试兼容端口 TCP `50019`。UDP `61018` 的在线状态报文携带实际 TCP 端口，便于对端找到当前监听地址。Windows 防火墙同步当前程序的 TCP 和 UDP 规则，备用端口启用时停用该程序的首选 TCP 规则。Android 保持原有入站端口策略。

## 验证

- 60 项聊天室测试通过，包含首选 TCP 端口被占用时备用端口收发、TCP 文本与附件传输、UDP 在线报文及其来源地址校验。
- Windows Release 构建通过。2026 年 11 月 18 日同步 `C:/Program Files/VNT App/data/app.so` 后，安装进程同时监听 TCP `50019` 和 UDP `61018`。两个端口的防火墙规则均生效，作用范围为当前 VNT 子网。
- TCP 本机连接成功。安装进程从三个 VNT 对端接收并处理聊天同步请求，VNT 核心服务保持运行。
