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
  default     = 3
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
