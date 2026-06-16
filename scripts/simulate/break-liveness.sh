#!/usr/bin/env bash
set -euo pipefail

echo "Injecting failing liveness probe on demo-shop/api..."
kubectl patch deployment api -n demo-shop --type=json -p='[
  {"op": "replace", "path": "/spec/template/spec/containers/0/livenessProbe/httpGet/path", "value": "/healthz-does-not-exist"}
]'

echo ""
echo "Wait ~30s, then check:"
echo "  kubectl get pods -n demo-shop"
echo "  kubectl describe pod -n demo-shop -l app=api"
echo ""
echo "Ask observability-agent:"
echo '  kagent invoke --agent observability-agent -t "Pods in demo-shop are failing health checks. What is wrong?"'
echo ""
echo "Recovery: ./scripts/workshop.sh reset-demo-shop"
