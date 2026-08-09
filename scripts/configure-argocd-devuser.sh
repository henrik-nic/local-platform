#!/usr/bin/env bash
set -euo pipefail

CONTEXT="${CONTEXT:-k3d-local}"
ARGOCD_SERVER="${ARGOCD_SERVER:-argocd.local.cloud}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-}"
PASSWORD="${1:-}"
MANIFEST="${MANIFEST:-gitops/bootstrap/argocd-rbac-devuser.yaml}"

if [ -z "${PASSWORD}" ]; then
  echo "Usage: $0 <devuser-password>" >&2
  exit 1
fi

if [ "${#PASSWORD}" -lt 12 ]; then
  echo "Password must be at least 12 characters." >&2
  exit 1
fi

for cmd in kubectl argocd; do
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    echo "Missing required command: ${cmd}" >&2
    exit 1
  fi
done

kubectl --context "${CONTEXT}" apply -f "${MANIFEST}"
kubectl --context "${CONTEXT}" -n argocd rollout restart deployment/argocd-server
kubectl --context "${CONTEXT}" -n argocd rollout status deployment/argocd-server --timeout=180s

if [ -z "${ADMIN_PASSWORD}" ]; then
  ADMIN_PASSWORD="$(
    kubectl --context "${CONTEXT}" -n argocd get secret argocd-initial-admin-secret \
      -o jsonpath='{.data.password}' | base64 -d
  )"
fi

argocd login "${ARGOCD_SERVER}" \
  --username admin \
  --password "${ADMIN_PASSWORD}" \
  --grpc-web

argocd account update-password \
  --account devuser \
  --new-password "${PASSWORD}" \
  --current-password "${ADMIN_PASSWORD}"

echo "Configured Argo CD devuser account for project local-dev."
