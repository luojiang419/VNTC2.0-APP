import json
import os
from pathlib import Path
import subprocess
import tarfile
from concurrent.futures import ThreadPoolExecutor

app = Path(__file__).resolve().parents[2]
root = Path(os.environ.get("VNT_ANDROID_MULTI_LAB_DIR", app / "temp" / "android-multi-linux-vms")).resolve()
dist = Path(os.environ.get("VNT_ANDROID_MULTI_DIST_DIR", app.parent / "dist" / "releases")).resolve()
server = dist / "v4.8.41/linux-server-inspection/vnts2-4.8.41-linux-x86_64/vnts2"
bundle = dist / "v4.8.43-local/VNTC_Linux_WebUI_4.8.43_ubuntu24.04_x86_64.tar.gz"
client = root / "vntc-linux-webui"
if not client.exists():
    with tarfile.open(bundle) as archive:
        entry = next(x for x in archive.getmembers() if x.name.endswith("/vntc-linux-webui"))
        client.write_bytes(archive.extractfile(entry).read())

options = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=10",
           "-o", "StrictHostKeyChecking=yes", "-o", f"UserKnownHostsFile={root / 'known_hosts'}",
           "-i", str(root / "lab_ed25519")]


def deploy(letter, host, overlay, port, external):
    target = f"vnttest@{host}"
    ssh = ["ssh", *options, target]
    work = root / letter
    work.mkdir(exist_ok=True)
    for name, p in [("server", port)] + ([("conflict", 29984)] if letter == "A" else []):
        (work / (name + ".toml")).write_text(f"""tcp_bind = "{host}:{p}"
quic_bind = "{host}:{p}"
network = "{overlay}.0/24"
white_list = []
lease_duration = 86400
persistence = false
[custom_nets]
""")
    (work / "config.json").write_text(json.dumps({
        "auto_start": True,
        "web": {"listen": "127.0.0.1", "port": 18080, "access_token": None},
        "vnt": {
            "server_addresses": [f"quic://{host}:{port}"],
            "network_code": f"android-multi-test-{letter}", "device_id": f"linux-peer-{letter}",
            "device_name": f"Linux-{letter}", "tun_name": "vnt0",
            "virtual_ip": f"{overlay}.5", "mtu": 1400,
            "output_routes": [f"{external}.0/24"], "udp_stun": [], "tcp_stun": [],
        },
    }))
    subprocess.run(["scp", *options, str(server), str(client), *map(str, work.glob("*.toml")),
                    str(work / "config.json"), f"{target}:"], check=True)
    script = f"""set -eu
sudo systemctl stop vnts-test vnts-conflict vntc-test vnt-http 2>/dev/null || true
sudo systemctl reset-failed vnts-test vnts-conflict vntc-test vnt-http 2>/dev/null || true
chmod +x vnts2 vntc-linux-webui
sudo systemd-run --collect --unit=vnts-test --property=WorkingDirectory=/home/vnttest /home/vnttest/vnts2 -c /home/vnttest/server.toml
{"sudo systemd-run --collect --unit=vnts-conflict --property=WorkingDirectory=/home/vnttest /home/vnttest/vnts2 -c /home/vnttest/conflict.toml" if letter == "A" else ""}
sleep 1
sudo ip addr replace {external}.5/32 dev lo
ldd -v ./vntc-linux-webui | grep 'not found' || true
sudo systemd-run --collect --unit=vntc-test --property=WorkingDirectory=/home/vnttest /home/vnttest/vntc-linux-webui --config /home/vnttest/config.json
sudo systemd-run --collect --unit=vnt-http --property=WorkingDirectory=/home/vnttest /usr/bin/python3 -m http.server 18081
sudo ss -lntup
"""
    completed = subprocess.run([*ssh, "bash -s"], input=script.encode(),
                               capture_output=True)
    print(letter, completed.stdout.decode("utf8", "replace"),
          completed.stderr.decode("utf8", "replace"))
    completed.check_returncode()


cases = [("A", "192.168.171.21", "10.84.10", 29982, "172.21.30"),
         ("B", "192.168.171.22", "10.84.20", 29983, "172.21.31")]
with ThreadPoolExecutor() as pool:
    list(pool.map(lambda args: deploy(*args), cases))
