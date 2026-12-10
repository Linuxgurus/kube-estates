locals {
  helm_values = {
    serviceMonitor = {
      enabled = true
      # The exporter reports a pod, never a node: smartctl_device carries no host
      # identity, so `instance` is whatever PodIP the DaemonSet pod happened to
      # get. Stamp the node name over it so dashboards name a host instead of an
      # IP, and so the label stops churning on every exporter restart. Alerts
      # still join kube_pod_info for the same reason (see alerts.tf).
      relabelings = [{
        sourceLabels = ["__meta_kubernetes_pod_node_name"]
        targetLabel  = "instance"
        action       = "replace"
      }]
    }
  }
}
