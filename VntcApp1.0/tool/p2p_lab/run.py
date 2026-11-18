"""Run paired VNT trials against the three isolated Hyper-V guests."""

import argparse
import concurrent.futures
import json
import math
from pathlib import Path
import re
import shlex
import subprocess
import time


SERVER = "tcp://198.18.252.100:29872"
STUN = [f"198.18.252.{i}:3478" for i in range(21, 25)]
NODES = (11, 12)
PUBLIC = ("192.0.0.10:", "192.0.0.9:")


class Lab:
    def __init__(self, directory, deadline, run_id):
        self.options = [
            "-i", str(directory / "lab_ed25519"),
            "-o", f"UserKnownHostsFile={directory / 'known_hosts'}",
            "-o", "StrictHostKeyChecking=yes",
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=5",
        ]
        self.directory = directory / run_id
        self.directory.mkdir()
        self.deadline = deadline
        self.run_id = run_id

    def ssh(self, node, command, timeout):
        return subprocess.run(
            ["ssh.exe", *self.options, f"lab@198.18.251.{node}", command],
            capture_output=True, text=True, encoding="utf-8", errors="replace",
            timeout=timeout,
        )

    def run_endpoint(self, index, version, network, port):
        local = f"10.26.0.{index + 2}"
        peer = f"10.26.0.{3 - index}"
        client = shlex.join([
            f"./p2p-{version}", SERVER, network, local, peer, str(self.deadline),
            str(port), *STUN,
        ])
        script = f"""
timeout {self.deadline + 8} {client} &
node=$!
(
    for i in $(seq 1 35); do
        if ip link show vntlab0 >/dev/null 2>&1; then break; fi
        sleep 0.1
    done
    if ping -I vntlab0 -c 4 -i 0.25 -W 1 -w 4 {peer} >/dev/null 2>&1; then
        echo CONNECTED
    fi
) &
traffic=$!
wait "$node"
status=$?
wait "$traffic"
exit "$status"
"""
        return self.ssh(NODES[index], f"sudo ip netns exec endpoint bash -c {shlex.quote(script)}",
                        self.deadline + 18)

    def trial(self, number, seed, scenario, version, executor):
        profile = self.ssh(13, shlex.join([
            "sudo", "python3", "router.py", "profile", "--a", scenario[0],
            "--b", scenario[1], "--seed", str(seed),
        ]), 10)
        if profile.returncode:
            raise RuntimeError(profile.stderr[:600])
        network = f"p2p-{self.run_id}-{number}"
        results = [
            executor.submit(self.run_endpoint, i, endpoint_version, network, 41000 + number % 9000)
            for i, endpoint_version in enumerate(version)
        ]
        endpoints = []
        for i, future in enumerate(results):
            result = future.result()
            (self.directory / f"{number:03}-{i}.log").write_text(
                f"{result.stdout}\n--- STDERR ---\n{result.stderr}", encoding="utf-8",
            )
            if not re.search(r"^READY ", result.stdout, re.M) or result.returncode:
                raise RuntimeError(f"试验 {number} 的节点 {i} 未正常完成，见对应日志")
            direct = re.search(r"^DIRECT (\d+) (\S+) ping_ok=true$", result.stdout, re.M)
            valid = bool(direct and direct.group(2).startswith(PUBLIC[i]))
            endpoints.append({
                "direct": valid,
                "direct_ms": int(direct.group(1)) if valid else None,
                "route": direct.group(2) if direct else None,
                "connected": valid or "CONNECTED" in result.stdout.splitlines(),
            })
        record = {
            "trial": number, "seed": seed, "scenario": scenario, "version": version,
            "direct": all(e["direct"] for e in endpoints),
            "connected": all(e["connected"] for e in endpoints), "endpoints": endpoints,
        }
        with (self.directory / "trials.jsonl").open("a", encoding="utf-8") as stream:
            print(json.dumps(record), file=stream)
        print(json.dumps(record), flush=True)
        return record


def exact_mcnemar(gained, lost):
    total = gained + lost
    return min(1.0, 2 * sum(math.comb(total, k) for k in range(min(gained, lost) + 1)) / 2**total)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", required=True, type=Path)
    parser.add_argument("--scenario", default="linear:linear")
    parser.add_argument("--pairs", type=int, default=16)
    parser.add_argument("--start-seed", type=int, default=100)
    parser.add_argument("--deadline", type=int, default=7)
    parser.add_argument("--candidate", default="adaptive:adaptive")
    parser.add_argument("--run-id", default=None)
    args = parser.parse_args()
    scenario = tuple(args.scenario.split(":"))
    candidate = tuple(args.candidate.split(":"))
    run_id = args.run_id or str(int(time.time()))[-9:]
    lab = Lab(args.directory.resolve(), args.deadline, run_id)
    versions = [("baseline", "baseline"), candidate]
    gained = lost = 0
    totals = [{"direct": 0, "connected": 0} for _ in versions]
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as executor:
        for pair in range(args.pairs):
            outcomes = {}
            for leg, order in enumerate((1, 0) if pair % 2 else (0, 1)):
                result = lab.trial(pair * 2 + leg, args.start_seed + pair, scenario,
                                   versions[order], executor)
                outcomes[order] = result["direct"]
                for field in ("direct", "connected"):
                    totals[order][field] += int(result[field])
            gained += int(outcomes[1] and not outcomes[0])
            lost += int(outcomes[0] and not outcomes[1])
    summary = {
        "scenario": scenario, "pairs": args.pairs, "candidate": candidate,
        "baseline": totals[0], "enhanced": totals[1], "gained": gained, "lost": lost,
        "mcnemar_p": exact_mcnemar(gained, lost),
    }
    (lab.directory / "summary.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(json.dumps(summary), flush=True)


if __name__ == "__main__":
    main()
