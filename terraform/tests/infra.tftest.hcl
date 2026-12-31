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

mock_provider "openstack" {
  mock_resource "openstack_networking_floatingip_v2" {
    defaults = { address = "192.0.2.1" }
  }
}
mock_provider "helm" {}
mock_provider "argocd" {}
mock_provider "tls" {}
mock_provider "kubernetes" {
  mock_data "kubernetes_secret_v1" {
    defaults = { data = { password = "mock" } }
  }
}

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
      try(yamldecode(one(helm_release.argocd.values)).server.service.type, "ClusterIP") == "ClusterIP" &&
      !try(yamldecode(one(helm_release.argocd.values)).server.ingress.enabled, false)
    )
    error_message = "Argo CD must stay internal."
  }

  assert {
    condition = (
      argocd_application.root.metadata[0].name == "root" &&
      argocd_application.root.metadata[0].namespace == "argocd" &&
      argocd_application.root.spec[0].source[0].target_revision == "main" &&
      argocd_application.root.spec[0].source[0].path == "argocd/root" &&
      argocd_application.root.spec[0].source[0].directory[0].recurse &&
      one(argocd_application.root.spec[0].sync_policy[0].automated).prune &&
      one(argocd_application.root.spec[0].sync_policy[0].automated).self_heal &&
      argocd_application.root.cascade
    )
    error_message = "The root application must reconcile the argocd/root directory and cascade deletion."
  }

  assert {
    condition = (
      yamldecode(file("${path.module}/../argocd/root/applicationsets/infra.yaml")).spec.template.spec.source.path == "argocd/infra/{{ .name }}" &&
      alltrue([for name in ["envoy", "monitoring"] : fileexists("${path.module}/../argocd/infra/${name}/Chart.yaml")])
    )
    error_message = "The infra ApplicationSet must resolve both Helm charts under argocd/infra."
  }

  assert {
    condition = (
      kubernetes_secret_v1.gateway_tls.metadata[0].namespace == "llmd" &&
      kubernetes_secret_v1.gateway_tls.metadata[0].name == "gateway-tls" &&
      one(tls_self_signed_cert.gateway.ip_addresses) == openstack_networking_floatingip_v2.gateway.address &&
      openstack_lb_listener_v2.https.protocol_port == 443 &&
      one(openstack_lb_listener_v2.https.allowed_cidrs) == "${local.admin_ipv4}/32" &&
      length(openstack_lb_member_v2.gpu) == 2 &&
      alltrue([for member in openstack_lb_member_v2.gpu : member.protocol_port == local.gateway_node_port])
    )
    error_message = "Expected an HTTPS listener forwarding to both Envoy NodePorts."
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
