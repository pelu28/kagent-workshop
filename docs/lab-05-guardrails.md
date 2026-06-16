# Lab 5 — AI Gateway with agentgateway and Azure OpenAI

## Goals

- Route Azure OpenAI calls through **agentgateway** and understand why a dedicated AI gateway matters
- See how agentgateway injects credentials automatically — no api-key in client code
- Apply rate limiting to LLM traffic using `AgentgatewayPolicy`
- (Optional) Connect a kagent ModelConfig through the gateway

## Background

kgateway has split into two products:

| Product | Data plane | Purpose |
|---|---|---|
| **kgateway + Envoy** | C++ | HTTP/gRPC ingress & egress (labs 1–4) |
| **agentgateway** | Rust | AI-first: LLM routing, MCP, A2A |

agentgateway understands LLM semantics natively. It knows how to talk to Azure OpenAI, Anthropic, Gemini, Bedrock and others — routing, credential injection, token-aware rate limiting, and prompt guardrails are all first-class features, not bolt-ons.

## Architecture

```
curl / kagent agent
        │
        ▼  http://ai-gateway.127.0.0.1.nip.io:8089
 ┌─────────────────────┐
 │    agentgateway     │  ← AgentgatewayBackend: provider config, credential injection
 │  (Rust data plane)  │  ← AgentgatewayPolicy: rate limiting, guardrails
 └─────────────────────┘
        │  HTTPS — TLS handled automatically
        ▼
  Azure OpenAI
  <your-resource>.openai.azure.com
```

Key insight: the API key never leaves the cluster. agentgateway reads it from a Kubernetes Secret and injects it as the `api-key` header on every request to Azure. Clients send standard OpenAI-format requests with no credentials.

---

## Setup

Prerequisites: `install-agentgateway` must have run (done as part of `install-all` in a fresh cluster).

```bash
./scripts/workshop.sh setup-ai-gateway
```

This applies:

- `manifests/guardrails/agentgateway-backend.yaml` — `AgentgatewayBackend` with Azure provider config and Secret reference
- `manifests/guardrails/agentgateway-route.yaml` — `HTTPRoute` routing all traffic to the Azure backend

The setup script also creates the `azure-openai-secret` from `AZURE_OPENAI_API_KEY` in `.env`.

Verify the backend and route are accepted:

```bash
kubectl get agentgatewaybackend -n agentgateway-system
kubectl get httproute -n agentgateway-system
```

---

## Exercise A — Direct vs gateway

**1. Call Azure OpenAI directly** (api-key required, full Azure URL):

> Load your endpoint and key first: `set -a && source .env && set +a`

```bash
curl -s -X POST \
  "${AZURE_OPENAI_ENDPOINT}openai/deployments/gpt-5/chat/completions?api-version=2024-12-01-preview" \
  -H "Content-Type: application/json" \
  -H "api-key: ${AZURE_OPENAI_API_KEY}" \
  -d '{"messages":[{"role":"user","content":"What is an AI gateway in one sentence?"}],"max_completion_tokens":40}' \
  | jq '.choices[0].message.content'
```

**2. Call through agentgateway** (no api-key, standard OpenAI URL):

```bash
curl -s -X POST \
  "http://ai-gateway.127.0.0.1.nip.io:8089/v1/chat/completions" \
  -H "Content-Type: application/json" \
  -d '{"model":"gpt-5","messages":[{"role":"user","content":"What is an AI gateway in one sentence?"}],"max_completion_tokens":40}' \
  | jq '.choices[0].message.content'
```

The responses are identical. Notice what changed:
- No `api-key` header — agentgateway injects it from the Secret
- Standard `/v1/chat/completions` path — agentgateway rewrites to the Azure deployment endpoint
- No Azure-specific URL — agentgateway handles provider routing

**What happens if you send a request without a valid key?** Try removing the Secret:

```bash
kubectl delete secret azure-openai-secret -n agentgateway-system

curl -s -X POST \
  "http://ai-gateway.127.0.0.1.nip.io:8089/v1/chat/completions" \
  -H "Content-Type: application/json" \
  -d '{"model":"gpt-5","messages":[{"role":"user","content":"ping"}],"max_completion_tokens":5}' \
  | jq .
# Expect: 401 from Azure (no key injected)

# Restore
./scripts/workshop.sh setup-ai-gateway
```

---

## Exercise B — Rate limiting

Apply a rate limit via `AgentgatewayPolicy`. This limits each client IP to **3 requests per minute** to make it easy to trigger during the lab:

```bash
kubectl apply -f- <<EOF
apiVersion: agentgateway.dev/v1alpha1
kind: AgentgatewayPolicy
metadata:
  name: azure-llm-ratelimit
  namespace: agentgateway-system
spec:
  targetRefs:
    - group: gateway.networking.k8s.io
      kind: HTTPRoute
      name: azure-llm
  traffic:
    rateLimit:
      local:
        - requests: 3
          unit: Minutes
EOF
```

**Exhaust the limit** — run 5 requests quickly:

```bash
for i in $(seq 1 5); do
  echo -n "Request $i: "
  curl -s -o /dev/null -w "HTTP %{http_code}\n" -X POST \
    "http://ai-gateway.127.0.0.1.nip.io:8089/v1/chat/completions" \
    -H "Content-Type: application/json" \
    -d '{"model":"gpt-5","messages":[{"role":"user","content":"ping"}],"max_completion_tokens":3}'
done
```

Expected output:
```
Request 1: HTTP 200
Request 2: HTTP 200
Request 3: HTTP 200
Request 4: HTTP 429
Request 5: HTTP 429
```

**429 means agentgateway rejected the request — Azure OpenAI was never called.** This protects both cost and quota.

Clean up the rate limit:

```bash
kubectl delete agentgatewaypolicy azure-llm-ratelimit -n agentgateway-system
```

---

## Exercise C — Inspect the AgentgatewayBackend

Look at the backend configuration agentgateway is using:

```bash
kubectl get agentgatewaybackend azure-openai -n agentgateway-system -o yaml
```

Notice `spec.ai.provider.azure` — this tells agentgateway exactly how to construct the Azure OpenAI endpoint URL, which API version to use, and which model deployment to target. The Secret reference in `spec.policies.auth` tells it where to find the credential.

Compare this to what a client sends:

```bash
# Client sends a simple OpenAI-format request (no Azure specifics)
curl -s -X POST \
  "http://ai-gateway.127.0.0.1.nip.io:8089/v1/chat/completions" \
  -H "Content-Type: application/json" \
  -d '{"model":"gpt-5","messages":[{"role":"user","content":"List three cloud providers"}],"max_completion_tokens":30}' \
  | jq '{model, finish_reason: .choices[0].finish_reason, content: .choices[0].message.content}'
```

The provider abstraction means you can switch from Azure OpenAI to OpenAI, Anthropic, or Bedrock by changing the `AgentgatewayBackend` — not the client code.

---

## Exercise D — (Optional) Connect kagent through the gateway

> Route a kagent agent's LLM traffic through agentgateway so the same policies apply to agent calls.

Create a ModelConfig in kagent that points at the agentgateway endpoint.

agentgateway exposes a standard OpenAI-compatible API, so use `provider: OpenAI` — this makes kagent send `/v1/chat/completions` requests that agentgateway understands. The existing `kagent-azureopenai` secret is referenced so kagent has a valid credential reference (agentgateway will override it with the key from `azure-openai-secret`):

```bash
kubectl apply -f manifests/guardrails/modelconfig-via-gateway.yaml
```

> **Why a Service DNS name, not `ai-gateway.127.0.0.1.nip.io`?** This call happens
> *inside the cluster* (the kagent pod calls the gateway). From within a pod,
> `127.0.0.1` is the pod itself — the nip.io address would never reach the gateway,
> on any cluster including kind. Pod-to-pod traffic uses the Kubernetes Service DNS
> name `agentgateway-proxy.agentgateway-system.svc.cluster.local:8089`, which is
> portable across kind, minikube, AKS, and EKS. The manifest applied above uses it:
>
> ```yaml
> spec:
>   provider: OpenAI
>   model: gpt-5
>   apiKeySecret: kagent-azureopenai
>   apiKeySecretKey: AZURE_OPENAI_API_KEY
>   openAI:
>     baseUrl: "http://agentgateway-proxy.agentgateway-system.svc.cluster.local:8089"
> ```

Switch an agent to this ModelConfig in the kagent UI:

1. Open `http://kagent.127.0.0.1.nip.io:8088`
2. Select any agent → Edit → Model Config → choose `gateway-model-config`
3. Ask the agent something — the request now routes through agentgateway
4. Apply the 3-request rate limit from Exercise B, then send 4+ messages quickly to watch the agent get throttled

Clean up:

```bash
kubectl delete modelconfig gateway-model-config -n kagent
```

---

## Verification checklist

- [ ] Gateway call returns the same LLM response as the direct call (Exercise A)
- [ ] Gateway call requires no `api-key` header — agentgateway injects it (Exercise A)
- [ ] Requests 4+ return HTTP 429 after exhausting the rate limit (Exercise B)
- [ ] `kubectl get agentgatewaybackend` shows the Azure provider config (Exercise C)

---

## Cleanup

```bash
kubectl delete agentgatewaypolicy azure-llm-ratelimit -n agentgateway-system --ignore-not-found
kubectl delete httproute azure-llm -n agentgateway-system --ignore-not-found
kubectl delete agentgatewaybackend azure-openai -n agentgateway-system --ignore-not-found
kubectl delete secret azure-openai-secret -n agentgateway-system --ignore-not-found
kubectl delete modelconfig gateway-model-config -n kagent --ignore-not-found

# Or destroy everything:
./scripts/workshop.sh destroy
```
