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

variable "base_domain" {
  type        = string
  description = "Base domain used for local ingress hostnames."
}

variable "argocd_host" {
  type        = string
  description = "Hostname used to reach the Argo CD UI through ingress."
}

variable "argocd_tls_secret_name" {
  type        = string
  description = "TLS secret name used by the Argo CD ingress."
}

variable "cert_manager_version" {
  type        = string
  description = "cert-manager version to install for local platform services that require certificates."
}

variable "rancher_version" {
  type        = string
  description = "Rancher Helm chart version to install."
}

variable "rancher_host" {
  type        = string
  description = "Hostname used to reach the Rancher UI through ingress."
}

variable "rancher_tls_secret_name" {
  type        = string
  description = "TLS secret name used by the Rancher ingress."
}

variable "metallb_version" {
  type        = string
  description = "MetalLB version to install in the local cluster."
}

variable "metallb_ip_range" {
  type        = string
  description = "Optional explicit MetalLB address range in start-end form. When empty, the range is derived from the k3d Docker network."
}
