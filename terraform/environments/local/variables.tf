variable "cluster_name" {
  type        = string
  description = "Name of the local k3d cluster."
  default     = "local"
}

variable "server_count" {
  type        = number
  description = "Number of k3d server nodes to create."
  default     = 1
}

variable "k3s_image" {
  type        = string
  description = "Pinned k3s image used for the local k3d cluster."
  default     = "rancher/k3s:v1.33.3-k3s1"
}

variable "agent_count" {
  type        = number
  description = "Number of k3d agent nodes to create."
  default     = 2
}

variable "namespaces" {
  type        = list(string)
  description = "Namespaces to create in the local cluster."
  default = [
    "argocd",
    "cert-manager",
    "cattle-system",
    "ingress-nginx",
    "local-dev",
    "local-test",
    "local-staging",
    "local-prod-sim",
  ]
}

variable "cert_manager_version" {
  type        = string
  description = "cert-manager version to install."
  default     = "v1.18.2"
}

variable "rancher_version" {
  type        = string
  description = "Rancher Helm chart version to install."
  default     = "2.12.1"
}

variable "ingress_nginx_version" {
  type        = string
  description = "ingress-nginx Helm chart version to install."
  default     = "4.13.0"
}

variable "app_namespaces" {
  type        = list(string)
  description = "Namespaces that represent deployable application environments."
  default = [
    "local-dev",
    "local-test",
    "local-staging",
    "local-prod-sim",
  ]
}

variable "host_bind_address" {
  type        = string
  description = "Host address used for k3d ingress port bindings. Keep this on localhost for public-IP machines."
  default     = "127.0.0.1"
}

variable "kube_api_bind_address" {
  type        = string
  description = "Host address used for the Kubernetes API server port. Keep this on localhost and use an SSH tunnel for remote kubectl access."
  default     = "127.0.0.1"
}

variable "kube_api_port" {
  type        = number
  description = "Host port used for the Kubernetes API server."
  default     = 6443
}

variable "kube_api_tls_san" {
  type        = string
  description = "Optional DNS name or IP address added to the Kubernetes API server certificate. Set this to the public or private address used by remote kubectl clients."
  default     = ""
}

variable "rancher_bootstrap_password" {
  type        = string
  description = "Initial Rancher admin bootstrap password. Override with TF_VAR_rancher_bootstrap_password."
  sensitive   = true
  default     = "change-this-local-password"

  validation {
    condition     = lower(var.rancher_bootstrap_password) != "admin" && length(var.rancher_bootstrap_password) >= 12
    error_message = "rancher_bootstrap_password must not be admin and must be at least 12 characters."
  }
}
