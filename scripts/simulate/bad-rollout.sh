#!/usr/bin/env bash
set -euo pipefail

echo "Rolling out invalid image on demo-shop/api..."
kubectl set image deployment/api api=invalid-image.example.com/nope:broken -n demo-shop

echo ""
echo "Wait ~30s, then check:"
echo "  kubectl get pods -n demo-shop"
echo "  kubectl describe pod -n demo-shop -l app=api | grep -A5 Events"
echo ""
echo "Ask observability-agent:"
echo '  kagent invoke --agent observability-agent -t "Why is demo-shop/api in ImagePullBackOff?"'
echo ""
echo "Recovery: ./scripts/workshop.sh reset-demo-shop"
