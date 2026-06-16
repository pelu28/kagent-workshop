# kagent + kgateway Half-Day Workshop

Hands-on workshop (~3 hours) for running [kagent](https://kagent.dev) AI agents and [kgateway](https://kgateway.dev) on a local **kind** cluster. You install both platforms, deploy a breakable demo app, triage incidents with the bundled **observability-agent** (SRE-style workflows), and route traffic through kgateway.

## Prerequisites

| Tool | Purpose |
|------|---------|
| Docker (**10 GB+ RAM required**) | 3-node kind cluster (1 control-plane + 2 workers) |
| [kind](https://kind.sigs.k8s.io/) | Local Kubernetes |
| kubectl | Cluster access |
| Helm 3 | kgateway install |
| curl | CLI install, smoke tests |
| Azure OpenAI API key + endpoint | kagent LLM provider (both provided by facilitator) |
| envsubst (gettext) | Fills the endpoint into manifests at apply time (preinstalled on most macOS/Linux; `apt install gettext-base` / `brew install gettext` if missing) |

Optional: [kagent CLI](https://kagent.dev/docs/kagent/getting-started/quickstart) (`brew install kagent` or install script).

## Cross-platform support

| Platform | Recommended entry |
|----------|-------------------|
| **macOS** | `./scripts/workshop.sh <command>` |
| **Linux** | `./scripts/workshop.sh <command>` |
| **Windows (WSL2)** | `./scripts/workshop.sh <command>` inside WSL |
| **Windows (PowerShell)** | `.\scripts\workshop.ps1 <command>` |

All platforms need Docker Desktop (Windows) or Docker Engine (Linux/macOS), plus `kind`, `kubectl`, and `helm` on your `PATH`.

Load secrets from `.env`:

```bash
# macOS / Linux / Git Bash / WSL
cp .env.example .env
set -a && source .env && set +a
```

```powershell
# Windows PowerShell — workshop.ps1 loads .env automatically
Copy-Item .env.example .env
# Edit .env, then:
.\scripts\workshop.ps1 check
```

On Windows, install the **kagent CLI** manually if `curl | bash` is unavailable ([kagent install docs](https://kagent.dev/docs/kagent/introduction/installation)).

## Quick start (facilitator bootstrap)

**macOS / Linux / WSL:**

```bash
cp .env.example .env
# Edit .env and set AZURE_OPENAI_API_KEY and AZURE_OPENAI_ENDPOINT (both from facilitator)
set -a && source .env && set +a

./scripts/workshop.sh check
./scripts/workshop.sh cluster
./scripts/workshop.sh install-all
./scripts/workshop.sh deploy-app
./scripts/workshop.sh deploy-httpbin
./scripts/workshop.sh open-dashboard   # http://localhost:8082
```

**Windows PowerShell:**

```powershell
Copy-Item .env.example .env
# Edit .env and set AZURE_OPENAI_API_KEY and AZURE_OPENAI_ENDPOINT (both from facilitator)

.\scripts\workshop.ps1 check
.\scripts\workshop.ps1 cluster
.\scripts\workshop.ps1 install-all
.\scripts\workshop.ps1 deploy-app
.\scripts\workshop.ps1 deploy-httpbin
.\scripts\workshop.ps1 open-dashboard
```

## Running on your own cluster (minikube / AKS / EKS / existing)

kind is the default, but the workshop runs on any cluster. Skip the `cluster`
command and point kubectl at your context:

```bash
kubectl config use-context <your-context>     # or: ./scripts/workshop.sh ... with current context
./scripts/workshop.sh install-all
```

The only kind-specific detail is browser/curl access to the gateways. kind maps
host ports so the `*.127.0.0.1.nip.io:8088/:8089` URLs work directly; other
clusters have no such mapping. On those, run in a **separate terminal**:

```bash
./scripts/workshop.sh forward      # PowerShell: .\scripts\workshop.ps1 forward
```

This tunnels the gateways to localhost, so the **exact same nip.io URLs work** —
no manifest edits, no LoadBalancer, no external IP. (`nip.io` resolves to
127.0.0.1, which is where the tunnel listens.) An external/LoadBalancer address
is only needed when the gateway is a shared central ingress across clusters —
not for this self-contained workshop. In-cluster traffic (e.g. kagent → the AI
gateway in lab-05) uses Kubernetes Service DNS and is already cluster-agnostic.

## Workshop labs

New to kagent, kgateway, or the Gateway API? Read [docs/concepts.md](docs/concepts.md)
first — it explains what each project is, how kagent's controller and CRDs work, and why
kgateway and agentgateway are separate.

| Lab | Doc | Time |
|-----|-----|------|
| 1 — Bootstrap kagent | [docs/lab-01-bootstrap.md](docs/lab-01-bootstrap.md) | ~35 min |
| 2 — kgateway + httpbin | [docs/lab-02-kgateway-httpbin.md](docs/lab-02-kgateway-httpbin.md) | ~40 min |
| 3 — Demo application | [docs/lab-03-demo-app.md](docs/lab-03-demo-app.md) | ~35 min |
| 4 — SRE agent exercises | [docs/lab-04-sre-agent.md](docs/lab-04-sre-agent.md) | ~50 min |
| 5 — kgateway guardrails | [docs/lab-05-guardrails.md](docs/lab-05-guardrails.md) | ~20 min |

Facilitators: the instructor guide and slides are distributed separately (they are not part of this public repository).

## SRE agents in kagent

There is no CRD named `sre-agent`. This workshop uses bundled agents from `kagent install --profile demo`:

- **observability-agent** — primary lab agent (Prometheus, Grafana, Kubernetes diagnostics)
- **k8s-agent** — cluster inspection and remediation tools
- **promql-agent** — PromQL helper (delegated by observability-agent)

## Fault injection

After deploying `demo-shop`:

```bash
./scripts/workshop.sh break-probes      # CrashLoopBackOff via bad liveness probe
./scripts/workshop.sh bad-rollout       # ImagePullBackOff
./scripts/workshop.sh memory-pressure   # OOM / restarts
./scripts/workshop.sh reset-demo-shop   # restore healthy state
```

## Command reference

```bash
./scripts/workshop.sh help
./scripts/workshop.sh version
./scripts/workshop.sh destroy
```

Windows PowerShell:

```powershell
.\scripts\workshop.ps1 help
.\scripts\workshop.ps1 version
.\scripts\workshop.ps1 destroy
```

## Minikube (optional)

kind is the supported path. For minikube, create a cluster, set `kubectl` context, then run `./scripts/workshop.sh install-all` and the same lab steps. Ensure the cluster has enough memory (≥8GB).

## Upstream references

- [kagent quickstart](https://kagent.dev/docs/kagent/getting-started/quickstart)
- [kgateway quickstart](https://kgateway.dev/docs/envoy/latest/quickstart/)
- [kgateway guardrails + kagent](https://kagent.dev/blog/kgateway-guardrails)
- [observability-agent](https://kagent.dev/agents/observability-agent)

## Cleanup

```bash
./scripts/workshop.sh destroy
```
