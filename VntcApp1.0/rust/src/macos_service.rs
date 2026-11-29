use std::collections::HashMap;
use std::fs::{self, Permissions};
use std::future::Future;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::fs::{chown, PermissionsExt};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::PathBuf;
use std::pin::Pin;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

use anyhow::{bail, Context};
use serde::Deserialize;
use serde_json::{json, Value};

use crate::api::vnt_api::{
    init_log_with_path, RustConnectInfo, RustDeviceConfig, RustErrorInfo, RustHandshakeInfo,
    RustRegisterInfo, VntApi, VntConfig, VntEventSink,
};

const BUILD_ID: &str = "mac-service-v1";
const SERVICE_ROOT: &str = "/Library/Application Support/VNTC/Service";

#[derive(Clone)]
struct EventSink(Arc<Mutex<Value>>);

impl VntEventSink for EventSink {
    fn emit_success(&self) {
        self.0.lock().unwrap()["connectionState"] = json!("connected");
    }
    fn emit_connect(&self, info: RustConnectInfo) {
        let mut state = self.0.lock().unwrap();
        state["connectionState"] = json!("connecting");
        state["connectTarget"] = json!(info.address);
    }
    fn emit_handshake(&self, _info: RustHandshakeInfo) {}
    fn emit_register(&self, info: RustRegisterInfo) {
        self.0.lock().unwrap()["virtualIp"] = json!(info.virtual_ip);
    }
    fn emit_error(&self, info: RustErrorInfo) {
        self.0.lock().unwrap()["lastError"] = json!(info.msg);
    }
    fn request_android_vpn_fd(
        &self,
        _info: RustDeviceConfig,
    ) -> Pin<Box<dyn Future<Output = anyhow::Result<u32>> + Send + '_>> {
        Box::pin(async { bail!("macOS 服务不使用 Android VPN fd") })
    }
}

struct Connection {
    api: VntApi,
    sink: EventSink,
}

impl Connection {
    fn snapshot(&self, key: &str) -> Value {
        let api = &self.api;
        let current = api.current_device();
        let peers = api.device_list();
        let peer_nat: serde_json::Map<String, Value> = peers
            .iter()
            .filter_map(|peer| {
                api.peer_nat_info(&peer.virtual_ip)
                    .map(|nat| (peer.virtual_ip.clone(), json!(nat)))
            })
            .collect();
        let mut snapshot = self.sink.0.lock().unwrap().clone();
        snapshot["serviceState"] = json!("running");
        snapshot["configKey"] = json!(key);
        snapshot["virtualIp"] = json!(current.virtual_ip);
        snapshot["connectTarget"] = json!(current.connect_server);
        snapshot["connectionState"] = json!(if current.status == "Online" {
            "connected"
        } else {
            "connecting"
        });
        snapshot["network"] = json!({
            "currentDevice": current, "peers": peers, "routes": api.route_list(),
            "natInfo": api.nat_info(), "peerNat": peer_nat,
            "diagnostics": api.p2p_diagnostics(),
            "upStream": api.up_stream(), "downStream": api.down_stream(),
            "traffic": api.stream_all().into_iter().map(|(ip, tx, rx)|
                (ip, tx.to_string(), rx.to_string())).collect::<Vec<_>>()
        });
        snapshot
    }
}

struct Service {
    connections: HashMap<String, Connection>,
    configurations: HashMap<String, Value>,
    state_file: PathBuf,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Request {
    id: String,
    command: String,
    #[serde(default)]
    config_key: String,
    configuration: Option<Value>,
}

impl Service {
    fn start(&mut self, key: &str, configuration: Value) -> anyhow::Result<Value> {
        if let Some(connection) = self.connections.get(key) {
            return Ok(connection.snapshot(key));
        }
        let config: VntConfig = serde_json::from_value(configuration.clone())?;
        let sink = EventSink(Arc::new(Mutex::new(json!({"lastError":""}))));
        let api = VntApi::new_with_sink(config, sink.clone())?;
        let connection = Connection { api, sink };
        let snapshot = connection.snapshot(key);
        self.connections.insert(key.into(), connection);
        self.configurations.insert(key.into(), configuration);
        self.save()?;
        Ok(snapshot)
    }

    fn save(&self) -> anyhow::Result<()> {
        let temporary = self.state_file.with_extension("tmp");
        fs::write(&temporary, serde_json::to_vec(&self.configurations)?)?;
        fs::rename(temporary, &self.state_file)?;
        Ok(())
    }

    fn handle(&mut self, request: &Request) -> anyhow::Result<Value> {
        match request.command.as_str() {
            "ping" => Ok(json!({"buildId":BUILD_ID})),
            "start" => self.start(
                &request.config_key,
                request.configuration.clone().context("缺少组网配置")?,
            ),
            "status" => Ok(self
                .connections
                .get(&request.config_key)
                .map(|connection| connection.snapshot(&request.config_key))
                .unwrap_or_else(
                    || json!({"serviceState":"running","connectionState":"disconnected"}),
                )),
            "list" => Ok(json!({"connections":self.connections.iter()
                .map(|(key, connection)| connection.snapshot(key)).collect::<Vec<_>>()})),
            "stop" => {
                if let Some(connection) = self.connections.remove(&request.config_key) {
                    connection.api.stop();
                }
                self.configurations.remove(&request.config_key);
                self.save()?;
                Ok(json!({"stopped":true}))
            }
            _ => bail!("不支持的组网服务请求"),
        }
    }
}

fn handle_client(mut stream: UnixStream, service: &Mutex<Service>) -> anyhow::Result<()> {
    stream.set_read_timeout(Some(Duration::from_secs(10)))?;
    let mut line = String::new();
    BufReader::new(&stream).read_line(&mut line)?;
    let request: Request = serde_json::from_str(&line)?;
    let result = service.lock().unwrap().handle(&request);
    let response = match result {
        Ok(result) => json!({"id":request.id,"ok":true,"result":result}),
        Err(error) => json!({"id":request.id,"ok":false,"error":format!("{error:#}")}),
    };
    writeln!(stream, "{response}")?;
    Ok(())
}

pub fn run() -> anyhow::Result<()> {
    if std::env::args().any(|arg| arg == "--build-id") {
        println!("{BUILD_ID}");
        return Ok(());
    }
    let uid: u32 = std::env::args()
        .nth(1)
        .context("缺少授权用户 UID")?
        .parse()?;
    let root = PathBuf::from(SERVICE_ROOT);
    fs::create_dir_all(&root)?;
    fs::set_permissions(&root, Permissions::from_mode(0o700))?;
    init_log_with_path(
        root.join("logs").to_string_lossy().into(),
        root.join("active.json").to_string_lossy().into(),
    )?;
    let state_file = root.join("active.json");
    let saved: HashMap<String, Value> = if state_file.exists() {
        serde_json::from_slice(&fs::read(&state_file)?)?
    } else {
        HashMap::new()
    };
    let service = Arc::new(Mutex::new(Service {
        connections: HashMap::new(),
        configurations: saved.clone(),
        state_file,
    }));
    let socket = format!("/var/run/top.wherewego.vnt-{uid}.sock");
    if std::path::Path::new(&socket).exists() {
        fs::remove_file(&socket)?;
    }
    let listener = UnixListener::bind(&socket)?;
    chown(&socket, Some(uid), None)?;
    fs::set_permissions(&socket, Permissions::from_mode(0o600))?;
    let restore = service.clone();
    thread::spawn(move || {
        for (key, configuration) in saved {
            if let Err(error) = restore.lock().unwrap().start(&key, configuration) {
                log::error!("恢复组网失败: {error:#}");
            }
        }
    });
    for stream in listener.incoming() {
        let stream = stream?;
        let service = service.clone();
        thread::spawn(move || {
            if let Err(error) = handle_client(stream, &service) {
                log::error!("本地服务请求失败: {error:#}");
            }
        });
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stopping_one_network_preserves_other_persisted_networks() {
        let directory = std::env::temp_dir().join(format!("vnt-service-{}", std::process::id()));
        fs::create_dir_all(&directory).unwrap();
        let state_file = directory.join("active.json");
        let mut service = Service {
            connections: HashMap::new(),
            configurations: HashMap::from([
                ("first".into(), json!({"token":"private-first"})),
                ("second".into(), json!({"token":"private-second"})),
            ]),
            state_file: state_file.clone(),
        };
        let stop: Request =
            serde_json::from_value(json!({"id":"1","command":"stop","configKey":"first"})).unwrap();
        assert_eq!(service.handle(&stop).unwrap()["stopped"], true);
        let saved: Value = serde_json::from_slice(&fs::read(&state_file).unwrap()).unwrap();
        assert!(saved.get("first").is_none());
        assert_eq!(saved["second"]["token"], "private-second");
        let status: Request = serde_json::from_value(json!({"id":"2","command":"list"})).unwrap();
        assert!(!service
            .handle(&status)
            .unwrap()
            .to_string()
            .contains("private-second"));
        fs::remove_dir_all(directory).unwrap();
    }
}
