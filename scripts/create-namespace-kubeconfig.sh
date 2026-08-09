#!/usr/bin/env bash
set -euo pipefail

CONTEXT="${CONTEXT:-k3d-local}"
USER_NAME="${1:-devuser}"
NAMESPACE="${2:-local-dev}"
OUT_DIR="${OUT_DIR:-.secrets/kubeconfigs}"
OUT_FILE="${3:-${OUT_DIR}/${USER_NAME}-${NAMESPACE}.kubeconfig}"
SERVICE_ACCOUNT="${USER_NAME}"
ROLE_NAME="${USER_NAME}-namespace-developer"
ROLE_BINDING_NAME="${USER_NAME}-namespace-developer"

for cmd in kubectl; do
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    echo "Missing required command: ${cmd}" >&2
    exit 1
  fi
done

mkdir -p "$(dirname "${OUT_FILE}")"

kubectl --context "${CONTEXT}" get namespace "${NAMESPACE}" >/dev/null

cat <<YAML | kubectl --context "${CONTEXT}" apply -f -
apiVersion: v1
kind: ServiceAccount
metadata:
  name: ${SERVICE_ACCOUNT}
  namespace: ${NAMESPACE}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: ${ROLE_NAME}
  namespace: ${NAMESPACE}
rules:
  - apiGroups: [""]
    resources:
      - configmaps
      - endpoints
      - events
      - persistentvolumeclaims
      - pods
      - pods/log
      - replicationcontrollers
      - secrets
      - serviceaccounts
      - services
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  - apiGroups: [""]
    resources:
      - pods/exec
      - pods/portforward
    verbs: ["create"]
  - apiGroups: ["apps"]
    resources:
      - deployments
      - deployments/scale
      - replicasets
      - statefulsets
      - daemonsets
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  - apiGroups: ["batch"]
    resources:
      - cronjobs
      - jobs
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  - apiGroups: ["networking.k8s.io"]
    resources:
      - ingresses
      - networkpolicies
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  - apiGroups: ["autoscaling"]
    resources:
      - horizontalpodautoscalers
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: ${ROLE_BINDING_NAME}
  namespace: ${NAMESPACE}
subjects:
  - kind: ServiceAccount
    name: ${SERVICE_ACCOUNT}
    namespace: ${NAMESPACE}
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: ${ROLE_NAME}
YAML

TOKEN="$(kubectl --context "${CONTEXT}" -n "${NAMESPACE}" create token "${SERVICE_ACCOUNT}")"
CLUSTER_NAME="$(kubectl config view --raw -o jsonpath="{.contexts[?(@.name==\"${CONTEXT}\")].context.cluster}")"
SERVER="$(kubectl config view --raw -o jsonpath="{.clusters[?(@.name==\"${CLUSTER_NAME}\")].cluster.server}")"
CA_DATA="$(kubectl config view --raw -o jsonpath="{.clusters[?(@.name==\"${CLUSTER_NAME}\")].cluster.certificate-authority-data}")"
LIMITED_CONTEXT="${USER_NAME}-${NAMESPACE}"

cat > "${OUT_FILE}" <<YAML
apiVersion: v1
kind: Config
clusters:
  - name: ${CLUSTER_NAME}
    cluster:
      server: ${SERVER}
      certificate-authority-data: ${CA_DATA}
users:
  - name: ${USER_NAME}
    user:
      token: ${TOKEN}
contexts:
  - name: ${LIMITED_CONTEXT}
    context:
      cluster: ${CLUSTER_NAME}
      namespace: ${NAMESPACE}
      user: ${USER_NAME}
current-context: ${LIMITED_CONTEXT}
YAML

chmod 600 "${OUT_FILE}"

echo "Created limited kubeconfig: ${OUT_FILE}"
echo
echo "Test it with:"
echo "  KUBECONFIG=${OUT_FILE} kubectl auth can-i create deployments"
echo "  KUBECONFIG=${OUT_FILE} kubectl auth can-i create deployments -n local-test"
