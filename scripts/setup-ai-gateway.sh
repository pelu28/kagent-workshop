#!/usr/bin/env bash
# Set up the AI gateway lab using agentgateway (agentgateway.dev).
#
# agentgateway is the AI-first data plane from the kgateway project.
# It has native Azure OpenAI support via AgentgatewayBackend with spec.ai.provider.azure.
#
# Prerequisites: install-agentgateway must have run first.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
[[ -f "${ROOT}/.env" ]] && set -a && source "${ROOT}/.env" && set +a

echo "=== Setting up AI gateway (agentgateway → Azure OpenAI) ==="
echo ""

# 1. Verify prerequisites
echo "--- Checking prerequisites ---"

if ! kubectl get ns agentgateway-system &>/dev/null; then
  echo "ERROR: agentgateway-system namespace not found."
  echo "       Run ./scripts/workshop.sh install-agentgateway first."
  exit 1
fi
echo "agentgateway-system namespace: OK"

if ! kubectl get crd agentgatewaybackends.agentgateway.dev &>/dev/null; then
  echo "ERROR: AgentgatewayBackend CRD not found."
  echo "       Run ./scripts/workshop.sh install-agentgateway first."
  exit 1
fi
echo "AgentgatewayBackend CRD:       OK"

if ! kubectl get gateway agentgateway-proxy -n agentgateway-system &>/dev/null; then
  echo "ERROR: agentgateway-proxy Gateway not found."
  echo "       Run ./scripts/workshop.sh install-agentgateway first."
  exit 1
fi
echo "agentgateway-proxy Gateway:    OK"

if [[ -z "${AZURE_OPENAI_API_KEY:-}" ]]; then
  echo ""
  echo "ERROR: AZURE_OPENAI_API_KEY is not set."
  echo "       Add it to .env or export it before running this script."
  exit 1
fi
echo "AZURE_OPENAI_API_KEY:          OK"

if [[ -z "${AZURE_OPENAI_ENDPOINT:-}" ]]; then
  echo ""
  echo "ERROR: AZURE_OPENAI_ENDPOINT is not set."
  echo "       Add it to .env (provided by the facilitator) before running this script."
  exit 1
fi
# Derive the Azure resource name (hostname prefix) used by AgentgatewayBackend.
# e.g. https://my-resource.openai.azure.com/ -> my-resource
_host="${AZURE_OPENAI_ENDPOINT#*://}"
export AZURE_OPENAI_RESOURCE_NAME="${_host%%.*}"
echo "AZURE_OPENAI_ENDPOINT:         OK (resource: ${AZURE_OPENAI_RESOURCE_NAME})"

# 2. Create the API key Secret.
#    agentgateway reads the 'Authorization' key from the secret and injects it
#    as the api-key header to Azure OpenAI. Never committed to git.
echo ""
echo "--- Creating Azure OpenAI API key Secret ---"
kubectl create secret generic azure-openai-secret \
  --from-literal=Authorization="${AZURE_OPENAI_API_KEY}" \
  --namespace agentgateway-system \
  --dry-run=client -o yaml | kubectl apply -f -

# 3. Apply AgentgatewayBackend (AI provider config) and HTTPRoute.
echo ""
echo "--- Applying AgentgatewayBackend and HTTPRoute ---"
# envsubst fills ${AZURE_OPENAI_RESOURCE_NAME} from .env at apply time — the manifest
# on disk keeps only the placeholder, so the real resource is never committed.
envsubst < "${ROOT}/manifests/guardrails/agentgateway-backend.yaml" | kubectl apply -f -
kubectl apply -f "${ROOT}/manifests/guardrails/agentgateway-route.yaml"

echo ""
echo "=== AI gateway setup complete ==="
echo ""
echo "  Endpoint: http://ai-gateway.127.0.0.1.nip.io:8089/v1/chat/completions"
echo ""
echo "  Smoke test (api-key injected automatically by agentgateway):"
cat <<'CURL'
  curl -s -X POST \
    "http://ai-gateway.127.0.0.1.nip.io:8089/v1/chat/completions" \
    -H "Content-Type: application/json" \
    -d '{"model":"gpt-5","messages":[{"role":"user","content":"Reply with one word: ready"}],"max_completion_tokens":5}' \
    | jq .
CURL
