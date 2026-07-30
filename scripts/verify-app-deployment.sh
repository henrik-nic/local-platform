#!/usr/bin/env bash
set -euo pipefail

APP_NAME="${1:-}"
DEPLOY_ENV="${2:-dev}"
TIMEOUT="${TIMEOUT:-180s}"
SKIP_HTTP_CHECK="${SKIP_HTTP_CHECK:-0}"

if [ -z "${APP_NAME}" ]; then
  echo "Usage: $0 <app-name> [env]" >&2
  echo "Example: $0 app1 dev" >&2
  exit 1
fi

case "${DEPLOY_ENV}" in
  dev)
    NAMESPACE="local-dev"
    ;;
  test)
    NAMESPACE="local-test"
    ;;
  stage)
    NAMESPACE="local-staging"
    ;;
  prod)
    NAMESPACE="local-prod-sim"
    ;;
  *)
    echo "Unsupported environment: ${DEPLOY_ENV}" >&2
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

if [ "${SKIP_HTTP_CHECK}" != "1" ] && ! command -v curl >/dev/null 2>&1; then
  echo "Missing required command: curl" >&2
  exit 1
fi

echo "Verifying deployment for ${APP_NAME} in ${NAMESPACE}..."
kubectl rollout status "deployment/${APP_NAME}" -n "${NAMESPACE}" --timeout="${TIMEOUT}"
kubectl wait --for=condition=available "deployment/${APP_NAME}" -n "${NAMESPACE}" --timeout="${TIMEOUT}"
kubectl get service "${APP_NAME}" -n "${NAMESPACE}" >/dev/null
kubectl get ingress "${APP_NAME}" -n "${NAMESPACE}" >/dev/null

if [ "${SKIP_HTTP_CHECK}" != "1" ]; then
  echo "Checking application response through k3d ingress on localhost:8080..."
  curl --fail --silent --show-error --max-time 10 \
    --header "Host: ${APP_NAME}-${DEPLOY_ENV}.local.cloud" \
    "http://127.0.0.1:8080/" >/dev/null
fi

echo "Verification passed for ${APP_NAME} ${DEPLOY_ENV}."
