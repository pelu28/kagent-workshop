#!/usr/bin/env bash
set -euo pipefail

GATEWAY_URL="http://httpbin.127.0.0.1.nip.io:8088"

echo "Testing httpbin via kgateway: ${GATEWAY_URL}/headers"
curl -sf -w "\nHTTP %{http_code}\n" "${GATEWAY_URL}/headers"

echo ""
echo "httpbin smoke test passed."
