# Commands for Ubuntu, Debian, Rocky Linux and CentOS Stream, step by step

`vm-1` and `vm-2` are example names: replace them with your own. Docker and vind
can share a VM. K3s and MicroShift each need their own.

Run everything from the project folder, with `local-vm-provisioner` in the folder next to
it. `hosts.yml` is `ansible/inventories/local/hosts.yml`.

## Once per workstation

Install the tools you need from [PREREQUISITES.md](../PREREQUISITES.md): Ansible for
everything, `kubectl` for every cluster, and Helm for Kata and vCluster on K3s. Then create your
settings files:

```bash
cp -n ansible/inventories/local/hosts.yml.example ansible/inventories/local/hosts.yml
cp -n local.mk.example local.mk
grep ssh_public_key_file ../local-vm-provisioner/stacks/vms/local.auto.tfvars
nano local.mk      # SSH_KEY := the path shown above, without .pub
make test
```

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
| MicroShift | 4 | 4 | 40 |

The images are listed in the [support matrix](SUPPORT_MATRIX.md#vm-images). Use a free
address:

```hcl
  vm-1 = { image = "ubuntu24", ip = "192.168.150.21", cpu = 4, memory_gb = 4, disk_gb = 40 }
```

Create it. Read the plan first: it must not replace or destroy VMs you want to keep.

```bash
make -C ../local-vm-provisioner plan STACK=vms
make -C ../local-vm-provisioner apply STACK=vms
```

**2.** In `hosts.yml`, add it to the group of its operating system: `ubuntu`, `debian`,
`rocky` or `centos`. If the group is empty, replace its `{}`. For Ubuntu:

```yaml
    ubuntu:
      hosts:
        vm-1:
```

If you reuse a VM name, remove it from the groups you no longer use, such as `k3s_lab`.

**3.** Wait a minute for the VM to start, then connect:

```bash
make inventory
make host-key TARGET=vm-1
make check TARGET=vm-1
```

| Command | When to run it |
|---|---|
| `make inventory` | After VMs are created, removed or get a new address. Once covers all VMs. |
| `make host-key` | Once per new or recreated VM, one VM at a time |
| `make check` | Optional: every deployment runs the same checks first |

For a recreated K3s node, first see
[Rebuild a K3s node](MAINTENANCE.md#rebuild-a-k3s-node).

## 1. Docker

```bash
make docker TARGET=vm-1
```

Optional, to use `docker` without `sudo`: set this in `hosts.yml`, run the command again,
then log out of the VM and back in. It gives the user root access to the VM.

```yaml
    ubuntu:
      hosts:
        vm-1:
          docker_users: [your-username]
```

## 2. Podman

Best on a VM of its own: sharing one with Docker or K3s hasn't been tested.

```bash
make podman TARGET=vm-1
```

Then, on the VM, without `sudo`:

```bash
podman run --rm docker.io/library/hello-world:linux
```

## 3. K3s, one node

In `hosts.yml`, add below the operating systems:

```yaml
    k3s_lab:
      hosts:
        vm-1: {k3s_role: server}
```

```bash
make k3s CLUSTER=k3s_lab
kubectl --kubeconfig .cache/kubeconfig/k3s_lab.yaml get nodes
```

Expected: one node, `Ready`.

## 4. K3s, one server and one worker

Prepare `vm-2` as well, with its own address. This works for a new cluster, or to add a
worker to the one from part 3. In `hosts.yml`, add `k3s_lab` or change the existing one:

```yaml
    k3s_lab:
      hosts:
        vm-1: {k3s_role: server}
        vm-2: {k3s_role: agent}
```

```bash
make k3s CLUSTER=k3s_lab
kubectl --kubeconfig .cache/kubeconfig/k3s_lab.yaml get nodes
```

Expected: two nodes, both `Ready`.

## 5. Kata Containers on K3s

Needs a K3s cluster from part 3 or 4, Helm, and VMs with nested virtualization. Check that
on every node: `test -e /dev/kvm && echo ok` must print `ok`.

**This restarts K3s on every node**, one at a time:

```bash
make kata CLUSTER=k3s_lab
kubectl --kubeconfig .cache/kubeconfig/k3s_lab.yaml get runtimeclass kata-qemu-runtime-rs
```

Expected: the runtime class is listed. A pod uses Kata only if it asks for it:

```yaml
spec:
  runtimeClassName: kata-qemu-runtime-rs
```

After adding an agent to the cluster, run `make kata` again.

## 6. vCluster on K3s

Needs a K3s cluster from part 3 or 4, and Helm. Define the vClusters in
`vcluster/clusters/k3s_lab.yaml`, a file with the name of the K3s cluster. Each one needs its
own port, from 30000 to 32767:

```yaml
- name: dev
  node_port: 30443
```

```bash
make vcluster CLUSTER=k3s_lab NAME=dev
kubectl --kubeconfig .cache/kubeconfig/k3s_lab-dev.yaml get namespaces
```

Expected: the namespaces of the new vCluster, such as `default` and `kube-system`.

## 7. vCluster in Docker (vind)

This installs Docker too. In `hosts.yml`, add below the operating systems:

```yaml
    docker_lab:
      hosts:
        vm-1:
          vind_clusters:
            - name: demo
              port: 8443
```

`NAME` must match the `name` in `hosts.yml`:

```bash
make vind TARGET=vm-1 NAME=demo
kubectl --kubeconfig .cache/kubeconfig/vm-1-demo.yaml get nodes
```

Expected: one node, `Ready`.

## 8. vind with multiple nodes

The control plane is already a node, so two workers make three nodes. The workers are
containers on the same VM: don't add them to an operating system group.

If `demo` from part 7 exists, remove it first. **This deletes everything in it:**

```bash
make vind-remove TARGET=vm-1 NAME=demo CONFIRM=demo
```

In `hosts.yml`, add `docker_lab` or change the existing one:

```yaml
    docker_lab:
      hosts:
        vm-1:
          vind_clusters:
            - name: demo
              port: 8443
              values:
                experimental:
                  docker:
                    nodes:
                      - name: worker-1
                        args: ["--restart=unless-stopped"]
                      - name: worker-2
                        args: ["--restart=unless-stopped"]
```

```bash
make vind TARGET=vm-1 NAME=demo
kubectl --kubeconfig .cache/kubeconfig/vm-1-demo.yaml get nodes
```

Expected: three nodes, all `Ready`.

## 9. MicroShift

Needs a VM of its own.

```bash
make microshift TARGET=vm-1
kubectl --kubeconfig .cache/kubeconfig/vm-1.yaml get pods -A
```

Expected: every pod is `Running`. The first run takes several minutes, because the VM
downloads the images.
