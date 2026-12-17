# Local VM Platform

Prepares a container and Kubernetes platform on existing virtual machines: Docker,
Podman, K3s and vCluster. Ubuntu, Debian and Rocky Linux are set up with Ansible,
NixOS with its own native configuration.

It works with VMs from
[local-vm-provisioner](https://github.com/nemethk/local-vm-provisioner) and with any
other VM you can reach over SSH. Applications that run on the platform, and tools such
as Flux that deploy them, belong in other repositories.

**Status (2026-12-17):** Docker has been deployed to lab VMs with Ubuntu and NixOS.
Podman, and K3s on NixOS, passed in temporary test systems. Everything else still has to
be confirmed on a real VM.

| Command | What it deploys |
|---|---|
| `make docker TARGET=vm-1` | Docker Engine and Compose |
| `make podman TARGET=vm-1` | Podman, for containers without root |
| `make k3s CLUSTER=k3s_lab` | A K3s cluster with one server and any number of agents |
| `make vcluster CLUSTER=k3s_lab NAME=dev` | A virtual cluster inside a K3s cluster |
| `make vind TARGET=vm-1 NAME=demo` | A virtual cluster in Docker on one VM, without K3s |
| `make nixos TARGET=vm-1` | Everything enabled in a NixOS VM's own configuration |

Each command checks first, then deploys and tests the result. Running it again changes
only what differs. Run `make` to list all commands.

## Getting started

Follow the guide for your VMs, from setting up the workstation to the first deployment:

- [docs/COMMANDS-ANSIBLE.md](docs/COMMANDS-ANSIBLE.md) for Ubuntu, Debian and Rocky Linux
- [docs/COMMANDS-NIXOS.md](docs/COMMANDS-NIXOS.md) for NixOS

## Documentation

| Document | Contents |
|---|---|
| [docs/COMMANDS-ANSIBLE.md](docs/COMMANDS-ANSIBLE.md) | Setup, Docker, K3s, vind and Podman on Ubuntu, Debian and Rocky Linux, step by step |
| [docs/COMMANDS-NIXOS.md](docs/COMMANDS-NIXOS.md) | Setup, Docker, K3s, vind and Podman on NixOS, step by step |
| [PREREQUISITES.md](PREREQUISITES.md) | Tools to install on the workstation |
| [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) | Settings and requirements, and vCluster on K3s |
| [docs/MAINTENANCE.md](docs/MAINTENANCE.md) | Updates, rebuilds, removal and troubleshooting |
| [docs/OVERVIEW.md](docs/OVERVIEW.md) | Important files, supported systems and scripts |

## License

[MIT](LICENSE)
