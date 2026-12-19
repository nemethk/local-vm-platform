"""Record a VM's SSH host key in this project's known_hosts file.

A local libvirt VM is asked for its key through the QEMU guest agent, which
doesn't use the network. Otherwise the key is read over the network and you
confirm it by entering the fingerprint you got from the VM in another way.
"""
import argparse
import base64
import json
import os
import subprocess
import sys
from pathlib import Path

KEY_FILE = "/etc/ssh/ssh_host_ed25519_key.pub"


def parse_key(text):
    """Return "type key" from a public key line, without its comment."""
    fields = text.split()
    if len(fields) < 2 or fields[0] != "ssh-ed25519":
        raise ValueError("not an ed25519 public key")
    base64.b64decode(fields[1], validate=True)
    return " ".join(fields[:2])


def agent(name, command, **arguments):
    request = json.dumps({"execute": command, "arguments": arguments})
    result = subprocess.run(
        ["virsh", "-c", "qemu:///system", "qemu-agent-command", name, request],
        capture_output=True, text=True, check=True, timeout=30,
    )
    return json.loads(result.stdout)["return"]


def key_from_agent(name):
    """Return the key, or None if this way isn't available."""
    try:
        handle = agent(name, "guest-file-open", path=KEY_FILE, mode="r")
        try:
            data = agent(name, "guest-file-read", handle=handle, count=4096)
        finally:
            agent(name, "guest-file-close", handle=handle)
        return parse_key(base64.b64decode(data["buf-b64"]).decode())
    except (OSError, subprocess.SubprocessError, ValueError, KeyError):
        return None


def fingerprint(key):
    result = subprocess.run(
        ["ssh-keygen", "-lf", "-"], input=key + "\n",
        capture_output=True, text=True, check=True,
    )
    return result.stdout.split()[1]


def key_from_network(address, port):
    result = subprocess.run(
        ["ssh-keyscan", "-T", "10", "-t", "ed25519", "-p", str(port), address],
        capture_output=True, text=True, check=False,  # no answer is handled below
    )
    lines = [
        line for line in result.stdout.splitlines() if line and not line.startswith("#")
    ]
    if not lines:
        sys.exit(f"No SSH host key received from {address} port {port}.")
    key = parse_key(lines[0].split(maxsplit=1)[1])
    print("The guest agent isn't used for this VM. Get the fingerprint from the VM")
    print("without using the network, for example on its console:")
    print(f"  ssh-keygen -lf {KEY_FILE}")
    try:
        answer = input("Fingerprint (SHA256:...): ").strip()
    except (EOFError, KeyboardInterrupt):
        sys.exit("\nNothing was saved.")
    if answer != fingerprint(key):
        sys.exit("The fingerprint doesn't match the key on the network. Nothing was saved.")
    return key


def update(text, host, key):
    """Return (new file content, whether another key was replaced)."""
    lines = text.splitlines()
    old = [line for line in lines if line.split(" ", 1)[0] == host]
    kept = [line for line in lines if line.split(" ", 1)[0] != host]
    entry = f"{host} {key}"
    return "\n".join([*kept, entry]) + "\n", bool(old) and old != [entry]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("name")
    parser.add_argument("variables", help="output of ansible-inventory --host")
    parser.add_argument("known_hosts", type=Path)
    parser.add_argument("--no-agent", action="store_true",
                        help="don't ask a local VM: one with this name may be another VM")
    args = parser.parse_args()

    variables = json.loads(args.variables)
    address = variables.get("ansible_host")
    if not address:
        sys.exit(f'{args.name} has no address. For provisioned VMs, run "make inventory".')
    port = int(variables.get("ansible_port", 22))
    host = address if port == 22 else f"[{address}]:{port}"

    key = None if args.no_agent else key_from_agent(args.name)
    source = "guest agent"
    if key is None:
        key, source = key_from_network(address, port), "confirmed by you"

    os.umask(0o077)
    args.known_hosts.parent.mkdir(parents=True, exist_ok=True)
    old = args.known_hosts.read_text() if args.known_hosts.exists() else ""
    text, replaced = update(old, host, key)
    args.known_hosts.write_text(text)
    if replaced:
        print(f"Replaced a different key for {host}. Expected only if the VM was rebuilt.")
    print(f"{args.name}  {host}  {fingerprint(key)}  ({source})")


if __name__ == "__main__":
    main()
