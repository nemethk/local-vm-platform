"""Turn "terraform output -json vms" (stdin) into an Ansible inventory file.

nixos_manager.sh reads the same file. Only addresses and SSH users are written.
Groups belong in hosts.yml.
"""
import ipaddress
import json
import os
import re
import sys
from pathlib import Path

NAME = re.compile(r"[a-z]([a-z0-9-]{0,61}[a-z0-9])?")
SSH = re.compile(r"ssh ([A-Za-z0-9_][A-Za-z0-9_.-]*)@(\S+)")


def build(vms):
    """Return (inventory, names of VMs without an address)."""
    hosts, skipped = {}, []
    for name, vm in sorted(vms.items()):
        if not NAME.fullmatch(name):
            raise ValueError(f"unexpected VM name: {name!r}")
        if not vm["ip"]:
            skipped.append(name)
            continue
        address = str(ipaddress.ip_address(vm["ip"][0]))
        # The provisioner exposes the user only inside its ssh command.
        match = SSH.fullmatch(vm["ssh"][0])
        if not match or match[2] != address:
            raise ValueError(f"unexpected ssh command for {name}: {vm['ssh'][0]!r}")
        hosts[name] = {"ansible_host": address, "ansible_user": match[1]}
    return {"all": {"hosts": hosts}}, skipped


def main():
    target = Path(sys.argv[1])
    try:
        inventory, skipped = build(json.load(sys.stdin))
    except (ValueError, KeyError, IndexError, TypeError, AttributeError) as error:
        sys.exit(f"Can't read the provisioner's output: {error!r}")
    os.umask(0o077)
    target.parent.mkdir(parents=True, exist_ok=True)
    part = target.with_suffix(".part")
    part.write_text(json.dumps(inventory, indent=2) + "\n")
    part.replace(target)
    for name, host in inventory["all"]["hosts"].items():
        print(f"{name}  {host['ansible_user']}@{host['ansible_host']}")
    for name in skipped:
        print(f"{name}  skipped: stopped or no address yet", file=sys.stderr)
    print(f"{len(inventory['all']['hosts'])} VM(s) written to {target}")


if __name__ == "__main__":
    main()
