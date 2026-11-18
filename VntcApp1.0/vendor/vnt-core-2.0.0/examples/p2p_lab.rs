//! Runs the actual VNT core against an isolated NAT test network.
use anyhow::{Context, Result, bail};
use std::net::Ipv4Addr;
use std::time::{Duration, Instant};
use vnt_core::context::config::Config;
use vnt_core::core::{NetworkManager, RegisterResponse};
use vnt_core::utils::task_control::TaskGroupManager;

struct LabLogger;

impl log::Log for LabLogger {
    fn enabled(&self, metadata: &log::Metadata<'_>) -> bool {
        metadata.target().starts_with("vnt_core")
    }
    fn log(&self, record: &log::Record<'_>) {
        if self.enabled(record.metadata()) {
            eprintln!("{} {}", record.level(), record.args());
        }
    }
    fn flush(&self) {}
}

#[tokio::main(worker_threads = 2)]
async fn main() -> Result<()> {
    log::set_logger(&LabLogger).map_err(|_| anyhow::anyhow!("实验日志初始化失败"))?;
    log::set_max_level(log::LevelFilter::Debug);
    let args = std::env::args().skip(1).collect::<Vec<_>>();
    let [
        server,
        network_code,
        self_ip,
        peer_ip,
        deadline,
        tunnel_port,
        stun @ ..,
    ] = args.as_slice()
    else {
        bail!(
            "用法: p2p_lab <服务器> <网络编号> <本端虚拟IP> <对端虚拟IP> <期限秒> <UDP端口> <STUN地址...>"
        );
    };
    let self_ip: Ipv4Addr = self_ip.parse()?;
    let peer_ip: Ipv4Addr = peer_ip.parse()?;
    let deadline = Duration::from_secs(deadline.parse()?);
    let config = Config {
        server_addr: vec![server.parse().map_err(anyhow::Error::msg)?],
        network_code: network_code.clone(),
        device_id: self_ip.to_string(),
        device_name: self_ip.to_string(),
        tun_name: Some("vntlab0".to_string()),
        ip: Some(self_ip),
        udp_stun: stun.to_vec(),
        tcp_stun: vec![stun.first().context("缺少 STUN 地址")?.clone()],
        tunnel_port: Some(tunnel_port.parse()?),
        password: Some("isolated-lab-only".to_string()),
        ..Config::default()
    };
    let manager = TaskGroupManager::new();
    let (group, _guard) = manager.create_task()?;
    let mut client = NetworkManager::create_network(Box::new(config), group).await?;
    match client.register().await? {
        RegisterResponse::Success(network) => {
            client.start_tun().await?;
            client
                .set_tun_network_ip(network.ip, network.prefix_len)
                .await?;
        }
        RegisterResponse::Failed(error) => bail!("注册失败: {error:?}"),
    }
    let api = client.vnt_api();
    println!("READY {self_ip}");
    let start = Instant::now();
    let mut first_direct = None;
    let mut ping_on_direct = None;
    while start.elapsed() < deadline {
        if let Some(route) = api.find_route(&peer_ip).filter(|route| route.is_direct()) {
            if first_direct.is_none() {
                first_direct = Some((start.elapsed().as_millis(), route.route_key()));
                ping_on_direct = Some(
                    tokio::process::Command::new("ping")
                        .args(["-I", "vntlab0", "-c", "3", "-i", "0.2", "-W", "1"])
                        .arg(peer_ip.to_string())
                        .stdout(std::process::Stdio::null())
                        .stderr(std::process::Stdio::null())
                        .spawn()?,
                );
            }
        }
        tokio::time::sleep(Duration::from_millis(25)).await;
    }
    match first_direct {
        Some((ms, route)) => {
            let ping_ok = ping_on_direct.as_mut().unwrap().wait().await?.success();
            println!("DIRECT {ms} {} ping_ok={ping_ok}", route.addr());
        }
        None => println!("NO_DIRECT"),
    }
    Ok(())
}
