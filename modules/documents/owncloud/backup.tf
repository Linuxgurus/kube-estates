module "backup" {
  for_each = local.backup_targets

  source    = "../../storage/backup/schedule"
  target    = each.key
  namespace = var.namespace
  selector  = each.value

  default_volumes_to_fs_backup = true
}
