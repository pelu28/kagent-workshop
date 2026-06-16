#!/usr/bin/env bash
set -euo pipefail

echo "Injecting memory pressure on demo-shop/api (low limit + stress)..."
kubectl patch deployment api -n demo-shop --type=strategic -p '
spec:
  template:
    spec:
      containers:
        - name: api
          resources:
            limits:
              memory: 32Mi
            requests:
              memory: 32Mi
'

kubectl patch deployment api -n demo-shop --type=json -p='[
  {"op": "add", "path": "/spec/template/spec/containers/-", "value": {
    "name": "stress",
    "image": "polinux/stress:latest",
    "command": ["stress"],
    "args": ["--vm", "1", "--vm-bytes", "48M", "--vm-hang", "1"],
    "resources": {"limits": {"memory": "64Mi"}}
  }}
]' 2>/dev/null || {
  echo "Stress sidecar may already exist; continuing..."
}

echo ""
echo "Wait for OOMKilled / restarts:"
echo "  kubectl get pods -n demo-shop -w"
echo ""
echo "Ask observability-agent:"
echo '  kagent invoke --agent observability-agent -t "Are there OOM or restart issues in demo-shop?"'
echo ""
echo "Recovery: ./scripts/workshop.sh reset-demo-shop"
