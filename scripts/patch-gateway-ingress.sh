#!/usr/bin/env bash
# Patch the kgateway proxy deployment so it is reachable via the kind port mapping
# (host:8088 → kind node containerPort:80) without port-forwarding.
#
# This mirrors the pattern used by the official nginx-ingress kind quickstart:
#   - nodeSelector: ingress-ready=true  → schedule on the control-plane node
#                                         that has the kind port mapping
#   - toleration for control-plane taint → allow scheduling on that node
#   - hostPort: 80 on the envoy container → bind port 80 on the node so
#                                           kind's containerPort:80 mapping hits the proxy
set -euo pipefail

NAMESPACE="kgateway-system"
DEPLOYMENT="http"
HOST_PORT=80
PROXY_PORT=8080  # Gateway listener port

echo "Waiting for kgateway proxy deployment '${DEPLOYMENT}' to exist..."
kubectl wait deployment "${DEPLOYMENT}" -n "${NAMESPACE}" \
  --for=condition=available --timeout=120s 2>/dev/null \
  || kubectl rollout status deployment/"${DEPLOYMENT}" -n "${NAMESPACE}" --timeout=120s

# Detect the first container name dynamically so this works across kgateway versions.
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
echo "Gateway accessible at:"
echo "  http://httpbin.127.0.0.1.nip.io:8088"
echo "  http://grafana.127.0.0.1.nip.io:8088"
echo "  http://kagent.127.0.0.1.nip.io:8088"
echo "  http://demo-shop.127.0.0.1.nip.io:8088"
