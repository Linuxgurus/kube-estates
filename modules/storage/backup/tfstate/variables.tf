variable "namespace" {
  type        = string
  description = "Namespace for the CronJob, ServiceAccount, key and S3 credential Secrets."
}

variable "source_namespace" {
  type        = string
  default     = "kube-system"
  description = "Namespace whose tfstate-default-* Secrets are read."
}

variable "secret_prefix" {
  type        = string
  default     = "tfstate-default-"
  description = "Secret name prefix to back up."
}

variable "bucket" {
  type        = string
  description = "S3 bucket that holds the encrypted state copies."
}

variable "region" {
  type        = string
  description = "S3 region/signing region."
}

variable "endpoint" {
  type        = string
  description = "S3 endpoint, usually the cluster's S3 gateway."
}

variable "prefix" {
  type        = string
  default     = "tfstate"
  description = "Key prefix inside the bucket; the live share is the backupstore bucket."
}

variable "gateway_name" {
  type    = string
  default = "private"
}

variable "gateway_namespace" {
  type    = string
  default = "kube-network"
}

variable "schedule" {
  type        = string
  default     = "30 2 * * *"
  description = "Daily capture, UTC, before the 03:00 Velero schedules."
}

variable "stale_hours" {
  type        = number
  default     = 26
  description = "Hours after the last successful run before the stale alert fires."
}

variable "image" {
  type    = string
  default = "python"
}

variable "image_tag" {
  type    = string
  default = "3.12.16-bookworm"
}

variable "key_secret_name" {
  type    = string
  default = "tfstate-backup-key"
}

variable "s3_secret_name" {
  type    = string
  default = "tfstate-backup-s3"
}

variable "s3_user" {
  type    = string
  default = "tfstate-backup"
}

variable "seaweedfs_namespace" { default = "kube-storage" }
variable "seaweedfs_release" { default = "seaweedfs-s3" }
variable "seaweedfs_container" { default = "seaweedfs" }
variable "seaweedfs_master" { default = "seaweedfs-master:9333" }
