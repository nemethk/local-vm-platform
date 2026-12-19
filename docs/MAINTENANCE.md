# Maintenance

Updating, rebuilding, removing and solving problems.

## Update

Change the version, then run the same deployment command again. Podman has no version
setting: it comes with the system's packages.

| | Ubuntu, Debian, Rocky, CentOS | NixOS |
|---|---|---|
| Docker | `docker_version` in `ansible/roles/docker/defaults/main.yml` | `make nixos-lock` |
| Podman | On the VM: `sudo apt update && sudo apt install --only-upgrade podman`, or `sudo dnf upgrade podman` | `make nixos-lock` |
| K3s | `k3s_version` and `k3s_sha256` in `ansible/roles/k3s/defaults/main.yml` | `make nixos-lock`; for a new minor version also `k3s_1_36` in `nixos/modules/k3s.nix` |
| Kata Containers | `kata_version` and `kata_chart_sha256` in `group_vars/all.yml`, and the image digests in `kata/values.yaml`. Updating hasn't been tested | The same |
| MicroShift | The versions and checksums in `ansible/roles/microshift/defaults/main.yml`. Updating hasn't been tested: rebuilding the VM is safer | Not available |
| vCluster on K3s | `vcluster_version` and `vcluster_cli_sha256` in `group_vars/all.yml` | The same |
| vCluster in Docker | The same two settings | `version` and `sha256` in `nixos/modules/vind.nix` |

- Update K3s one minor version at a time, and check that vCluster supports it.
- Keep the vCluster version the same for both: `make test` compares them.
- `make nixos-lock` updates all packages of every NixOS VM. Each VM gets them with its
  next `make nixos`.

## Go back

- **Docker:** set the old version and deploy again.
- **NixOS:** restore the old `nixos/flake.lock` from Git and deploy again.
- **K3s:** Kubernetes doesn't support going back to an older minor version. Rebuild the
  cluster instead.
- **vCluster:** delete it, on K3s including its namespace, and create it again with the old
  version.

## Remove

To remove Docker, Podman, K3s, Kata Containers or MicroShift, rebuild the VM. On NixOS, you
can remove Podman by deleting its settings and deploying again.

A vCluster can be deleted on its own. **Everything that runs in it is deleted**, so it needs
`CONFIRM`:

```bash
make vcluster-remove CLUSTER=k3s_lab NAME=dev CONFIRM=dev          # on K3s
make vind-remove TARGET=vm-1 NAME=demo CONFIRM=demo                # in Docker
make nixos-vind-remove TARGET=vm-1 NAME=demo CONFIRM=demo          # in Docker on NixOS
```

Do this before you delete its definition. On NixOS, `make nixos` creates it again until
the definition is gone.

On K3s, its namespace and storage volume remain, with the vCluster's data. A new vCluster with
the same name would use that volume again. **To delete the data as well**, delete the namespace
(on NixOS, the kubeconfig has the server's name, such as `vm-1.yaml`):

```bash
kubectl --kubeconfig .cache/kubeconfig/k3s_lab.yaml delete namespace vcluster-dev
```

## Rebuild a K3s node

K3s remembers every node, and refuses a rebuilt VM that joins again under the same
name. For an agent, remove the old node first. On NixOS, the kubeconfig has the server's
name, such as `vm-1.yaml`:

```bash
kubectl --kubeconfig .cache/kubeconfig/k3s_lab.yaml delete node vm-2
```

Then rebuild the VM, run `make inventory` and `make host-key` for it, and deploy again
with `make k3s`, or `make nixos` on NixOS.

The server holds the whole cluster. If you rebuild it, the cluster and its vClusters
are lost: rebuild the agents as well and deploy everything again.

## SSH host keys

Connections to unknown or changed host keys are refused. `make host-key` reads
the key through the QEMU guest agent, so it doesn't rely on the network.

Where the agent isn't available or refuses, and always with `ADDRESS=`, it asks for the
fingerprint instead. Get it from the VM's own console.

After a VM is rebuilt it has a new key: run `make host-key` again. If a key
changes and you didn't rebuild the VM, find out why first.

## Troubleshooting

| Message | What to do |
|---|---|
| `Host key verification failed` | `make host-key TARGET=<vm>` |
| `Permission denied (publickey)` | Check `SSH_KEY` in `local.mk` |
| `A cluster needs exactly one server, and all its nodes must be reachable` | Scroll up: a node failed an earlier check. Also check that the cluster has one server |
| `needs an operating system group` | Add the VM to `hosts.yml`, run `make inventory` |
| `skipped: stopped or no address yet` | Start the VM, then run `make inventory` |
| `has no range in /etc/subuid` (Podman) | Add a range for that user with `usermod`, as the message says |
| `A firewall is active` | Open the listed ports, then set `k3s_firewall_ready: true`, or `microshift_firewall_ready: true` for MicroShift |
| `kernel-modules-extra` can't be found (Rocky 10, CentOS 10) | The package for the running kernel is gone. Run `sudo dnf upgrade` on the VM, restart it and deploy again |
| MicroShift doesn't start | On the VM: `sudo journalctl -u microshift -u crio -n 100` |
| `The new configuration failed` (NixOS) | Restart the VM to go back, then fix the configuration |
| `lacks a signature by a trusted key` (NixOS) | The SSH user must be in `nix.settings.trusted-users` on the VM. VMs from the provisioner have this |
| `Gave up waiting for` (NixOS) | Read the error below it. For K3s, run `sudo journalctl -u k3s` on the VM |
| `Docker isn't running on this VM` (vind) | Run `sudo systemctl status docker` on the VM |
| `Check that every node has Kata` fails | An earlier installation failed, or a node was rebuilt, and Helm sees nothing to change. Run `helm --kubeconfig .cache/kubeconfig/<cluster>.yaml -n kube-system uninstall kata-deploy`, then `make kata` again |
| An agent never becomes ready after its VM was rebuilt | See [Rebuild a K3s node](#rebuild-a-k3s-node) |
| `was not completely created` (vind) | `make vind-remove`, then `make vind` again. On NixOS, `make nixos-vind-remove`, then `make nixos` |

If the smoke test fails, it shows the nodes, pods and events of the cluster. The
kubeconfig is already saved at that point, so you can look further with `kubectl`.
