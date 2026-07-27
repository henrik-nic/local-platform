# local-platform

`local-platform` is a reusable local Kubernetes platform for development, testing, and GitOps workflows.

It creates a local `k3d` cluster, installs shared platform services, and gives you a repeatable way to run one or many application repositories on the same machine.

## What this platform includes

- `k3d` for the local Kubernetes cluster
- `Argo CD` for GitOps deployments
- `Rancher` for cluster and workload visualization
- `MetalLB` for local `LoadBalancer` services
- `Traefik` from k3s for ingress routing
- local TLS certificates generated with `mkcert`
- pre-created namespaces for `dev`, `test`, `stage`, and `prod-sim`

## Who this is for

Use this repo if you want:

- a local Kubernetes platform that can host multiple apps
- a local GitOps workflow with Argo CD
- a visual cluster UI with Rancher
- stable local URLs for apps and platform services
- a repeatable bootstrap that another developer can run on a new machine

## High-level flow

1. Bootstrap the local platform.
2. Open Rancher to inspect the cluster.
3. Open Argo CD to manage GitOps applications.
4. Scaffold one or more apps into `gitops/apps/`.
5. Deploy app manifests through Argo CD or use the local helper scripts for faster dev testing.

## Repo layout

```text
local-platform/
  gitops/
    environments/
      dev/
      test/
      stage/
      prod/
    templates/
      app/
  scripts/
    install-prereqs.sh
    bootstrap-local.sh
    start-local.sh
    stop-local.sh
    destroy-local.sh
    create-app.sh
    create-argocd-repo-secret.sh
    build-app-image.sh
    deploy-app-dev.sh
    verify-app-deployment.sh
    apply-app-tls.sh
  terraform/
    environments/
      local/
    modules/
      local_platform/
```

## Important folders

- `terraform/modules/local_platform`: shared bootstrap logic for the cluster and platform services
- `terraform/environments/local`: the local machine entrypoint for Terraform
- `gitops/environments/*`: Argo CD `Application` manifests by environment
- `gitops/templates/app`: templates used when scaffolding a new app
- `gitops/apps/<app-name>`: Kubernetes base and overlays for each app
- `scripts/`: helper commands for bootstrapping, app scaffolding, local deploys, and verification

## Prerequisites

You need:

- Docker
- `terraform`
- `kubectl`
- `helm`
- `k3d`
- `mkcert`

Notes:

- `scripts/install-prereqs.sh` currently targets apt-based Linux environments.
- On macOS, install the tools yourself, then run the bootstrap scripts.
- `mkcert` is used so local HTTPS works without browser certificate warnings after trust is installed.

## Quick start

Bootstrap the platform:

```bash
cd local-platform
./scripts/bootstrap-local.sh
```

That command:

- initializes Terraform in `terraform/environments/local`
- creates or recreates the local `k3d` cluster
- installs MetalLB, cert-manager, Argo CD, and Rancher
- creates the local namespaces
- configures local TLS for the platform UIs

## Start, stop, and destroy

Start an existing stopped platform:

```bash
cd local-platform
./scripts/start-local.sh
```

Stop the platform without deleting state:

```bash
cd local-platform
./scripts/stop-local.sh
```

Destroy the platform completely:

```bash
cd local-platform
./scripts/destroy-local.sh
```

Use `destroy-local.sh` when you want a full reset of the cluster, registry, and Terraform-managed platform resources.

## URLs after bootstrap

The k3d load balancer is exposed on:

- `http://localhost:8080`
- `https://localhost:8443`

Platform UIs:

- Argo CD: `https://argocd.local.cloud:8443`
- Rancher: `https://rancher.local.cloud:8443`

Why these hostnames work:

- `local.cloud` should resolve through your local DNS or proxy setup
- add DNS or `/etc/hosts` entries if your environment does not already resolve it
- `mkcert` provides locally trusted certificates for the HTTPS endpoints

## First login

### Rancher

Open:

```text
https://rancher.local.cloud:8443
```

Important:

- Rancher may take a few minutes to become fully ready after the Helm release is installed.
- The bootstrap password may be reset during troubleshooting or reinstallation.
- If the login page says the current password is invalid, fetch or reset the live password from the cluster instead of assuming it is still the original default.

### Argo CD

Open:

```text
https://argocd.local.cloud:8443
```

This repo installs Argo CD and exposes it through Traefik ingress with local TLS.

## Service exposure model

Apps in this platform can be exposed in two main ways:

- `Ingress` through Traefik on `localhost:8080` and `localhost:8443`
- `LoadBalancer` services backed by MetalLB

Recommendations:

- prefer `Ingress` when you want hostname-based routing such as `app1-dev.local.cloud`
- prefer `LoadBalancer` if an app should be reachable directly without ingress
- avoid relying on `NodePort` unless you specifically want to manage host port mappings yourself

## Default local cluster settings

The local environment defaults to:

- `cluster_name = "local"`
- `server_count = 1`
- `agent_count = 5`
- `k3s_image = "rancher/k3s:v1.33.3-k3s1"`

Why the k3s image is pinned:

- Rancher has Kubernetes version compatibility requirements
- this repo pins a Rancher-compatible k3s image so bootstrap stays repeatable

If you need to change these values, edit:

- [terraform/environments/local/variables.tf](/Users/henrikjansson/GitHub/local-platform/terraform/environments/local/variables.tf:1)
- `terraform/environments/local/terraform.tfvars` if you create one locally

## Namespaces created by default

The bootstrap creates:

- `argocd`
- `cert-manager`
- `cattle-system`
- `local-dev`
- `local-test`
- `local-staging`
- `local-prod-sim`

These application namespaces are intended to represent local versions of your delivery environments.

## Working with multiple apps

This platform is designed for multiple repositories.

Recommended model:

- one Git repository per application
- one Argo CD repository secret per repository
- one scaffold under `gitops/apps/<app-name>`
- one Argo CD `Application` manifest per app per environment

That means the platform repo stays focused on shared infrastructure, while each application keeps its own source code and release history.

## Add a new app

Create a scaffold:

```bash
cd local-platform
./scripts/create-app.sh app1
```

This creates:

- `gitops/apps/app1/base`
- `gitops/apps/app1/overlays/dev`
- `gitops/apps/app1/overlays/test`
- `gitops/apps/app1/overlays/stage`
- `gitops/apps/app1/overlays/prod`
- `gitops/environments/dev/app1-application.yaml`
- `gitops/environments/test/app1-application.yaml`
- `gitops/environments/stage/app1-application.yaml`
- `gitops/environments/prod/app1-application.yaml`

After scaffolding, update the generated Argo CD application manifests so they point at the correct repository, branch, and app path.

## Add an Argo CD repository secret

The helper script requires an explicit repository URL:

```bash
cd local-platform
./scripts/create-argocd-repo-secret.sh git@github.com:your-org/your-app.git
```

For multiple repositories:

```bash
cd local-platform
./scripts/create-argocd-repo-secret.sh git@github.com:your-org/app1.git app1-repo app1 ./.secrets/argocd/app1_deploy_key
./scripts/create-argocd-repo-secret.sh git@github.com:your-org/app2.git app2-repo app2 ./.secrets/argocd/app2_deploy_key
```

Recommended naming:

- secret name: `<repo-name>-repo`
- Argo CD repo name: `<repo-name>`
- key path: `.secrets/argocd/<repo-name>_deploy_key`

## Fast local app deployment

If you want to test an app quickly without waiting on a full GitOps cycle, use the local helper scripts.

Build and push an image into the local k3d registry:

```bash
cd local-platform
./scripts/build-app-image.sh app1 ../app1 dev
```

Deploy directly into `local-dev`:

```bash
cd local-platform
./scripts/deploy-app-dev.sh app1 ../app1 dev dev
```

This command performs a local verification step after deployment.

Default dev URL example:

```text
http://app1-dev.local.cloud:8080
```

## Enable app TLS

To generate trusted HTTPS for an app across local environments:

```bash
cd local-platform
./scripts/apply-app-tls.sh app1
```

Example HTTPS URLs after that:

- `https://app1-dev.local.cloud:8443`
- `https://app1-test.local.cloud:8443`
- `https://app1-stage.local.cloud:8443`
- `https://app1-prod.local.cloud:8443`

## Verify an app deployment

You can run verification directly:

```bash
cd local-platform
./scripts/verify-app-deployment.sh app1 test
```

This is useful when:

- a deployment completed but the app is not reachable
- you want a quick check of deployment, service, ingress, and HTTP response
- you changed ingress, TLS, or service configuration

## Configuration files you will most likely edit

- [terraform/environments/local/variables.tf](/Users/henrikjansson/GitHub/local-platform/terraform/environments/local/variables.tf:1)
- [terraform/environments/local/main.tf](/Users/henrikjansson/GitHub/local-platform/terraform/environments/local/main.tf:1)
- [terraform/modules/local_platform/main.tf](/Users/henrikjansson/GitHub/local-platform/terraform/modules/local_platform/main.tf:1)
- `gitops/environments/*`
- `gitops/apps/<app-name>/*`

## Troubleshooting

### Rancher password does not work

Possible reasons:

- the initial bootstrap password was changed already
- Rancher was reinstalled or partially reset
- browser session state is stale

Practical fixes:

- try a private/incognito window
- read the live bootstrap secret from the cluster
- reset the Rancher admin password from the Rancher pod if needed

### Rancher install fails on Kubernetes version compatibility

This repo pins `k3s_image = "rancher/k3s:v1.33.3-k3s1"` to avoid that.

If you change the k3s image, make sure the Rancher chart version and Kubernetes version are compatible.

### Cluster was recreated but platform services are missing

The Terraform bootstrap is wired so cluster-dependent resources rerun after cluster recreation.

If you still suspect drift, rerun:

```bash
cd local-platform
./scripts/bootstrap-local.sh
```

### HTTPS warnings in the browser

Make sure `mkcert` is installed and its local CA is trusted on your machine.

## Summary

This repo is the shared local platform layer.

Use it to:

- bootstrap the cluster
- expose shared UIs like Rancher and Argo CD
- host multiple local environments
- scaffold GitOps app structure
- support fast local dev deployment when needed

Keep application source code in separate repositories, and use this repo as the platform that runs them locally.
