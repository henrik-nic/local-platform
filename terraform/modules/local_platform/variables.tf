variable "cluster_name" {
  type        = string
  description = "Name of the local k3d cluster."
}

variable "server_count" {
  type        = number
  description = "Number of k3d server nodes to create."
}

variable "k3s_image" {
  type        = string
  description = "Pinned k3s image used for the local k3d cluster."
}

variable "agent_count" {
  type        = number
  description = "Number of k3d agent nodes to create."
}

variable "namespaces" {
  type        = list(string)
  description = "Namespaces to create in the local cluster."
}

variable "app_namespaces" {
  type        = list(string)
  description = "Application namespaces that should receive quotas and defaults."
}

variable "cert_manager_version" {
  type        = string
  description = "cert-manager version to install for Rancher."
}

variable "rancher_version" {
  type        = string
  description = "Rancher Helm chart version to install."
}

variable "ingress_nginx_version" {
  type        = string
  description = "ingress-nginx Helm chart version to install."
}
