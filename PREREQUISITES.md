# Prerequisites

Tools to install on the workstation (Linux, x86_64). Run the commands yourself: the
project installs software only on the VMs.

| Tool | Version | Needed for |
|---|---|---|
| Ansible (`ansible-core`) | 2.22.1 | Everything |
| `kubernetes.core` collection | 7.0.0 | Kata and vCluster on K3s |
| `kubectl` | 1.36.7 | Kata, MicroShift, both kinds of vCluster, and using any cluster from here |
| Helm | 4.3.3 | Kata and vCluster on K3s |
| vCluster CLI | 0.37.9 | Nothing. Optional, for commands such as `vcluster connect` |

For Docker or Podman, you only need step 1. K3s, vind and MicroShift also need step 3, and
Kata and vCluster on K3s need steps 3 and 4. Use these versions: `kubectl` matches K3s, and
the vCluster CLI matches the vClusters.

You also need:

| | Needed for |
|---|---|
| Python 3.13 to 3.15 | Ansible |
| `make`, `curl` and the OpenSSH client | Everything |
| An SSH key whose public part is on the VMs | Everything |
| Terraform | `make inventory`, which reads the provisioner's output |
| `virsh` and membership of the `libvirt` group | `make host-key` without typing a fingerprint |
| Docker and membership of the `docker` group | Building NixOS configurations |

Each block below stops at the first error. If a checksum doesn't match, nothing is
installed.

## 1. Ansible

Run this in the project folder. Ansible is installed in `.venv/` inside it, not
system-wide:

```bash
python3 -m venv .venv &&
.venv/bin/pip install -r ansible/requirements.txt &&
.venv/bin/ansible-galaxy collection install -r ansible/requirements.yml -p .venv/collections
```

Warnings about the collections path, an old DSA key type or a newer `pip` are harmless.

If you move or rename the project folder later, delete `.venv/` and run this again.

## 2. Download folder

Run steps 3 to 5 in a folder of their own:

```bash
mkdir -p ~/Downloads/k8s-tools && cd ~/Downloads/k8s-tools
```

## 3. kubectl

```bash
curl -fLO https://dl.k8s.io/release/v1.36.7/bin/linux/amd64/kubectl &&
curl -fLO https://dl.k8s.io/release/v1.36.7/bin/linux/amd64/kubectl.sha256 &&
echo "$(cat kubectl.sha256)  kubectl" | sha256sum --check &&
sudo install -m 0755 kubectl /usr/local/bin/kubectl
```

## 4. Helm

```bash
curl -fLO https://get.helm.sh/helm-v4.3.3-linux-amd64.tar.gz &&
curl -fLO https://get.helm.sh/helm-v4.3.3-linux-amd64.tar.gz.sha256sum &&
sha256sum --check helm-v4.3.3-linux-amd64.tar.gz.sha256sum &&
tar -xzf helm-v4.3.3-linux-amd64.tar.gz &&
sudo install -m 0755 linux-amd64/helm /usr/local/bin/helm
```

## 5. vCluster CLI (optional)

```bash
curl -fL -o vcluster https://github.com/loft-sh/vcluster/releases/download/v0.37.9/vcluster-linux-amd64 &&
echo "b3c6bf94daf5de6601aaed93e9be5eba9e315de5a918a983453156846c074708  vcluster" | sha256sum --check &&
sudo install -m 0755 vcluster /usr/local/bin/vcluster
```

vCluster in Docker also needs this CLI on its VM. The project installs it there.

## 6. Check

In the project folder:

```bash
.venv/bin/ansible --version
.venv/bin/ansible-galaxy collection list -p .venv/collections
make test
```

Expected: `core 2.22.1`, `kubernetes.core 7.0.0`, and no errors. `make test` now also
checks the playbooks.

For the tools you installed in steps 3 to 5:

```bash
kubectl version --client
helm version --short
vcluster --version
```

Expected: the versions from the table at the top.
