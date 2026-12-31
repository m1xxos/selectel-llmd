output "project_id" {
  value = selectel_vpc_project_v2.llmd.id
}

output "cluster_id" {
  value = selectel_mks_cluster_v1.llmd.id
}

output "kubeconfig" {
  value     = data.selectel_mks_kubeconfig_v1.llmd.raw_config
  sensitive = true
}

output "gateway_url" {
  value = "https://${openstack_networking_floatingip_v2.gateway.address}"
}
