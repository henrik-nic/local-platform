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
  default     = 5
}

variable "namespaces" {
  type        = list(string)
  description = "Namespaces to create in the local cluster."
  default = [
    "argocd",
    "cert-manager",
    "cattle-system",
    "local-dev",
    "local-test",
    "local-staging",
    "local-prod-sim",
  ]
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

variable "base_domain" {
  type        = string
  description = "Base domain used for local ingress hostnames."
  default     = "localtest.me"
}

variable "argocd_host" {
  type        = string
  description = "Hostname used to reach the Argo CD UI through ingress."
  default     = "argocd.localtest.me"
}

variable "argocd_tls_secret_name" {
  type        = string
  description = "TLS secret name used by the Argo CD ingress."
  default     = "argocd-server-tls"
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

variable "rancher_host" {
  type        = string
  description = "Hostname used to reach the Rancher UI through ingress."
  default     = "rancher.localtest.me"
}

variable "rancher_tls_secret_name" {
  type        = string
  description = "TLS secret name used by the Rancher ingress."
  default     = "tls-rancher-ingress"
}

variable "metallb_version" {
  type        = string
  description = "MetalLB version to install in the local cluster."
  default     = "v0.14.9"
}

variable "metallb_ip_range" {
  type        = string
  description = "Optional explicit MetalLB address range in start-end form. When empty, the range is derived from the k3d Docker network."
  default     = ""
}
