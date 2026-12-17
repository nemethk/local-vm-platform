# shellcheck shell=sh
# Creates, upgrades or removes one vCluster in Docker. Runs as root on the VM.
# The vCluster CLI only has commands, so this keeps a record of what was
# deployed and does nothing when that hasn't changed. The last line printed is
# "changed" or "unchanged".
#   NAME    name of the vCluster
#   STATE   present or absent
#   VALUES  vcluster.yaml, base64-encoded
set -eu
export HOME=/root PATH="$PATH:/usr/local/bin"
dir=/var/lib/local-vm-platform/vind
record=$dir/$NAME.yaml
container=vcluster.cp.$NAME

# Without these checks, a stopped Docker would look like a missing cluster.
docker info >/dev/null || { echo "Docker isn't running on this VM." >&2; exit 1; }
command -v vcluster >/dev/null || {
  echo "The vCluster CLI is missing. Deploy this VM again with the cluster still defined." >&2
  exit 1
}
# The settings may contain credentials.
mkdir -p "$dir"
chmod 700 "$dir"
exists=no
if docker container inspect "$container" >/dev/null 2>&1; then exists=yes; fi

if [ "$STATE" = absent ]; then
  if [ "$exists" = no ]; then rm -f "$record"; echo unchanged; exit 0; fi
  vcluster delete "$NAME" --driver docker
  rm -f "$record"
  echo changed
  exit 0
fi

new=$record.new
{ echo "# $(vcluster --version)"; echo "$VALUES" | base64 -d; } > "$new"

if [ "$exists" = yes ]; then
  # "--upgrade" skips the installation, so it can't repair a failed creation.
  [ -f "$record" ] || {
    echo "$NAME exists but was not completely created by this project. Remove it first." >&2
    exit 1
  }
  if [ "$(cat "$new")" = "$(cat "$record")" ]; then
    rm "$new"
    if [ "$(docker container inspect -f '{{.State.Running}}' "$container")" = true ]; then
      echo unchanged
    else
      vcluster resume "$NAME" --driver docker
      echo changed
    fi
    exit 0
  fi
  set -- --upgrade
else
  rm -f "$record"
  set --
fi
vcluster create "$NAME" --driver docker --values "$new" --connect=false --add=false "$@"
mv "$new" "$record"
echo changed
