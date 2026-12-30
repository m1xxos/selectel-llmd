mock_provider "selectel" {
  mock_resource "selectel_mks_nodegroup_v1" {
    defaults = {
      nodes = [
        { hostname = "worker-a", id = "a", ip = "10.10.0.11" },
        { hostname = "worker-b", id = "b", ip = "10.10.0.12" },
      ]
    }
  }

  mock_data "selectel_compute_flavor_v2" {
    defaults = {
      name  = "GL21.8-32768-1GPU"
      vcpus = 8
      ram   = 32768
      disk  = 0
    }
  }

  mock_data "selectel_mks_kubeconfig_v1" {
    defaults = {
      raw_config = <<-YAML
        clusters:
          - cluster:
              server: https://example.invalid
              certificate-authority-data: Y2E=
        users:
          - user:
              client-certificate-data: Y2VydA==
              client-key-data: a2V5
      YAML
    }
  }
}

mock_provider "openstack" {}
mock_provider "helm" {}

run "gpu_lab" {
  command = apply

  assert {
    condition = (
      selectel_mks_cluster_v1.llmd.cluster_type == "BASIC" &&
      selectel_mks_cluster_v1.llmd.cni_type == "CILIUM" &&
      selectel_mks_nodegroup_v1.gpu.nodes_count == 2 &&
      selectel_mks_nodegroup_v1.gpu.flavor_id == "13960" &&
      selectel_mks_nodegroup_v1.gpu.install_nvidia_device_plugin &&
      !selectel_mks_nodegroup_v1.gpu.enable_autoscale
    )
    error_message = "Expected a basic Cilium cluster with exactly two single-L4 nodes."
  }

  assert {
    condition = (
      helm_release.argocd.namespace == "argocd" &&
      yamldecode(one(helm_release.argocd.values)).global.networkPolicy.create &&
      yamldecode(one(helm_release.argocd.values)).server.service.type == "NodePort" &&
      openstack_lb_listener_v2.https.protocol_port == 443 &&
      one(openstack_lb_listener_v2.https.allowed_cidrs) == "${local.admin_ipv4}/32" &&
      length(openstack_lb_member_v2.gpu) == 2 &&
      alltrue([for member in openstack_lb_member_v2.gpu : member.protocol_port == yamldecode(one(helm_release.argocd.values)).server.service.nodePortHttps])
    )
    error_message = "Expected a single-client HTTPS listener forwarding to both Argo CD NodePorts."
  }

  assert {
    condition = (
      selectel_mks_nodegroup_v1.gpu.keypair_name == selectel_compute_keypair_v2.gpu.name &&
      !yamldecode(base64decode(selectel_mks_nodegroup_v1.gpu.user_data)).ssh_pwauth &&
      strcontains(base64decode(selectel_mks_nodegroup_v1.gpu.user_data), "AuthenticationMethods publickey")
    )
    error_message = "Workers must require SSH public key authentication."
  }
}

run "reject_wrong_flavor" {
  command = plan

  override_data {
    target = data.selectel_compute_flavor_v2.l4
    values = { name = "wrong-flavor" }
  }

  expect_failures = [data.selectel_compute_flavor_v2.l4]
}
