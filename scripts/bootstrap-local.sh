#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="${ROOT_DIR}/terraform/environments/local"

for cmd in docker terraform kubectl k3d helm; do
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    echo "Missing required command: ${cmd}" >&2
    exit 1
  fi
done

cd "${TF_DIR}"
terraform init

if ! k3d cluster list 2>/dev/null | awk '{print $1}' | grep -qx "local"; then
  terraform state rm \
    module.local_platform.null_resource.k3d_cluster \
    module.local_platform.null_resource.node_scheduling \
    module.local_platform.null_resource.namespaces \
    module.local_platform.null_resource.quotas_and_limits \
    module.local_platform.null_resource.network_policies \
    module.local_platform.null_resource.remove_traefik \
    module.local_platform.null_resource.ingress_nginx \
    module.local_platform.null_resource.argocd \
    module.local_platform.null_resource.cert_manager \
    module.local_platform.null_resource.rancher >/dev/null 2>&1 || true
fi

terraform apply -auto-approve
