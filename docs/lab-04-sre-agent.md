# Lab 4 — SRE agent exercises (observability-agent)

## Goals

- Use **observability-agent** to triage injected failures in `demo-shop`
- Practice UI and CLI workflows
- Interpret tool calls (kubectl, Prometheus, Grafana)
- (Exercise F) Build and test your own SRE agent with a custom system prompt

There is no agent named `sre-agent`; **observability-agent** is the primary SRE-oriented bundled agent.

## Setup

Ensure demo-shop is healthy:

```bash
./scripts/workshop.sh reset-demo-shop
kubectl get pods -n demo-shop
```

Open the dashboard: `./scripts/workshop.sh open-dashboard`

---

## Exercise A — Failing health checks

### Inject

```bash
./scripts/workshop.sh break-probes
```

Wait ~30 seconds. Confirm:

```bash
kubectl get pods -n demo-shop
```

### Prompts (UI or CLI)

**UI:** Open **observability-agent** and send:

> Pods in demo-shop are failing health checks. What is wrong and which workload is affected?

**CLI:**

```bash
kagent invoke --agent observability-agent \
  -t "Pods in demo-shop are failing health checks. What is wrong and which workload is affected?"
```

### Expected behavior

- Agent inspects `demo-shop` pods and events
- Identifies `api` Deployment / CrashLoopBackOff or probe failures
- Mentions bad liveness path `/healthz-does-not-exist` (or equivalent from describe)

### Recover

```bash
./scripts/workshop.sh reset-demo-shop
```

---

## Exercise B — Bad rollout (ImagePullBackOff)

### Inject

```bash
./scripts/workshop.sh bad-rollout
```

### Prompt

> Why is demo-shop/api failing to start? What image is configured?

### Expected behavior

- Agent reports `ImagePullBackOff` / invalid image
- Suggests `kubectl rollout undo deployment/api -n demo-shop` or fixing the image

### Recover

```bash
./scripts/workshop.sh reset-demo-shop
```

---

## Exercise C — Memory pressure / OOM

### Inject

```bash
./scripts/workshop.sh memory-pressure
```

Watch:

```bash
kubectl get pods -n demo-shop -w
```

### Prompt

> Are there OOMKilled containers or elevated restart counts in demo-shop? Summarize root cause.

### Expected behavior

- Agent finds restarts, OOMKilled, or memory limit issues on `api`
- May reference Prometheus metrics if tools reach the workshop Prometheus

### Recover

```bash
./scripts/workshop.sh reset-demo-shop
```

---

## Exercise D — Prometheus-aware triage (Tier B)

Requires `./scripts/workshop.sh install-observability` complete. That step also points
the kagent **Grafana MCP** (`kagent-grafana-mcp`) at the workshop Grafana, so the agent's
`query_prometheus`, `list_datasources`, and `search_dashboards` tools work. (If those
tools error with `no Host in request URL`, the MCP env was not set — see Troubleshooting
below.)

This exercise is where observability becomes the star: the agent doesn't just read events,
it queries live metrics and you watch the same numbers move on a dashboard.

### Step 1 — Open the dashboard, then inject a fault

Open Grafana to the **Workshop SRE — Pod Health** dashboard (it's the default home):

```
http://grafana.127.0.0.1.nip.io:8088      # on kind
# non-kind: ./scripts/workshop.sh forward (separate terminal), then the same URL
```

Inject memory pressure and leave the dashboard visible:

```bash
./scripts/workshop.sh memory-pressure
```

Within ~30–60s the **Total Pod Restarts** and **Pod Restarts Over Time** panels climb and
the **Waiting Containers** table shows the failing `api` container. This is the human view.

### Step 2 — Ask the agent for the metric-backed story

Prompt **observability-agent** (or your `my-sre-agent` from Exercise F):

> Query Prometheus for demo-shop pod health. Which container is restarting, how many times,
> and what is the waiting reason? Cite the PromQL you ran.

Expected: the agent calls `query_prometheus` and reports actual numbers, drawn from
kube-state-metrics. The metrics that exist in this cluster (Prometheus scrapes
kube-state-metrics, not cAdvisor, so use these rather than container memory bytes):

| Signal | PromQL |
|--------|--------|
| Restart count | `sum by (pod) (kube_pod_container_status_restarts_total{namespace="demo-shop"})` |
| Restarts in last 5m | `increase(kube_pod_container_status_restarts_total{namespace="demo-shop"}[5m])` |
| Waiting reason (CrashLoop/ImagePull) | `kube_pod_container_status_waiting_reason{namespace="demo-shop"} == 1` |
| Running pod count | `count(kube_pod_status_phase{namespace="demo-shop", phase="Running"} == 1)` |

Expand the UI **Arguments / Results** panel to show participants the exact query the agent
sent and the raw series it got back — then point at the dashboard showing the same value.
That round-trip (agent → PromQL → result, mirrored by the human dashboard) is the core
observability teaching moment.

### Step 3 — Verify recovery with metrics

```bash
./scripts/workshop.sh reset-demo-shop
```

Ask the agent to re-run the restart query and confirm the count has stopped climbing and
running pods are back to the expected count — a quantitative "all clear" rather than a
guess. Watch the dashboard flip back to green alongside it.

### Compare with k8s-agent

```bash
kagent invoke --agent k8s-agent -t "List pods and events in demo-shop namespace"
```

The teaching point: `k8s-agent` sees Kubernetes API resources and events only;
`observability-agent` (and your custom agent) additionally query Prometheus and reference
Grafana dashboards. Same incident, richer, metric-backed answer.

---

## Exercise E — Safe remediation

After Exercise A or B, ask:

> Suggest a safe remediation for the demo-shop/api issue. Do not apply changes without explaining them.

Recovery:

```bash
./scripts/workshop.sh reset-demo-shop
```

---

## Exercise F — Build your own SRE agent

> Estimated: 15 minutes. Based on [cloudnativedeepdive.com — Building your production-grade SRE agent](https://www.cloudnativedeepdive.com/building-your-production-grade-sre-agent/).

You'll create a custom SRE agent with a tailored system prompt stored in a ConfigMap. The agent uses the same Azure OpenAI backend (`default-model-config`) already configured for the workshop — no extra credentials needed.

### Step 1 — Understand the prompt ConfigMap

Open `manifests/agents/sre-system-prompt.yaml`. This is the system prompt stored as a ConfigMap — a useful pattern because it lets you review, edit, and version-control the prompt independently of the Kubernetes resource.

```bash
kubectl apply -f manifests/agents/sre-system-prompt.yaml
kubectl get configmap my-sre-prompt -n kagent -o jsonpath='{.data.system-prompt}' | head -20
```

> **Note:** The kagent Agent CR stores the system message as an inline string — it does not read from ConfigMaps at runtime. The ConfigMap is the human-readable source of truth; the Agent CR carries the same content inlined. If you edit the prompt, update both files and re-apply the Agent.

Also check the RemoteMCPServer name in your cluster (it must match what's in `custom-sre-agent.yaml`):

```bash
kubectl get remotemcpserver -n kagent
```

If the name differs from `kagent-tool-server`, edit `manifests/agents/custom-sre-agent.yaml` before the next step.

### Step 2 — Apply the custom Agent

```bash
kubectl apply -f manifests/agents/custom-sre-agent.yaml
```

The kagent controller creates a Deployment. An init container (`skills-init`) clones the SRE skill from GitHub — the skill's `SKILL.md` defines which Kubernetes tools the agent can call.

Verify it is ready:

```bash
kubectl get agent my-sre-agent -n kagent
```

Within a few seconds the agent should appear in the kagent UI at `http://kagent.127.0.0.1.nip.io:8088`.

### Step 3 — Inject a failure and compare

Inject a fault you've already seen:

```bash
./scripts/workshop.sh break-probes
```

Now ask **both** `observability-agent` and `my-sre-agent` the same question:

> Pods in demo-shop are failing. Investigate and recommend a fix.

**CLI comparison:**

```bash
kagent invoke --agent observability-agent \
  -t "Pods in demo-shop are failing. Investigate and recommend a fix."

kagent invoke --agent my-sre-agent \
  -t "Pods in demo-shop are failing. Investigate and recommend a fix."
```

Look for differences in:
- Investigation sequence (does yours follow the structured process in the prompt?)
- How cautious the agent is about proposing remediation
- Tone and conciseness

### Step 4 — Customise the prompt (optional)

Edit the prompt in the ConfigMap (your source of truth in git), then re-apply the Agent CR:

```bash
# 1. Edit the source of truth
kubectl edit configmap my-sre-prompt -n kagent

# 2. Copy the updated text into custom-sre-agent.yaml spec.declarative.systemMessage
#    then re-apply:
kubectl apply -f manifests/agents/custom-sre-agent.yaml
```

The agent pod restarts automatically when the Agent CR changes. Try:
- Adding your cluster's specific namespaces or service names
- Changing the remediation approval threshold
- Adding a "preferred PromQL queries" section so the agent consistently reaches for your dashboards

### Step 5 — Clean up

```bash
kubectl delete agent my-sre-agent -n kagent
./scripts/workshop.sh reset-demo-shop
```

---

## Troubleshooting — Grafana MCP

If a Grafana/Prometheus tool fails with `list datasources: Get "https:///api/datasources": http: no Host in request URL`, the `kagent-grafana-mcp` deployment has an empty/placeholder `GRAFANA_URL` (the demo profile ships it with no scheme and a trailing `/api`). `install-observability` now fixes this automatically; to apply it by hand:

```bash
kubectl set env deployment/kagent-grafana-mcp -n kagent \
  GRAFANA_URL=http://grafana.observability.svc.cluster.local:3000
kubectl rollout status deployment/kagent-grafana-mcp -n kagent
```

Two supporting details: the workshop Grafana runs with anonymous **Admin** (set in `grafana.yaml`) so the MCP can list datasources/dashboards without a token, and the custom agent intentionally omits `query_loki_logs` — there is no Loki in this workshop, so that tool would always fail.

## Success criteria

- [ ] Expanded **Arguments / Results** in UI show tool invocations
- [ ] Agent correctly names the failing Deployment (`api`)
- [ ] Participant can explain one manual recovery step
- [ ] Optional: compared observability-agent vs k8s-agent responses
- [ ] (Exercise F) Custom SRE agent created, tested, and compared against bundled agent

## Optional stretch

- [khook](https://github.com/kagent-dev/khook) auto-trigger on `probe-failed` (see facilitator guide)
- Add `builtin.kubernetes.execute_command` to your SRE agent and test whether the approval prompt in the system prompt prevents autonomous remediations

## Next lab

[Lab 5 — kgateway AI gateway](lab-05-guardrails.md)
