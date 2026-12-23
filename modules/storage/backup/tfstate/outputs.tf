output "key_secret_name" {
  value = kubernetes_secret_v1.key.metadata[0].name
}

output "s3_secret_name" {
  value = module.s3_user.secret_name
}

output "prefix" {
  value = var.prefix
}
