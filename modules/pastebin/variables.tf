variable "namespace" { default = "pastebin" }
variable "name" { default = "pastebin" }

variable "domain" { type = string }

variable "cert_issuer" { type = string }

# The app is public; authentik stays on the private gateway.
variable "gateway_name" { default = "public" }
variable "gateway_namespace" { default = "kube-network" }

# Only the OIDC egress peer uses this: authentik is served by the private gateway.
variable "auth_gateway_name" { default = "private" }

variable "oidc_issuer_base" {
  type        = string
  description = "authentik root URL, e.g. https://auth.example.net. The issuer is derived from it and this module's name, which is the slug the OIDC application is created with."
}

variable "app_name" { default = "Pastebin" }

variable "image" { default = "ghcr.io/smp46/pingvin-share-x" }
# ★ 2026-12-08 currency check: v2.1.1 -> v2.2.1 (upstream released 2026-12-06).
# Verified BEFORE the bump, because a release tag is not an image (see the "v2.2.0 has no image"
# commit in this repo): both v2.2.0 and v2.2.1 resolve in GHCR as a multi-arch INDEX with 4
# manifests; v2.2.1 index digest sha256:b369e1a46b1c1…; running v2.1.1 is index sha256:c8c203d931719…
# Upstream notes for v2.2.1: non-admin users could reach /admin navigation; dependency bumps.
# The digest the pod actually runs (arm64 child) is sha256:7b3a70a6f016…, which is NOT the index
# digest — compare indexes to indexes and children to children, or the check reports a phantom drift.
variable "image_tag" { default = "v2.2.1" }

variable "port" { default = 3000 }

variable "storage_class" { default = "longhorn" }

# The SQLite database and every uploaded file, so it grows with the shares.
variable "data_size" { default = "50Gi" }
