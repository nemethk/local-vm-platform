# Requirements and settings

What each part needs, and what you can change. For the steps, see
[COMMANDS-ANSIBLE.md](COMMANDS-ANSIBLE.md), or [COMMANDS-NIXOS.md](COMMANDS-NIXOS.md) for
NixOS.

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

**Rocky 10 and CentOS 10:** Docker, K3s and MicroShift need extra kernel modules for exactly the
running kernel. If they can't be found, update the VM with `sudo dnf upgrade`, restart it and
deploy again.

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
- On Rocky 10 and CentOS 10, it uses the SELinux policy for version 9, like K3s's own installer.

## Kata Containers on K3s

- Deploy K3s first. `make kata` then installs Kata on every node of the cluster, with Helm
  from this computer. The settings are in `kata/values.yaml`.
- Every node needs `/dev/kvm`, so its VM needs nested virtualization. A VM with 4 CPUs and
  4 GB of memory is a reasonable start.
- Installing restarts K3s on each node, so the API of a single-node cluster is briefly
  unavailable.
- Normal pods don't change. A pod with `runtimeClassName: kata-qemu-runtime-rs` runs in its
  own small VM, and reserves an extra 320 MiB of memory and 0.25 CPU.
- The installer runs a privileged container on each node.
- On Rocky and CentOS, the installer also adds its own SELinux policy. The playbook turns
  this on when the cluster has such a node.
- On NixOS, set `lab.kata.enable = true` and deploy that first. It loads kernel modules that
  Kata's installer can't load there.

## vCluster on K3s

- Deploy K3s first. The vClusters of a K3s cluster are defined in
  `vcluster/clusters/<cluster>.yaml`, and the settings for all of them in `vcluster/values.yaml`.
- Its API is available on the K3s server's address, at `node_port`.
- It uses the open source edition with one replica and SQLite. Choose another storage type,
  through `values`, before the first deployment: it can't be changed later.

## vCluster in Docker

- Every vCluster needs its own port on its VM.
- `values` is optional and holds any `vcluster.yaml` settings, such as
  [more nodes](COMMANDS-ANSIBLE.md#8-vind-with-multiple-nodes).
- vCluster still calls this feature experimental. The clusters run in privileged
  containers, so treat them as having root access to their VM.

## MicroShift

MicroShift is a small OpenShift: one VM, one node, with OpenShift features such as Routes.
It is a cluster of its own, so it can't share a VM with K3s or Docker.

- Several nodes aren't supported. Use K3s for that.
- Upstream supports Ubuntu and CentOS Stream, but not Debian or Rocky Linux.
- Use full image names, such as `docker.io/library/nginx`.
- The settings are in `ansible/roles/microshift/defaults/main.yml`. Add others to
  `microshift_extra_config` under the VM in `hosts.yml`.
- **Pod security is stricter than on K3s.** Containers can't run as root by default, so some
  images and Helm charts need other settings.
- On Ubuntu 26.04, containers with `allowPrivilegeEscalation: false` can't send signals to
  their own processes. AppArmor prevents it, so a server in such a container may not reload
  its settings. MicroShift's own pods aren't affected.
- There are no persistent volumes yet.
- Usage data isn't sent to Red Hat: telemetry is turned off.
- Routes are served on ports 80 and 443 of the VM. Their default names end in
  `apps.example.com`, which your DNS doesn't know. Set `dns.baseDomain` to change that.
- `crictl` is on the VM for debugging: `sudo crictl ps`. Don't use Podman there, although
  CentOS and Rocky Linux install it as a dependency: a cleanup could remove images that
  MicroShift uses.
- On CentOS and Rocky Linux, CRI-O comes from a beta repository of OpenShift, the only one
  with the version that MicroShift requires. Its packages are signed by Red Hat.
