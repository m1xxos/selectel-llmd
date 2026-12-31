locals {
  admin_ipv4        = trimspace(file("${path.module}/admin.ipv4"))
  gateway_node_port = yamldecode(file("${path.module}/../argocd/infra/envoy/values.yaml")).nodePort
}

resource "openstack_lb_loadbalancer_v2" "gateway" {
  name          = "gateway"
  vip_subnet_id = openstack_networking_subnet_v2.llmd.id

  depends_on = [openstack_networking_router_interface_v2.llmd]
}

resource "openstack_lb_listener_v2" "https" {
  name            = "gateway-https"
  loadbalancer_id = openstack_lb_loadbalancer_v2.gateway.id
  protocol        = "TCP"
  protocol_port   = 443
  allowed_cidrs   = ["${local.admin_ipv4}/32"]

  lifecycle {
    precondition {
      condition     = try(cidrhost("${local.admin_ipv4}/32", 0) == local.admin_ipv4 && local.admin_ipv4 != "0.0.0.0", false)
      error_message = "Set admin.ipv4 to one IPv4 address without a prefix."
    }
  }
}

resource "openstack_lb_pool_v2" "gateway" {
  name        = "gateway"
  listener_id = openstack_lb_listener_v2.https.id
  protocol    = "TCP"
  lb_method   = "ROUND_ROBIN"
}

resource "openstack_lb_member_v2" "gpu" {
  count         = selectel_mks_nodegroup_v1.gpu.nodes_count
  pool_id       = openstack_lb_pool_v2.gateway.id
  subnet_id     = openstack_networking_subnet_v2.llmd.id
  address       = sort(selectel_mks_nodegroup_v1.gpu.nodes[*].ip)[count.index]
  protocol_port = local.gateway_node_port
}

resource "openstack_lb_monitor_v2" "gateway" {
  pool_id     = openstack_lb_pool_v2.gateway.id
  type        = "TCP"
  delay       = 10
  timeout     = 5
  max_retries = 3
}

resource "openstack_networking_floatingip_v2" "gateway" {
  pool    = data.openstack_networking_network_v2.external.name
  port_id = openstack_lb_loadbalancer_v2.gateway.vip_port_id

  depends_on = [
    helm_release.argocd,
    openstack_lb_member_v2.gpu,
    openstack_lb_monitor_v2.gateway,
  ]
}
