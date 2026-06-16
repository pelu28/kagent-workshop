# Concepts — kagent, kgateway, and agentgateway

This page gives the background the labs build on. Read it once before the workshop, or
refer back to it whenever you want the "why" behind a command. It assumes you know
Kubernetes basics (pods, deployments, services, CRDs) but nothing about agents or the
Gateway API.

## The big picture

The workshop wires together three open-source projects, each solving a different problem:

- **kagent** runs AI agents *inside* Kubernetes, as first-class API objects.
- **kgateway** routes ordinary HTTP/gRPC traffic in and out of the cluster (the Kubernetes Gateway API, with Envoy as the data plane).
- **agentgateway** routes *LLM and agent* traffic specifically, applying AI-aware policy.

A useful one-line mental model: kagent is the thing *doing* the work, kgateway is the
front door for normal traffic, and agentgateway is the front door (and policy
checkpoint) for traffic going to language models.

## kagent

### What it is

kagent is a framework for running AI agents natively on Kubernetes. Instead of an agent
being a script you run on a laptop, it is a Kubernetes object you declare in YAML and the
cluster keeps running for you. Because agents are ordinary API resources, they inherit
everything Kubernetes already gives you: RBAC, namespaces, audit logging, GitOps, and the
standard `kubectl` workflow.

### The core CRDs

kagent introduces a handful of Custom Resource Definitions. Three matter for this workshop:

- **Agent** — defines a single agent: its system prompt, which model it uses, and which tools it may call. This is the object you create to "make an agent."
- **ModelConfig** — describes how to reach a language model (provider, deployment, endpoint, and a reference to the credential Secret). An Agent points at a ModelConfig rather than embedding model settings directly, so many agents can share one model configuration.
- **ToolServer** (an MCP server) — exposes a set of tools (for example `kubectl` operations or PromQL queries) that agents are allowed to call.

The demo profile used in the labs ships several ready-made agents — notably
`observability-agent` (Kubernetes + Prometheus diagnostics), `k8s-agent` (cluster
inspection and remediation), and `promql-agent` (a PromQL helper sub-agent) — so you do
not have to author an agent to start exploring.

### How the controller works (reconciliation)

kagent follows the standard Kubernetes controller pattern. You declare *desired state*
(an `Agent` resource), and the kagent **controller** watches for changes and
**reconciles** the cluster toward that state — creating or updating the Deployment and
pod that actually run the agent, wiring in the ModelConfig and ToolServers, and writing
the observed state back to the resource's `status`. Edit the Agent and the controller
rolls the change out automatically; you can watch this with
`kubectl get pods -n kagent -w` while you apply an update. This is the same loop that
manages Deployments and Services — kagent just adds agents to the set of things
Kubernetes knows how to keep running.

### What happens at runtime

When you talk to an agent (through the kagent UI or CLI), the flow is:

1. Your message goes to the **Agent**, which combines it with the system prompt and the list of available tools.
2. The agent calls the **LLM** (via its ModelConfig) to decide what to do.
3. If the model wants to use a tool, the agent calls the **MCP ToolServer**, which executes it (for example, running a read-only `kubectl` command against the **Kubernetes API**).
4. Results flow back to the model, which produces the final answer.

The **Model Context Protocol (MCP)** is the open standard that lets agents call tools in
a uniform way; a ToolServer can wrap almost any API. Agents can also **delegate to
sub-agents** (for instance, `observability-agent` leaning on `promql-agent`), which keeps
each agent focused.

### Why tool transparency matters

In the kagent UI, every tool call exposes its **Arguments** and **Results**. You can see
exactly what the agent asked for and what came back. This is the feature to lean on
during the labs: it turns the agent from a black box into something you can audit, debug,
and trust — and it is what makes "agents in production" a defensible idea rather than a
leap of faith.

## kgateway

kgateway implements the **Kubernetes Gateway API** — the modern, role-oriented successor
to Ingress controllers — using **Envoy** as its data plane. The Gateway API splits
responsibilities across a small hierarchy:

- **GatewayClass** — registers a controller (here, kgateway) at the cluster level.
- **Gateway** — a concrete listener: a port, protocol, and optional TLS/hostname.
- **HTTPRoute** — the L7 rules: match on path, header, or hostname and forward to a backend Service, with optional weighting for canaries and splits.

Compared with the old Ingress resource, the Gateway API is portable across
implementations, far more expressive, and cleanly separates the cluster operator's
concerns (the Gateway) from the application team's concerns (the HTTPRoutes). In Labs 1–4
all workshop services (the kagent UI, httpbin, Grafana, demo-shop) are reached through a
single kgateway listener.

## agentgateway, and why it is separate from kgateway

Lab 5 introduces **agentgateway**, a different data plane aimed specifically at AI
traffic. It is easy to assume one gateway should handle everything, so it is worth being
precise about why there are two.

Envoy — kgateway's data plane — is optimized for **stateless REST**: one request in, one
backend, one response out. LLM and agent traffic does not look like that. It is
**streaming** (tokens arrive incrementally), uses **long-lived connections**, and carries
**per-session context**. It also needs policies that only make sense for AI: injecting a
provider API key so it never appears in client code, **rate limiting by token usage**,
**model allowlisting**, prompt/response **guardrails** (such as PII redaction), and cost
tracking. agentgateway is built for this from the ground up, with native understanding of
providers like Azure OpenAI, OpenAI, Anthropic, Google Gemini and Vertex AI, Amazon
Bedrock, Ollama, vLLM, and any OpenAI-compatible endpoint.

| | kgateway | agentgateway |
|---|---|---|
| **Handles** | HTTP/gRPC ingress & egress | LLM / agent (and MCP) traffic |
| **Data plane** | Envoy (C++) | purpose-built (Rust) |
| **Traffic shape** | stateless request/response | streaming, long-lived, session-aware |
| **Key config** | `Gateway`, `HTTPRoute` | `AgentgatewayBackend`, `AgentgatewayPolicy` |
| **Typical policy** | path/header routing, weighting, TLS | credential injection, token rate limits, model allowlists, guardrails |
| **In this workshop** | Labs 1–4, port 8088 | Lab 5, port 8089 |

The payoff of routing LLM calls through agentgateway is **provider abstraction and
central policy**: clients send a plain OpenAI-format request with no credentials, and the
gateway injects the key, enforces rate limits, and can swap Azure OpenAI for another
provider by changing one `AgentgatewayBackend` manifest — not the client code. In Lab 5
you see this directly: the same request works with and without the gateway, but only the
gateway path is rate-limited and credential-free.

### One subtlety: internal vs external addresses

The gateway is reached two different ways depending on *who* is calling:

- **From your laptop** (curl, a browser), you reach it from *outside* the cluster — on kind via its host-port mapping and the `*.127.0.0.1.nip.io` URLs, or on any other cluster via `./scripts/workshop.sh forward`.
- **From inside the cluster** (for example, a kagent agent calling the AI gateway in Lab 5 Exercise D), you use the Kubernetes **Service DNS** name `agentgateway-proxy.agentgateway-system.svc.cluster.local:8089` — never a `127.0.0.1` address, because inside a pod `127.0.0.1` is the pod itself.

Same gateway, two addresses, because "localhost" means something different inside a pod
than it does on your machine.

## Where to go next

- kagent: https://kagent.dev/docs
- kgateway: https://kgateway.dev/docs
- agentgateway: https://agentgateway.dev/docs
- Model Context Protocol: https://modelcontextprotocol.io
