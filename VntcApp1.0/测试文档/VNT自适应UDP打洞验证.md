# VNT 自适应 UDP 打洞设计与验证

## 目标

在现有 VNT P2P 协商中加入对规律端口映射的预测，优先提高两端均为目标相关 NAT 时的 UDP 直连率。继续使用现有 VNTS、STUN 配置和 VNT 数据路由。

## 设计

- 使用已有的第二个主 UDP socket，顺序向不同的 STUN 目标采样。每个样本校验响应来源、事务 ID 和 socket 索引。
- 常规 STUN 轮询保留在第一个主 UDP socket 上。预留第二个 socket 的初始映射，是为了防止 STUN 缓存端口混进同一组样本。增强采样观测到的映射也写回正常 NAT 信息。
- 三个样本的公网 IP 相同、相邻端口差一致时预测下一个端口。步长为零代表样本中的映射稳定。拒绝跳变、地址不一致和端口越界的预测。
- 保留 `PunchInfo` 原有字段，通过可选字段交换预测端点。老版本可以继续解析原消息。双方在短窗口内使用同一个 UDP socket 重试同一远端地址，避免改变目的端口时消耗新的 NAT 映射。
- 只有收到现有 VNT 协议验证并形成可用直连路由才算成功。预测无法使用或探测未成功时走既有打洞策略和中继路线。

## 验证口径

- 从基线提交 `c2d53ba` 和增强分支构建同一个 `p2p_lab` 实验入口。使用相同编译环境、依赖锁和 VNTS 版本。
- 在 Hyper-V 上使用两个 VNT 端点虚拟机和一个 NAT／STUN／VNTS 虚拟机，两端的私有网络通过独立虚拟交换机隔离。
- 双方在同一试验期限内均选中对端实验公网地址的直连路由，并能互通业务探测，计为一次公网 P2P 成功。中继可达单独计数。
- 对称 NAT 主试验采用配对 A/B，每对复用同一个拓扑与映射种子并重置 NAT 状态。显著提升定义为直连率增加至少 15 个百分点且双侧精确 McNemar 检验 `p < 0.05`。兼容性对照覆盖锥形 NAT、非规律端口映射和新旧客户端混合。

## 环境与复测

实验使用三台 Hyper-V Generation 2 虚拟机，Debian 12 云镜像，内核 `6.1.0-56-cloud-amd64`。系统镜像下载后按 Debian 发布的 SHA-512 清单校验。管理网为 `198.18.251.0/24`，A、B 和路由虚拟机分别使用尾号 11、12 和 13。A、B 的私有网分别为 `10.201.1.0/24` 和 `10.201.2.0/24`。客户端进程在只包含私有网卡的 `endpoint` 命名空间中运行，以排除经管理网直连。

路由虚拟机使用两个独立 NAT 命名空间和 Linux nftables/conntrack，使用 `192.0.0.9` 和 `192.0.0.10` 作为隔离实验网的出口地址。每个试验腿清除两个命名空间的 conntrack 记录。规则会丢弃发往 NAT 网关本身的未匹配 UDP 包，防止防火墙接收一个本应被丢弃的先到包，并让它抢占外部连接跟踪元组。STUN 和 VNTS 由路由虚拟机在实验 WAN 上提供，沿用已有 VNTS 发行包 `v4.8.41`。

复测脚本位于 `tool/p2p_lab/`。在 Linux 编译器环境运行 `bash tool/p2p_lab/build.sh c2d53ba <结果目录>`，将两个实验客户端复制到 A、B 的实验用户主目录。路由虚拟机安装 `nftables`、`conntrack` 和 Python 3，执行 `sudo python3 router.py setup` 后启动 `python3 router.py stun` 和 VNTS。VNTS 监听 `198.18.252.100:29872`，虚拟网段为 `10.26.0.0/24`。在 Windows 主机运行以下命令执行对照。

```powershell
python tool/p2p_lab/run.py --directory D:/tmp/vnt-p2p-lab-20261118 --scenario linear:linear --pairs 16 --start-seed 100 --deadline 7
```

试验输出记录每端选中路由、耗时和探测结果。每组包含 `trials.jsonl`、逐端日志和 `summary.json`。

## 正式验收

2026 年 11 月 18 日完成 38 组配对，共运行 76 次双端会话。每端从 `READY` 起观察 7 秒，基线和增强版交替先跑。两端均选中对方 NAT 出口并通过 ICMP 业务探测才计为直连。

| 对照场景 | 基线直连 | 增强版或混合版本直连 | 会话连通 |
| --- | ---: | ---: | --- |
| 双线性对称 NAT | 1/16 | 16/16 | 两版均为 16/16 |
| 双锥形 NAT | 4/4 | 4/4 | 两版均为 4/4 |
| 锥形 NAT ↔ 线性对称 NAT | 4/4 | 4/4 | 两版均为 4/4 |
| 双随机对称 NAT | 0/4 | 0/4 | 两版均为 4/4 |
| 直连 UDP 被阻断 ↔ 线性对称 NAT | 0/4 | 0/4 | 两版均为 4/4 |
| 锥形 NAT，A 新 B 旧 | 3/3 | 3/3 | 两版均为 3/3 |
| 锥形 NAT，A 旧 B 新 | 3/3 | 3/3 | 两版均为 3/3 |

主试验提高 **93.75 个百分点**，15 组从失败变为成功，0 组变为失败。双侧精确 McNemar 检验 `p = 0.00006103515625`，达到预设阈值。增强版 16 次成功会话中，两端日志均记录了预测探测成功。每次取较慢一端的就绪至直连时间，范围为 182–218 毫秒，中位数为 184 毫秒。另一次调试捕获了两端对应 NAT 元组的 conntrack `ASSURED` 状态，该次调试未纳入正式样本。

Windows 和 Linux 各通过 31 项 VNT 核心单元测试。Windows 应用 Rust 库通过 `cargo check`，该检查报告项目已有的 Flutter Rust Bridge `frb_expand` 及未使用函数警告。上述直连率适用于本实验拓扑和观察窗口。公网运营商 CGNAT、双重 NAT 和多个对端竞争映射的环境尚无实测数据。

原始结果保存在 `D:/tmp/vnt-p2p-lab-20261118/formal-*`，调试记录保存在 `pilot3`。实验 VNTS、基线和增强可执行文件分别保存在同一目录根目录的 `vnts2`、`p2p-baseline`、`p2p-adaptive`。

## Windows 本机同步状态

Windows Release 受管文件构建完成。暂存的 `rust_lib_vnt_app.dll` 可加载，并保留了安装版本的全部 28 个导出符号。新版 `vnt_service.exe --validate-config` 通过。两份文件位于 `D:/tmp/vnt-p2p-lab-20261118/windows-stage`。

2026 年 11 月 18 日 10:29（北京时间），应用户要求将这两个受管文件同步到 `C:/Program Files/VNT App`。替换前已备份旧文件并核对 SHA-256，备份位于 `D:/tmp/vnt-p2p-lab-20261118/windows-install-backup-20261118-102921`。同步后核对了两个安装文件的 SHA-256，并确认 VNT App 加载了新版 DLL。系统服务已恢复连接，虚拟 IP 为 `10.10.10.2`，配置版本与同步前一致。部署记录位于 `D:/tmp/vnt-p2p-lab-20261118/windows-deployment.json`。

[CODEX_LONG_TASK_CONTINUE_V3]
