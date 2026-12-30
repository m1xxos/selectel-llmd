resource "openstack_networking_network_v2" "llmd" {
  name = local.name
}

resource "openstack_networking_subnet_v2" "llmd" {
  name            = local.name
  network_id      = openstack_networking_network_v2.llmd.id
  cidr            = "10.10.0.0/24"
  ip_version      = 4
  dns_nameservers = ["188.93.16.19", "188.93.17.19"]
}

data "openstack_networking_network_v2" "external" {
  name     = "external-network"
  external = true
}

resource "openstack_networking_router_v2" "llmd" {
  name                = local.name
  external_network_id = data.openstack_networking_network_v2.external.id
  enable_snat         = true
}

resource "openstack_networking_router_interface_v2" "llmd" {
  router_id = openstack_networking_router_v2.llmd.id
  subnet_id = openstack_networking_subnet_v2.llmd.id
}
