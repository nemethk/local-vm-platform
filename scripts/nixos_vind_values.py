"""Print "name port values" for every vCluster in Docker of a NixOS VM.

Reads lab.vind.clusters as JSON on stdin. The argument is the VM's address. The
values are a base64-encoded vcluster.yaml, the same as ansible/playbooks/vind.yml
creates for other systems.
"""
import base64
import json
import sys
from typing import Any


def merge(base, extra) -> Any:
    """Merge nested settings; lists are joined."""
    if isinstance(base, dict) and isinstance(extra, dict):
        return base | {k: merge(base[k], v) if k in base else v for k, v in extra.items()}
    if isinstance(base, list) and isinstance(extra, list):
        return base + extra
    return extra


def values(address, cluster) -> dict[str, Any]:
    return merge({
        "controlPlane": {"proxy": {"extraSANs": [address]}},
        "telemetry": {"enabled": False},
        "experimental": {"docker": {
            "ports": [f"{cluster['port']}:8443"],
            "args": ["--restart=unless-stopped"],
        }},
    }, cluster["values"])


if __name__ == "__main__":
    for name, cluster in sorted(json.load(sys.stdin).items()):
        text = json.dumps(values(sys.argv[1], cluster), indent=2, sort_keys=True) + "\n"
        print(name, cluster["port"], base64.b64encode(text.encode()).decode())
