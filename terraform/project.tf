locals {
  name     = "selectel-llmd"
  region   = "ru-7"
  zone     = "ru-7a"
  auth_url = "https://cloud.api.selcloud.ru/identity/v3"
}

resource "selectel_vpc_project_v2" "llmd" {
  name = local.name
}
