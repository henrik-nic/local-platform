# local-platform infrastructure diagrams

Paste these Mermaid diagrams into a Mermaid renderer, GitHub Markdown preview, or documentation tool.

## Platform overview

```mermaid
flowchart LR
    Dev[Developer machine] --> Docker[Docker Engine]
    Dev --> Terraform[Terraform local environment]
    Dev --> Kubectl[kubectl context: k3d-local]
    Dev --> Helm[Helm]

    Terraform -->|./scripts/bootstrap-local.sh| Module[terraform/modules/local_platform]
    Module -->|creates / reconciles| K3D[k3d cluster: local]
    Module -->|creates if needed| Registry[local image registry<br/>host localhost:5001<br/>cluster k3d-local-registry:5000]

    subgraph K3DCluster[k3d-local Kubernetes cluster]
        Server[server-0<br/>control-plane]
        Agent0[agent-0<br/>worker]
        Agent1[agent-1<br/>worker]

        subgraph PlatformNS[platform namespaces]
            IngressNginx[ingress-nginx<br/>NodePort 30080 / 30443]
            ArgoCD[Argo CD<br/>argocd namespace]
            CertManager[cert-manager<br/>cert-manager namespace]
            Rancher[Rancher<br/>cattle-system namespace]
        end

        subgraph AppNS[application namespaces]
            DevNS[local-dev]
            TestNS[local-test]
            StageNS[local-staging]
            ProdSimNS[local-prod-sim]
        end
    end

    Docker --> K3D
    Server --> IngressNginx
    Server --> ArgoCD
    Server --> Rancher
    CertManager --> Rancher

    ArgoCD -->|syncs Application manifests| AppNS
    Registry -->|image pulls| AppNS
```

## Routing and ports

```mermaid
flowchart LR
    Browser[Browser / local client]

    subgraph Host[Host / Docker]
        Nginx[Docker Nginx<br/>owns public ports 80 / 443]
        Host6443[host port 6443<br/>Kubernetes API]
        Host8080[host port 8080]
        RegistryHost[localhost:5001<br/>local registry]
    end

    subgraph K3D[k3d cluster: local]
        NodePortHTTP[NodePort 30080<br/>ingress-nginx HTTP]
        APIServer[Kubernetes API<br/>HTTPS]
        Ingress[ingress-nginx controller]

        ArgoIngress[Ingress host<br/>argocd.local.cloud]
        RancherIngress[Ingress host<br/>rancher.local.cloud]
        AppIngress[Ingress host<br/>&lt;app&gt;-&lt;env&gt;.local.cloud]

        ArgoSvc[argocd-server service<br/>ClusterIP 80 -> 8080]
        RancherSvc[rancher service]
        AppSvc[app service<br/>ClusterIP 80 -> container http]
        AppPod[app pod<br/>containerPort 80]
    end

    Browser -->|http://argocd.local.cloud:80| Nginx
    Browser -->|http://rancher.local.cloud:80| Nginx
    Browser -->|http://app-dev.local.cloud:80| Nginx
    Browser -->|kubectl through SSH tunnel<br/>https://127.0.0.1:6443| Host6443

    Nginx -->|proxy_pass http://127.0.0.1:8080<br/>preserve Host header| Host8080

    Host6443 --> APIServer
    Host8080 --> NodePortHTTP
    NodePortHTTP --> Ingress

    Ingress --> ArgoIngress --> ArgoSvc
    Ingress --> RancherIngress --> RancherSvc
    Ingress --> AppIngress --> AppSvc --> AppPod
```

## Bootstrap runflow

```mermaid
flowchart TD
    Start[Run ./scripts/bootstrap-local.sh]
    CheckTools[Check docker, terraform, kubectl, k3d, helm]
    TFInit[terraform init<br/>terraform/environments/local]
    StateClean[If k3d cluster local is missing:<br/>remove stale Terraform null_resource state]
    Apply[terraform apply -auto-approve]

    CreateRegistry[Create k3d local-registry<br/>host port 5001]
    CreateCluster[Create k3d cluster local<br/>1 server, 2 agents<br/>k3s rancher/k3s:v1.33.3-k3s1]
    DisableDefaults[Disable Traefik and servicelb]
    BindPorts[Bind host 6443 -> Kubernetes API<br/>Bind host 8080 -> NodePort 30080<br/>Bind host 8443 -> NodePort 30443]
    LabelNodes[Label server as control-plane<br/>label agents as workers]
    Namespaces[Create namespaces<br/>argocd, cert-manager, cattle-system,<br/>ingress-nginx, local-dev, local-test,<br/>local-staging, local-prod-sim]
    Quotas[Apply ResourceQuota and LimitRange<br/>to app namespaces]
    InstallIngress[Install ingress-nginx Helm chart<br/>default ingress class, NodePort service]
    InstallArgo[Install Argo CD<br/>patch server insecure HTTP<br/>create argocd.local.cloud Ingress]
    InstallCertManager[Install cert-manager manifest]
    InstallRancher[Install Rancher Helm chart<br/>host rancher.local.cloud]
    Done[Platform ready]

    Start --> CheckTools --> TFInit --> StateClean --> Apply
    Apply --> CreateRegistry --> CreateCluster --> DisableDefaults --> BindPorts
    BindPorts --> LabelNodes --> Namespaces --> Quotas
    Namespaces --> InstallIngress
    InstallIngress --> InstallArgo
    Namespaces --> InstallCertManager
    InstallCertManager --> InstallRancher
    InstallIngress --> InstallRancher
    InstallArgo --> Done
    InstallRancher --> Done
```

## App work and deployment flow

```mermaid
flowchart TD
    AppRepo[Application repo<br/>contains Dockerfile and app source]
    Scaffold[./scripts/create-app.sh &lt;app-name&gt;]
    GitOps[gitops/apps/&lt;app-name&gt;<br/>base + dev/test/stage/prod overlays]
    ArgoApps[gitops/environments/*/&lt;app-name&gt;-application.yaml]

    RepoSecret[./scripts/create-argocd-repo-secret.sh<br/>creates Argo CD repository Secret manifest]
    TLS[Optional ./scripts/apply-app-tls.sh &lt;app-name&gt;<br/>creates mkcert TLS secrets per app environment]

    LocalDeploy[./scripts/deploy-app-dev.sh &lt;app-name&gt; &lt;app-dir&gt; dev dev]
    Build[./scripts/build-app-image.sh<br/>docker build]
    Tag[Tag image as<br/>localhost:5001/&lt;app&gt;:dev<br/>and k3d-local-registry:5000/&lt;app&gt;:dev]
    Push[Push to local registry<br/>localhost:5001]
    ApplyOverlay[kubectl apply -k<br/>gitops/apps/&lt;app&gt;/overlays/dev]
    Verify[./scripts/verify-app-deployment.sh<br/>rollout, service, ingress, HTTP Host check]

    subgraph Cluster[Kubernetes]
        Namespace[local-dev / local-test / local-staging / local-prod-sim]
        Deployment[Deployment<br/>replicas 1<br/>image k3d-local-registry:5000/&lt;app&gt;:dev]
        Service[Service<br/>port 80 -> targetPort http]
        Ingress[Ingress<br/>&lt;app&gt;-&lt;env&gt;.local.cloud]
    end

    AppRepo --> LocalDeploy
    Scaffold --> GitOps --> ArgoApps
    RepoSecret --> ArgoApps
    TLS -. optional .-> Ingress

    LocalDeploy --> Build --> Tag --> Push --> ApplyOverlay --> Verify
    ApplyOverlay --> Namespace --> Deployment --> Service --> Ingress
```

## Operating notes

- Public host ports `80` and `443` belong to the separate Docker Nginx container, not Kubernetes.
- The Kubernetes API is HTTPS on `127.0.0.1:6443`; use an SSH tunnel for local-machine `kubectl`.
- Kubernetes ingress is reached through host ports `8080` and `8443`.
- Inside k3d, ingress-nginx uses NodePorts `30080` and `30443`.
- The local image registry is pushed from the host as `localhost:5001` and pulled inside the cluster as `k3d-local-registry:5000`.
- Default app container port is `80`; the generated Service exposes port `80`.
- Argo CD is exposed at `argocd.local.cloud`; Rancher is exposed at `rancher.local.cloud`.
- Generated app hosts follow `<app-name>-<env>.local.cloud`.
- `dev`, `test`, `stage`, and `prod` map to namespaces `local-dev`, `local-test`, `local-staging`, and `local-prod-sim`.
- Run `./scripts/doctor-local.sh` when a colleague needs to check tools, ports, network access, k3d state, Kubernetes API access, and platform pods.
