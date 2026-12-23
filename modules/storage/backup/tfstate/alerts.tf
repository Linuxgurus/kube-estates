locals {
  selector = "namespace=\"${var.namespace}\", cronjob=\"${local.name}\""
  rules = [
    {
      alert = "TfstateBackupStale"
      expr  = "kube_cronjob_status_last_successful_time{${local.selector}} > 0 and time() - kube_cronjob_status_last_successful_time{${local.selector}} > ${var.stale_hours} * 3600"
      "for" = "30m"

      labels = { severity = "critical" }

      annotations = {
        summary     = "Terraform state backup has not succeeded in more than ${var.stale_hours}h"
        description = "The last successful tfstate-backup run is older than one daily slot. Check `kubectl -n ${var.namespace} get cronjob,pods -l app.kubernetes.io/name=${local.name}` and its logs."
      }
    },
    {
      alert = "TfstateBackupNeverSucceeded"
      expr  = "time() - kube_cronjob_created{${local.selector}} > ${var.stale_hours} * 3600 unless on(namespace, cronjob) kube_cronjob_status_last_successful_time{${local.selector}} > 0"
      "for" = "30m"

      labels = { severity = "critical" }

      annotations = {
        summary     = "Terraform state backup has never completed a successful run"
        description = "The CronJob exists but has no successful run after the first daily slot. Check its Events and first Job logs."
      }
    },
    {
      alert = "TfstateBackupScheduleMissing"
      expr  = "absent(kube_cronjob_created{${local.selector}})"
      "for" = "30m"

      labels = { severity = "critical" }

      annotations = {
        summary     = "Terraform state backup CronJob is missing from kube-state-metrics"
        description = "The tfstate-backup CronJob was deleted, suspended away, or kube-state-metrics cannot see it. State is no longer being copied."
      }
    },
    {
      alert = "TfstateBackupJobFailed"
      expr  = "kube_job_status_failed{namespace=\"${var.namespace}\", job_name=~\"${local.name}-.*\"} > 0"
      "for" = "5m"

      labels = { severity = "critical" }

      annotations = {
        summary     = "A Terraform state backup Job failed"
        description = "Job {{ $labels.job_name }} failed; at least one tfstate-default-* Secret was not backed up or failed its round-trip verification. Inspect its pod logs."
      }
    },
  ]
}

resource "kubectl_manifest" "alerts" {
  yaml_body = yamlencode({
    apiVersion = "monitoring.coreos.com/v1"
    kind       = "PrometheusRule"

    metadata = {
      name      = local.name
      namespace = var.namespace

      # Prometheus only loads rules carrying the selector the chart sets.
      labels = { release = "prometheus" }
    }

    spec = {
      groups = [{
        name  = local.name
        rules = local.rules
      }]
    }
  })
}
