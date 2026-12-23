locals {
  name   = "tfstate-backup"
  labels = { "app.kubernetes.io/name" = local.name }
}

# A bucket-scoped credential, distinct from Velero's, so the state job never needs Velero's admin key.
module "s3_user" {
  source = "../../seaweedfs/s3_user"

  user      = var.s3_user
  bucket    = var.bucket
  role      = "admin"
  namespace = var.namespace

  secret_name = var.s3_secret_name

  seaweedfs_namespace = var.seaweedfs_namespace
  seaweedfs_release   = var.seaweedfs_release
  seaweedfs_container = var.seaweedfs_container
  seaweedfs_master    = var.seaweedfs_master
}

# Terraform-generated, cluster-held key. The encrypted artifacts are useless without it, so an
# offline copy of this Secret is part of the restore runbook (docs/tfstate-backup.md).
resource "random_password" "key" {
  length  = 48
  special = true
}

resource "kubernetes_secret_v1" "key" {
  type = "Opaque"

  metadata {
    name      = var.key_secret_name
    namespace = var.namespace
    labels    = local.labels
  }

  data = {
    key = random_password.key.result
  }
}

resource "kubernetes_service_account_v1" "backup" {
  metadata {
    name      = local.name
    namespace = var.namespace
    labels    = local.labels
  }
}

# list is inherent to discovering tfstate-default-* names; RBAC cannot scope list by resourceNames.
resource "kubernetes_role_v1" "read_states" {
  metadata {
    name      = local.name
    namespace = var.source_namespace
    labels    = local.labels
  }

  rule {
    api_groups = [""]
    resources  = ["secrets"]
    verbs      = ["get", "list"]
  }
}

resource "kubernetes_role_binding_v1" "read_states" {
  metadata {
    name      = local.name
    namespace = var.source_namespace
    labels    = local.labels
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role_v1.read_states.metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account_v1.backup.metadata[0].name
    namespace = var.namespace
  }
}

resource "kubernetes_config_map_v1" "script" {
  metadata {
    name      = "${local.name}-script"
    namespace = var.namespace
    labels    = local.labels
  }

  data = {
    "tfstate_backup.py" = file("${path.module}/tfstate_backup.py")
  }
}

resource "kubernetes_cron_job_v1" "backup" {
  metadata {
    name      = local.name
    namespace = var.namespace
    labels    = local.labels
  }

  spec {
    schedule                      = var.schedule
    concurrency_policy            = "Forbid"
    successful_jobs_history_limit = 3
    failed_jobs_history_limit     = 3

    job_template {
      metadata {
        labels = local.labels
      }

      spec {
        active_deadline_seconds    = 1800
        backoff_limit              = 1
        ttl_seconds_after_finished = 86400

        template {
          metadata {
            labels = local.labels
          }

          spec {
            restart_policy       = "Never"
            service_account_name = kubernetes_service_account_v1.backup.metadata[0].name

            security_context {
              run_as_non_root = true
              run_as_user     = 65534
              run_as_group    = 65534

              seccomp_profile {
                type = "RuntimeDefault"
              }
            }

            container {
              name    = "backup"
              image   = "${var.image}:${var.image_tag}"
              command = ["python3", "/app/tfstate_backup.py"]

              env {
                name  = "PYTHONUNBUFFERED"
                value = "1"
              }

              env {
                name  = "SOURCE_NAMESPACE"
                value = var.source_namespace
              }

              env {
                name  = "SECRET_PREFIX"
                value = var.secret_prefix
              }

              env {
                name  = "S3_BUCKET"
                value = var.bucket
              }

              env {
                name  = "S3_REGION"
                value = var.region
              }

              env {
                name  = "S3_ENDPOINT"
                value = var.endpoint
              }

              env {
                name  = "S3_PREFIX"
                value = var.prefix
              }

              env {
                name = "S3_ACCESS_KEY"
                value_from {
                  secret_key_ref {
                    name = module.s3_user.secret_name
                    key  = "accessKey"
                  }
                }
              }

              env {
                name = "S3_SECRET_KEY"
                value_from {
                  secret_key_ref {
                    name = module.s3_user.secret_name
                    key  = "secretKey"
                  }
                }
              }

              env {
                name = "TFSTATE_BACKUP_KEY"
                value_from {
                  secret_key_ref {
                    name = kubernetes_secret_v1.key.metadata[0].name
                    key  = "key"
                  }
                }
              }

              security_context {
                allow_privilege_escalation = false
                read_only_root_filesystem  = true

                capabilities {
                  drop = ["ALL"]
                }
              }

              volume_mount {
                name       = "script"
                mount_path = "/app"
                read_only  = true
              }

              volume_mount {
                name       = "tmp"
                mount_path = "/tmp"
              }
            }

            volume {
              name = "script"

              config_map {
                name         = kubernetes_config_map_v1.script.metadata[0].name
                default_mode = 0555
              }
            }

            volume {
              name = "tmp"

              empty_dir {}
            }
          }
        }
      }
    }
  }

  depends_on = [module.s3_user]
}
