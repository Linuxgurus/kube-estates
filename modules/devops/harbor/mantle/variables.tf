variable "domain" { type = string }
variable "name" { default = "harbor" }
variable "oauth2_server" { type = string }

variable "projects" { type = map(any) }

# Proxy-cache projects keyed by Harbor project name.
#   provider_name: Harbor registry adapter ("docker-registry", "docker-hub", ...)
#   endpoint_url:  upstream registry URL (e.g. https://mirror.gcr.io)
variable "proxy_projects" {
  type = map(object({
    provider_name                  = string
    endpoint_url                   = string
    public                         = optional(bool, true)
    proxy_cache_local_on_not_found = optional(bool, true)
  }))
  default = {}
}
