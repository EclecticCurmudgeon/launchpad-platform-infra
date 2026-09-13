resource "kubernetes_namespace" "argocd" {
  metadata {
    name = "argocd"
  }

  depends_on = [azurerm_kubernetes_cluster.this]
}

resource "helm_release" "argocd" {
  name       = "argocd"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.argocd_chart_version
  namespace  = kubernetes_namespace.argocd.metadata[0].name

  # MVP: defaults are fine for a demo cluster. Production would pin more of
  # this down explicitly (ingress, RBAC, HA replica counts, resource limits).
  values = [
    yamlencode({
      server = {
        service = {
          type = "ClusterIP" # reach the UI with `kubectl port-forward` for the demo
        }
      }
    })
  ]

  depends_on = [kubernetes_namespace.argocd]
}
