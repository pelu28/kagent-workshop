#!/usr/bin/env bash
# Cross-platform workshop CLI (macOS, Linux, Windows Git Bash / WSL).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

# shellcheck source=/dev/null
[[ -f "${ROOT}/.env" ]] && set -a && source "${ROOT}/.env" && set +a

usage() {
  cat <<'EOF'
Usage: ./scripts/workshop.sh <command>

Commands:
  check                 Verify prerequisites
  cluster               Create kind cluster
  destroy               Delete kind cluster
  install-kagent        Install kagent (demo profile, Azure OpenAI)
  install-kgateway      Install kgateway (Envoy-based ingress/egress gateway)
  install-agentgateway  Install agentgateway (AI-first LLM/MCP gateway, lab-05)
  install-observability Install metrics-server, Prometheus, Grafana
  install-all           install-kagent + install-kgateway + install-observability
  deploy-app            Deploy demo-shop
  deploy-httpbin        Deploy httpbin app + its HTTPRoute (run after install-kgateway)
  test-httpbin          Smoke test httpbin via gateway
  setup-ai-gateway      Set up agentgateway AI gateway for Azure OpenAI (lab-05)
  forward               Port-forward gateways to localhost (use on minikube/AKS/EKS — any non-kind cluster)
  open-dashboard        Open kagent UI  (http://kagent.127.0.0.1.nip.io:8088)
  open-grafana          Open Grafana    (http://grafana.127.0.0.1.nip.io:8088)
  open-demo-shop        Open demo-shop  (http://demo-shop.127.0.0.1.nip.io:8088)
  version               Print tool / pod versions
  break-probes          Inject liveness probe failure
  bad-rollout           Inject invalid image
  memory-pressure       Inject OOM scenario
  reset-demo-shop       Restore demo-shop
  help                  Show this help

Gateway URLs (available after deploy-httpbin):
  http://httpbin.127.0.0.1.nip.io:8088
  http://grafana.127.0.0.1.nip.io:8088      (admin / admin)
  http://kagent.127.0.0.1.nip.io:8088
  http://demo-shop.127.0.0.1.nip.io:8088
  http://ai-gateway.127.0.0.1.nip.io:8089   (after setup-ai-gateway)

On kind these URLs work directly (hostPort mapping). On minikube/AKS/EKS or any
non-kind cluster, run './scripts/workshop.sh forward' in a separate terminal first —
it tunnels the gateways to localhost so the exact same URLs work.

On macOS/Linux: ./scripts/workshop.sh <command>
On Windows PowerShell: .\scripts\workshop.ps1 <command>
EOF
}

run() {
  local script="${1:?}"
  shift
  bash "${ROOT}/scripts/${script}" "$@"
}

open_url() {
  local url="${1:?}"
  if command -v open >/dev/null 2>&1; then
    open "${url}"
  elif command -v xdg-open >/dev/null 2>&1; then
    xdg-open "${url}"
  else
    echo "Open in your browser: ${url}"
  fi
}

cmd="${1:-help}"
case "${cmd}" in
  help|-h|--help) usage ;;
  check) run check-prereqs.sh ;;
  cluster) run create-cluster.sh ;;
  destroy) run destroy.sh ;;
  install-kagent) run install-kagent.sh ;;
  install-kgateway) run install-kgateway.sh ;;
  install-agentgateway) run install-agentgateway.sh ;;
  install-observability) run install-observability.sh ;;
  install-all)
    run install-kagent.sh
    run install-kgateway.sh
    run install-observability.sh
    echo "install-all complete."
    ;;
  deploy-app) run deploy-demo-app.sh ;;
  deploy-httpbin)
    # Deploy the httpbin app and its HTTPRoutes.
    # The Gateway is created by install-kgateway — run that first.
    kubectl apply -f "${ROOT}/manifests/kgateway/httpbin.yaml"
    kubectl apply -f "${ROOT}/manifests/kgateway/httproute.yaml"           # www.example.com (lab exercise)
    kubectl apply -f "${ROOT}/manifests/kgateway/httproute-httpbin-nip.yaml"  # httpbin.127.0.0.1.nip.io:8088
    echo ""
    echo "httpbin deployed:"
    echo "  http://httpbin.127.0.0.1.nip.io:8088"
    ;;
  test-httpbin) run test-httpbin.sh ;;
  setup-ai-gateway) run setup-ai-gateway.sh ;;
  open-dashboard)
    # Port-forward works from Lab 1 (before kgateway is installed).
    # After install-kgateway, http://kagent.127.0.0.1.nip.io:8088 also works.
    LOCAL_PORT=8082
    echo "Starting port-forward: kagent UI → http://localhost:${LOCAL_PORT}"
    echo "Press Ctrl+C to stop."
    kubectl port-forward -n kagent svc/kagent-ui "${LOCAL_PORT}:8080" &
    PF_PID=$!
    sleep 2
    open_url "http://localhost:${LOCAL_PORT}"
    wait "${PF_PID}" 2>/dev/null || true
    ;;
  open-grafana)   open_url "http://grafana.127.0.0.1.nip.io:8088" ;;
  open-demo-shop) open_url "http://demo-shop.127.0.0.1.nip.io:8088" ;;
  forward)
    # Cluster-agnostic access: tunnel the gateways to localhost so the same
    # *.127.0.0.1.nip.io URLs resolve (nip.io → 127.0.0.1 → the forwarded port).
    # Needed on any non-kind cluster (minikube/AKS/EKS) that has no hostPort mapping.
    pids=()
    if kubectl get deploy/http -n kgateway-system >/dev/null 2>&1; then
      kubectl port-forward -n kgateway-system deploy/http 8088:8080 >/dev/null 2>&1 &
      pids+=($!)
      echo "  kgateway     → http://{httpbin,kagent,grafana,demo-shop}.127.0.0.1.nip.io:8088"
    fi
    if kubectl get deploy/agentgateway-proxy -n agentgateway-system >/dev/null 2>&1; then
      kubectl port-forward -n agentgateway-system deploy/agentgateway-proxy 8089:8089 >/dev/null 2>&1 &
      pids+=($!)
      echo "  agentgateway → http://ai-gateway.127.0.0.1.nip.io:8089"
    fi
    if [[ ${#pids[@]} -eq 0 ]]; then
      echo "No gateways found. Run install-kgateway and/or install-agentgateway first." >&2
      exit 1
    fi
    # shellcheck disable=SC2064
    trap "kill ${pids[*]} 2>/dev/null || true" EXIT INT TERM
    sleep 2
    echo "Press Ctrl+C to stop."
    wait
    ;;
  version)
    echo "kind:    $(kind version 2>/dev/null || echo n/a)"
    echo "helm:    $(helm version --short 2>/dev/null || echo n/a)"
    echo "kagent:  $(kagent version 2>/dev/null || echo not installed)"
    kubectl get pods -n kagent 2>/dev/null || true
    kubectl get pods -n kgateway-system 2>/dev/null || true
    ;;
  break-probes) run simulate/break-liveness.sh ;;
  bad-rollout) run simulate/bad-rollout.sh ;;
  memory-pressure) run simulate/memory-pressure.sh ;;
  reset-demo-shop) run simulate/reset-demo-shop.sh ;;
  *)
    echo "Unknown command: ${cmd}" >&2
    usage >&2
    exit 1
    ;;
esac
