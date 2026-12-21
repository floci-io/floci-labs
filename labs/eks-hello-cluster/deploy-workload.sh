#!/usr/bin/env bash
# deploy-workload.sh — BONUS, real-mode only. Needs the Docker CLI.
#
# Read the k3s admin kubeconfig directly for this local Docker demo.
# The host port comes from Docker rather than a container-network endpoint.
set -euo pipefail

CLUSTER="${CLUSTER:-hello-cluster}"
CONTAINER=""
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KCFG="$HERE/kubeconfig-${CLUSTER}"
export KUBECONFIG="$KCFG"

say() { printf '\n\033[1;33m== %s\033[0m\n' "$*"; }
ok()  { printf '\033[1;32m  ✓ %s\033[0m\n' "$*"; }
die() { printf '\033[1;31m  ✗ %s\033[0m\n' "$*"; exit 1; }

command -v docker  >/dev/null || die "docker CLI not found (this bonus needs it)"
command -v kubectl >/dev/null || die "kubectl not found"

say "Locate the k3s container for cluster '$CLUSTER'"
for candidate in "floci-aws-eks-${CLUSTER}" "floci-eks-${CLUSTER}"; do
  if docker inspect "$candidate" >/dev/null 2>&1; then
    CONTAINER="$candidate"
    break
  fi
done
[ -n "$CONTAINER" ] || die "k3s container for '$CLUSTER' not found — run ./run.sh first (and ensure Floci is in real mode, mock=false)"
ok "found container $CONTAINER"

say "Find the host port Floci published for the k3s API (6500-6599)"
# docker port maps container 6443 -> host port; take the port off the last field.
HOSTPORT="$(docker port "$CONTAINER" 6443 2>/dev/null | head -n1 | sed -E 's/.*:([0-9]+)$/\1/')"
[ -n "${HOSTPORT:-}" ] || die "could not read published port for $CONTAINER:6443"
ok "k3s API published on host port $HOSTPORT"

say "Pull k3s's admin kubeconfig and point it at the host port"
mkdir -p "$(dirname "$KCFG")"
umask 077
TMP_KCFG="$(mktemp "${KCFG}.XXXXXX")"
trap 'rm -f "$TMP_KCFG"' EXIT
docker exec "$CONTAINER" cat /etc/rancher/k3s/k3s.yaml | \
  sed -E "s#server: https://127.0.0.1:6443#server: https://127.0.0.1:${HOSTPORT}#" > "$TMP_KCFG"
mv "$TMP_KCFG" "$KCFG"
ok "kubeconfig written to $KCFG (admin client cert included)"

say "Confirm kubectl can reach AND authenticate to the API"
kubectl --namespace=default --request-timeout=15s get --raw /readyz >/dev/null 2>&1 || die "API not reachable/authorized at https://127.0.0.1:${HOSTPORT}"
kubectl --namespace=default get nodes
ok "authenticated to the k3s cluster"

say "Deploy nginx (Deployment + ClusterIP Service)"
kubectl --namespace=default apply -f "$HERE/k8s/nginx.yaml"
kubectl --namespace=default rollout status deployment/hello-nginx --timeout=120s
ok "deployment rolled out"

say "Verify pods and Service"
kubectl --namespace=default get pods,svc -l app=hello-nginx

say "Reach the app from inside the cluster"
kubectl --namespace=default run "curltest-$RANDOM" --image=curlimages/curl:8.10.1 --restart=Never --rm -i --quiet -- \
  curl -fsS --max-time 10 http://hello-nginx.default.svc.cluster.local \
  | grep -i "welcome to nginx" >/dev/null
ok "got the nginx welcome page through the Service"

printf '\n\033[1;32mBonus passed — a workload is serving traffic on the Floci-backed k3s node.\033[0m\n'
echo "kubeconfig left at: $KCFG   (export KUBECONFIG=$KCFG to keep using kubectl)"
