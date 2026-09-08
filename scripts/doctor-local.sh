#!/usr/bin/env bash
set -u

CLUSTER_NAME="${CLUSTER_NAME:-local}"
CONTEXT="k3d-${CLUSTER_NAME}"
REGISTRY_NAME="${REGISTRY_NAME:-local-registry}"

PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  printf '[PASS] %s\n' "$1"
}

warn() {
  WARN_COUNT=$((WARN_COUNT + 1))
  printf '[WARN] %s\n' "$1"
}

fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  printf '[FAIL] %s\n' "$1"
}

have() {
  command -v "$1" >/dev/null 2>&1
}

check_cmd() {
  if have "$1"; then
    pass "$1 is installed ($(command -v "$1"))"
  else
    fail "$1 is not installed"
  fi
}

check_url() {
  local name="$1"
  local url="$2"

  if ! have curl; then
    warn "curl is missing; skipped ${name} network check"
    return
  fi

  if curl -fsSL --max-time 20 "$url" >/dev/null; then
    pass "${name} is reachable"
  else
    fail "${name} is not reachable: ${url}"
  fi
}

check_port() {
  local port="$1"

  if have ss; then
    if ss -ltn "sport = :${port}" | awk 'NR > 1 { found = 1 } END { exit(found ? 0 : 1) }'; then
      warn "host port ${port} is already listening"
    else
      pass "host port ${port} is free"
    fi
  elif have lsof; then
    if lsof -iTCP:"${port}" -sTCP:LISTEN >/dev/null 2>&1; then
      warn "host port ${port} is already listening"
    else
      pass "host port ${port} is free"
    fi
  else
    warn "ss/lsof missing; skipped host port ${port} check"
  fi
}

check_ingress_route() {
  local name="$1"
  local host="$2"
  local expected="$3"

  if ! have curl; then
    warn "curl is missing; skipped ${name} ingress route check"
    return
  fi

  local status
  status="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 10 \
    -H "Host: ${host}" \
    "http://127.0.0.1:8080/" 2>/dev/null || true)"

  if printf '%s\n' "${expected}" | grep -qx "${status}"; then
    pass "${name} is reachable through localhost ingress (${status})"
  else
    warn "${name} localhost ingress returned ${status:-no response}; expected ${expected}"
  fi
}

section() {
  printf '\n== %s ==\n' "$1"
}

section "Host commands"
for cmd in docker terraform kubectl k3d helm curl; do
  check_cmd "$cmd"
done

section "Docker"
if have docker; then
  if docker info >/dev/null 2>&1; then
    pass "Docker daemon is reachable"
  else
    fail "Docker daemon is not reachable; check Docker Engine and user group access"
  fi

  if docker ps -a --format '{{.Names}}' | grep -qx "k3d-${REGISTRY_NAME}"; then
    pass "k3d registry container exists: k3d-${REGISTRY_NAME}"
  else
    warn "k3d registry container does not exist yet"
  fi
fi

section "Network dependencies"
check_url "Kubernetes apt packages" "https://pkgs.k8s.io/core:/stable:/v1.30/deb/Release"
check_url "HashiCorp apt packages" "https://apt.releases.hashicorp.com/"
check_url "ingress-nginx chart repo" "https://kubernetes.github.io/ingress-nginx/index.yaml"
check_url "Rancher chart repo" "https://releases.rancher.com/server-charts/stable/index.yaml"
check_url "Argo CD install manifest" "https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml"
check_url "cert-manager install manifest" "https://github.com/cert-manager/cert-manager/releases/download/v1.18.2/cert-manager.yaml"

section "Host ports"
warn "host ports 80 and 443 are expected to be owned by your Docker Nginx container"
check_port 5001
check_port 6443
check_port 8080
check_port 8443

section "k3d"
if have k3d; then
  if k3d cluster list 2>/dev/null | awk '{print $1}' | grep -qx "${CLUSTER_NAME}"; then
    pass "k3d cluster exists: ${CLUSTER_NAME}"
  else
    warn "k3d cluster does not exist: ${CLUSTER_NAME}"
  fi

  k3d cluster list 2>/dev/null || true
fi

section "Kubernetes"
if have kubectl; then
  if kubectl config get-contexts "${CONTEXT}" >/dev/null 2>&1; then
    pass "kubectl context exists: ${CONTEXT}"
  else
    warn "kubectl context does not exist yet: ${CONTEXT}"
  fi

  if kubectl --context "${CONTEXT}" get nodes >/dev/null 2>&1; then
    pass "Kubernetes API is reachable"
    kubectl --context "${CONTEXT}" get nodes -o wide

    for namespace in ingress-nginx argocd cert-manager cattle-system; do
      printf '\nPods in %s:\n' "${namespace}"
      kubectl --context "${CONTEXT}" get pods -n "${namespace}" -o wide 2>/dev/null || true
    done

    printf '\nIngress routes:\n'
    kubectl --context "${CONTEXT}" get ingress -A -o wide 2>/dev/null || true

    section "Local ingress HTTP"
    check_ingress_route "Argo CD" "argocd.local.cloud" "200"
    check_ingress_route "Rancher" "rancher.local.cloud" "200
302
308"
  else
    warn "Kubernetes API is not reachable through ${CONTEXT}"
  fi
fi

section "Summary"
printf 'Passed: %s, warnings: %s, failures: %s\n' "${PASS_COUNT}" "${WARN_COUNT}" "${FAIL_COUNT}"

if [ "${FAIL_COUNT}" -gt 0 ]; then
  exit 1
fi
