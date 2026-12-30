resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "10.20.14"
  namespace        = "argocd"
  create_namespace = true
  atomic           = true
  wait             = true
  timeout          = 600

  values = [yamlencode({
    global = {
      networkPolicy = { create = true }
    }
    server = {
      service = {
        type          = "NodePort"
        nodePortHttps = local.argocd_node_port
      }
    }
  })]

  depends_on = [selectel_mks_nodegroup_v1.gpu]
}
