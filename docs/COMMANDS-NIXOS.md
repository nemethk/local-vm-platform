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
`../local-vm-provisioner/stacks/vms/terraform.tfvars`, with a free address:

```hcl
  vm-1 = { image = "nixos2611", ip = "192.168.150.21", cpu = 4, memory_gb = 4 }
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

Every part below uses the same command. It deploys the VM's whole file and tests
everything enabled in it:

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

## 2. K3s, one node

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

## 3. K3s, one server and one worker

Deploy the server first, as in part 2. Prepare `vm-2` as well, with its own address. In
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

## 4. vCluster in Docker (vind)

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

## 5. vind with multiple nodes

The control plane is already a node, so two workers make three nodes. The workers are
containers on the same VM: don't create folders for them.

If `demo` from part 4 exists, remove it first. **This deletes everything in it:**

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

## 6. Podman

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

## More

- **vCluster on K3s:** see [DEPLOYMENT.md](DEPLOYMENT.md#vcluster-on-k3s). Use the
  server's name as the cluster, such as `CLUSTER=vm-1`.
- **VMs that aren't from the provisioner:** skip `make inventory` and add the address to
  both commands:

  ```bash
  make host-key TARGET=vm-1 ADDRESS=192.0.2.10
  make nixos TARGET=vm-1 ADDRESS=192.0.2.10 SSH_USER=admin
  ```

  Such a VM needs its own `hardware-configuration.nix`, your SSH key, and a user with
  passwordless sudo who is trusted by Nix (`nix.settings.trusted-users`).
