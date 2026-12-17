#!/usr/bin/env bash
# Builds NixOS configurations in a container, so Nix isn't installed on this
# computer, and deploys them over SSH. Ansible isn't involved. Called by make.
#
#   nixos_manager.sh lock
#   nixos_manager.sh build NAME
#   nixos_manager.sh deploy NAME
#   nixos_manager.sh vind-remove NAME CLUSTER
#
# The address and user come from "make inventory". For other VMs, set ADDRESS
# and SSH_USER, and PORT if it isn't 22.
# Also from the environment: GENERATED, KNOWN_HOSTS, and SSH_KEY or an SSH agent.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
version=2.35.6
image=nixos/nix:$version@sha256:b49cb33f3a7e5cf3933ad8774529de0e3807ec5cf54987aa7ccdfb49f2fc55ed
# Keeps downloads between builds. It also holds Nix itself, hence the version.
volume=local-vm-platform-nix-$version
nix='nix --extra-experimental-features "nix-command flakes"'

ssh_options=(-o BatchMode=yes -o StrictHostKeyChecking=yes -o GlobalKnownHostsFile=/dev/null)

# Set user, address and port of a VM.
locate() {
  port=22
  if [[ -n ${ADDRESS:-} ]]; then
    address=$ADDRESS user=${SSH_USER:?Set SSH_USER as well} port=${PORT:-22}
    return
  fi
  read -r user address < <(python3 - "$GENERATED" "$1" <<'PY'
import json, sys
try:
    host = json.load(open(sys.argv[1]))["all"]["hosts"][sys.argv[2]]
    print(host["ansible_user"], host["ansible_host"])
except (OSError, KeyError):
    sys.exit(f'No address for {sys.argv[2]}. Run "make inventory", or set ADDRESS and SSH_USER.')
PY
  ) || exit 1
}

remote() {
  ssh "${ssh_options[@]}" -o ControlPath=none -o ConnectTimeout=15 \
    -o "UserKnownHostsFile=$KNOWN_HOSTS" ${SSH_KEY:+-o IdentitiesOnly=yes -i "$SSH_KEY"} \
    -p "$port" "$user@$address" "$@"
}

build() {
  [[ -f $root/nixos/flake.lock ]] || { echo "No nixos/flake.lock. Run: make nixos-lock" >&2; exit 1; }
  docker run --rm -v "$volume:/nix" -v "$root/nixos:/src:ro" "$image" sh -euc \
    "$nix build \"path:/src#nixosConfigurations.$1.config.system.build.toplevel\" \
     --no-link --print-out-paths --no-update-lock-file -L"
}

copy() {
  local args=() options="${ssh_options[*]} -o UserKnownHostsFile=/ssh/known_hosts -p $port"
  if [[ -n ${SSH_KEY:-} ]]; then
    args+=(-v "$SSH_KEY:/ssh/key:ro")
    options+=" -o IdentitiesOnly=yes -i /ssh/key"
  fi
  # Docker would create a folder in place of a missing socket.
  if [[ -S ${SSH_AUTH_SOCK:-} ]]; then
    args+=(-v "$SSH_AUTH_SOCK:/ssh/agent" -e SSH_AUTH_SOCK=/ssh/agent)
  fi
  # Packages built here have no signature. The VM accepts them without one only
  # from its trusted users, and only when asked to.
  # Host network: libvirt blocks connections from Docker's own network to VMs.
  docker run --rm --network host -v "$volume:/nix" -v "$KNOWN_HOSTS:/ssh/known_hosts:ro" \
    "${args[@]}" -e NIX_SSHOPTS="$options" "$image" sh -euc \
    "$nix copy --no-check-sigs --substitute-on-destination --to ssh-ng://$user@$address $1"
}

# Print what the configuration enables. First line: "docker" or "-", "podman" or
# "-", the K3s role or "-", and for agents the server's address. Second line: lab.vind.clusters.
describe() {
  # shellcheck disable=SC2016  # Nix syntax, not shell
  local expression='c: "${if c.docker.enable then "docker" else "-"} ${if c.podman.enable then "podman" else "-"} ${if c.k3s.enable then c.k3s.role else "-"} ${c.k3s.serverAddress}\n${builtins.toJSON c.vind.clusters}"'
  docker run --rm -v "$volume:/nix" -v "$root/nixos:/src:ro" "$image" sh -euc \
    "$nix eval --raw --no-update-lock-file \"path:/src#nixosConfigurations.$1.config.lab\" --apply \"\$1\"" sh "$expression"
}

# Check that the VM is NixOS, has finished booting and allows sudo.
check() {
  # shellcheck disable=SC2016  # expanded on the VM
  remote '
    . /etc/os-release
    [ "$ID" = nixos ] || { echo "This VM runs $ID, not NixOS." >&2; exit 1; }
    if systemctl cat cloud-final.service >/dev/null 2>&1; then
      timeout 300 sh -c "until systemctl is-active --quiet cloud-final; do sleep 2; done" ||
        { echo "Cloud-init did not finish within 5 minutes." >&2; exit 1; }
    fi
    sudo -n true || { echo "This user needs sudo without a password." >&2; exit 1; }'
}

switch() {
  local system=$1 profile=/nix/var/nix/profiles/system
  if [[ $(remote "readlink -f /run/current-system; readlink -f $profile") == "$system"$'\n'"$system" ]]; then
    echo "Already running this configuration: $system"
    return
  fi

  copy "$system"
  # Try it first without making it the default. If the VM can't be reached
  # afterwards, restarting it brings back the previous configuration.
  if ! remote "sudo systemd-run --collect --wait --pipe --quiet --service-type=exec $system/bin/switch-to-configuration test" ||
    ! remote true; then
    echo "The new configuration failed and is NOT the default. Restart the VM to go back." >&2
    exit 1
  fi
  remote "sudo nix-env --profile $profile --set $system && sudo $system/bin/switch-to-configuration boot"
  echo "Deployed: $system"
}

# Repeat a command on the VM until it succeeds, for up to 5 minutes. Its errors
# are shown only if it never does.
wait_for() {
  local what=$1 command=$2
  remote "timeout 300 sh -c 'until $command >/dev/null 2>&1; do sleep 5; done'" && return
  echo "Gave up waiting for $what. The last attempt says:" >&2
  remote "$command" >&2 || true
  exit 1
}

# Run on the K3s server: wait for one node, then test the whole cluster.
test_k3s() {
  local node=$1 k3s=/run/current-system/sw/bin/k3s count script
  echo "Waiting for node $node..."
  wait_for "node $node" "sudo $k3s kubectl wait --for=condition=Ready node/$node --timeout=30s"
  wait_for "the system workloads" "sudo $k3s kubectl -n kube-system wait --for=condition=Available deployment --all --timeout=30s"
  count=$(remote "sudo $k3s kubectl get nodes --no-headers" | grep -cw Ready)
  script=$(base64 -w0 "$root/scripts/k8s_smoke_test.sh")
  remote "sudo env KUBECTL='$k3s kubectl' REPLICAS=$count sh -c \"\$(echo $script | base64 -d)\""
}

save_kubeconfig() {
  local file=$root/.cache/kubeconfig/$1.yaml config
  wait_for "K3s" "sudo test -s /etc/rancher/k3s/k3s.yaml"
  config=$(remote "sudo cat /etc/rancher/k3s/k3s.yaml")
  (
    umask 077
    mkdir -p "$(dirname "$file")"
    sed -E "s|https://127.0.0.1:6443|https://$address:6443|; s/((name|cluster|user|current-context): )default\$/\1$1/" <<<"$config" >"$file"
  )
}

# Create, update or remove one vCluster in Docker on the VM.
vind() {
  local script
  script=$(base64 -w0 "$root/scripts/vind_manager.sh")
  remote "sudo env NAME=$1 STATE=$2 VALUES=${3:-} sh -c \"\$(echo $script | base64 -d)\""
}

deploy_vind() {
  local vm=$1 name=$2 port_number=$3 values=$4 config file=$root/.cache/kubeconfig/$1-$2.yaml
  echo "Deploying vCluster $name in Docker (the first time takes several minutes)..."
  vind "$name" present "$values"
  wait_for "vCluster $name" "sudo docker exec vcluster.cp.$name cat /var/lib/vcluster/kubeconfig.yaml"
  config=$(remote "sudo docker exec vcluster.cp.$name cat /var/lib/vcluster/kubeconfig.yaml")
  (
    umask 077
    mkdir -p "$(dirname "$file")"
    sed -E "s|server: .*|server: https://$address:$port_number|" <<<"$config" >"$file"
  )
  export KUBECONFIG=$file
  timeout 300 sh -c 'until kubectl get serviceaccount default >/dev/null 2>&1; do sleep 5; done' ||
    { echo "The API of vCluster $name doesn't answer at $address:$port_number." >&2; exit 1; }
  KUBECTL=kubectl REPLICAS=1 sh "$root/scripts/k8s_smoke_test.sh"
  echo "$name is ready. Use: export KUBECONFIG=\$PWD/.cache/kubeconfig/$vm-$name.yaml"
}

deploy() {
  local name=$1 settings docker_enabled podman_enabled role server system token clusters cluster port_number values
  [[ -d $root/nixos/hosts/$name ]] || { echo "Create nixos/hosts/$name/default.nix first. See docs/COMMANDS-NIXOS.md." >&2; exit 1; }
  locate "$name"
  check
  system=$(build "$name")
  [[ $system =~ ^/nix/store/[a-zA-Z0-9._+-]+$ ]] || { echo "Unexpected build result: $system" >&2; exit 1; }
  settings=$(describe "$name")
  read -r docker_enabled podman_enabled role server <<<"${settings%%$'\n'*}"
  clusters=$(python3 "$root/scripts/nixos_vind_values.py" "$address" <<<"${settings#*$'\n'}")
  if [[ -n $clusters ]] && ! command -v kubectl >/dev/null; then
    echo "kubectl is missing. See PREREQUISITES.md." >&2
    exit 1
  fi

  # An agent needs the server's token. It is passed through stdin, so it never
  # appears in a process list, in the Nix store or on this computer's disk.
  if [[ $role == agent ]]; then
    token=$(address=$server remote "sudo cat /var/lib/rancher/k3s/server/node-token")
    remote "sudo install -D -m 0600 /dev/stdin /var/lib/local-vm-platform/k3s-token" < <(printf '%s\n' "$token")
  fi

  switch "$system"

  if [[ $docker_enabled == docker ]]; then
    remote "sudo docker run --rm hello-world:linux" | grep -F "Hello from Docker!"
  fi
  if [[ $podman_enabled == podman ]]; then
    # Without root, unless this user isn't in lab.podman.users.
    remote "sudo=sudo; if grep -q '^$user:' /etc/subuid; then sudo=; fi
      \$sudo podman run --rm docker.io/library/hello-world:linux" | grep -F "Hello from Docker!"
  fi
  case $role in
    server)
      # Saved before the tests, so it can be used to look into a failure.
      save_kubeconfig "$name"
      test_k3s "$name"
      echo "$name is ready. Use: export KUBECONFIG=\$PWD/.cache/kubeconfig/$name.yaml"
      ;;
    agent) address=$server test_k3s "$name" ;;
  esac

  # File descriptor 3, so that ssh doesn't read the list.
  while read -r cluster port_number values <&3; do
    [[ -z $cluster ]] || deploy_vind "$name" "$cluster" "$port_number" "$values"
  done 3<<<"$clusters"
}

case ${1:-} in
  lock)
    docker run --rm -v "$volume:/nix" -v "$root/nixos:/src" "$image" sh -euc \
      "$nix flake update --flake path:/src --output-lock-file /src/flake.lock
       chown $(id -u):$(id -g) /src/flake.lock"
    ;;
  build) build "${2:?}" ;;
  deploy) deploy "${2:?}" ;;
  vind-remove)
    locate "${2:?}"
    vind "${3:?}" absent
    rm -f "$root/.cache/kubeconfig/$2-$3.yaml"
    ;;
  *) sed -n '2,12p' "$0" >&2; exit 2 ;;
esac
