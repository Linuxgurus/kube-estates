resource "harbor_project" "project" {
  for_each             = var.projects
  name                 = each.key
  force_destroy        = true
  public               = each.value.public
  auto_sbom_generation = true
}

# Pull-through proxy-cache projects: a Harbor project backed by a remote registry endpoint
# (mirror.gcr.io, docker.io, ghcr.io, ...). One upstream per project; pulls populate Harbor's
# cache so consumers read from Harbor instead of the upstream.
resource "harbor_registry" "proxy" {
  for_each      = var.proxy_projects
  name          = "${each.key}-upstream"
  provider_name = each.value.provider_name
  endpoint_url  = each.value.endpoint_url
}

resource "harbor_project" "proxy" {
  for_each                       = var.proxy_projects
  name                           = each.key
  registry_id                    = harbor_registry.proxy[each.key].registry_id
  public                         = try(each.value.public, true)
  proxy_cache_local_on_not_found = try(each.value.proxy_cache_local_on_not_found, true)
  force_destroy                  = true
}
