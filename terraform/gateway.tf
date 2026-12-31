resource "kubernetes_namespace_v1" "llmd" {
  metadata {
    name = "llmd"
  }

  depends_on = [selectel_mks_nodegroup_v1.gpu]
}

resource "tls_private_key" "gateway" {
  algorithm   = "ECDSA"
  ecdsa_curve = "P256"
}

resource "tls_self_signed_cert" "gateway" {
  private_key_pem       = tls_private_key.gateway.private_key_pem
  ip_addresses          = [openstack_networking_floatingip_v2.gateway.address]
  validity_period_hours = 8760
  early_renewal_hours   = 168
  allowed_uses          = ["digital_signature", "server_auth"]

  subject {
    common_name = "llmd"
  }
}

resource "kubernetes_secret_v1" "gateway_tls" {
  metadata {
    name      = "gateway-tls"
    namespace = kubernetes_namespace_v1.llmd.metadata[0].name
  }

  type = "kubernetes.io/tls"
  data = {
    "tls.crt" = tls_self_signed_cert.gateway.cert_pem
    "tls.key" = tls_private_key.gateway.private_key_pem
  }
}
