# shellcheck shell=sh disable=SC2086  # $KUBECTL and $ips hold several words
# Runs a small web server REPLICAS times, each on a different node, and checks
# that every pod reaches every other pod and the service name. Cleans up after.
#   KUBECTL        how to call kubectl
#   REPLICAS       number of pods
#   ROUTE_ADDRESS  only for MicroShift: the VM's address, to test a Route as well
set -eu
# OpenShift gives every namespace its own user IDs and rejects any other.
user='runAsUser: 65534, '
[ -z "${ROUTE_ADDRESS:-}" ] || user=
ns=platform-smoke-test

cleanup() { $KUBECTL delete namespace "$ns" --ignore-not-found --timeout=120s; }
finish() {
  status=$?
  if [ "$status" -ne 0 ]; then
    echo "Smoke test FAILED. State of the cluster:" >&2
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
$KUBECTL -n "$ns" apply -f - <<EOF
apiVersion: apps/v1
kind: Deployment
metadata: {name: web}
spec:
  replicas: $REPLICAS
  selector: {matchLabels: {app: web}}
  template:
    metadata: {labels: {app: web}}
    spec:
      securityContext: {${user}runAsNonRoot: true, seccompProfile: {type: RuntimeDefault}}
      affinity:
        podAntiAffinity:
          requiredDuringSchedulingIgnoredDuringExecution:
            - topologyKey: kubernetes.io/hostname
              labelSelector: {matchLabels: {app: web}}
      containers:
        - name: web
          image: docker.io/library/busybox:1.37
          command: [sh, -c, "mkdir /tmp/www && echo ok > /tmp/www/index.html && exec httpd -f -p 8080 -h /tmp/www"]
          securityContext: {allowPrivilegeEscalation: false, capabilities: {drop: [ALL]}}
          readinessProbe: {tcpSocket: {port: 8080}}
---
apiVersion: v1
kind: Service
metadata: {name: web}
spec:
  selector: {app: web}
  ports: [{port: 80, targetPort: 8080}]
EOF
$KUBECTL -n "$ns" rollout status deployment/web --timeout=300s

pods=$($KUBECTL -n "$ns" get pods -l app=web -o jsonpath='{.items[*].metadata.name}')
ips=$($KUBECTL -n "$ns" get pods -l app=web -o jsonpath='{.items[*].status.podIP}')
for pod in $pods; do
  for target in $(printf '%s:8080 ' $ips) web; do
    try=1
    until $KUBECTL -n "$ns" exec "$pod" -- wget -q -T 5 -O /dev/null "http://$target/"; do
      [ "$try" -lt 6 ] || { echo "$pod can't reach $target" >&2; exit 1; }
      try=$((try + 1)); sleep 5
    done
  done
done

if [ -n "${ROUTE_ADDRESS:-}" ]; then
  host=smoke-test.apps.example.com
  $KUBECTL -n "$ns" apply -f - <<EOF
apiVersion: route.openshift.io/v1
kind: Route
metadata: {name: web}
spec:
  host: $host
  to: {kind: Service, name: web}
  port: {targetPort: 8080}
EOF
  try=1
  until [ "$(curl -s -m 5 -H "Host: $host" "http://$ROUTE_ADDRESS/")" = ok ]; do
    [ "$try" -lt 24 ] || { echo "The Route can't be reached at $ROUTE_ADDRESS" >&2; exit 1; }
    try=$((try + 1)); sleep 5
  done
  echo "The Route works."
fi
echo "Smoke test passed."
