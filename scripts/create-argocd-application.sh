#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONTEXT="${CONTEXT:-k3d-local}"
AUTO_SYNC="${AUTO_SYNC:-1}"
WAIT="${WAIT:-1}"

usage() {
  cat >&2 <<EOF
Usage:
  $0 <repo-url>
  $0 <repo-url> [source-path] [target-revision] [env]
  $0 <app-name> <repo-url> [source-path] [target-revision] [env]

Examples:
  $0 git@github.com:henrik-nic/nicInternaldocs.git
  $0 git@github.com:henrik-nic/nicInternaldocs.git deploy/overlays/dev
  $0 nicinternaldocs git@github.com:henrik-nic/nicInternaldocs.git deploy/overlays/dev main dev

Environment:
  CONTEXT     Kubernetes context to use. Default: k3d-local
  AUTO_SYNC   Set to 0 to omit automated sync policy. Default: 1
  WAIT        Set to 0 to skip waiting for sync/health. Default: 1
EOF
}

infer_app_name() {
  basename "$1" .git \
    | tr '[:upper:]' '[:lower:]' \
    | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//'
}

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ] || [ "$#" -lt 1 ]; then
  usage
  exit 1
fi

if [[ "${1}" == git@* || "${1}" == ssh://* || "${1}" == http://* || "${1}" == https://* ]]; then
  REPO_URL="${1}"
  APP_NAME="${APP_NAME:-$(infer_app_name "${REPO_URL}")}"
  SOURCE_PATH="${2:-deploy/overlays/dev}"
  TARGET_REVISION="${3:-main}"
  ENV_NAME="${4:-dev}"
else
  APP_NAME="${1}"
  REPO_URL="${2:-}"
  SOURCE_PATH="${3:-deploy/overlays/dev}"
  TARGET_REVISION="${4:-main}"
  ENV_NAME="${5:-dev}"
fi

if [ -z "${REPO_URL}" ]; then
  usage
  exit 1
fi

if [[ ! "${APP_NAME}" =~ ^[a-z0-9-]+$ ]]; then
  echo "App name must use lowercase letters, digits, and hyphens only." >&2
  exit 1
fi

case "${ENV_NAME}" in
  dev)
    namespace="local-dev"
    project_name="local-dev"
    ;;
  test)
    namespace="local-test"
    project_name="local-test"
    ;;
  stage)
    namespace="local-staging"
    project_name="local-stage"
    ;;
  prod)
    namespace="local-prod-sim"
    project_name="local-prod-sim"
    ;;
  *)
    echo "Unsupported env: ${ENV_NAME}" >&2
    echo "Expected one of: dev, test, stage, prod" >&2
    exit 1
    ;;
esac

for cmd in kubectl; do
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    echo "Missing required command: ${cmd}" >&2
    exit 1
  fi
done

app_manifest="${ROOT_DIR}/gitops/environments/${ENV_NAME}/${APP_NAME}-application.yaml"
project_manifest="${ROOT_DIR}/gitops/environments/${ENV_NAME}/project.yaml"
mkdir -p "$(dirname "${app_manifest}")"

if [ ! -f "${project_manifest}" ]; then
  echo "Missing project manifest: ${project_manifest}" >&2
  exit 1
fi

if [ "${AUTO_SYNC}" = "1" ]; then
  sync_policy=$(cat <<'YAML'
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
YAML
)
else
  sync_policy=$(cat <<'YAML'
  syncPolicy:
    syncOptions:
      - CreateNamespace=true
YAML
)
fi

cat > "${app_manifest}" <<YAML
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: ${APP_NAME}-${ENV_NAME}
  namespace: argocd
spec:
  project: ${project_name}
  source:
    repoURL: ${REPO_URL}
    targetRevision: ${TARGET_REVISION}
    path: ${SOURCE_PATH}
  destination:
    server: https://kubernetes.default.svc
    namespace: ${namespace}
${sync_policy}
YAML

kubectl --context "${CONTEXT}" apply -f "${project_manifest}"
kubectl --context "${CONTEXT}" apply -f "${app_manifest}"

echo "Created Argo CD Application: ${APP_NAME}-${ENV_NAME}"
echo "Manifest: ${app_manifest}"
echo "Project: ${project_name}"
echo "Destination namespace: ${namespace}"

if [ "${WAIT}" = "1" ]; then
  echo "Waiting for Argo CD sync/health..."
  kubectl --context "${CONTEXT}" -n argocd wait \
    --for=jsonpath='{.status.sync.status}'=Synced \
    "application/${APP_NAME}-${ENV_NAME}" \
    --timeout=180s

  kubectl --context "${CONTEXT}" -n argocd wait \
    --for=jsonpath='{.status.health.status}'=Healthy \
    "application/${APP_NAME}-${ENV_NAME}" \
    --timeout=180s
fi
