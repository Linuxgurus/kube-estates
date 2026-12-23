module "tfstate_backup" {
  count = var.tfstate_backup_enabled ? 1 : 0

  source = "./tfstate"

  namespace = kubernetes_namespace_v1.namespace.metadata[0].name
  bucket    = var.bucket
  region    = var.region
  endpoint  = var.endpoint
  prefix    = var.tfstate_backup_prefix

  gateway_name      = var.gateway_name
  gateway_namespace = var.gateway_namespace

  seaweedfs_namespace = var.seaweedfs_namespace
  seaweedfs_release   = var.seaweedfs_release
  seaweedfs_container = var.seaweedfs_container
  seaweedfs_master    = var.seaweedfs_master

  depends_on = [terraform_data.provision]
}
