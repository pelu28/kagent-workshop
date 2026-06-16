#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

echo "Restoring demo-shop to healthy manifests..."
kubectl delete deployment api frontend -n demo-shop --ignore-not-found
kubectl apply -k "${ROOT}/manifests/demo-shop/"

kubectl rollout status deployment/api -n demo-shop --timeout=120s
kubectl rollout status deployment/frontend -n demo-shop --timeout=120s

kubectl get pods -n demo-shop
echo "demo-shop restored."
