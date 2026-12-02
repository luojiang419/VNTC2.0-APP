from io import BytesIO
import os
from pathlib import Path

import pycdlib

app = Path(__file__).resolve().parents[2]
root = Path(os.environ.get("VNT_ANDROID_MULTI_LAB_DIR", app / "temp" / "android-multi-linux-vms")).resolve()
public_key = (root / "lab_ed25519.pub").read_text().strip()

for suffix, address, mac in [
    ("a", "192.168.171.21", "02:02:12:17:10:21"),
    ("b", "192.168.171.22", "02:02:12:17:10:22"),
]:
    hostname = f"vnt-android-linux-{suffix}"
    metadata = f"instance-id: {hostname}-20261202\nlocal-hostname: {hostname}\n"
    userdata = f"""#cloud-config
users:
  - name: vnttest
    shell: /bin/bash
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: true
    ssh_authorized_keys:
      - {public_key}
ssh_pwauth: false
"""
    network = f"""version: 2
ethernets:
  lab:
    match:
      macaddress: '{mac}'
    set-name: eth0
    dhcp4: false
    addresses:
      - {address}/24
"""
    iso = pycdlib.PyCdlib()
    iso.new(interchange_level=3, joliet=3, vol_ident="CIDATA")
    for iso_path, name, value in [
        ("/META_DAT.;1", "meta-data", metadata),
        ("/USER_DAT.;1", "user-data", userdata),
        ("/NETWORK.;1", "network-config", network),
    ]:
        data = value.encode()
        iso.add_fp(BytesIO(data), len(data), iso_path=iso_path, joliet_path=f"/{name}")
    iso.write(root / f"{suffix}-seed.iso")
    iso.close()
