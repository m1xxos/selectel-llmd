data "kubernetes_secret_v1" "argocd_admin" {
  metadata {
    name      = "argocd-initial-admin-secret"
    namespace = helm_release.argocd.namespace
  }

  depends_on = [helm_release.argocd]
}

resource "argocd_application" "root" {
  cascade = true
  wait    = true

  metadata {
    name      = "root"
    namespace = helm_release.argocd.namespace
  }

  spec {
    project = "default"

    source {
      repo_url        = "https://github.com/m1xxos/selectel-llmd.git"
      target_revision = "main"
      path            = "argocd/root"

      directory {
        recurse = true
      }
    }

    destination {
      server    = "https://kubernetes.default.svc"
      namespace = helm_release.argocd.namespace
    }

    sync_policy {
      automated {
        prune     = true
        self_heal = true
      }
    }
  }

  depends_on = [helm_release.argocd, kubernetes_secret_v1.gateway_tls]
}
