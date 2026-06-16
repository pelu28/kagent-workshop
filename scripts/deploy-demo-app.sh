#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

kubectl apply -k "${ROOT}/manifests/demo-shop/"

echo "Waiting for demo-shop workloads..."
kubectl wait --for=condition=available deployment/frontend -n demo-shop --timeout=120s
kubectl wait --for=condition=available deployment/api -n demo-shop --timeout=120s

kubectl get pods,svc -n demo-shop

# Apply kgateway HTTPRoute now that the namespace and service exist.
ROUTE="${ROOT}/manifests/kgateway/httproute-demo-shop.yaml"
if kubectl get gateway http -n kgateway-system &>/dev/null 2>&1; then
  kubectl apply -f "${ROUTE}"
  echo "  http://demo-shop.127.0.0.1.nip.io:8088"
else
  echo "Note: kgateway not installed yet. Run ./scripts/workshop.sh install-kgateway"
  echo "      to expose demo-shop via http://demo-shop.127.0.0.1.nip.io:8088"
fi

echo ""
echo "demo-shop is healthy. Inject faults with: ./scripts/workshop.sh break-probes | bad-rollout | memory-pressure"
