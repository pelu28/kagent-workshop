#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
[[ -f "${ROOT}/.env" ]] && source "${ROOT}/.env"

KGATEWAY_VERSION="${KGATEWAY_VERSION:-v2.3.1}"
GATEWAY_API_VERSION="${GATEWAY_API_VERSION:-v1.5.1}"

echo "Installing Gateway API experimental CRDs (${GATEWAY_API_VERSION})..."
# Experimental channel is a superset of standard — includes BackendTLSPolicy,
# TLSRoute, TCPRoute, etc.  kgateway v2.2+ enables experimental Gateway API
# features by default (KGW_ENABLE_EXPERIMENTAL_GATEWAY_API_FEATURES=true).
# Install experimental FIRST so the standard-channel ValidatingAdmissionPolicy
# is never created; if installed after standard it would block BackendTLSPolicy.
kubectl apply --server-side -f \
  "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API_VERSION}/experimental-install.yaml"

echo "Installing kgateway CRDs (${KGATEWAY_VERSION})..."
helm upgrade -i kgateway-crds oci://cr.kgateway.dev/kgateway-dev/charts/kgateway-crds \
  --create-namespace \
  --namespace kgateway-system \
  --version "${KGATEWAY_VERSION}"

echo "Installing kgateway control plane (${KGATEWAY_VERSION})..."
helm upgrade -i kgateway oci://cr.kgateway.dev/kgateway-dev/charts/kgateway \
  --namespace kgateway-system \
  --version "${KGATEWAY_VERSION}"

echo "Waiting for kgateway controller..."
kubectl wait --for=condition=available deployment/kgateway -n kgateway-system --timeout=300s

kubectl get gatewayclass kgateway
kubectl get pods -n kgateway-system

# Create the shared workshop Gateway (triggers kgateway to provision the Envoy proxy pod)
echo ""
echo "Creating workshop Gateway..."
kubectl apply -f "${ROOT}/manifests/kgateway/gateway.yaml"

# Patch the proxy pod for kind ingress (hostPort 80 → host port 8088)
echo ""
echo "Patching kgateway proxy for kind ingress..."
bash "${ROOT}/scripts/patch-gateway-ingress.sh"

# Apply only the kagent HTTPRoute now — kagent is already installed.
# Other service routes (grafana, demo-shop, httpbin) are applied when those
# services deploy, so kgateway never has unresolved backend references.
echo ""
echo "Applying kagent UI HTTPRoute..."
kubectl apply -f "${ROOT}/manifests/kgateway/httproute-kagent.yaml"

echo ""
echo "kgateway install complete."
echo ""
echo "  http://kagent.127.0.0.1.nip.io:8088   ← available now"
echo ""
echo "Additional routes are applied when each service deploys:"
echo "  install-observability → http://grafana.127.0.0.1.nip.io:8088"
echo "  deploy-app            → http://demo-shop.127.0.0.1.nip.io:8088"
echo "  deploy-httpbin        → http://httpbin.127.0.0.1.nip.io:8088"
