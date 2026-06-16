# Lab 2 — kgateway and httpbin

## Goals

- Install kgateway and Gateway API CRDs
- Understand the Gateway → HTTPRoute → Service traffic path
- Send traffic through the kgateway data plane without port-forwarding

## Steps

### 1. Install kgateway

```bash
./scripts/workshop.sh install-kgateway
```

This does more than just install the Helm chart — it also:

- Applies `manifests/kgateway/gateway.yaml` (creates the shared `http` Gateway)
- Patches the kgateway proxy pod for kind ingress (`hostPort: 80` on the control-plane node)
- Applies `manifests/kgateway/httproutes-workshop.yaml` (nip.io routes for all workshop services)

After this step, the kagent UI is accessible at `http://kagent.127.0.0.1.nip.io:8088` in addition to the port-forward from Lab 1.

### 2. Verify kgateway control plane

```bash
kubectl get pods -n kgateway-system
kubectl get gatewayclass kgateway
kubectl get gateway http -n kgateway-system
```

The Gateway should show `PROGRAMMED: True`.

### 3. Deploy httpbin

```bash
./scripts/workshop.sh deploy-httpbin
```

This deploys the httpbin app and its HTTPRoute:

- [manifests/kgateway/httpbin.yaml](../manifests/kgateway/httpbin.yaml) — Namespace + Deployment + Service
- [manifests/kgateway/httproute.yaml](../manifests/kgateway/httproute.yaml) — HTTPRoute: `httpbin.127.0.0.1.nip.io → httpbin:8000`

Check the route:

```bash
kubectl get httproute -A
kubectl get httproute httpbin -n httpbin -o yaml
```

Look for `Accepted` and `ResolvedRefs` in the status conditions.

### 4. Smoke test (no port-forward needed)

```bash
./scripts/workshop.sh test-httpbin
```

Or manually:

```bash
curl -i http://httpbin.127.0.0.1.nip.io:8088/headers
```

Expect **HTTP/1.1 200** and JSON headers from httpbin.

### 5. Architecture

```mermaid
sequenceDiagram
  participant Client as curl (host)
  participant Kind as kind node :8088
  participant Proxy as kgateway proxy (hostPort 80)
  participant Httpbin as httpbin:8000
  Client->>Kind: GET httpbin.127.0.0.1.nip.io:8088/headers
  Kind->>Proxy: → containerPort 80
  Proxy->>Httpbin: matched by HTTPRoute, forward
  Httpbin-->>Proxy: 200 JSON
  Proxy-->>Client: 200 JSON
```

`*.127.0.0.1.nip.io` resolves to `127.0.0.1` via public DNS — no `/etc/hosts` edits needed.

### 6. Workshop URLs (all active after this lab)

| Service | URL | Credentials |
|---------|-----|-------------|
| httpbin | http://httpbin.127.0.0.1.nip.io:8088 | — |
| kagent UI | http://kagent.127.0.0.1.nip.io:8088 | — |
| Grafana | http://grafana.127.0.0.1.nip.io:8088 | admin / admin |
| demo-shop | http://demo-shop.127.0.0.1.nip.io:8088 | — |

Grafana and demo-shop require their apps to be deployed first.

## Verification checklist

- [ ] kgateway controller pod Running
- [ ] Gateway `http` shows `PROGRAMMED: True`
- [ ] `curl http://httpbin.127.0.0.1.nip.io:8088/headers` returns 200
- [ ] `http://kagent.127.0.0.1.nip.io:8088` opens in browser (no port-forward)

## Troubleshooting

| Symptom | Action |
|---------|--------|
| Gateway proxy CrashLoopBackOff on macOS | Docker: disable Rosetta, recreate kind cluster (see kgateway docs) |
| `ERR_EMPTY_RESPONSE` on nip.io URLs | Gateway proxy not patched — re-run `./scripts/workshop.sh install-kgateway` |
| HTTPRoute not Accepted | `kubectl describe httproute httpbin -n httpbin` — check parentRef matches gateway name |
| `nip.io` not resolving | DNS blocked; add `127.0.0.1 httpbin.127.0.0.1.nip.io` to `/etc/hosts` as fallback |

## Next lab

[Lab 3 — Demo application](lab-03-demo-app.md)
