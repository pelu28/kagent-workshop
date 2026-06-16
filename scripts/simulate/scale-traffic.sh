#!/usr/bin/env bash
set -euo pipefail

echo "Scaling demo-shop/frontend to 5 replicas (optional load scenario)..."
kubectl scale deployment/frontend -n demo-shop --replicas=5

kubectl patch deployment frontend -n demo-shop --type=strategic -p '
spec:
  template:
    spec:
      containers:
        - name: nginx
          resources:
            limits:
              cpu: 50m
              memory: 64Mi
'

echo ""
echo "Check pending/throttled pods:"
echo "  kubectl get pods -n demo-shop"
echo "  kubectl top pods -n demo-shop  # requires metrics-server"
echo ""
echo "Restore: kubectl scale deployment/frontend -n demo-shop --replicas=1"
