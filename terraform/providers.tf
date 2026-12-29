terraform {
  required_version = ">= 1.10.0, < 2.0.0"

  required_providers {
    selectel = {
      source  = "selectel/selectel"
      version = "9.11.0"
    }
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "3.6.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "3.3.0"
    }
  }

  backend "s3" {
    endpoints                   = { s3 = "https://storage.yandexcloud.net" }
    region                      = "ru-central1"
    key                         = "selectel-llmd.tfstate"
    skip_region_validation      = true
    skip_credentials_validation = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_s3_checksum            = true
  }
}

provider "selectel" {
  auth_url    = local.auth_url
  auth_region = local.region
}

provider "openstack" {
  auth_url  = local.auth_url
  region    = local.region
  tenant_id = selectel_vpc_project_v2.llmd.id
}

provider "helm" {
  kubernetes = {
    host                   = local.kubeconfig.clusters[0].cluster.server
    cluster_ca_certificate = base64decode(local.kubeconfig.clusters[0].cluster.certificate-authority-data)
    client_certificate     = base64decode(local.kubeconfig.users[0].user.client-certificate-data)
    client_key             = base64decode(local.kubeconfig.users[0].user.client-key-data)
  }
}
