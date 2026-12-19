import base64
import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import make_host_key
import make_inventory
import nixos_vind_values

KEY = "ssh-ed25519 " + base64.b64encode(b"a" * 51).decode()
OTHER = "ssh-ed25519 " + base64.b64encode(b"b" * 51).decode()


class Inventory(unittest.TestCase):
    def test_address_and_user(self):
        result, skipped = make_inventory.build({
            "vm-01": {"ip": ["192.0.2.5"], "ssh": ["ssh admin@192.0.2.5"]},
            "vm-02": {"ip": [], "ssh": []},
        })
        self.assertEqual(result, {"all": {"hosts": {
            "vm-01": {"ansible_host": "192.0.2.5", "ansible_user": "admin"}}}})
        self.assertEqual(skipped, ["vm-02"])

    def test_user_name_with_a_dot(self):
        result, _ = make_inventory.build({"vm-01": {"ip": ["192.0.2.5"], "ssh": ["ssh first.last@192.0.2.5"]}})
        self.assertEqual(result["all"]["hosts"]["vm-01"]["ansible_user"], "first.last")

    def test_no_vms(self):
        self.assertEqual(make_inventory.build({}), ({"all": {"hosts": {}}}, []))

    def test_rejects_unexpected_output(self):
        for vms in (
            {"vm-01": {"ip": ["nope"], "ssh": ["ssh admin@nope"]}},
            {"vm-01": {"ip": ["192.0.2.5"], "ssh": ["ssh -oX=1 admin@192.0.2.5"]}},
            {"vm-01": {"ip": ["192.0.2.5"], "ssh": ["ssh admin@192.0.2.6"]}},
            {"Bad Name": {"ip": ["192.0.2.5"], "ssh": ["ssh admin@192.0.2.5"]}},
        ):
            with self.subTest(vms), self.assertRaises(ValueError):
                make_inventory.build(vms)


class HostKey(unittest.TestCase):
    def test_parse_drops_comment(self):
        self.assertEqual(make_host_key.parse_key(KEY + " root@vm\n"), KEY)
        with self.assertRaises(ValueError):
            make_host_key.parse_key("ssh-rsa AAAA")

    def test_update(self):
        text, replaced = make_host_key.update("", "192.0.2.5", KEY)
        self.assertEqual((text, replaced), (f"192.0.2.5 {KEY}\n", False))
        self.assertEqual(make_host_key.update(text, "192.0.2.5", KEY), (text, False))
        text, replaced = make_host_key.update(text + f"192.0.2.50 {KEY}\n", "192.0.2.5", OTHER)
        self.assertTrue(replaced)
        self.assertEqual(text, f"192.0.2.50 {KEY}\n192.0.2.5 {OTHER}\n")

    def test_agent(self):
        data = {"buf-b64": base64.b64encode((KEY + " root@vm\n").encode()).decode()}
        with mock.patch.object(make_host_key, "agent", side_effect=[1000, data, {}]):
            self.assertEqual(make_host_key.key_from_agent("vm-01"), KEY)
        with mock.patch.object(make_host_key, "agent", side_effect=OSError):
            self.assertIsNone(make_host_key.key_from_agent("vm-01"))


class Vind(unittest.TestCase):
    def test_values(self):
        result = nixos_vind_values.values("192.0.2.5", {"port": 8443, "values": {
            "telemetry": {"enabled": True},
            "experimental": {"docker": {"ports": ["80:80"], "nodes": [{"name": "w"}]}},
        }})
        self.assertEqual(result["controlPlane"]["proxy"]["extraSANs"], ["192.0.2.5"])
        self.assertTrue(result["telemetry"]["enabled"])
        self.assertEqual(result["experimental"]["docker"], {
            "ports": ["8443:8443", "80:80"],
            "args": ["--restart=unless-stopped"],
            "nodes": [{"name": "w"}],
        })

    def test_same_version_for_ansible_and_nixos(self):
        root = Path(__file__).parent.parent
        ansible = (root / "ansible/inventories/local/group_vars/all.yml").read_text()
        nixos = (root / "nixos/modules/vind.nix").read_text()
        for variable, option in (("vcluster_version", "version"), ("vcluster_cli_sha256", "sha256")):
            self.assertEqual(
                re.findall(rf"^{variable}: (\S+)$", ansible, re.MULTILINE)[0],
                re.findall(rf'{option} = "([^"]+)"', nixos)[0],
            )


ROOT = Path(__file__).parent.parent
ANSIBLE = ROOT / ".venv/bin/ansible-playbook"


class MakeChecks(unittest.TestCase):
    """The checks in the Makefile that run before a deployment."""

    def check(self, target, accepted, **variables):
        # Without the settings of the "make test" that runs this.
        env = {k: v for k, v in os.environ.items() if not k.startswith(("MAKE", "MFLAGS"))}
        command = ["make", "-s", target, *(f"{k}={v}" for k, v in variables.items())]
        result = subprocess.run(command, cwd=ROOT, env=env, capture_output=True, text=True, check=False)
        with self.subTest(target, **variables):
            self.assertEqual(result.returncode == 0, accepted, result.stderr)

    def test_target(self):
        for value in ("vm-1", "ubuntu", "vm-1,vm-2"):
            self.check("need-target", True, TARGET=value)
        for value in ("", "all", "vm-1,all", "ungrouped", "vm*", "!vm-1", "vm-1;id"):
            self.check("need-target", False, TARGET=value)

    def test_one_target(self):
        self.check("need-one-target", True, TARGET="vm-1")
        self.check("need-one-target", False, TARGET="vm-1,vm-2")

    def test_cluster(self):
        self.check("need-cluster", True, CLUSTER="k3s_lab")
        for value in ("", "all", "ubuntu", "centos", "K3S", "a,b"):
            self.check("need-cluster", False, CLUSTER=value)

    def test_confirm(self):
        self.check("need-confirm", True, NAME="dev", CONFIRM="dev")
        self.check("need-confirm", False, NAME="dev")
        self.check("need-confirm", False, NAME="dev", CONFIRM="test")
        self.check("need-confirm", False, NAME="", CONFIRM="")


@unittest.skipUnless(ANSIBLE.exists(), "Ansible is missing")
class SingleVm(unittest.TestCase):
    def test_group_is_refused(self):
        """Stops before connecting, so the addresses don't have to exist."""
        inventory = """
lab:
  vars: {vind_clusters: [{name: demo, port: 8443}]}
  hosts: {vm-1: {ansible_host: 192.0.2.1}, vm-2: {ansible_host: 192.0.2.2}}
"""
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "hosts.yml"
            path.write_text(inventory)
            for playbook, extra in (
                ("microshift", []),
                ("vind", ["-e", "instance_name=demo"]),
                ("vind", ["-e", "instance_name=demo", "-e", "instance_state=absent"]),
            ):
                with self.subTest(playbook, extra=extra):
                    result = subprocess.run(
                        [ANSIBLE, "-i", path, "--limit", "lab", *extra, ROOT / f"ansible/playbooks/{playbook}.yml"],
                        env=os.environ | {"ANSIBLE_CONFIG": str(ROOT / "ansible/ansible.cfg")},
                        capture_output=True, text=True, check=False,
                    )
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("TARGET must be a single VM, not a group: vm-1, vm-2", result.stdout + result.stderr)
                    self.assertNotIn("Connect and read", result.stdout)


if __name__ == "__main__":
    unittest.main()
