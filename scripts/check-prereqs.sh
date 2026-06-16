#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
[[ -f "${ROOT}/.env" ]] && source "${ROOT}/.env"

fail=0

check_cmd() {
  if command -v "$1" >/dev/null 2>&1; then
    echo "  ok  $1 ($("$1" --version 2>/dev/null | head -1 || "$1" version 2>/dev/null | head -1 || echo present))"
  else
    echo "  MISSING  $1"
    fail=1
  fi
}

echo "Checking workshop prerequisites..."
check_cmd docker
check_cmd kind
check_cmd kubectl
check_cmd helm
check_cmd curl
check_cmd envsubst   # from gettext; substitutes ${AZURE_OPENAI_ENDPOINT} into manifests at apply time

if [[ -z "${AZURE_OPENAI_API_KEY:-}" ]]; then
  echo "  WARN  AZURE_OPENAI_API_KEY is not set"
  echo "        cp .env.example .env and add the key provided by the facilitator"
  echo "        macOS/Linux: source .env  |  Windows PS: .\\scripts\\workshop.ps1 loads .env automatically"
else
  echo "  ok  AZURE_OPENAI_API_KEY is set"
fi

if [[ -z "${AZURE_OPENAI_ENDPOINT:-}" || "${AZURE_OPENAI_ENDPOINT:-}" == *YOUR-RESOURCE* ]]; then
  echo "  WARN  AZURE_OPENAI_ENDPOINT is not set (or still the placeholder)"
  echo "        set it in .env to the endpoint provided by the facilitator"
else
  echo "  ok  AZURE_OPENAI_ENDPOINT is set"
fi

if docker info >/dev/null 2>&1; then
  echo "  ok  Docker daemon is running"
else
  echo "  MISSING  Docker daemon is not running"
  fail=1
fi

if [[ "$fail" -ne 0 ]]; then
  echo ""
  echo "Fix missing tools and re-run: ./scripts/workshop.sh check"
  exit 1
fi

echo ""
echo "All required tools are available."
