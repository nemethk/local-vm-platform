import base64
import re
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


if __name__ == "__main__":
    unittest.main()
