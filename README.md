# Local VM Platform

Prepares a container and Kubernetes platform on existing virtual machines: Docker,
Podman, K3s, Kata Containers, MicroShift and vCluster. Ubuntu, Debian, Rocky Linux
and CentOS Stream are set up with Ansible, NixOS with its own native configuration.

It works with VMs from
[local-vm-provisioner](https://github.com/nemethk/local-vm-provisioner) and with any
other VM you can reach over SSH. Applications that run on the platform, and tools such
as Flux that deploy them, belong in other repositories.

**Status:**

- **On lab VMs:** Docker on Ubuntu and NixOS, and K3s with Kata Containers on Ubuntu 24.04.
- **On temporary VMs only:** Podman, MicroShift, vCluster on K3s, and the other systems.
- **Not yet on a real VM:** vCluster in Docker.

The [support matrix](docs/SUPPORT_MATRIX.md) shows what runs on which system.

| Command | What it deploys |
|---|---|
| `make docker TARGET=vm-1` | Docker Engine and Compose |
| `make podman TARGET=vm-1` | Podman, for containers without root |
| `make k3s CLUSTER=k3s_lab` | A K3s cluster with one server and any number of agents |
| `make kata CLUSTER=k3s_lab` | Kata Containers on a K3s cluster: pods that run in their own small VM |
| `make vcluster CLUSTER=k3s_lab NAME=dev` | A virtual cluster inside a K3s cluster |
| `make vind TARGET=vm-1 NAME=demo` | "vind", a virtual cluster in Docker on one VM, without K3s |
| `make microshift TARGET=vm-1` | MicroShift, a small OpenShift, on one VM |
| `make nixos TARGET=vm-1` | Everything enabled in a NixOS VM's own configuration |

Each command checks first, then deploys and tests the result. Running it again changes
only what differs. Run `make` to list all commands.

## Getting started

Follow the guide for your VMs, from setting up the workstation to the first deployment:

- [docs/COMMANDS-ANSIBLE.md](docs/COMMANDS-ANSIBLE.md) for Ubuntu, Debian, Rocky Linux and CentOS Stream
- [docs/COMMANDS-NIXOS.md](docs/COMMANDS-NIXOS.md) for NixOS

## Documentation

| Document | Contents |
|---|---|
| [PREREQUISITES.md](PREREQUISITES.md) | Tools to install on the workstation |
| [docs/COMMANDS-ANSIBLE.md](docs/COMMANDS-ANSIBLE.md) | Every deployment on Ubuntu, Debian, Rocky Linux and CentOS Stream, step by step |
| [docs/COMMANDS-NIXOS.md](docs/COMMANDS-NIXOS.md) | Every deployment on NixOS, step by step |
| [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) | What each part needs, and what you can change |
| [docs/SUPPORT_MATRIX.md](docs/SUPPORT_MATRIX.md) | What runs on which system |
| [docs/MAINTENANCE.md](docs/MAINTENANCE.md) | Updates, rebuilds, removal and troubleshooting |
| [docs/OVERVIEW.md](docs/OVERVIEW.md) | Important files and scripts |

## License

[MIT](LICENSE)
