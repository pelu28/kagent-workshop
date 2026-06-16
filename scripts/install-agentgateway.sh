#!/usr/bin/env bash
# Install agentgateway — the AI-first data plane for LLM/MCP routing.
# Separate from kgateway+Envoy (ingress/egress). Uses its own GatewayClass,
# CRDs, and namespace (agentgateway-system), exposed on host port 8089.
#
# Requires kind cluster created with kind/workshop-cluster.yaml which maps
#   host:8089 → containerPort:8089 on the control-plane node.
#
# Docs: https://agentgateway.dev/docs/kubernetes/latest/
set -euo pipefail

AGENTGATEWAY_VERSION="${AGENTGATEWAY_VERSION:-v1.2.1}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "=== Installing agentgateway ${AGENTGATEWAY_VERSION} ==="
echo ""

# 1. CRDs
echo "--- Installing agentgateway CRDs ---"
helm upgrade -i agentgateway-crds oci://cr.agentgateway.dev/charts/agentgateway-crds \
  --create-namespace \
  --namespace agentgateway-system \
  --version "${AGENTGATEWAY_VERSION}" \
  --set controller.image.pullPolicy=Always \
  --wait

# 2. Control plane
echo ""
echo "--- Installing agentgateway control plane ---"
helm upgrade -i agentgateway oci://cr.agentgateway.dev/charts/agentgateway \
  --namespace agentgateway-system \
  --version "${AGENTGATEWAY_VERSION}" \
  --set controller.image.pullPolicy=Always \
  --set controller.extraEnv.KGW_ENABLE_GATEWAY_API_EXPERIMENTAL_FEATURES=true \
  --wait

# 3. Gateway (proxy instance) — listens on port 8089 which kind maps to host:8089
echo ""
echo "--- Creating agentgateway proxy Gateway (port 8089) ---"
kubectl apply -f- <<EOF
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: agentgateway-proxy
  namespace: agentgateway-system
spec:
  gatewayClassName: agentgateway
  listeners:
  - protocol: HTTP
    port: 8089
    name: http
    allowedRoutes:
      namespaces:
        from: All
EOF

# 4. Patch the proxy deployment for kind ingress (hostPort 8089 → host:8089)
echo ""
echo "--- Patching agentgateway proxy for kind ingress ---"
bash "${ROOT}/scripts/patch-agentgateway-ingress.sh"

echo ""
echo "=== agentgateway installed ==="
echo ""
echo "  Endpoint: http://ai-gateway.127.0.0.1.nip.io:8089"
echo ""
kubectl get pods -n agentgateway-system
