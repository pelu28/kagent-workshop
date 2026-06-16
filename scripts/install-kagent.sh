#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
# set -a so .env values are exported — kagent install AND envsubst (below) both
# read them from the environment, so they must be exported, not just shell-local.
[[ -f "${ROOT}/.env" ]] && set -a && source "${ROOT}/.env" && set +a

if [[ -z "${AZURE_OPENAI_API_KEY:-}" ]]; then
  echo "ERROR: AZURE_OPENAI_API_KEY must be set."
  echo "       Copy .env.example to .env and add the key provided by the facilitator."
  exit 1
fi

if [[ -z "${AZURE_OPENAI_ENDPOINT:-}" ]]; then
  echo "ERROR: AZURE_OPENAI_ENDPOINT must be set."
  echo "       Copy .env.example to .env and set the endpoint provided by the facilitator."
  exit 1
fi

# Derive the Azure resource name (hostname prefix) from the endpoint so manifests
# can be templated without hardcoding it. e.g. https://my-resource.openai.azure.com/ -> my-resource
_host="${AZURE_OPENAI_ENDPOINT#*://}"
export AZURE_OPENAI_RESOURCE_NAME="${_host%%.*}"

KAGENT_NAMESPACE="kagent"

install_cli() {
  if command -v kagent >/dev/null 2>&1; then
    echo "kagent CLI already installed: $(kagent version 2>/dev/null || true)"
    return
  fi
  echo "Installing kagent CLI..."
  curl -fsSL https://raw.githubusercontent.com/kagent-dev/kagent/refs/heads/main/scripts/get-kagent | bash
}

wait_kagent_pods() {
  echo "Waiting for kagent pods..."
  kubectl wait --for=condition=available deployment -l app.kubernetes.io/part-of=kagent \
    -n "${KAGENT_NAMESPACE}" --timeout=600s 2>/dev/null \
    || kubectl wait --for=condition=ready pod -n "${KAGENT_NAMESPACE}" --all --timeout=600s
}

apply_azure_model() {
  echo ""
  echo "Configuring Azure OpenAI as the default model provider..."

  # Create the secret for our ModelConfig (separate from the Helm-owned "kagent-azure-openai").
  kubectl create secret generic kagent-azureopenai \
    --from-literal=AZURE_OPENAI_API_KEY="${AZURE_OPENAI_API_KEY}" \
    -n "${KAGENT_NAMESPACE}" \
    --dry-run=client -o yaml | kubectl apply -f -

  # Delete Helm's "default-model-config" — it is created with empty azureDeployment
  # and azureEndpoint because the CLI doesn't pass those values.  We replace it
  # with our correctly configured version using the same name so all demo agents
  # (which reference "default-model-config") work without any patching.
  kubectl delete modelconfig default-model-config -n "${KAGENT_NAMESPACE}" \
    --ignore-not-found 2>/dev/null || true

  # Also remove the extra "azuredefault-model-config" from any previous run.
  kubectl delete modelconfig azuredefault-model-config -n "${KAGENT_NAMESPACE}" \
    --ignore-not-found 2>/dev/null || true

  # Apply our correctly configured Azure ModelConfig as "default-model-config".
  # envsubst fills ${AZURE_OPENAI_ENDPOINT} from .env at apply time — the file on
  # disk keeps only the placeholder, so the real endpoint is never committed.
  envsubst < "${ROOT}/manifests/modelconfig/azure-modelconfig.yaml" | kubectl apply -f -

  echo "Active ModelConfigs:"
  kubectl get modelconfig -n "${KAGENT_NAMESPACE}" 2>/dev/null || true
}

# ── Install ──────────────────────────────────────────────────────────────────

install_cli

# Remove the orphaned pre-created secret (no Helm labels) so Helm can create its own.
if kubectl get secret kagent-azure-openai -n "${KAGENT_NAMESPACE}" >/dev/null 2>&1; then
  if ! kubectl get secret kagent-azure-openai -n "${KAGENT_NAMESPACE}" \
       -o jsonpath='{.metadata.labels.app\.kubernetes\.io/managed-by}' 2>/dev/null | grep -q Helm; then
    echo "Removing unmanaged kagent-azure-openai secret so Helm can adopt it..."
    kubectl delete secret kagent-azure-openai -n "${KAGENT_NAMESPACE}"
  fi
fi

if kubectl get namespace "${KAGENT_NAMESPACE}" >/dev/null 2>&1 && \
   kubectl get deployment -n "${KAGENT_NAMESPACE}" 2>/dev/null | grep -q kagent; then
  echo "kagent already installed — skipping helm install."
else
  echo "Installing kagent with demo profile (Azure OpenAI provider)..."
  # KAGENT_DEFAULT_MODEL_PROVIDER tells the CLI which provider to wire up.
  unset OPENAI_API_KEY || true
  export KAGENT_DEFAULT_MODEL_PROVIDER=azureOpenAI
  export AZURE_OPENAI_API_KEY="${AZURE_OPENAI_API_KEY}"
  export AZURE_OPENAI_ENDPOINT="${AZURE_OPENAI_ENDPOINT}"
  export AZURE_OPENAI_DEPLOYMENT="${AZURE_OPENAI_DEPLOYMENT:-gpt-5}"
  export AZURE_OPENAI_API_VERSION="${AZURE_OPENAI_API_VERSION:-2024-12-01-preview}"
  kagent install --profile demo
fi

wait_kagent_pods
apply_azure_model

echo ""
echo "Installed agents:"
kagent get agent 2>/dev/null || kubectl get agents -n "${KAGENT_NAMESPACE}" 2>/dev/null || true

echo ""
echo "Default model provider: Azure OpenAI (deployment: gpt-5)"
echo "kagent install complete. Open the UI with: ./scripts/workshop.sh open-dashboard"
