#!/usr/bin/env bash
# teardown.sh — delete the workload and the EKS cluster from Floci.
set -euo pipefail

CLUSTER="${CLUSTER:-hello-cluster}"
export AWS_ENDPOINT_URL="${AWS_ENDPOINT_URL:-http://localhost:4566}"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

export AWS_PAGER=""
KCFG="$HERE/kubeconfig-${CLUSTER}"

# Only use the kubeconfig created by this lab, never the user's current context.
if [ -f "$KCFG" ]; then
  kubectl --kubeconfig="$KCFG" --namespace=default delete -f "$HERE/k8s/nginx.yaml" \
    --ignore-not-found --request-timeout=10s || \
    echo "(skipped workload delete; cluster deletion removes the workload)"
fi
aws eks delete-cluster --name "$CLUSTER" >/dev/null
aws eks wait cluster-deleted --name "$CLUSTER"
echo "deleted cluster $CLUSTER"
rm -f "$KCFG"
