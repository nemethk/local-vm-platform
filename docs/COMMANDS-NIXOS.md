# Commands for NixOS, step by step

`vm-1` and `vm-2` are example names: replace them with your own. Docker and vind
can share a VM. K3s needs its own.

Run everything from the project folder, with `local-vm-provisioner` in the folder next to
it. Ansible doesn't configure NixOS: don't add these VMs to `hosts.yml`, and don't use
`make check`. Each VM has its own file instead, `nixos/hosts/<name>/default.nix`.

## Once per workstation

1. Follow "Once per workstation" in
   [COMMANDS-ANSIBLE.md](COMMANDS-ANSIBLE.md#once-per-workstation). `make host-key` uses
   Ansible to look up addresses.
2. Install Docker, and add your user to the `docker` group. NixOS configurations are
   built in a container, so you don't need Nix. The first build downloads a few GB.
3. Build the NixOS image: see "NixOS" in `../local-vm-provisioner/docs/COMMANDS.md`.

## For every new or recreated VM

**1.** For a new VM, add it to `vms` in
`../local-vm-provisioner/stacks/vms/terraform.tfvars`. Choose its size first: **changing
`disk_gb` or `ip` later erases the VM's disk.** These sizes are a good start:

| For | `cpu` | `memory_gb` | `disk_gb` |
|---|---|---|---|
| Docker or Podman | 2 | 2 | 20 |
| K3s, each node | 2 | 2, or 4 on a server with vClusters | 20 |
| K3s with Kata | 4 | 4 | 40 |
| vCluster in Docker | 4 | 4 | 40 |

Use a free address:

```hcl
  vm-1 = { image = "nixos2611", ip = "192.168.150.21", cpu = 4, memory_gb = 4, disk_gb = 40 }
```

Create it. Read the plan first: it must not replace or destroy VMs you want to keep.

```bash
make -C ../local-vm-provisioner plan STACK=vms
make -C ../local-vm-provisioner apply STACK=vms
```

**2.** For a new VM, copy the example. The folder must have the VM's name. Git ignores
the copy:

```bash
cp -r nixos/hosts/nixos-01 nixos/hosts/vm-1
nano nixos/hosts/vm-1/default.nix
```

Keep `imports` and `system.stateVersion`. Change only the `lab` settings, as shown in the
parts below.

**3.** Wait a minute for the VM to start, then connect:

```bash
make inventory
make host-key TARGET=vm-1
```

For a recreated K3s node, first see
[Rebuild a K3s node](MAINTENANCE.md#rebuild-a-k3s-node).

## Deploy

Every part below uses the same command. It deploys the VM's whole file and tests everything
enabled in it. Kata and vCluster on K3s need a second command after it:

```bash
make nixos TARGET=vm-1
```

To build the configuration without deploying it, use `make nixos-build TARGET=vm-1`.

If `make nixos` reports that the new configuration failed, restart the VM: it goes back to
the previous one.

## 1. Docker

```nix
  lab.docker.enable = true;
```

```bash
make nixos TARGET=vm-1
```

Optional, to use `docker` without `sudo`: add this, deploy again, then log out of the VM
and back in. It gives the user root access to the VM.

```nix
  lab.docker.users = [ "your-username" ];
```

## 2. Podman

Best on a VM of its own: sharing one with K3s hasn't been tested. Remove
`lab.docker.enable`, which the example turns on, and add your user on the VM:

```nix
  lab.podman.enable = true;
  lab.podman.users = [ "your-username" ];
```

```bash
make nixos TARGET=vm-1
```

Then, on the VM, without `sudo`:

```bash
podman run --rm docker.io/library/hello-world:linux
```

Don't add your user to `users.users` in NixOS: it would lose `sudo`, and be deleted once
you remove it from there.

## 3. K3s, one node

Remove `lab.docker.enable`, which the example turns on, and add:

```nix
  lab.k3s = {
    enable = true;
    role = "server";
  };
```

```bash
make nixos TARGET=vm-1
kubectl --kubeconfig .cache/kubeconfig/vm-1.yaml get nodes
```

Expected: one node, `Ready`. The cluster has the name of its server.

## 4. K3s, one server and one worker

Deploy the server first, as in part 3. Prepare `vm-2` as well, with its own address. In
`nixos/hosts/vm-2/default.nix`, remove `lab.docker.enable` and add the server's address:

```nix
  lab.k3s = {
    enable = true;
    role = "agent";
    serverAddress = "192.168.150.21";
  };
```

```bash
make nixos TARGET=vm-2
kubectl --kubeconfig .cache/kubeconfig/vm-1.yaml get nodes
```

Expected: two nodes, both `Ready`. The worker gets the server's token automatically.

## 5. Kata Containers on K3s

Needs a K3s server from part 3, Helm, and a VM with nested virtualization:
`test -e /dev/kvm && echo ok` must print `ok` on it. Add this next to `lab.k3s`, on agents
too:

```nix
  lab.kata.enable = true;
```

Deploy that first, then install Kata. The cluster has the name of its server. **This
restarts K3s on every node:**

```bash
make nixos TARGET=vm-1
make kata CLUSTER=vm-1
```

A pod uses Kata only if it sets `runtimeClassName: kata-qemu-runtime-rs`.

## 6. vCluster on K3s

Needs a K3s server from part 3, and Helm. The K3s cluster has the name of its server, so define
the vClusters in `vcluster/clusters/vm-1.yaml`. Each one needs its own port, from 30000 to
32767:

```yaml
- name: dev
  node_port: 30443
```

```bash
make vcluster CLUSTER=vm-1 NAME=dev
kubectl --kubeconfig .cache/kubeconfig/vm-1-dev.yaml get namespaces
```

Expected: the namespaces of the new vCluster, such as `default` and `kube-system`.

## 7. vCluster in Docker (vind)

This installs Docker too. Every vCluster needs its own port:

```nix
  lab.vind.clusters = {
    demo.port = 8443;
  };
```

```bash
make nixos TARGET=vm-1
kubectl --kubeconfig .cache/kubeconfig/vm-1-demo.yaml get nodes
```

Expected: one node, `Ready`.

## 8. vind with multiple nodes

The control plane is already a node, so two workers make three nodes. The workers are
containers on the same VM: don't create folders for them.

If `demo` from part 7 exists, remove it first. **This deletes everything in it:**

```bash
make nixos-vind-remove TARGET=vm-1 NAME=demo CONFIRM=demo
```

Change `lab.vind.clusters`:

```nix
  lab.vind.clusters = {
    demo = {
      port = 8443;
      values.experimental.docker.nodes = [
        {
          name = "worker-1";
          args = [ "--restart=unless-stopped" ];
        }
        {
          name = "worker-2";
          args = [ "--restart=unless-stopped" ];
        }
      ];
    };
  };
```

```bash
make nixos TARGET=vm-1
kubectl --kubeconfig .cache/kubeconfig/vm-1-demo.yaml get nodes
```

Expected: three nodes, all `Ready`.

## More

- **VMs that aren't from the provisioner:** skip `make inventory` and add the address to
  both commands:

  ```bash
  make host-key TARGET=vm-1 ADDRESS=192.0.2.10
  make nixos TARGET=vm-1 ADDRESS=192.0.2.10 SSH_USER=admin
  ```

  Such a VM needs its own `hardware-configuration.nix`, your SSH key, and a user with
  passwordless sudo who is trusted by Nix (`nix.settings.trusted-users`).
