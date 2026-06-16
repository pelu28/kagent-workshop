#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
[[ -f "${ROOT}/.env" ]] && source "${ROOT}/.env"

CLUSTER_NAME="${KIND_CLUSTER_NAME:-kagent-workshop}"
CONTEXT="kind-${CLUSTER_NAME}"

if kind get clusters 2>/dev/null | grep -qx "${CLUSTER_NAME}"; then
  echo "Kind cluster '${CLUSTER_NAME}' already exists. Using existing cluster."
else
  echo "Creating kind cluster '${CLUSTER_NAME}'..."
  kind create cluster --name "${CLUSTER_NAME}" --config "${ROOT}/kind/workshop-cluster.yaml"
fi

kubectl config use-context "${CONTEXT}"
kubectl cluster-info --context "${CONTEXT}"
kubectl get nodes -o wide

echo ""
echo "Cluster ready. Context: ${CONTEXT}"
