# Deployment

Settings and requirements of each part, and vCluster on K3s. For the steps, see
[COMMANDS-ANSIBLE.md](COMMANDS-ANSIBLE.md). For NixOS VMs, see [COMMANDS-NIXOS.md](COMMANDS-NIXOS.md).

## VMs

`TARGET` is a VM, a group such as `ubuntu`, or several separated by commas. `host-key`,
`vind` and the NixOS commands take one VM only.

VMs from local-vm-provisioner only need their name in `hosts.yml`. For any other VM, also
set how to reach it, and skip `make inventory`:

```yaml
    ubuntu:
      hosts:
        vm-1:
          ansible_host: 192.0.2.10
          ansible_user: admin
```

`make check` changes nothing on the VM. It checks the SSH connection, operating system,
cloud-init and sudo.

## Docker

The default settings are in `ansible/roles/docker/defaults/main.yml`. To change one for a
single VM, set it under the VM in `hosts.yml`, like `docker_users` in
[COMMANDS-ANSIBLE.md](COMMANDS-ANSIBLE.md#1-docker).

## Podman

- It runs containers as your own user, without root, a background service or a special
  group.
- It comes from the distribution's own packages, so the version differs per system.
- The SSH user needs a range in `/etc/subuid` and `/etc/subgid`. Users created by
  cloud-init normally have one. On NixOS, `lab.podman.users` adds it.
- Use full image names, such as `docker.io/library/nginx`.
- vCluster in Docker still needs Docker.

## K3s

- A cluster has exactly one server and any number of agents. Several servers (high
  availability) aren't supported yet.
- Give the VMs static addresses.
- The server needs at least 2 CPUs and 2 GB of memory, or 4 GB if it will run vClusters.
- To add an agent, add it to the cluster in `hosts.yml` and run `make k3s` again. To
  replace a node, see [Rebuild a K3s node](MAINTENANCE.md#rebuild-a-k3s-node).

## vCluster on K3s

Deploy K3s first. This also needs `kubectl` and Helm: see
[PREREQUISITES.md](../PREREQUISITES.md). Define the vCluster in
`vcluster/clusters/<cluster>.yaml`:

```yaml
- name: dev
  node_port: 30443    # its own port, from 30000 to 32767
```

```bash
make vcluster CLUSTER=k3s_lab NAME=dev
kubectl --kubeconfig .cache/kubeconfig/k3s_lab-dev.yaml get namespaces
```

Its API is available on the server's address at `node_port`. For K3s on NixOS, the
cluster has the name of its server, so the file is `vm-1.yaml` and the command uses
`CLUSTER=vm-1`.

It uses the open source edition with one replica and SQLite. Choose another storage
type, through `values`, before the first deployment: it can't be changed later.

## vCluster in Docker

- Every vCluster needs its own port on its VM.
- `values` is optional and holds any `vcluster.yaml` settings, such as
  [more nodes](COMMANDS-ANSIBLE.md#5-vind-with-multiple-nodes).
- vCluster still calls this feature experimental. The clusters run in privileged
  containers, so treat them as having root access to their VM.
