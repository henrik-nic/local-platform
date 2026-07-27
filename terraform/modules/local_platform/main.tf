resource "null_resource" "k3d_cluster" {
  triggers = {
    cluster_name = var.cluster_name
    k3s_image    = var.k3s_image
    server_count = var.server_count
    agent_count  = var.agent_count
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

CLUSTER_NAME="${var.cluster_name}"
K3S_IMAGE="${var.k3s_image}"
DESIRED_K8S_VERSION="$${K3S_IMAGE##*:}"
DESIRED_K8S_VERSION="$${DESIRED_K8S_VERSION/-k3s/+k3s}"

if k3d cluster list | grep -q "^$${CLUSTER_NAME} "; then
  CURRENT_K8S_VERSION="$(kubectl get nodes -o jsonpath='{.items[0].status.nodeInfo.kubeletVersion}' 2>/dev/null || true)"

  if [ "$${CURRENT_K8S_VERSION}" != "$${DESIRED_K8S_VERSION}" ]; then
    echo "Recreating cluster $${CLUSTER_NAME} to use Kubernetes $${DESIRED_K8S_VERSION} instead of $${CURRENT_K8S_VERSION:-unknown}."
    k3d cluster delete "$${CLUSTER_NAME}"
  else
    EXPECTED_NODES=("controlplane")
    for i in $(seq 1 ${var.agent_count}); do
      EXPECTED_NODES+=("$(printf "node-%02d" "$${i}")")
    done

    CURRENT_NODE_COUNT="$(kubectl get nodes --no-headers 2>/dev/null | wc -l | tr -d ' ')"
    if [ "$${CURRENT_NODE_COUNT}" != "$((${var.agent_count} + ${var.server_count}))" ]; then
      echo "Recreating cluster $${CLUSTER_NAME} to use ${var.server_count} server node(s) and ${var.agent_count} agent node(s)."
      k3d cluster delete "$${CLUSTER_NAME}"
    else
      for expected_node in "$${EXPECTED_NODES[@]}"; do
        if ! kubectl get node "$${expected_node}" >/dev/null 2>&1; then
          echo "Recreating cluster $${CLUSTER_NAME} to apply expected Kubernetes node names."
          k3d cluster delete "$${CLUSTER_NAME}"
          break
        fi
      done
    fi
  fi
fi

if ! k3d cluster list | grep -q "^$${CLUSTER_NAME} "; then
  k3d registry create local-registry --port 5001 || true

  K3S_ARGS=(
    --k3s-arg "--node-name=controlplane@server:0"
    --k3s-arg "--node-taint=node-role.kubernetes.io/control-plane=:NoSchedule@server:0"
  )

  for i in $(seq 0 $((${var.agent_count} - 1))); do
    NODE_NUMBER="$(printf "%02d" "$((i + 1))")"
    K3S_ARGS+=(--k3s-arg "--node-name=node-$${NODE_NUMBER}@agent:$${i}")
  done

  k3d cluster create "$${CLUSTER_NAME}" \
    --image "$${K3S_IMAGE}" \
    --servers ${var.server_count} \
    --agents ${var.agent_count} \
    --registry-use k3d-local-registry:5000 \
    --port "8080:80@loadbalancer" \
    --port "8443:443@loadbalancer" \
    "$${K3S_ARGS[@]}"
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

kubectl wait --for=condition=Ready node/controlplane --timeout=300s
kubectl label node controlplane local-platform/node-pool=platform --overwrite
kubectl label node controlplane kubernetes.io/hostname=controlplane --overwrite
kubectl label node controlplane node-role.kubernetes.io/control-plane=true --overwrite
kubectl taint node controlplane node-role.kubernetes.io/control-plane=:NoSchedule --overwrite

for i in $(seq 1 ${var.agent_count}); do
  NODE_NAME="$(printf "node-%02d" "$${i}")"
  kubectl wait --for=condition=Ready "node/$${NODE_NAME}" --timeout=300s
  kubectl label node "$${NODE_NAME}" local-platform/node-pool=workers --overwrite
  kubectl label node "$${NODE_NAME}" node-role.kubernetes.io/worker=true --overwrite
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
set -e

for ns in ${join(" ", var.namespaces)}; do
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f -
done
SCRIPT
  }
}

resource "null_resource" "metallb" {
  depends_on = [null_resource.node_scheduling]

  triggers = {
    cluster_instance = null_resource.k3d_cluster.id
    cluster_name     = var.cluster_name
    metallb_version  = var.metallb_version
    metallb_ip_range = var.metallb_ip_range
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

CLUSTER_NAME="${var.cluster_name}"
NETWORK_NAME="k3d-$${CLUSTER_NAME}"
CONFIGURED_RANGE="${var.metallb_ip_range}"

kubectl apply -f "https://raw.githubusercontent.com/metallb/metallb/${var.metallb_version}/config/manifests/metallb-native.yaml"
kubectl wait --for=condition=Available deployment/controller -n metallb-system --timeout=300s

if [ -n "$${CONFIGURED_RANGE}" ]; then
  ADDRESS_RANGE="$${CONFIGURED_RANGE}"
else
  SUBNET="$(docker network inspect "$${NETWORK_NAME}" -f '{{(index .IPAM.Config 0).Subnet}}')"
  if [ -z "$${SUBNET}" ]; then
    echo "Could not determine Docker subnet for network $${NETWORK_NAME}" >&2
    exit 1
  fi

  BASE_PREFIX="$(echo "$${SUBNET}" | cut -d/ -f1 | awk -F. '{print $1 "." $2 "." $3}')"
  ADDRESS_RANGE="$${BASE_PREFIX}.240-$${BASE_PREFIX}.250"
fi

cat <<YAML | kubectl apply -f -
apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata:
  name: local-platform-pool
  namespace: metallb-system
spec:
  addresses:
    - $${ADDRESS_RANGE}
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata:
  name: local-platform-l2
  namespace: metallb-system
spec:
  ipAddressPools:
    - local-platform-pool
YAML
SCRIPT
  }
}

resource "null_resource" "argocd" {
  depends_on = [null_resource.namespaces, null_resource.metallb]

  triggers = {
    cluster_instance          = null_resource.k3d_cluster.id
    scheduling_policy_version = "controlplane-v2"
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -e

kubectl apply --server-side -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

kubectl wait --for=condition=Available deployment/argocd-applicationset-controller -n argocd --timeout=300s
kubectl wait --for=condition=Available deployment/argocd-dex-server -n argocd --timeout=300s
kubectl wait --for=condition=Available deployment/argocd-notifications-controller -n argocd --timeout=300s
kubectl wait --for=condition=Available deployment/argocd-redis -n argocd --timeout=300s
kubectl wait --for=condition=Available deployment/argocd-repo-server -n argocd --timeout=300s
kubectl wait --for=condition=Available deployment/argocd-server -n argocd --timeout=300s
kubectl rollout status statefulset/argocd-application-controller -n argocd --timeout=300s

CONTROL_PLANE_PATCH='{
  "spec": {
    "template": {
      "spec": {
        "nodeSelector": {
          "kubernetes.io/hostname": "controlplane"
        },
        "tolerations": [
          {
            "key": "node-role.kubernetes.io/control-plane",
            "operator": "Exists",
            "effect": "NoSchedule"
          }
        ]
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
  kubectl patch "$${workload}" -n argocd --type merge -p "$${CONTROL_PLANE_PATCH}"
done

kubectl rollout restart deployment/argocd-applicationset-controller -n argocd
kubectl rollout restart deployment/argocd-dex-server -n argocd
kubectl rollout restart deployment/argocd-notifications-controller -n argocd
kubectl rollout restart deployment/argocd-redis -n argocd
kubectl rollout restart deployment/argocd-repo-server -n argocd
kubectl rollout restart deployment/argocd-server -n argocd
kubectl rollout restart statefulset/argocd-application-controller -n argocd

kubectl rollout status deployment/argocd-applicationset-controller -n argocd --timeout=300s
kubectl rollout status deployment/argocd-dex-server -n argocd --timeout=300s
kubectl rollout status deployment/argocd-notifications-controller -n argocd --timeout=300s
kubectl rollout status deployment/argocd-redis -n argocd --timeout=300s
kubectl rollout status deployment/argocd-repo-server -n argocd --timeout=300s
kubectl rollout status deployment/argocd-server -n argocd --timeout=300s
kubectl rollout status statefulset/argocd-application-controller -n argocd --timeout=300s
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

kubectl apply -f "https://github.com/cert-manager/cert-manager/releases/download/${var.cert_manager_version}/cert-manager.yaml"

kubectl wait --for=condition=Available deployment/cert-manager \
  -n cert-manager \
  --timeout=300s

kubectl wait --for=condition=Available deployment/cert-manager-webhook \
  -n cert-manager \
  --timeout=300s

kubectl wait --for=condition=Available deployment/cert-manager-cainjector \
  -n cert-manager \
  --timeout=300s
SCRIPT
  }
}

resource "null_resource" "argocd_tls" {
  depends_on = [null_resource.argocd]

  triggers = {
    argocd_instance = null_resource.argocd.id
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

CERT_DIR="$(mktemp -d)"
trap 'rm -rf "$${CERT_DIR}"' EXIT

mkcert -install
mkcert \
  -cert-file "$${CERT_DIR}/tls.crt" \
  -key-file "$${CERT_DIR}/tls.key" \
  "${var.argocd_host}"

kubectl create secret tls ${var.argocd_tls_secret_name} \
  -n argocd \
  --cert="$${CERT_DIR}/tls.crt" \
  --key="$${CERT_DIR}/tls.key" \
  --dry-run=client \
  -o yaml | kubectl apply -f -
SCRIPT
  }
}

resource "null_resource" "rancher_tls" {
  depends_on = [null_resource.cert_manager]

  triggers = {
    cert_manager_instance = null_resource.cert_manager.id
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

CERT_DIR="$(mktemp -d)"
trap 'rm -rf "$${CERT_DIR}"' EXIT

mkcert -install
mkcert \
  -cert-file "$${CERT_DIR}/tls.crt" \
  -key-file "$${CERT_DIR}/tls.key" \
  "${var.rancher_host}"

kubectl create secret tls ${var.rancher_tls_secret_name} \
  -n cattle-system \
  --cert="$${CERT_DIR}/tls.crt" \
  --key="$${CERT_DIR}/tls.key" \
  --dry-run=client \
  -o yaml | kubectl apply -f -

kubectl create secret generic tls-ca \
  -n cattle-system \
  --from-file=cacerts.pem="$(mkcert -CAROOT)/rootCA.pem" \
  --dry-run=client \
  -o yaml | kubectl apply -f -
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
set -e

for ns in ${join(" ", var.app_namespaces)}; do
cat <<YAML | kubectl apply -f -
apiVersion: v1
kind: ResourceQuota
metadata:
  name: $${ns}-quota
  namespace: $${ns}
spec:
  hard:
    requests.cpu: "2"
    requests.memory: 4Gi
    limits.cpu: "6"
    limits.memory: 8Gi
    pods: "60"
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

resource "null_resource" "rancher" {
  depends_on = [null_resource.cert_manager, null_resource.rancher_tls]

  triggers = {
    cert_manager_instance     = null_resource.cert_manager.id
    rancher_tls_instance      = null_resource.rancher_tls.id
    rancher_version           = var.rancher_version
    rancher_host              = var.rancher_host
    rancher_tls_secret_name   = var.rancher_tls_secret_name
    scheduling_policy_version = "controlplane-v2"
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -euo pipefail

helm repo add rancher-stable https://releases.rancher.com/server-charts/stable >/dev/null 2>&1 || true
helm repo update rancher-stable

VALUES_FILE="$(mktemp)"
trap 'rm -f "$${VALUES_FILE}"' EXIT

cat > "$${VALUES_FILE}" <<YAML
hostname: ${var.rancher_host}
bootstrapPassword: admin
ingress:
  tls:
    source: secret
privateCA: true
replicas: 1
nodeSelector:
  kubernetes.io/hostname: controlplane
tolerations:
  - key: node-role.kubernetes.io/control-plane
    operator: Exists
    effect: NoSchedule
YAML

helm upgrade --install rancher rancher-stable/rancher \
  --namespace cattle-system \
  --create-namespace \
  --version "${var.rancher_version}" \
  --wait \
  --values "$${VALUES_FILE}"

CONTROL_PLANE_PATCH='{
  "spec": {
    "template": {
      "spec": {
        "nodeSelector": {
          "kubernetes.io/hostname": "controlplane"
        },
        "tolerations": [
          {
            "key": "node-role.kubernetes.io/control-plane",
            "operator": "Exists",
            "effect": "NoSchedule"
          }
        ]
      }
    }
  }
}'

kubectl patch deployment/rancher -n cattle-system --type merge -p "$${CONTROL_PLANE_PATCH}"

kubectl rollout restart deployment/rancher -n cattle-system

kubectl rollout status deployment/rancher -n cattle-system --timeout=600s
SCRIPT
  }
}

resource "null_resource" "argocd_ingress" {
  depends_on = [null_resource.argocd, null_resource.argocd_tls]

  triggers = {
    argocd_instance     = null_resource.argocd.id
    argocd_tls_instance = null_resource.argocd_tls.id
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<SCRIPT
set -e

kubectl patch configmap argocd-cmd-params-cm \
  -n argocd \
  --type merge \
  -p '{"data":{"server.insecure":"true"}}'

kubectl rollout restart deployment/argocd-server -n argocd
kubectl rollout status deployment argocd-server -n argocd --timeout=300s

cat <<YAML | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: argocd-server
  namespace: argocd
  annotations:
    traefik.ingress.kubernetes.io/router.entrypoints: web,websecure
spec:
  ingressClassName: traefik
  tls:
    - hosts:
        - ${var.argocd_host}
      secretName: ${var.argocd_tls_secret_name}
  rules:
    - host: ${var.argocd_host}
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
SCRIPT
  }
}
