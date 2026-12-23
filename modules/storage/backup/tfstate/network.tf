# Kubernetes API and the S3 gateway on 443; nothing else leaves the pod.
module "egress" {
  source    = "../../../network/firewalls/policy"
  direction = "egress"

  namespace     = var.namespace
  name          = "${local.name}-egress"
  pod_selector  = local.labels
  allow_k8s_api = true

  allow_namespace = false
  allow_internet  = false
  peers = [{
    namespace    = var.gateway_namespace
    pod_selector = { "gateway.networking.k8s.io/gateway-name" = var.gateway_name }
    ports        = [{ port = 443 }]
  }]
}

resource "kubernetes_network_policy_v1" "ingress" {
  metadata {
    name      = "${local.name}-ingress"
    namespace = var.namespace
    labels    = local.labels
  }

  spec {
    pod_selector {
      match_labels = local.labels
    }

    policy_types = ["Ingress"]
  }
}
