# local-platform

`local-platform` is a small local Kubernetes platform for development and testing.

It creates a local `k3d` cluster with one control-plane node and three worker nodes. The bootstrap keeps the platform small and leaves public hostname routing to your Docker Nginx container.

## What this platform includes

- `k3d` for the local Kubernetes cluster
- a local Docker registry for app images
- `ingress-nginx` inside Kubernetes, exposed only on host ports `8080` and `8443`
- `Argo CD` for GitOps deployments
- `cert-manager` and `Rancher` for cluster and workload visualization
- pre-created namespaces for `dev`, `test`, `stage`, and `prod-sim`

What is deliberately not installed by default:

- MetalLB
- Traefik

Use your Docker Nginx container for public `80` and `443`. It should proxy to the k3d ingress bridge on host port `8080` for HTTP, or `8443` for HTTPS.

## Who this is for

Use this repo if you want:

- a local Kubernetes platform that can host multiple apps
- a small cluster without competing load-balancer controllers
- hostname routing through Docker Nginx
- a repeatable bootstrap that another developer can run on a new machine

## High-level flow

1. Bootstrap the local platform.
2. Deploy one or more apps.
3. Expose external UIs with Kubernetes `Ingress`.
4. Proxy public hostnames from Docker Nginx to k3d ingress on `8080/8443`.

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

- `terraform/modules/local_platform`: shared bootstrap logic for the cluster
- `terraform/environments/local`: the local machine entrypoint for Terraform
- `gitops/environments/*`: optional GitOps manifests by environment
- `gitops/templates/app`: templates used when scaffolding a new app
- `gitops/apps/<app-name>`: Kubernetes base and overlays for each app
- `scripts/`: helper commands for bootstrapping, app scaffolding, local deploys, and verification

## Prerequisites

You need:

- Docker
- `terraform`
- `kubectl`
- `k3d`
- `helm`

Notes:

- `scripts/install-prereqs.sh` currently targets apt-based Linux environments.
- On macOS, install the tools yourself, then run the bootstrap scripts.

## Quick start

Bootstrap the platform:

```bash
cd local-platform
./scripts/bootstrap-local.sh
```

That command:

- initializes Terraform in `terraform/environments/local`
- creates or recreates the local `k3d` cluster
- creates the local namespaces
- creates a local image registry if needed
- installs ingress-nginx, Argo CD, cert-manager, and Rancher

If bootstrap fails or a rebuilt Ubuntu server behaves strangely, run the doctor script first:

```bash
cd local-platform
./scripts/doctor-local.sh
```

It checks host prerequisites, Docker access, required network endpoints, the registry and ingress bridge ports, k3d state, Kubernetes API access, and the platform pods.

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

## URLs After Bootstrap

Your Docker Nginx container is expected to own public host ports `80` and `443`. The k3d cluster only binds host ports `8080` and `8443` for Kubernetes ingress.

Platform UIs:

```text
Argo CD:  http://argocd.local.cloud
Rancher:  http://rancher.local.cloud
```

Your Docker Nginx container should proxy those hostnames to `http://host.docker.internal:8080` and preserve the original Host header.

Example Docker Nginx config:

- [docs/nginx/local-platform.conf](/Users/henrikjansson/GitHub/local-platform/docs/nginx/local-platform.conf:1)

On Linux Docker, make sure the Nginx container has this host mapping:

```bash
--add-host=host.docker.internal:host-gateway
```

Argo CD initial admin password:

```bash
kubectl --context k3d-local -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d
```

Rancher bootstrap password:

```bash
kubectl --context k3d-local -n cattle-system get secret bootstrap-secret \
  -o go-template='{{.data.bootstrapPassword|base64decode}}{{ "\n" }}'
```

## Service Exposure Model

- Docker Nginx: public `80/443` and hostname routing
- Kubernetes `Ingress`: routes inside the cluster
- `ClusterIP`: normal internal services behind ingress

## Default local cluster settings

The local environment defaults to:

- `cluster_name = "local"`
- `server_count = 1`
- `agent_count = 3`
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
http://app1-dev.local.cloud
```

## Verify an app deployment

You can run verification directly:

```bash
cd local-platform
./scripts/verify-app-deployment.sh app1 test
```

This is useful when:

- a deployment completed but the app is not reachable
- you want a quick check of deployment and service health
- you changed service configuration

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
