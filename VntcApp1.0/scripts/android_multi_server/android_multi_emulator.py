import json
import os
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

APP = Path(__file__).resolve().parents[2]
DEFAULT_SDK = Path(os.environ.get("LOCALAPPDATA", str(Path.home()))) / "Android" / "Sdk"
ANDROID_SDK = Path(os.environ.get("ANDROID_HOME", DEFAULT_SDK))
ADB = os.environ.get("ANDROID_ADB", str(ANDROID_SDK / "platform-tools" / ("adb.exe" if os.name == "nt" else "adb")))
DEVICE = os.environ.get("ANDROID_SERIAL", "emulator-5556")
PACKAGE = "top.wherewego.vnt_app"


def adb(*args, data=None, check=True):
    result = subprocess.run([str(ADB), "-s", DEVICE, *args], input=data,
                            capture_output=True, check=check)
    return result.stdout.decode("utf8", "replace").strip()


def seed(count):
    configs = []
    for name, host, port, ip, route in [
        ("A", "192.168.171.21", 29982, "10.84.10.8", "172.21.30.0/24,10.84.10.5"),
        ("B", "192.168.171.22", 29983, "10.84.20.8", "172.21.31.0/24,10.84.20.5"),
        ("C", "192.168.171.21", 29984, "10.84.10.9", ""),
    ][:count]:
        configs.append(json.dumps({
            "itemKey": f"android-multi-{name}", "config_name": f"VNTS-{name}",
            "device_id": f"android-multi-device-{name}", "name": f"Android-{name}",
            "server_address": f"quic://{host}:{port}", "ip": ip,
            "network_code": f"android-multi-test-{name}", "mtu": 1400,
            "no_punch": True,
            "in_ips": [route] if route else [],
            "out_ips": [route.split(",")[0]] if route else [],
        }))
    prefs = ET.Element("map")
    values = {
        "data-key": "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu!" + json.dumps(configs),
        "data-key-native": json.dumps(configs),
        "default-key": "android-multi-A",
    }
    for name, value in values.items():
        ET.SubElement(prefs, "string", name=f"flutter.{name}").text = value
    adb("shell", "am", "force-stop", PACKAGE)
    adb("shell", "run-as", PACKAGE, "mkdir", "-p", "shared_prefs")
    prefs_file = APP / "temp" / "android-multi-prefs.xml"
    prefs_file.parent.mkdir(exist_ok=True)
    prefs_file.write_bytes(ET.tostring(prefs, encoding="utf-8", xml_declaration=True))
    adb("push", str(prefs_file), "/data/local/tmp/android-multi-prefs.xml")
    adb("shell", f"run-as {PACKAGE} cp /data/local/tmp/android-multi-prefs.xml shared_prefs/FlutterSharedPreferences.xml")
    adb("shell", "pm", "grant", PACKAGE, "android.permission.POST_NOTIFICATIONS")


def screen():
    dump = adb("shell", "uiautomator", "dump", "/data/local/tmp/android-multi-screen.xml")
    if "dumped" not in dump:
        raise RuntimeError(dump)
    xml = adb("shell", "cat", "/data/local/tmp/android-multi-screen.xml")
    return ET.fromstring(xml).iter("node")


def tap(label):
    for node in screen():
        if label in (node.get("text"), node.get("content-desc")):
            x0, y0, x1, y1 = map(int, re.findall("[0-9]+", node.get("bounds")))
            adb("shell", "input", "tap", str((x0+x1)//2), str((y0+y1)//2))
            print("TAP", label, node.get("bounds"))
            return
    raise SystemExit(f"可见控件未找到 {label}")


if __name__ == "__main__":
    match sys.argv[1:]:
        case ["seed", count]:
            seed(int(count))
        case ["start"]:
            print(adb("shell", "am", "start", "-n", PACKAGE + "/.MainActivity"))
        case ["screen"]:
            for node in screen():
                label = node.get("text") or node.get("content-desc")
                if label:
                    print(label, node.get("bounds"))
        case ["tap", label]:
            tap(label)
