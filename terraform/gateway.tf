resource "kubernetes_namespace_v1" "llmd" {
  metadata {
    name = "llmd"
  }

  depends_on = [selectel_mks_nodegroup_v1.gpu]
}
