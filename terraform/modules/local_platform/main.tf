resource "null_resource" "k3d_cluster" {
  triggers = {
    cluster_name = var.cluster_name
    k3s_image    = var.k3s_image
    server_count = var.server_count
    agent_count  = var.agent_count
    host_bind    = var.host_bind_address
    api_bind     = var.kube_api_bind_address
    api_port     = var.kube_api_port
    api_tls_san  = var.kube_api_tls_san
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

CLUSTER_NAME="${var.cluster_name}"
K3S_IMAGE="${var.k3s_image}"
HOST_BIND_ADDRESS="${var.host_bind_address}"
KUBE_API_BIND_ADDRESS="${var.kube_api_bind_address}"
KUBE_API_PORT="${var.kube_api_port}"
KUBE_API_TLS_SAN="${var.kube_api_tls_san}"
K3S_TLS_SAN_ARGS=()
if [ -n "$${KUBE_API_TLS_SAN}" ]; then
  K3S_TLS_SAN_ARGS+=(--k3s-arg "--tls-san=$${KUBE_API_TLS_SAN}@server:*")
fi
DESIRED_K8S_VERSION="$${K3S_IMAGE##*:}"
DESIRED_K8S_VERSION="$${DESIRED_K8S_VERSION/-k3s/+k3s}"

if k3d cluster list | grep -q "^$${CLUSTER_NAME} "; then
  CURRENT_K8S_VERSION="$(kubectl --context "k3d-$${CLUSTER_NAME}" get nodes -o jsonpath='{.items[0].status.nodeInfo.kubeletVersion}' 2>/dev/null || true)"

  if [ "$${CURRENT_K8S_VERSION}" != "$${DESIRED_K8S_VERSION}" ]; then
    echo "Recreating cluster $${CLUSTER_NAME} to use Kubernetes $${DESIRED_K8S_VERSION} instead of $${CURRENT_K8S_VERSION:-unknown}."
    k3d cluster delete "$${CLUSTER_NAME}"
  else
    CURRENT_NODE_COUNT="$(kubectl --context "k3d-$${CLUSTER_NAME}" get nodes --no-headers 2>/dev/null | wc -l | tr -d ' ')"
    if [ "$${CURRENT_NODE_COUNT}" != "$((${var.agent_count} + ${var.server_count}))" ]; then
      echo "Recreating cluster $${CLUSTER_NAME} to use ${var.server_count} server node(s) and ${var.agent_count} agent node(s)."
      k3d cluster delete "$${CLUSTER_NAME}"
    fi
  fi
fi

if k3d cluster list | grep -q "^$${CLUSTER_NAME} "; then
  CURRENT_HTTP_BIND="$(docker port "k3d-$${CLUSTER_NAME}-server-0" 30080/tcp 2>/dev/null || true)"
  CURRENT_HTTPS_BIND="$(docker port "k3d-$${CLUSTER_NAME}-server-0" 30443/tcp 2>/dev/null || true)"
  CURRENT_API_BIND="$(docker port "k3d-$${CLUSTER_NAME}-serverlb" 6443/tcp 2>/dev/null || true)"

  if [ -n "$${CURRENT_HTTP_BIND}$${CURRENT_HTTPS_BIND}$${CURRENT_API_BIND}" ] && {
    ! printf '%s\n' "$${CURRENT_HTTP_BIND}" | grep -q "$${HOST_BIND_ADDRESS}:8080" ||
    ! printf '%s\n' "$${CURRENT_HTTPS_BIND}" | grep -q "$${HOST_BIND_ADDRESS}:8443" ||
    ! printf '%s\n' "$${CURRENT_API_BIND}" | grep -q "$${KUBE_API_BIND_ADDRESS}:$${KUBE_API_PORT}";
  }; then
    echo "Recreating cluster $${CLUSTER_NAME} to bind ingress to $${HOST_BIND_ADDRESS} and Kubernetes API to $${KUBE_API_BIND_ADDRESS}:$${KUBE_API_PORT}."
    k3d cluster delete "$${CLUSTER_NAME}"
  fi
fi

if ! k3d cluster list | grep -q "^$${CLUSTER_NAME} "; then
  k3d registry create local-registry --port 5001 || true

  k3d cluster create "$${CLUSTER_NAME}" \
    --image "$${K3S_IMAGE}" \
    --servers ${var.server_count} \
    --agents ${var.agent_count} \
    --api-port "${var.kube_api_bind_address}:${var.kube_api_port}" \
    --registry-use k3d-local-registry:5000 \
    --k3s-arg "--disable=traefik@server:*" \
    --k3s-arg "--disable=servicelb@server:*" \
    "$${K3S_TLS_SAN_ARGS[@]}" \
    --port "${var.host_bind_address}:8080:30080@server:0" \
    --port "${var.host_bind_address}:8443:30443@server:0"
fi
SCRIPT
  }
}

resource "null_resource" "node_scheduling" {
  depends_on = [null_resource.k3d_cluster]

  triggers = {
    cluster_instance = null_resource.k3d_cluster.id
    agent_count      = var.agent_count
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

CONTROL_PLANE_NODE="k3d-${var.cluster_name}-server-0"

kubectl --context k3d-${var.cluster_name} wait --for=condition=Ready "node/$${CONTROL_PLANE_NODE}" --timeout=300s
kubectl --context k3d-${var.cluster_name} label node "$${CONTROL_PLANE_NODE}" node-role.kubernetes.io/control-plane=true --overwrite

for i in $(seq 0 $((${var.agent_count} - 1))); do
  NODE_NAME="k3d-${var.cluster_name}-agent-$${i}"
  kubectl --context k3d-${var.cluster_name} wait --for=condition=Ready "node/$${NODE_NAME}" --timeout=300s
  kubectl --context k3d-${var.cluster_name} label node "$${NODE_NAME}" node-role.kubernetes.io/worker=true --overwrite
done
SCRIPT
  }
}

resource "null_resource" "namespaces" {
  depends_on = [null_resource.node_scheduling]

  triggers = {
    cluster_instance = null_resource.k3d_cluster.id
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

for ns in ${join(" ", var.namespaces)}; do
  kubectl --context k3d-${var.cluster_name} create namespace "$ns" --dry-run=client -o yaml | kubectl --context k3d-${var.cluster_name} apply -f -
done

for ns in ${join(" ", var.app_namespaces)}; do
  kubectl --context k3d-${var.cluster_name} label namespace "$ns" \
    pod-security.kubernetes.io/enforce=restricted \
    pod-security.kubernetes.io/audit=restricted \
    pod-security.kubernetes.io/warn=restricted \
    --overwrite
done
SCRIPT
  }
}

resource "null_resource" "remove_traefik" {
  depends_on = [null_resource.node_scheduling]

  triggers = {
    cluster_instance = null_resource.k3d_cluster.id
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

CONTEXT="k3d-${var.cluster_name}"

kubectl --context "$${CONTEXT}" -n kube-system delete helmchart traefik traefik-crd --ignore-not-found
kubectl --context "$${CONTEXT}" -n kube-system delete deployment traefik --ignore-not-found
kubectl --context "$${CONTEXT}" -n kube-system delete service traefik --ignore-not-found
kubectl --context "$${CONTEXT}" -n kube-system delete ingressclass traefik --ignore-not-found
SCRIPT
  }
}

resource "null_resource" "quotas_and_limits" {
  depends_on = [null_resource.namespaces]

  triggers = {
    cluster_instance = null_resource.k3d_cluster.id
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

for ns in ${join(" ", var.app_namespaces)}; do
cat <<YAML | kubectl --context k3d-${var.cluster_name} apply -f -
apiVersion: v1
kind: ResourceQuota
metadata:
  name: $${ns}-quota
  namespace: $${ns}
spec:
  hard:
    requests.cpu: "1"
    requests.memory: 2Gi
    limits.cpu: "4"
    limits.memory: 8Gi
    pods: "80"
---
apiVersion: v1
kind: LimitRange
metadata:
  name: default-limits
  namespace: $${ns}
spec:
  limits:
    - type: Container
      defaultRequest:
        cpu: 50m
        memory: 128Mi
      default:
        cpu: 500m
        memory: 512Mi
YAML
done
SCRIPT
  }
}

resource "null_resource" "network_policies" {
  depends_on = [null_resource.namespaces]

  triggers = {
    cluster_instance = null_resource.k3d_cluster.id
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

for ns in ${join(" ", var.app_namespaces)}; do
cat <<YAML | kubectl --context k3d-${var.cluster_name} apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny-ingress
  namespace: $${ns}
spec:
  podSelector: {}
  policyTypes:
    - Ingress
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-ingress-nginx-and-same-namespace
  namespace: $${ns}
spec:
  podSelector: {}
  policyTypes:
    - Ingress
  ingress:
    - from:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: ingress-nginx
        - podSelector: {}
YAML
done
SCRIPT
  }
}

resource "null_resource" "ingress_nginx" {
  depends_on = [null_resource.namespaces, null_resource.remove_traefik]

  triggers = {
    cluster_instance      = null_resource.k3d_cluster.id
    ingress_nginx_version = var.ingress_nginx_version
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

CONTEXT="k3d-${var.cluster_name}"
VALUES_FILE="$(mktemp)"
trap 'rm -f "$${VALUES_FILE}"' EXIT

helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx >/dev/null 2>&1 || true
helm repo update ingress-nginx

cat > "$${VALUES_FILE}" <<YAML
controller:
  replicaCount: 1
  ingressClassResource:
    default: true
  nodeSelector:
    node-role.kubernetes.io/control-plane: "true"
  service:
    type: NodePort
    nodePorts:
      http: 30080
      https: 30443
YAML

helm --kube-context "$${CONTEXT}" upgrade --install ingress-nginx ingress-nginx/ingress-nginx \
  --namespace ingress-nginx \
  --create-namespace \
  --version "${var.ingress_nginx_version}" \
  --wait \
  --timeout 10m \
  --values "$${VALUES_FILE}"

kubectl --context "$${CONTEXT}" rollout status deployment/ingress-nginx-controller -n ingress-nginx --timeout=300s
SCRIPT
  }
}

resource "null_resource" "argocd" {
  depends_on = [null_resource.namespaces, null_resource.ingress_nginx]

  triggers = {
    cluster_instance          = null_resource.k3d_cluster.id
    scheduling_policy_version = "control-plane-ingress-v2"
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

CONTEXT="k3d-${var.cluster_name}"

kubectl --context "$${CONTEXT}" apply --server-side -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

kubectl --context "$${CONTEXT}" wait --for=condition=Available deployment/argocd-applicationset-controller -n argocd --timeout=300s
kubectl --context "$${CONTEXT}" wait --for=condition=Available deployment/argocd-dex-server -n argocd --timeout=300s
kubectl --context "$${CONTEXT}" wait --for=condition=Available deployment/argocd-notifications-controller -n argocd --timeout=300s
kubectl --context "$${CONTEXT}" wait --for=condition=Available deployment/argocd-redis -n argocd --timeout=300s
kubectl --context "$${CONTEXT}" wait --for=condition=Available deployment/argocd-repo-server -n argocd --timeout=300s
kubectl --context "$${CONTEXT}" wait --for=condition=Available deployment/argocd-server -n argocd --timeout=300s
kubectl --context "$${CONTEXT}" rollout status statefulset/argocd-application-controller -n argocd --timeout=300s

CONTROL_PLANE_PATCH='{
  "spec": {
    "template": {
      "spec": {
        "nodeSelector": {
          "node-role.kubernetes.io/control-plane": "true"
        }
      }
    }
  }
}'

for workload in \
  deployment/argocd-applicationset-controller \
  deployment/argocd-dex-server \
  deployment/argocd-notifications-controller \
  deployment/argocd-redis \
  deployment/argocd-repo-server \
  deployment/argocd-server \
  statefulset/argocd-application-controller; do
  kubectl --context "$${CONTEXT}" patch "$${workload}" -n argocd --type merge -p "$${CONTROL_PLANE_PATCH}"
done

kubectl --context "$${CONTEXT}" patch configmap argocd-cmd-params-cm \
  -n argocd \
  --type merge \
  -p '{"data":{"server.insecure":"true"}}'

kubectl --context "$${CONTEXT}" patch service argocd-server \
  -n argocd \
  --type merge \
  -p '{"spec":{"type":"ClusterIP","ports":[{"name":"http","port":80,"protocol":"TCP","targetPort":8080},{"name":"https","port":443,"protocol":"TCP","targetPort":8080}]}}'

cat <<YAML | kubectl --context "$${CONTEXT}" apply -f -
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: argocd-server
  namespace: argocd
spec:
  ingressClassName: nginx
  rules:
    - host: argocd.local.cloud
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: argocd-server
                port:
                  number: 80
YAML

kubectl --context "$${CONTEXT}" rollout restart deployment/argocd-applicationset-controller -n argocd
kubectl --context "$${CONTEXT}" rollout restart deployment/argocd-dex-server -n argocd
kubectl --context "$${CONTEXT}" rollout restart deployment/argocd-notifications-controller -n argocd
kubectl --context "$${CONTEXT}" rollout restart deployment/argocd-redis -n argocd
kubectl --context "$${CONTEXT}" rollout restart deployment/argocd-repo-server -n argocd
kubectl --context "$${CONTEXT}" rollout restart deployment/argocd-server -n argocd
kubectl --context "$${CONTEXT}" rollout restart statefulset/argocd-application-controller -n argocd

kubectl --context "$${CONTEXT}" rollout status deployment/argocd-applicationset-controller -n argocd --timeout=300s
kubectl --context "$${CONTEXT}" rollout status deployment/argocd-dex-server -n argocd --timeout=300s
kubectl --context "$${CONTEXT}" rollout status deployment/argocd-notifications-controller -n argocd --timeout=300s
kubectl --context "$${CONTEXT}" rollout status deployment/argocd-redis -n argocd --timeout=300s
kubectl --context "$${CONTEXT}" rollout status deployment/argocd-repo-server -n argocd --timeout=300s
kubectl --context "$${CONTEXT}" rollout status deployment/argocd-server -n argocd --timeout=300s
kubectl --context "$${CONTEXT}" rollout status statefulset/argocd-application-controller -n argocd --timeout=300s
SCRIPT
  }
}

resource "null_resource" "cert_manager" {
  depends_on = [null_resource.namespaces]

  triggers = {
    cluster_instance     = null_resource.k3d_cluster.id
    cert_manager_version = var.cert_manager_version
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

CONTEXT="k3d-${var.cluster_name}"

kubectl --context "$${CONTEXT}" apply \
  -f "https://github.com/cert-manager/cert-manager/releases/download/${var.cert_manager_version}/cert-manager.yaml"

kubectl --context "$${CONTEXT}" wait --for=condition=Available deployment/cert-manager \
  -n cert-manager \
  --timeout=300s

kubectl --context "$${CONTEXT}" wait --for=condition=Available deployment/cert-manager-webhook \
  -n cert-manager \
  --timeout=300s

kubectl --context "$${CONTEXT}" wait --for=condition=Available deployment/cert-manager-cainjector \
  -n cert-manager \
  --timeout=300s
SCRIPT
  }
}

resource "null_resource" "rancher" {
  depends_on = [null_resource.cert_manager, null_resource.ingress_nginx]

  triggers = {
    cert_manager_instance     = null_resource.cert_manager.id
    rancher_version           = var.rancher_version
    proxy_tls_mode            = "external-v1"
    scheduling_policy_version = "control-plane-ingress-v2"
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

CONTEXT="k3d-${var.cluster_name}"
VALUES_FILE="$(mktemp)"
trap 'rm -f "$${VALUES_FILE}"' EXIT

helm repo add rancher-stable https://releases.rancher.com/server-charts/stable >/dev/null 2>&1 || true
helm repo update rancher-stable

cat > "$${VALUES_FILE}" <<YAML
hostname: rancher.local.cloud
bootstrapPassword: ${var.rancher_bootstrap_password}
replicas: 1
tls: external
ingress:
  enabled: true
  ingressClassName: nginx
nodeSelector:
  node-role.kubernetes.io/control-plane: "true"
YAML

helm --kube-context "$${CONTEXT}" upgrade --install rancher rancher-stable/rancher \
  --namespace cattle-system \
  --create-namespace \
  --version "${var.rancher_version}" \
  --wait \
  --timeout 10m \
  --values "$${VALUES_FILE}"

kubectl --context "$${CONTEXT}" rollout status deployment/rancher -n cattle-system --timeout=600s
SCRIPT
  }
}
