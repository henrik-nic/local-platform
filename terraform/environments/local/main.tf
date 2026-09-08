terraform {
  required_version = ">= 1.5.0"

  required_providers {
    null = {
      source  = "hashicorp/null"
      version = "~> 3.2"
    }
  }
}

module "local_platform" {
  source = "../../modules/local_platform"

  cluster_name               = var.cluster_name
  server_count               = var.server_count
  k3s_image                  = var.k3s_image
  agent_count                = var.agent_count
  namespaces                 = var.namespaces
  app_namespaces             = var.app_namespaces
  cert_manager_version       = var.cert_manager_version
  rancher_version            = var.rancher_version
  ingress_nginx_version      = var.ingress_nginx_version
  host_bind_address          = var.host_bind_address
  kube_api_bind_address      = var.kube_api_bind_address
  kube_api_port              = var.kube_api_port
  kube_api_tls_san           = var.kube_api_tls_san
  rancher_bootstrap_password = var.rancher_bootstrap_password
}
