# Lab 1 — Bootstrap kagent on kind

## Goals

- Create a local kind cluster
- Install kagent with the **demo** profile (bundled agents + MCP tools)
- Open the kagent dashboard and list agents

## Steps

### 1. Configure environment

**macOS / Linux / WSL:**

```bash
cp .env.example .env
# Set AZURE_OPENAI_API_KEY to the value provided by the facilitator
set -a && source .env && set +a
./scripts/workshop.sh check
```

**Windows PowerShell:**

```powershell
Copy-Item .env.example .env
# Set AZURE_OPENAI_API_KEY to the value provided by the facilitator
.\scripts\workshop.ps1 check
```

### 2. Create the cluster

```bash
./scripts/workshop.sh cluster    # macOS / Linux / WSL
```

```powershell
.\scripts\workshop.ps1 cluster    # Windows PowerShell
```

Verify:

```bash
kubectl get nodes
kubectl config current-context   # kind-kagent-workshop
```

### 3. Install kagent

```bash
./scripts/workshop.sh install-kagent
```

Expected agents (via CLI):

```bash
kagent get agent
```

You should see **observability-agent**, **k8s-agent**, **helm-agent**, and others from the demo profile.

### 4. Open the dashboard

```bash
./scripts/workshop.sh open-dashboard
```

This starts a port-forward and opens **http://localhost:8082** in your browser. Complete or skip the welcome wizard. Keep this terminal tab open (Ctrl+C to stop the port-forward when done).

> **Note:** After Lab 2 (install-kgateway), the dashboard is also accessible at `http://kagent.127.0.0.1.nip.io:8088` without port-forwarding.

### 5. First conversation (k8s-agent)

In the UI, open **k8s-agent** (or your first Kubernetes agent) and ask:

> What API resources are running in my cluster?

Expand **Arguments** and **Results** to see tool calls (for example `kubectl`).

CLI equivalent:

```bash
kagent invoke --agent k8s-agent -t "What namespaces exist in this cluster?"
```

## Verification checklist

- [ ] `kubectl get pods -n kagent` shows Running pods
- [ ] `kagent get agent` lists observability-agent
- [ ] Dashboard loads on port 8082
- [ ] At least one agent responds with tool output

## Troubleshooting

| Symptom | Action |
|---------|--------|
| `AZURE_OPENAI_API_KEY` error | `source .env` before install, or ask the facilitator for the key |
| Pods Pending | `kubectl describe pod -n kagent` — often insufficient Docker memory |
| CLI not found | Re-run install script or `brew install kagent` |

## Next lab

[Lab 2 — kgateway + httpbin](lab-02-kgateway-httpbin.md)
