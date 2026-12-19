# Entry point for all commands. Run "make" to list them.

SHELL := /bin/bash
ROOT  := $(CURDIR)

# What to work on. Give these on the command line: ":=" ignores variables with
# the same name in your terminal, so a command never picks a VM by itself.
TARGET   :=
CLUSTER  :=
NAME     :=
CONFIRM  :=
# Only for NixOS VMs that aren't in the provisioner.
ADDRESS  :=
SSH_USER :=
PORT     :=
export TARGET CLUSTER NAME CONFIRM ADDRESS SSH_USER PORT

# Settings that local.mk can change.
ENV         := local
PROVISIONER := $(ROOT)/../local-vm-provisioner
SSH_KEY     :=
-include local.mk
# Docker doesn't understand "~".
override SSH_KEY := $(patsubst ~/%,$(HOME)/%,$(SSH_KEY))

BIN         := $(ROOT)/.venv/bin
HOSTS       := $(ROOT)/ansible/inventories/$(ENV)/hosts.yml
GENERATED   := $(ROOT)/.cache/inventory/$(ENV).json
KNOWN_HOSTS := $(ROOT)/.cache/known_hosts
export KNOWN_HOSTS SSH_KEY GENERATED

# The generated file only exists after "make inventory".
INVENTORY := -i $(HOSTS) $(if $(wildcard $(GENERATED)),-i $(GENERATED))

export ANSIBLE_CONFIG := $(ROOT)/ansible/ansible.cfg
export ANSIBLE_SSH_COMMON_ARGS := -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$(KNOWN_HOSTS) -o GlobalKnownHostsFile=/dev/null $(if $(SSH_KEY),-o IdentitiesOnly=yes)
ifneq ($(SSH_KEY),)
export ANSIBLE_PRIVATE_KEY_FILE := $(SSH_KEY)
endif

PLAYBOOK := $(BIN)/ansible-playbook $(INVENTORY)
# One named vCluster.
INSTANCE = -e "instance_name=$$NAME"

.DEFAULT_GOAL := help
.PHONY: help inventory hosts host-key check docker podman k3s kata microshift vcluster vcluster-remove vind vind-remove \
  nixos nixos-vind-remove nixos-lock nixos-build test \
  need-ansible need-hosts need-target need-one-target need-cluster need-kubeconfig need-vclusters need-name need-key need-tools need-confirm

help: ## Show this help
	@grep -hE '^[a-z0-9-]+:.*## ' $(firstword $(MAKEFILE_LIST)) | sed -E 's/:.*## /\t/' | expand -t 18

need-ansible:
	@test -x "$(BIN)/ansible-playbook" || { echo "Ansible is missing. See PREREQUISITES.md." >&2; exit 1; }

need-hosts:
	@test -f "$(HOSTS)" || { echo "hosts.yml is missing. Copy it from hosts.yml.example: see docs/COMMANDS-ANSIBLE.md." >&2; exit 1; }

# Names only: no patterns, and not the built-in groups that match every VM.
need-target:
	@[[ "$$TARGET" =~ ^[a-z0-9_][a-z0-9_,-]*$$ ]] || { echo "Set TARGET to a VM or group, such as TARGET=ubuntu-01" >&2; exit 1; }
	@[[ ! ",$$TARGET," =~ ,(all|ungrouped), ]] || { echo "TARGET can't be all or ungrouped. Name the VMs or groups." >&2; exit 1; }

need-one-target: need-target
	@[[ "$$TARGET" != *,* ]] || { echo "TARGET must be a single VM here." >&2; exit 1; }

need-cluster:
	@[[ "$$CLUSTER" =~ ^[a-z][a-z0-9_]*$$ && ! "$$CLUSTER" =~ ^(all|ungrouped|ubuntu|debian|rocky|centos)$$ ]] || { echo "Set CLUSTER to a cluster in hosts.yml, such as CLUSTER=k3s_lab" >&2; exit 1; }

need-kubeconfig:
	@[[ "$$CLUSTER" =~ ^[a-z][a-z0-9_-]*$$ ]] || { echo "Set CLUSTER to a K3s cluster, such as CLUSTER=k3s_lab" >&2; exit 1; }
	@test -f "$(ROOT)/.cache/kubeconfig/$$CLUSTER.yaml" || { echo "No kubeconfig for $$CLUSTER. Deploy the cluster first." >&2; exit 1; }

need-vclusters: need-kubeconfig
	@test -f "$(ROOT)/vcluster/clusters/$$CLUSTER.yaml" || { echo "Define its vClusters in vcluster/clusters/$$CLUSTER.yaml first." >&2; exit 1; }

need-name:
	@[[ "$$NAME" =~ ^[a-z]([a-z0-9-]{0,38}[a-z0-9])?$$ ]] || { echo "Set NAME to a vCluster you defined, such as NAME=dev" >&2; exit 1; }

need-key:
	@[[ -z "$$SSH_KEY" || -f "$$SSH_KEY" ]] || { echo "SSH_KEY in local.mk doesn't exist: $$SSH_KEY" >&2; exit 1; }

need-tools:
	@for tool in $(TOOLS); do command -v $$tool >/dev/null || { echo "$$tool is missing. See PREREQUISITES.md." >&2; exit 1; }; done

need-confirm: need-name
	@[[ "$$CONFIRM" == "$$NAME" ]] || { echo "This deletes vCluster $$NAME and everything in it. To go on, add CONFIRM=$$NAME" >&2; exit 1; }

inventory: ## Read VM addresses from local-vm-provisioner
	@vms=$$(terraform -chdir="$(PROVISIONER)/stacks/vms" output -json vms) && python3 scripts/make_inventory.py "$(GENERATED)" <<<"$$vms"

hosts: need-ansible ## Show all VMs and groups
	@$(BIN)/ansible-inventory $(INVENTORY) --graph

# With ADDRESS, the VM doesn't have to be in an inventory, or on this computer.
host-key: $(if $(ADDRESS),,need-ansible) need-one-target ## Trust the SSH host key of TARGET (one VM)
ifdef ADDRESS
	@[[ "$$ADDRESS" =~ ^[A-Za-z0-9.:-]+$$ && "$$PORT" =~ ^[0-9]*$$ ]] || { echo "ADDRESS or PORT isn't valid." >&2; exit 1; }
	@python3 scripts/make_host_key.py "$$TARGET" "{\"ansible_host\": \"$$ADDRESS\", \"ansible_port\": $${PORT:-22}}" "$(KNOWN_HOSTS)" --no-agent
else
	@vars=$$($(BIN)/ansible-inventory $(INVENTORY) --host "$$TARGET") && python3 scripts/make_host_key.py "$$TARGET" "$$vars" "$(KNOWN_HOSTS)"
endif

check: need-ansible need-hosts need-target need-key ## Check that TARGET is reachable and ready
	@$(PLAYBOOK) --limit "$$TARGET" ansible/playbooks/check.yml

docker: need-ansible need-hosts need-target need-key ## Install Docker on TARGET (not NixOS)
	@$(PLAYBOOK) --limit "$$TARGET" ansible/playbooks/docker.yml

podman: need-ansible need-hosts need-target need-key ## Install Podman on TARGET (not NixOS)
	@$(PLAYBOOK) --limit "$$TARGET" ansible/playbooks/podman.yml

k3s: need-ansible need-hosts need-cluster need-key ## Deploy the K3s cluster CLUSTER (not NixOS)
	@$(PLAYBOOK) --limit "$$CLUSTER" -e "cluster=$$CLUSTER" ansible/playbooks/k3s.yml

kata: TOOLS := kubectl helm
kata: need-ansible need-tools need-kubeconfig ## Install Kata Containers on K3s cluster CLUSTER
	@$(PLAYBOOK) -e "cluster=$$CLUSTER" ansible/playbooks/kata.yml

microshift: TOOLS := kubectl
microshift: need-ansible need-hosts need-tools need-one-target need-key ## Deploy MicroShift on TARGET (not NixOS)
	@$(PLAYBOOK) --limit "$$TARGET" ansible/playbooks/microshift.yml

vcluster vcluster-remove: TOOLS := kubectl helm
vcluster: need-ansible need-tools need-vclusters need-name ## Deploy vCluster NAME on K3s cluster CLUSTER
	@$(PLAYBOOK) -e "cluster=$$CLUSTER" $(INSTANCE) ansible/playbooks/vcluster.yml

vcluster-remove: need-ansible need-tools need-vclusters need-confirm ## Delete vCluster NAME from CLUSTER
	@$(PLAYBOOK) -e "cluster=$$CLUSTER" $(INSTANCE) -e instance_state=absent ansible/playbooks/vcluster.yml

vind: TOOLS := kubectl
vind: need-ansible need-hosts need-tools need-one-target need-name need-key ## Deploy vCluster NAME in Docker on TARGET
	@$(PLAYBOOK) --limit "$$TARGET" $(INSTANCE) ansible/playbooks/vind.yml

vind-remove: need-ansible need-hosts need-one-target need-confirm need-key ## Delete vCluster NAME in Docker from TARGET
	@$(PLAYBOOK) --limit "$$TARGET" $(INSTANCE) -e instance_state=absent ansible/playbooks/vind.yml

nixos: need-one-target need-key ## Deploy the NixOS VM TARGET
	@scripts/nixos_manager.sh deploy "$$TARGET"

nixos-vind-remove: need-one-target need-confirm need-key ## Delete vCluster NAME in Docker from NixOS VM TARGET
	@scripts/nixos_manager.sh vind-remove "$$TARGET" "$$NAME"

nixos-lock: ## Pin the newest NixOS 26.11 packages
	@scripts/nixos_manager.sh lock

nixos-build: need-one-target ## Build the configuration of TARGET without deploying it
	@scripts/nixos_manager.sh build "$$TARGET"

test: ## Test the scripts, and the playbooks if Ansible is installed
	@python3 -m unittest discover -s scripts
	@for file in scripts/*.sh; do bash -n "$$file" || exit 1; done
	@if [ -x "$(BIN)/ansible-playbook" ]; then $(PLAYBOOK) -e cluster=ubuntu -e instance_name=x --syntax-check ansible/playbooks/*.yml; else echo "Ansible is missing: playbooks NOT checked."; fi
