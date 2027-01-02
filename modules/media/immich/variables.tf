variable "namespace" { default = "media" }
variable "name" { default = "immich" }

variable "domain" { type = string }
variable "cert_issuer" { type = string }
variable "gateway_name" { default = "media-private" }
variable "gateway_namespace" { default = "media" }

variable "library_pvc" { type = string }

variable "auth_gateway_name" { default = "private" }
variable "auth_gateway_namespace" { default = "kube-network" }

variable "helm_version" { default = "0.14.0" }

# Server and machine-learning move together: they are the same Immich release.
variable "image_tag" { default = "v4.0.1" }

variable "storage_class" { default = "longhorn" }

variable "ml_cache_size" { default = "10Gi" }

variable "postgres_image" { default = "ghcr.io/immich-app/postgres" }

# VectorChord is not optional: the server refuses to boot without a supported version.
# vchord 1.x needs `ALTER EXTENSION vchord UPDATE` + REINDEX once this image is live.
variable "postgres_image_tag" { default = "17-vectorchord1.5.0-pgvector0.8.7" }
variable "postgres_size" { default = "20Gi" }

variable "metrics_enabled" { default = true }

variable "icon" {
  type        = string
  default     = null
  description = "authentik icon URL; null guesses the dashboard-icons CDN, empty string for no icon."
}
