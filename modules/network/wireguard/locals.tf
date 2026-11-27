locals {
  wg_spec = {
    mtu                      = "1380"
    enableIpForwardOnPodInit = true
    serviceType              = "LoadBalancer"
    dns                      = var.dns != "" ? var.dns : null
    dnsSearchDomain          = length(var.dns_search_domains) > 0 ? join(", ", var.dns_search_domains) : null
    externalAddress          = var.external_address != "" ? var.external_address : null
  }

  helm_values = {
    nameOverride = "wireguard-operator"
    image = {
      tag        = var.image_tag
      pullPolicy = "IfNotPresent"
    }
    # 128Mi (the chart default) OOMKills manager v2.12.0 on startup; it dies
    # right after acquiring the lease. Measured 2026-11-27.
    resources = {
      limits   = { cpu = "500m", memory = "512Mi" }
      requests = { cpu = "10m", memory = "64Mi" }
    }
  }
}
