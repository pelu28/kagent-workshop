# Lab 3 — Demo application and observability

## Goals

- Deploy the **demo-shop** test application
- Install a slim metrics + Prometheus + Grafana stack
- Confirm the environment is ready for SRE agent labs

## Steps

### 1. Deploy demo-shop

```bash
./scripts/workshop.sh deploy-app
```

```bash
kubectl get pods,svc -n demo-shop
curl -s $(kubectl get svc api -n demo-shop -o jsonpath='{.spec.clusterIP}'):8080/ || \
  kubectl run curl-test --rm -it --restart=Never --image=curlimages/curl -- \
  curl -s demo-shop-api.demo-shop.svc:8080/
```

Workloads:

| Deployment | Image | Role |
|------------|-------|------|
| `frontend` | nginx | Static UI |
| `api` | hello-app:2.0 | Sample API |

### 2. Install observability (if not done in bootstrap)

```bash
./scripts/workshop.sh install-observability
```

Components in namespace `observability`:

- Prometheus (scrapes pods with `prometheus.io/scrape` annotations)
- Grafana (admin / admin, anonymous read enabled for labs)
- metrics-server in `kube-system`

Verify:

```bash
kubectl top nodes
kubectl top pods -n demo-shop
```

Port-forward Grafana (optional):

```bash
kubectl port-forward -n observability svc/grafana 3000:3000
# http://localhost:3000
```

### 3. Preview fault injection (do not run yet if doing Lab 4 live)

Available scenarios:

```bash
./scripts/workshop.sh break-probes      # bad liveness probe
./scripts/workshop.sh bad-rollout       # invalid image
./scripts/workshop.sh memory-pressure   # OOM / restarts
./scripts/workshop.sh reset-demo-shop   # restore
```

## Verification checklist

- [ ] All `demo-shop` pods Running (before faults)
- [ ] `kubectl top pods -n demo-shop` works
- [ ] Prometheus pod Running in `observability`
- [ ] Grafana reachable (optional port-forward)

## Next lab

[Lab 4 — SRE agent exercises](lab-04-sre-agent.md)
