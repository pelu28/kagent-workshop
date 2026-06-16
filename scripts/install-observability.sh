#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "Installing metrics-server..."
kubectl apply -f "${ROOT}/manifests/observability/metrics-server.yaml"

echo ""
echo "Creating observability namespace..."
kubectl apply -f "${ROOT}/manifests/observability/namespace.yaml"

echo ""
echo "Installing Prometheus + kube-state-metrics..."
kubectl apply -f "${ROOT}/manifests/observability/prometheus.yaml"
kubectl apply -f "${ROOT}/manifests/observability/kube-state-metrics.yaml"

echo ""
echo "Installing Grafana with pre-built SRE dashboards..."
kubectl apply -f "${ROOT}/manifests/observability/grafana-dashboards.yaml"
kubectl apply -f "${ROOT}/manifests/observability/grafana.yaml"

echo ""
echo "Waiting for observability workloads..."
kubectl wait --for=condition=available deployment/prometheus          -n observability --timeout=300s
kubectl wait --for=condition=available deployment/kube-state-metrics -n observability --timeout=300s
kubectl wait --for=condition=available deployment/grafana            -n observability --timeout=300s

# metrics-server may need extra time on kind
sleep 10
kubectl get deployment metrics-server -n kube-system 2>/dev/null || true
kubectl get pods -n observability

# Point the kagent Grafana MCP at the workshop Grafana.
# The demo profile ships kagent-grafana-mcp with a placeholder GRAFANA_URL that has
# no scheme and a trailing /api (e.g. "grafana.kagent:3000/api"), so every Grafana
# tool fails with: http: no Host in request URL. Override it with the real Service
# URL (scheme included, no /api — the MCP appends the API path itself).
echo ""
if kubectl get deployment kagent-grafana-mcp -n kagent >/dev/null 2>&1; then
  echo "Configuring Grafana MCP (kagent-grafana-mcp) to reach the workshop Grafana..."
  kubectl set env deployment/kagent-grafana-mcp -n kagent \
    GRAFANA_URL=http://grafana.observability.svc.cluster.local:3000
  kubectl rollout status deployment/kagent-grafana-mcp -n kagent --timeout=120s || true
else
  echo "Note: kagent-grafana-mcp not found — install kagent first, then run:"
  echo "  kubectl set env deployment/kagent-grafana-mcp -n kagent GRAFANA_URL=http://grafana.observability.svc.cluster.local:3000"
fi

# Apply kgateway HTTPRoute for Grafana now that the namespace and service exist
ROUTE="${ROOT}/manifests/kgateway/httproute-grafana.yaml"
if kubectl get gateway http -n kgateway-system &>/dev/null 2>&1; then
  kubectl apply -f "${ROUTE}"
  echo ""
  echo "Grafana:    http://grafana.127.0.0.1.nip.io:8088   (admin / admin)"
else
  echo ""
  echo "Note: kgateway not installed. Run ./scripts/workshop.sh install-kgateway"
  echo "      then: kubectl apply -f manifests/kgateway/httproute-grafana.yaml"
fi

echo ""
echo "Observability stack ready."
echo "  Prometheus: http://prometheus.observability.svc:9090 (in-cluster)"
echo ""
echo "Grafana opens to 'Workshop SRE — Pod Health' dashboard by default."
echo "Key metrics (from kube-state-metrics):"
echo "  kube_pod_container_status_restarts_total  — restart count per container"
echo "  kube_pod_status_phase                     — Running / Pending / Failed"
echo "  kube_pod_container_status_waiting_reason  — CrashLoopBackOff, ImagePullBackOff"
