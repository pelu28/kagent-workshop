#!/usr/bin/env bash
# Patch the agentgateway proxy deployment so it is reachable via the kind port mapping
# (host:8089 → kind node containerPort:8089) without port-forwarding.
#
# Same pattern as patch-gateway-ingress.sh for kgateway:
#   - nodeSelector: ingress-ready=true  → schedule on the control-plane node
#                                         that has the kind port mapping
#   - toleration for control-plane taint → allow scheduling on that node
#   - hostPort: 8089 on the proxy container → bind port 8089 on the node so
#                                             kind's containerPort:8089 mapping hits the proxy
set -euo pipefail

NAMESPACE="agentgateway-system"
DEPLOYMENT="agentgateway-proxy"
HOST_PORT=8089
PROXY_PORT=8089  # agentgateway Gateway listener port

echo "Waiting for agentgateway proxy deployment '${DEPLOYMENT}' to exist..."
kubectl wait deployment "${DEPLOYMENT}" -n "${NAMESPACE}" \
  --for=condition=available --timeout=120s 2>/dev/null \
  || kubectl rollout status deployment/"${DEPLOYMENT}" -n "${NAMESPACE}" --timeout=120s

# Detect the first container name dynamically.
CONTAINER=$(kubectl get deployment "${DEPLOYMENT}" -n "${NAMESPACE}" \
  -o jsonpath='{.spec.template.spec.containers[0].name}')
echo "Patching container '${CONTAINER}' in deployment '${DEPLOYMENT}'..."

kubectl patch deployment "${DEPLOYMENT}" -n "${NAMESPACE}" \
  --type=strategic \
  -p "{
    \"spec\": {
      \"template\": {
        \"spec\": {
          \"nodeSelector\": {
            \"ingress-ready\": \"true\"
          },
          \"tolerations\": [
            {
              \"key\": \"node-role.kubernetes.io/control-plane\",
              \"operator\": \"Equal\",
              \"effect\": \"NoSchedule\"
            }
          ],
          \"containers\": [
            {
              \"name\": \"${CONTAINER}\",
              \"ports\": [
                {
                  \"name\": \"http\",
                  \"containerPort\": ${PROXY_PORT},
                  \"hostPort\": ${HOST_PORT},
                  \"protocol\": \"TCP\"
                }
              ]
            }
          ]
        }
      }
    }
  }"

echo "Waiting for rollout after patch..."
kubectl rollout status deployment/"${DEPLOYMENT}" -n "${NAMESPACE}" --timeout=120s

echo ""
echo "agentgateway AI gateway accessible at:"
echo "  http://ai-gateway.127.0.0.1.nip.io:8089"
