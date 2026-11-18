"""Configure an isolated two-NAT topology and serve local STUN bindings."""

import argparse
import random
import selectors
import socket
import struct
import subprocess


NAMES = ("lab-nat-a", "lab-nat-b")
PUBLIC = ("192.0.0.9", "192.0.0.10")
STUN = tuple(f"198.18.252.{n}" for n in range(21, 25))
VNTS = "198.18.252.100"


def run(*command, content=None):
    return subprocess.run(command, input=content, text=True, check=True)


def setup():
    for ip in (*STUN, VNTS):
        run("ip", "addr", "replace", f"{ip}/32", "dev", "lo")
    run("sysctl", "-qw", "net.ipv4.ip_forward=1")
    for i, (namespace, public) in enumerate(zip(NAMES, PUBLIC), 1):
        lan = f"lab{i + 1}"
        outer = f"labwan{i}"
        host = f"172.30.21.{4 * i + 1}"
        client = f"172.30.21.{4 * i + 2}"
        run("ip", "netns", "add", namespace)
        run("ip", "link", "set", lan, "netns", namespace)
        run("ip", "link", "add", outer, "type", "veth", "peer", "name", "wan", "netns", namespace)
        run("ip", "addr", "add", f"{host}/30", "dev", outer)
        run("ip", "link", "set", outer, "up")
        run("ip", "route", "add", f"{public}/32", "via", client, "dev", outer)
        ns = ("ip", "netns", "exec", namespace)
        run(*ns, "ip", "link", "set", "lo", "up")
        run(*ns, "ip", "addr", "replace", f"10.201.{i}.1/24", "dev", lan)
        run(*ns, "ip", "link", "set", lan, "up")
        run(*ns, "ip", "addr", "add", f"{client}/30", "dev", "wan")
        run(*ns, "ip", "addr", "add", f"{public}/32", "dev", "wan")
        run(*ns, "ip", "link", "set", "wan", "up")
        run(*ns, "ip", "route", "replace", "default", "via", host, "dev", "wan")
        run(*ns, "sysctl", "-qw", "net.ipv4.ip_forward=1")
        run(*ns, "sysctl", "-qw", "net.ipv4.conf.all.rp_filter=0")


def ports_for(mode, seed):
    rng = random.Random(seed)
    base = rng.randrange(18000, 38000)
    if mode == "linear":
        step = rng.choice((1, 2, 3, 5, 7))
        return [base + index * step for index in range(1600)]
    if mode == "random":
        return rng.sample(range(10240, 65536), 1600)
    return []


def profile(a, b, seed):
    for index, (namespace, public, mode) in enumerate(zip(NAMES, PUBLIC, (a, b)), 1):
        lan = f"lab{index + 1}"
        extra = ""
        ports = ports_for(mode, seed * 2 + index)
        if ports:
            # The allocator advances once per new conntrack tuple across
            # all sockets behind this NAT.
            values = ", ".join(f"{i} : {port}" for i, port in enumerate(ports))
            extra = (
                f'iifname "{lan}" oifname "wan" ip protocol udp '
                f"snat to {public} : numgen inc mod {len(ports)} map {{ {values} }}"
            )
        other = PUBLIC[2 - index]
        blocked = (
            f'iifname "wan" ip saddr {other} ip protocol udp drop\n'
            f'iifname "{lan}" ip daddr {other} ip protocol udp drop'
            if mode == "blocked"
            else ""
        )
        rules = f'''
flush ruleset
table ip lab {{
    chain input {{
        type filter hook input priority filter; policy accept;
        iifname "wan" ip protocol udp drop
    }}
    chain forward {{
        type filter hook forward priority filter; policy drop;
        {blocked}
        ct state established,related accept
        iifname "{lan}" oifname "wan" ip daddr {{ {", ".join((*STUN, VNTS, *PUBLIC))} }} accept
    }}
    chain postrouting {{
        type nat hook postrouting priority srcnat; policy accept;
        {extra}
        iifname "{lan}" oifname "wan" snat to {public}
    }}
}}
'''
        ns = ("ip", "netns", "exec", namespace)
        run(*ns, "conntrack", "-F")
        run(*ns, "nft", "-f", "-", content=rules)


def serve_stun():
    selector = selectors.DefaultSelector()
    for ip, port in [*((ip, 3478) for ip in STUN), (STUN[2], 19302)]:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.bind((ip, port))
        selector.register(sock, selectors.EVENT_READ)
    while True:
        for key, _ in selector.select():
            sock = key.fileobj
            request, remote = sock.recvfrom(1024)
            if len(request) < 20 or request[:2] != b"\x00\x01":
                continue
            attr = struct.pack("!HHBBH4s", 1, 8, 0, 1, remote[1], socket.inet_aton(remote[0]))
            response = struct.pack("!HH", 0x0101, len(attr)) + request[4:20] + attr
            sock.sendto(response, remote)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("setup", "profile", "stun"))
    parser.add_argument("--a", default="linear", choices=("linear", "cone", "random", "blocked"))
    parser.add_argument("--b", default="linear", choices=("linear", "cone", "random", "blocked"))
    parser.add_argument("--seed", type=int, default=0)
    args = parser.parse_args()
    if args.command == "setup":
        setup()
    elif args.command == "profile":
        profile(args.a, args.b, args.seed)
    else:
        serve_stun()
