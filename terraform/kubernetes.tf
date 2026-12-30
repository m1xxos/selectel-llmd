data "selectel_compute_flavor_v2" "l4" {
  project_id = selectel_vpc_project_v2.llmd.id
  region     = local.region
  flavor_id  = "13960"

  lifecycle {
    postcondition {
      condition     = self.name == "GL21.8-32768-1GPU" && self.vcpus == 8 && self.ram == 32768 && self.disk == 0
      error_message = "Expected a single NVIDIA L4 with 8 vCPUs, 32 GiB RAM and network storage."
    }
  }
}

data "selectel_mks_kube_versions_v1" "llmd" {
  project_id = selectel_vpc_project_v2.llmd.id
  region     = local.region
}

resource "selectel_mks_cluster_v1" "llmd" {
  name                              = local.name
  project_id                        = selectel_vpc_project_v2.llmd.id
  region                            = local.region
  cluster_type                      = "BASIC"
  kube_version                      = data.selectel_mks_kube_versions_v1.llmd.default_version
  enable_patch_version_auto_upgrade = false
  cni_type                          = "CILIUM"
  private_kube_api                  = false
  network_id                        = openstack_networking_network_v2.llmd.id
  subnet_id                         = openstack_networking_subnet_v2.llmd.id

  depends_on = [
    openstack_networking_router_interface_v2.llmd,
    data.selectel_compute_flavor_v2.l4,
  ]
}

resource "selectel_compute_keypair_v2" "gpu" {
  project_id = selectel_vpc_project_v2.llmd.id
  region     = local.region
  name       = local.name
  public_key = trimspace(file(pathexpand("~/.ssh/id_rsa.pub")))
}

resource "selectel_mks_nodegroup_v1" "gpu" {
  project_id                   = selectel_vpc_project_v2.llmd.id
  region                       = local.region
  cluster_id                   = selectel_mks_cluster_v1.llmd.id
  availability_zone            = local.zone
  flavor_id                    = data.selectel_compute_flavor_v2.l4.flavor_id
  nodes_count                  = 2
  enable_autoscale             = false
  install_nvidia_device_plugin = true
  volume_type                  = "fast.${local.zone}"
  volume_gb                    = 64
  keypair_name                 = selectel_compute_keypair_v2.gpu.name

  user_data = base64encode(<<-EOF
    #cloud-config
    ssh_pwauth: false
    write_files:
      - path: /etc/ssh/sshd_config.d/00-llmd.conf
        permissions: '0644'
        content: |
          AuthenticationMethods publickey
          PubkeyAuthentication yes
          PasswordAuthentication no
          KbdInteractiveAuthentication no
    runcmd:
      - [sh, -ec, "sshd -t && systemctl reload ssh"]
  EOF
  )
}

data "selectel_mks_kubeconfig_v1" "llmd" {
  project_id = selectel_vpc_project_v2.llmd.id
  region     = local.region
  cluster_id = selectel_mks_cluster_v1.llmd.id
}

locals {
  kubeconfig = sensitive(yamldecode(data.selectel_mks_kubeconfig_v1.llmd.raw_config))
}
