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

Requires `./scripts/workshop.sh install-observability` complete.

### Prompt

> Are there Prometheus metrics or scrape targets for demo-shop? Is error rate or restart count elevated?

### Compare with k8s-agent

```bash
kagent invoke --agent k8s-agent -t "List pods and events in demo-shop namespace"
```

Note: observability-agent combines metrics + logs; k8s-agent focuses on Kubernetes API resources.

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
