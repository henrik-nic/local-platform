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

variable "host_bind_address" {
  type        = string
  description = "Host address used for k3d ingress port bindings. Use 127.0.0.1 on public-IP machines."
}

variable "kube_api_bind_address" {
  type        = string
  description = "Host address used for the Kubernetes API server port. Use 127.0.0.1 and SSH tunneling on public-IP machines."
}

variable "kube_api_port" {
  type        = number
  description = "Host port used for the Kubernetes API server."
}

variable "kube_api_tls_san" {
  type        = string
  description = "Optional DNS name or IP address added to the Kubernetes API server certificate. Set this to the address used by remote kubectl clients."
}

variable "rancher_bootstrap_password" {
  type        = string
  description = "Initial Rancher admin bootstrap password."
  sensitive   = true

  validation {
    condition     = lower(var.rancher_bootstrap_password) != "admin" && length(var.rancher_bootstrap_password) >= 12
    error_message = "rancher_bootstrap_password must not be admin and must be at least 12 characters."
  }
}
