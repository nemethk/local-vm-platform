# Overview

Important files and scripts. For the commands, see
[COMMANDS-ANSIBLE.md](COMMANDS-ANSIBLE.md). "vind" is short for vCluster in Docker.

## Important files

| Path | Purpose | In Git |
|---|---|---|
| `ansible/inventories/local/hosts.yml` | VMs configured with Ansible, and their groups | No |
| `ansible/inventories/local/hosts.yml.example` | Template for `hosts.yml` | Yes |
| `.cache/inventory/local.json` | Addresses and users, from `make inventory` | No |
| `ansible/inventories/local/group_vars/` | Settings shared by a group of VMs | Yes |
| `ansible/roles/*/defaults/` | Default settings and versions | Yes |
| `kata/values.yaml` | Settings of Kata Containers on K3s | Yes |
| `vcluster/values.yaml` | Settings of every vCluster on K3s | Yes |
| `vcluster/clusters/` | Which vClusters run on each K3s cluster | Yes |
| `nixos/hosts/<name>/` | Configuration of one NixOS VM | Only the example, `nixos-01` |
| `nixos/flake.lock` | Exact NixOS package versions | Yes |
| `.cache/kubeconfig/` | Access to your clusters. Contains credentials | No |
| `.cache/known_hosts` | Trusted SSH host keys of the VMs | No |
| `local.mk` | Your SSH key | No |

## What each system can run

See the [support matrix](SUPPORT_MATRIX.md).

## Helper scripts

All are in `scripts/`. You don't run them yourself: `make` and the playbooks do.

| File | Purpose | Used by |
|---|---|---|
| `make_inventory.py` | Reads VM addresses from the provisioner | `make inventory` |
| `make_host_key.py` | Saves a VM's SSH host key as trusted | `make host-key` |
| `nixos_manager.sh` | Builds and deploys NixOS VMs | `make nixos` and the other NixOS commands |
| `nixos_vind_values.py` | Prepares the vCluster in Docker settings for NixOS | `nixos_manager.sh` |
| `vind_manager.sh` | Creates, upgrades or removes a vCluster in Docker; runs on the VM | `make vind`, `make nixos` |
| `k8s_smoke_test.sh` | Runs a test workload in a cluster | Every Kubernetes deployment |
| `kata_smoke_test.sh` | Checks on every node that a Kata pod runs in its own VM | `make kata` |
| `test_scripts.py` | Tests the Python scripts, and the checks on `TARGET`, `CLUSTER` and `CONFIRM` | `make test` |

Shell scripts mainly run other commands. Python scripts read, check or change data.
