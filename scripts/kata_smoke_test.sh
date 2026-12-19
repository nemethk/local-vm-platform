# shellcheck shell=sh disable=SC2086  # $KUBECTL holds several words
# Runs one pod with Kata on every node. Its kernel must differ from the node's,
# which proves that it runs in its own VM. Cleans up after.
#   KUBECTL  how to call kubectl
set -eu
ns=kata-smoke-test

cleanup() { $KUBECTL delete namespace "$ns" --ignore-not-found --timeout=120s; }
finish() {
  status=$?
  if [ "$status" -ne 0 ]; then
    echo "Kata smoke test FAILED. State of the cluster:" >&2
    $KUBECTL get nodes -o wide >&2 || true
    $KUBECTL -n "$ns" get pods -o wide >&2 || true
    $KUBECTL -n "$ns" get events --sort-by=.lastTimestamp >&2 || true
  fi
  cleanup || true
  exit "$status"
}
cleanup
trap finish EXIT

$KUBECTL create namespace "$ns"
# A pod is refused until Kubernetes has created this account, which can take a
# moment right after a restart.
try=1
until $KUBECTL -n "$ns" get serviceaccount default >/dev/null 2>&1; do
  [ "$try" -lt 60 ] || { echo "The namespace has no default service account." >&2; exit 1; }
  try=$((try + 1)); sleep 2
done
nodes=$($KUBECTL get nodes -o jsonpath='{.items[*].metadata.name}')
[ -n "$nodes" ] || { echo "The cluster has no nodes." >&2; exit 1; }
number=0
for node in $nodes; do
  number=$((number + 1))
  pod="kata-$number"
  $KUBECTL -n "$ns" apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata: {name: $pod}
spec:
  runtimeClassName: kata-qemu-runtime-rs
  restartPolicy: Never
  nodeSelector: {kubernetes.io/hostname: "$node"}
  containers:
    - name: kernel
      image: docker.io/library/busybox:1.37
      command: [uname, -r]
EOF
  $KUBECTL -n "$ns" wait --for=jsonpath='{.status.phase}'=Succeeded "pod/$pod" --timeout=300s
  pod_kernel=$($KUBECTL -n "$ns" logs "$pod")
  node_kernel=$($KUBECTL get node "$node" -o jsonpath='{.status.nodeInfo.kernelVersion}')
  if [ -z "$pod_kernel" ] || [ "$pod_kernel" = "$node_kernel" ]; then
    echo "$node: the pod doesn't run in its own VM (kernel: '$pod_kernel')" >&2
    exit 1
  fi
  echo "$node: kernel $node_kernel, Kata pod: $pod_kernel"
done
echo "Kata smoke test passed."
