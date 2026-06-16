# Cross-platform workshop CLI for Windows PowerShell (native, no WSL required).
# Usage: .\scripts\workshop.ps1 <command>
param(
    [Parameter(Position = 0)]
    [string]$Command = "help"
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $Root

function Load-EnvFile {
    $envPath = Join-Path $Root ".env"
    if (-not (Test-Path $envPath)) { return }
    Get-Content $envPath | ForEach-Object {
        $line = $_.Trim()
        if ($line -eq "" -or $line.StartsWith("#")) { return }
        $idx = $line.IndexOf("=")
        if ($idx -lt 1) { return }
        $name = $line.Substring(0, $idx).Trim()
        $value = $line.Substring($idx + 1).Trim()
        Set-Item -Path "env:$name" -Value $value
    }
}

function Require-Command([string]$Name) {
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Required command not found: $Name"
    }
}

# Azure resource name = hostname prefix of the endpoint.
# e.g. https://my-resource.openai.azure.com/ -> my-resource
function Get-AzureResourceName {
    if (-not $env:AZURE_OPENAI_ENDPOINT) { return "" }
    $h = $env:AZURE_OPENAI_ENDPOINT -replace '^[a-z]+://', ''
    return ($h -split '\.')[0]
}

# envsubst equivalent: replace ${VAR} placeholders from the current env, then
# pipe to kubectl apply. The manifest on disk keeps only placeholders, so the
# real endpoint/resource is never committed.
function Apply-Template([string]$Path) {
    $content = Get-Content $Path -Raw
    $content = $content.Replace('${AZURE_OPENAI_ENDPOINT}', "$env:AZURE_OPENAI_ENDPOINT")
    $content = $content.Replace('${AZURE_OPENAI_RESOURCE_NAME}', (Get-AzureResourceName))
    $content | kubectl apply -f -
}

function Show-Help {
    @"
Usage: .\scripts\workshop.ps1 <command>

Commands:
  check                 Verify prerequisites
  cluster               Create kind cluster  (skip if using minikube/existing cluster)
  use-context [NAME]    Switch kubectl context — use for minikube or existing clusters
  destroy               Delete kind cluster

  install-kagent        Install kagent (Azure OpenAI provider)
  install-kgateway      Install kgateway (Envoy-based HTTP gateway)
  install-agentgateway  Install agentgateway (AI gateway, lab-05)
  install-observability Install metrics-server, Prometheus, Grafana
  install-all           install-kagent + install-kgateway + install-observability

  deploy-app            Deploy demo-shop
  deploy-httpbin        Deploy httpbin + HTTPRoutes
  test-httpbin          Smoke test httpbin via gateway (port-forward)
  setup-ai-gateway      Configure agentgateway for Azure OpenAI (lab-05)
  forward               Port-forward gateways to localhost (use on minikube/AKS/EKS — any non-kind cluster)
  open-dashboard        Open kagent UI (port-forward)
  version               Print tool/pod versions

  break-probes          Inject liveness probe failure
  bad-rollout           Inject invalid image
  memory-pressure       Inject OOM scenario
  reset-demo-shop       Restore demo-shop to working state

  help                  Show this help

Requires: Docker Desktop (or Docker), kind, kubectl, helm, curl
kagent CLI: https://kagent.dev/docs/kagent/getting-started/quickstart

Using minikube or an existing cluster?
  Skip the 'cluster' command. Run: .\scripts\workshop.ps1 use-context <context-name>
  NOTE: nip.io URLs (port 8088/8089) work directly only on kind (hostPort mapping).
        On minikube/AKS/EKS, run '.\scripts\workshop.ps1 forward' in a separate
        terminal — it tunnels the gateways to localhost so the same URLs work.

WSL2: use ./scripts/workshop.sh from an Ubuntu WSL terminal instead.
"@
}

function Get-IsKindCluster {
    $ctx = kubectl config current-context 2>$null
    return ($ctx -and $ctx.StartsWith("kind-"))
}

Load-EnvFile

$KIND_CLUSTER_NAME = if ($env:KIND_CLUSTER_NAME) { $env:KIND_CLUSTER_NAME } else { "kagent-workshop" }
$KGATEWAY_VERSION = if ($env:KGATEWAY_VERSION) { $env:KGATEWAY_VERSION } else { "v2.3.1" }
$GATEWAY_API_VERSION = if ($env:GATEWAY_API_VERSION) { $env:GATEWAY_API_VERSION } else { "v1.5.1" }
$AGENTGATEWAY_VERSION = if ($env:AGENTGATEWAY_VERSION) { $env:AGENTGATEWAY_VERSION } else { "v1.2.1" }

switch ($Command) {
    "help" { Show-Help; exit 0 }

    "check" {
        Write-Host "Checking workshop prerequisites..."
        foreach ($tool in @("docker", "kind", "kubectl", "helm", "curl")) {
            Require-Command $tool
            Write-Host "  ok  $tool"
        }
        if (-not $env:AZURE_OPENAI_API_KEY) {
            Write-Host "  WARN  AZURE_OPENAI_API_KEY is not set (copy .env.example to .env)"
        } else {
            Write-Host "  ok  AZURE_OPENAI_API_KEY is set"
        }
        if (-not $env:AZURE_OPENAI_ENDPOINT -or $env:AZURE_OPENAI_ENDPOINT -like "*YOUR-RESOURCE*") {
            Write-Host "  WARN  AZURE_OPENAI_ENDPOINT is not set (or still the placeholder) — set it in .env"
        } else {
            Write-Host "  ok  AZURE_OPENAI_ENDPOINT is set"
        }
        docker info | Out-Null
        Write-Host "  ok  Docker daemon is running"
        Write-Host "`nAll required tools are available."
    }

    "cluster" {
        Require-Command kind
        $exists = kind get clusters 2>$null | Select-String -Pattern "^$([regex]::Escape($KIND_CLUSTER_NAME))$" -Quiet
        if ($exists) {
            Write-Host "Kind cluster '$KIND_CLUSTER_NAME' already exists."
        } else {
            kind create cluster --name $KIND_CLUSTER_NAME --config (Join-Path $Root "kind/workshop-cluster.yaml")
        }
        kubectl config use-context "kind-$KIND_CLUSTER_NAME"
        kubectl cluster-info
        kubectl get nodes -o wide
    }

    "use-context" {
        # Switch to an existing cluster context (minikube, k3s, EKS, AKS, etc.)
        $ctx = $args[0]
        if (-not $ctx) {
            Write-Host "Available contexts:"
            kubectl config get-contexts
            Write-Host ""
            Write-Host "Usage: .\scripts\workshop.ps1 use-context <context-name>"
            Write-Host "       .\scripts\workshop.ps1 use-context minikube"
        } else {
            kubectl config use-context $ctx
            kubectl cluster-info
            Write-Host ""
            Write-Host "Active context: $ctx"
            if (-not $ctx.StartsWith("kind-")) {
                Write-Host ""
                Write-Host "NOTE: nip.io gateway URLs (port 8088/8089) work directly only on kind."
                Write-Host "      On $ctx, run '.\scripts\workshop.ps1 forward' to tunnel them to localhost."
            }
        }
    }

    "destroy" {
        Require-Command kind
        kind delete cluster --name $KIND_CLUSTER_NAME
        Write-Host "Cleanup complete."
    }

    "install-kagent" {
        if (-not $env:AZURE_OPENAI_API_KEY) { throw "AZURE_OPENAI_API_KEY must be set in .env" }
        if (-not $env:AZURE_OPENAI_ENDPOINT) { throw "AZURE_OPENAI_ENDPOINT must be set in .env" }
        if (-not (Get-Command kagent -ErrorAction SilentlyContinue)) {
            Write-Host @"
ERROR: kagent CLI not found in PATH.
Install from: https://kagent.dev/docs/kagent/getting-started/quickstart
Or use WSL2 and run: ./scripts/workshop.sh install-kagent
"@
            exit 1
        }

        # Check if already installed (idempotent)
        $alreadyInstalled = kubectl get deployment -n kagent --ignore-not-found 2>$null |
                            Select-String "kagent" -Quiet
        if (-not $alreadyInstalled) {
            Write-Host "Installing kagent with demo profile (Azure OpenAI provider)..."
            # Set provider env vars BEFORE calling kagent install so it wires up Azure correctly.
            # kagent install reads these to configure the default ModelConfig.
            $env:KAGENT_DEFAULT_MODEL_PROVIDER = "azureOpenAI"
            $env:AZURE_OPENAI_DEPLOYMENT  = if ($env:AZURE_OPENAI_DEPLOYMENT)  { $env:AZURE_OPENAI_DEPLOYMENT }  else { "gpt-5" }
            $env:AZURE_OPENAI_API_VERSION = if ($env:AZURE_OPENAI_API_VERSION) { $env:AZURE_OPENAI_API_VERSION } else { "2024-12-01-preview" }
            # Remove OPENAI_API_KEY so kagent does not fall back to OpenAI provider
            Remove-Item Env:OPENAI_API_KEY -ErrorAction SilentlyContinue
            kagent install --profile demo
        } else {
            Write-Host "kagent already installed — skipping Helm install."
        }

        # Wait for pods
        kubectl wait --for=condition=available deployment -l app.kubernetes.io/part-of=kagent `
            -n kagent --timeout=600s 2>$null
        if ($LASTEXITCODE -ne 0) {
            kubectl wait --for=condition=ready pod -n kagent --all --timeout=600s
        }

        # Apply our Azure ModelConfig — replaces the default-model-config created by Helm
        # (which may have empty azureDeployment/azureEndpoint values).
        Write-Host "Configuring Azure OpenAI ModelConfig..."
        kubectl create secret generic kagent-azureopenai `
            --from-literal=AZURE_OPENAI_API_KEY=$env:AZURE_OPENAI_API_KEY `
            -n kagent --dry-run=client -o yaml | kubectl apply -f -
        kubectl delete modelconfig default-model-config       -n kagent --ignore-not-found 2>$null
        kubectl delete modelconfig azuredefault-model-config  -n kagent --ignore-not-found 2>$null
        Apply-Template (Join-Path $Root "manifests/modelconfig/azure-modelconfig.yaml")

        Write-Host ""
        Write-Host "Installed agents:"
        kagent get agent 2>$null
        Write-Host ""
        Write-Host "Default model: Azure OpenAI / gpt-5"
        Write-Host "Open UI: .\scripts\workshop.ps1 open-dashboard"
    }

    "install-kgateway" {
        kubectl apply -f "https://github.com/kubernetes-sigs/gateway-api/releases/download/$GATEWAY_API_VERSION/experimental-install.yaml"
        helm upgrade -i kgateway-crds oci://cr.kgateway.dev/kgateway-dev/charts/kgateway-crds `
            --create-namespace --namespace kgateway-system --version $KGATEWAY_VERSION
        helm upgrade -i kgateway oci://cr.kgateway.dev/kgateway-dev/charts/kgateway `
            --namespace kgateway-system --version $KGATEWAY_VERSION
        kubectl wait --for=condition=available deployment/kgateway -n kgateway-system --timeout=300s

        # Apply Gateway resource
        kubectl apply -f (Join-Path $Root "manifests/kgateway/gateway.yaml")

        # Patch proxy deployment for kind hostPort — only on kind clusters
        if (Get-IsKindCluster) {
            Write-Host "kind cluster detected — patching proxy for hostPort 80..."
            kubectl patch deployment http -n kgateway-system --type=strategic -p @"
spec:
  template:
    spec:
      nodeSelector:
        ingress-ready: "true"
      tolerations:
        - key: node-role.kubernetes.io/control-plane
          operator: Exists
          effect: NoSchedule
      containers:
        - name: kgateway
          ports:
            - containerPort: 80
              hostPort: 80
              protocol: TCP
"@
        } else {
            Write-Host "Non-kind cluster — skipping hostPort patch."
            Write-Host "Use 'minikube tunnel' or port-forward to access gateway services."
        }

        kubectl get gatewayclass kgateway
        kubectl get pods -n kgateway-system
    }

    "install-observability" {
        kubectl apply -f (Join-Path $Root "manifests/observability/metrics-server.yaml")
        kubectl apply -f (Join-Path $Root "manifests/observability/namespace.yaml")
        kubectl apply -f (Join-Path $Root "manifests/observability/prometheus.yaml")
        kubectl apply -f (Join-Path $Root "manifests/observability/grafana.yaml")
        kubectl wait --for=condition=available deployment/prometheus -n observability --timeout=300s
        kubectl wait --for=condition=available deployment/grafana -n observability --timeout=300s
        kubectl get pods -n observability
    }

    "install-all" {
        & $MyInvocation.MyCommand.Path install-kagent
        & $MyInvocation.MyCommand.Path install-kgateway
        & $MyInvocation.MyCommand.Path install-observability
        Write-Host "install-all complete."
    }

    "install-agentgateway" {
        helm upgrade -i agentgateway-crds oci://cr.agentgateway.dev/charts/agentgateway-crds `
            --create-namespace --namespace agentgateway-system `
            --version $AGENTGATEWAY_VERSION `
            --set controller.image.pullPolicy=Always `
            --wait
        helm upgrade -i agentgateway oci://cr.agentgateway.dev/charts/agentgateway `
            --namespace agentgateway-system `
            --version $AGENTGATEWAY_VERSION `
            --set controller.image.pullPolicy=Always `
            --set "controller.extraEnv.KGW_ENABLE_GATEWAY_API_EXPERIMENTAL_FEATURES=true" `
            --wait

        # Create the Gateway listener
        @"
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: agentgateway-proxy
  namespace: agentgateway-system
spec:
  gatewayClassName: agentgateway
  listeners:
    - name: http
      port: 8089
      protocol: HTTP
      allowedRoutes:
        namespaces:
          from: All
"@ | kubectl apply -f -

        # Patch proxy deployment for kind hostPort — only on kind clusters
        if (Get-IsKindCluster) {
            Write-Host "kind cluster detected — patching proxy for hostPort 8089..."
            kubectl patch deployment agentgateway -n agentgateway-system --type=strategic -p @"
spec:
  template:
    spec:
      nodeSelector:
        ingress-ready: "true"
      tolerations:
        - key: node-role.kubernetes.io/control-plane
          operator: Exists
          effect: NoSchedule
      containers:
        - name: agentgateway
          ports:
            - containerPort: 8089
              hostPort: 8089
              protocol: TCP
"@
        } else {
            Write-Host "Non-kind cluster — skipping hostPort patch."
            Write-Host "To access agentgateway, run: .\scripts\workshop.ps1 forward"
            Write-Host "  (or: kubectl port-forward -n agentgateway-system deploy/agentgateway-proxy 8089:8089)"
        }

        kubectl get pods -n agentgateway-system
    }

    "setup-ai-gateway" {
        if (-not $env:AZURE_OPENAI_API_KEY) { throw "AZURE_OPENAI_API_KEY must be set in .env" }
        if (-not $env:AZURE_OPENAI_ENDPOINT) { throw "AZURE_OPENAI_ENDPOINT must be set in .env" }
        kubectl create secret generic azure-openai-secret `
            --from-literal=Authorization=$env:AZURE_OPENAI_API_KEY `
            --namespace agentgateway-system `
            --dry-run=client -o yaml | kubectl apply -f -
        Apply-Template (Join-Path $Root "manifests/guardrails/agentgateway-backend.yaml")
        kubectl apply -f (Join-Path $Root "manifests/guardrails/agentgateway-route.yaml")
        Write-Host "AI gateway configured."
    }

    "deploy-app" {
        kubectl apply -k (Join-Path $Root "manifests/demo-shop")
        kubectl wait --for=condition=available deployment/frontend -n demo-shop --timeout=120s
        kubectl wait --for=condition=available deployment/api -n demo-shop --timeout=120s
        kubectl get pods,svc -n demo-shop
    }

    "deploy-httpbin" {
        kubectl apply -f (Join-Path $Root "manifests/kgateway/httpbin.yaml")
        kubectl apply -f (Join-Path $Root "manifests/kgateway/httproute.yaml")
        kubectl apply -f (Join-Path $Root "manifests/kgateway/httproute-httpbin-nip.yaml")
        Write-Host "httpbin deployed. Run: .\scripts\workshop.ps1 test-httpbin"
    }

    "test-httpbin" {
        $job = Start-Job { kubectl port-forward -n kgateway-system deployment/http 18080:8080 }
        Start-Sleep -Seconds 4
        try {
            $resp = Invoke-WebRequest -Uri "http://127.0.0.1:18080/headers" `
                -Headers @{ Host = "www.example.com" } -UseBasicParsing
            Write-Host "HTTP $($resp.StatusCode)"
            $resp.Content.Substring(0, [Math]::Min(500, $resp.Content.Length))
            Write-Host "`nhttpbin smoke test passed."
        } finally {
            Stop-Job $job -ErrorAction SilentlyContinue
            Remove-Job $job -Force -ErrorAction SilentlyContinue
        }
    }

    "forward" {
        # Cluster-agnostic access: tunnel the gateways to localhost so the same
        # *.127.0.0.1.nip.io URLs resolve. Needed on any non-kind cluster.
        $jobs = @()
        if (kubectl get deploy/http -n kgateway-system 2>$null) {
            $jobs += Start-Job { kubectl port-forward -n kgateway-system deploy/http 8088:8080 }
            Write-Host "  kgateway     -> http://{httpbin,kagent,grafana,demo-shop}.127.0.0.1.nip.io:8088"
        }
        if (kubectl get deploy/agentgateway-proxy -n agentgateway-system 2>$null) {
            $jobs += Start-Job { kubectl port-forward -n agentgateway-system deploy/agentgateway-proxy 8089:8089 }
            Write-Host "  agentgateway -> http://ai-gateway.127.0.0.1.nip.io:8089"
        }
        if ($jobs.Count -eq 0) { throw "No gateways found. Run install-kgateway and/or install-agentgateway first." }
        Start-Sleep -Seconds 2
        Write-Host "Press Ctrl+C to stop."
        try { Wait-Job $jobs | Out-Null }
        finally { $jobs | Stop-Job -ErrorAction SilentlyContinue; $jobs | Remove-Job -Force -ErrorAction SilentlyContinue }
    }

    "open-dashboard" {
        $localPort = 8082
        Write-Host "Starting port-forward: kagent UI -> http://localhost:$localPort"
        Write-Host "Press Ctrl+C to stop."
        $job = Start-Job { kubectl port-forward -n kagent svc/kagent-ui 8082:8080 }
        Start-Sleep -Seconds 2
        Start-Process "http://localhost:$localPort"
        Wait-Job $job | Out-Null
    }

    "version" {
        Write-Host "kind:   $(kind version 2>$null)"
        Write-Host "helm:   $(helm version --short 2>$null)"
        Write-Host "kagent: $(kagent version 2>$null)"
        kubectl get pods -n kagent 2>$null
        kubectl get pods -n kgateway-system 2>$null
    }

    "break-probes" {
        kubectl patch deployment api -n demo-shop --type=json -p='[{"op": "replace", "path": "/spec/template/spec/containers/0/livenessProbe/httpGet/path", "value": "/healthz-does-not-exist"}]'
        Write-Host "Injected failing liveness probe. Recovery: .\scripts\workshop.ps1 reset-demo-shop"
    }

    "bad-rollout" {
        kubectl set image deployment/api api=invalid-image.example.com/nope:broken -n demo-shop
        Write-Host "Invalid image set. Recovery: .\scripts\workshop.ps1 reset-demo-shop"
    }

    "memory-pressure" {
        kubectl patch deployment api -n demo-shop --type=strategic -p @"
spec:
  template:
    spec:
      containers:
        - name: api
          resources:
            limits:
              memory: 32Mi
            requests:
              memory: 32Mi
"@
        Write-Host "Memory pressure applied. Recovery: .\scripts\workshop.ps1 reset-demo-shop"
    }

    "reset-demo-shop" {
        kubectl delete deployment api,frontend -n demo-shop --ignore-not-found
        kubectl apply -k (Join-Path $Root "manifests/demo-shop")
        kubectl rollout status deployment/api -n demo-shop --timeout=120s
        kubectl rollout status deployment/frontend -n demo-shop --timeout=120s
        kubectl get pods -n demo-shop
    }

    default {
        Write-Error "Unknown command: $Command"
        Show-Help
        exit 1
    }
}
