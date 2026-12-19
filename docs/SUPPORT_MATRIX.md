# Support matrix

What runs on which system.

| | Docker | Podman | K3s | Kata on K3s | MicroShift | vCluster on K3s | vCluster in Docker |
|---|---|---|---|---|---|---|---|
| Ubuntu 24.04 | Yes | Yes | Yes | Yes | Yes | Yes | Yes |
| Ubuntu 26.04 | Yes | Yes | Yes | Yes | Yes | Yes | Yes |
| Debian 13 | Yes | Yes | Yes | Yes | Yes | Yes | Yes |
| Rocky 9 | Yes | Yes | Yes | Yes | Yes | Yes | Yes |
| Rocky 10 | Yes | Yes | Yes | Yes | Yes | Yes | Yes |
| CentOS Stream 9 | Yes | Yes | Yes | Yes | Yes | Yes | Yes |
| CentOS Stream 10 | Yes | Yes | Yes | Yes | Yes | Yes | Yes |
| NixOS 26.11 | Yes | Yes | Yes | Yes | No | Yes | Yes |

- "Yes" means that the code supports it.
- K3s can have one server and several agents. MicroShift runs on one node only.
- There is no NixOS package for MicroShift.
- Full OKD isn't supported: one node needs 16 GB of memory.

## How each part is deployed

| | Ubuntu, Debian, Rocky, CentOS | NixOS | Install first |
|---|---|---|---|
| Docker | `make docker` | `make nixos` | |
| Podman | `make podman` | `make nixos` | |
| K3s | `make k3s` | `make nixos` | |
| Kata on K3s | `make kata` | `make nixos`, then `make kata` | K3s |
| vCluster on K3s | `make vcluster` | `make vcluster` | K3s |
| vCluster in Docker | `make vind` | `make nixos` | Nothing: it installs Docker itself |
| MicroShift | `make microshift` | Not supported | |

Use a separate VM for each of these:

- Docker, with or without vCluster in Docker
- Podman
- K3s, with or without Kata and vCluster on K3s
- MicroShift: the deployment refuses a VM that has K3s or Docker

## VM images

From [local-vm-provisioner](https://github.com/nemethk/local-vm-provisioner). VMs created
another way work too.

| System | Image |
|---|---|
| Ubuntu 24.04 | `ubuntu24` |
| Ubuntu 26.04 | `ubuntu26` |
| Debian 13 | `debian13` |
| Rocky 9 | `rocky9` |
| Rocky 10 | `rocky10` |
| CentOS Stream 9 | `centos9` |
| CentOS Stream 10 | `centos10` |
| NixOS 26.11 | `nixos2611`, built with `make image` |

Every image has been started as a VM and reached over SSH.

All images are for x86_64. Kata also needs nested virtualization on the workstation.
