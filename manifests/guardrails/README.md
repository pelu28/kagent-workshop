# manifests/guardrails

AI gateway manifests for Lab 5. Uses **agentgateway** (the AI-first data plane from the kgateway project) to route LLM traffic to Azure OpenAI.

See [docs/lab-05-guardrails.md](../../docs/lab-05-guardrails.md) for the full lab guide.

## Active manifests

| File | Kind | Purpose |
|---|---|---|
| `agentgateway-backend.yaml` | `AgentgatewayBackend` | Azure OpenAI provider config — resource name, model, api-version, Secret ref |
| `agentgateway-route.yaml` | `HTTPRoute` | Routes all traffic on the agentgateway-proxy Gateway to the Azure backend |

## How it works

agentgateway handles natively:
- TLS origination to `*.openai.azure.com:443`
- Host header rewriting to the Azure endpoint
- api-key injection from the `azure-openai-secret` Kubernetes Secret
- Path rewriting to `/openai/deployments/{model}/chat/completions`

Clients send standard OpenAI-format requests to `http://ai-gateway.127.0.0.1.nip.io:8089/v1/chat/completions` — no Azure-specific headers or paths needed.

## Security

`azure-openai-secret` is created at runtime by `scripts/setup-ai-gateway.sh` from `AZURE_OPENAI_API_KEY` in `.env`. It is never committed to git.

## Archived (not used)

`azure-backend.yaml`, `azure-llm-route.yaml`, `azure-ratelimit.yaml` — earlier attempt using kgateway+Envoy (`Backend(static)` + `BackendConfigPolicy` + `TrafficPolicy`). kgateway v2.3 Envoy data plane has no native AI/LLM backend type; agentgateway is the correct product.

`kgateway-ai-route.yaml` — workaround to proxy agentgateway through kgateway. Not needed; agentgateway runs on its own port (8089) via the same hostPort pattern as kgateway (8088).
