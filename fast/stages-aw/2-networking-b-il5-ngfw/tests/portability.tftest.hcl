# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

test {
  parallel = true
}

mock_provider "google" {}

mock_provider "google" {
  alias = "billing"
}

mock_provider "google-beta" {}

mock_provider "google-beta" {
  alias = "billing"
}

mock_provider "external" {}

mock_provider "local" {}

mock_provider "random" {}

mock_provider "time" {}

mock_provider "tls" {}

mock_provider "null" {}

override_data {
  target = data.external.openssl
  values = {
    result = {
      hash = "$5$testsalt$testhashvalue"
    }
  }
}

variables {
  alert_email = "admin@example.com"
  automation = {
    outputs_bucket = "test-bucket"
  }
  billing_account = {
    id = "000000-AAAAAA-000000"
  }
  cidrs = {
    healthchecks = ["35.191.0.0/16", "130.211.0.0/22"]
    iap          = ["35.235.240.0/20"]
    internal     = ["10.0.0.0/8"]
  }
  envs_folders = {
    Prod    = { admin = "group:prod-admins@example.com" }
    Int     = { admin = "group:int-admins@example.com" }
    Test    = { admin = "group:test-admins@example.com" }
    Staging = { admin = "group:staging-admins@example.com" }
  }
  folder_ids = {
    networking = "folders/123456789012"
  }
  organization = {
    domain      = "example.com"
    id          = 123456789012
    customer_id = "C00000000"
  }
  prefix = "test"
  proxy_subnets = {
    prod    = "10.1.1.0/24"
    Int     = "10.1.2.0/24"
    test    = "10.1.3.0/24"
    staging = "10.1.4.0/24"
  }
  regions = {
    primary = "us-east4"
  }
  service_accounts = {
    data-platform-dev    = "dp-dev@test-automation.iam.gserviceaccount.com"
    data-platform-prod   = "dp-prod@test-automation.iam.gserviceaccount.com"
    gke-dev              = "gke-dev@test-automation.iam.gserviceaccount.com"
    gke-prod             = "gke-prod@test-automation.iam.gserviceaccount.com"
    networking           = "net@test-automation.iam.gserviceaccount.com"
    networking-r         = "net-r@test-automation.iam.gserviceaccount.com"
    project-factory-dev  = "pf-dev@test-automation.iam.gserviceaccount.com"
    project-factory-prod = "pf-prod@test-automation.iam.gserviceaccount.com"
  }
  subnets = {
    landing = [
      { name = "landing-default", ip_cidr_range = "10.64.0.0/24", region = "us-east4" },
    ]
    dmz = [
      { name = "dmz-default", ip_cidr_range = "10.64.128.0/24", region = "us-east4" },
    ]
    mgmt = [
      { name = "mgmt-default", ip_cidr_range = "10.64.129.0/24", region = "us-east4" },
    ]
    prod = [
      { name = "prod-tenant-1-subnet", ip_cidr_range = "10.201.0.0/16", region = "us-east4", tenant = "ten-1" },
    ]
    int = [
      { name = "int-tenant-1-subnet", ip_cidr_range = "10.150.0.0/16", region = "us-east4", tenant = "ten-1" },
    ]
    test = [
      { name = "test-tenant-1-subnet", ip_cidr_range = "10.100.0.0/16", region = "us-east4", tenant = "ten-1" },
    ]
    staging = [
      { name = "staging-tenant-1-subnet", ip_cidr_range = "10.120.0.0/16", region = "us-east4", tenant = "ten-1" },
    ]
  }
  tenant_accounts = {
    prod-ten-1 = {
      tenant          = "ten-1"
      env             = "prod"
      main_project    = "test-prod-ten-1"
      admin_principal = "group:ten-1-admins@example.com"
    }
    int-ten-1 = {
      tenant          = "ten-1"
      env             = "int"
      main_project    = "test-int-ten-1"
      admin_principal = "group:ten-1-admins@example.com"
    }
  }
}

run "greenfield_unknown_zones_and_envs_portability_and_outputs" {
  command   = plan
  state_key = "greenfield_unknown_zones_and_envs_portability_and_outputs"

  override_resource {
    target          = module.vdss-host-project.google_project.project[0]
    override_during = plan
    values = {
      number = "100000000001"
    }
  }

  override_resource {
    target          = module.env-spoke-projects["Prod"].google_project.project[0]
    override_during = plan
    values = {
      number = "100000000002"
    }
  }

  override_resource {
    target          = module.env-spoke-projects["Int"].google_project.project[0]
    override_during = plan
    values = {
      number = "100000000003"
    }
  }

  override_resource {
    target          = module.env-spoke-projects["Test"].google_project.project[0]
    override_during = plan
    values = {
      number = "100000000004"
    }
  }

  override_resource {
    target          = module.env-spoke-projects["Staging"].google_project.project[0]
    override_during = plan
    values = {
      number = "100000000005"
    }
  }

  override_resource {
    target          = module.env-spoke-vpc["Prod"].google_compute_subnetwork.subnetwork["us-east4/prod-tenant-1-subnet"]
    override_during = plan
    values = {
      self_link = "https://www.googleapis.com/compute/v1/projects/test-prod-net-host/regions/us-east4/subnetworks/prod-tenant-1-subnet"
    }
  }

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
    null                = null
  }

  assert {
    condition = (
      data.google_compute_image.vmseries.filter == "name=vmseries-flex-byol-1120 AND family=vmseries-112" &&
      data.google_compute_image.vmseries.project == "paloaltonetworksgcp-public" &&
      data.google_compute_image.vmseries.most_recent == true
    )
    error_message = "Default vmseries image filter must preserve name=vmseries-flex-byol-1120 AND family=vmseries-112."
  }

  assert {
    condition = (
      toset(local._spoke_dns_admins["Prod"]) == toset([
        "serviceAccount:gke-prod@test-automation.iam.gserviceaccount.com",
        "serviceAccount:pf-prod@test-automation.iam.gserviceaccount.com",
      ]) &&
      toset(local._spoke_dns_admins["Int"]) == toset([
        "serviceAccount:gke-dev@test-automation.iam.gserviceaccount.com",
        "serviceAccount:pf-dev@test-automation.iam.gserviceaccount.com",
      ]) &&
      toset(local._spoke_dns_admins["Test"]) == toset([
        "serviceAccount:gke-dev@test-automation.iam.gserviceaccount.com",
        "serviceAccount:pf-dev@test-automation.iam.gserviceaccount.com",
      ]) &&
      toset(local._spoke_dns_admins["Staging"]) == toset([
        "serviceAccount:gke-dev@test-automation.iam.gserviceaccount.com",
        "serviceAccount:pf-dev@test-automation.iam.gserviceaccount.com",
      ])
    )
    error_message = "Prod must receive -prod SAs and Int/Test/Staging must receive -dev SAs for roles/dns.admin."
  }

  assert {
    condition = (
      module.env-spoke-vpc["Prod"].subnets_proxy_only["us-east4/proxy-us-east4"].ip_cidr_range == "10.1.1.0/24" &&
      module.env-spoke-vpc["Int"].subnets_proxy_only["us-east4/proxy-us-east4"].ip_cidr_range == "10.1.2.0/24" &&
      module.env-spoke-vpc["Test"].subnets_proxy_only["us-east4/proxy-us-east4"].ip_cidr_range == "10.1.3.0/24" &&
      module.env-spoke-vpc["Staging"].subnets_proxy_only["us-east4/proxy-us-east4"].ip_cidr_range == "10.1.4.0/24"
    )
    error_message = "proxy_subnets must resolve both lowercased and exact-case keys."
  }

  assert {
    condition = (
      toset(local._spoke_svc_projects["Prod"]) == toset(["test-prod-ten-1"]) &&
      toset(local._spoke_svc_projects["Int"]) == toset(["test-int-ten-1"]) &&
      toset(keys(google_compute_subnetwork_iam_member.allow_admin_principals)) == toset([
        "test-prod-ten-1-us-east4",
        "test-int-ten-1-us-east4",
      ])
    )
    error_message = "shared_vpc_service_projects and allow_admin_principals must match tenant_accounts case-insensitively."
  }

  assert {
    condition = (
      local.host_project_numbers["prod-landing"] == "100000000001" &&
      local.host_project_numbers["prod"] == "100000000002" &&
      local.host_project_numbers["int"] == "100000000003" &&
      local.host_project_numbers["test"] == "100000000004" &&
      local.host_project_numbers["staging"] == "100000000005" &&
      local.envs["Prod"].shared_subnet == "https://www.googleapis.com/compute/v1/projects/test-prod-net-host/regions/us-east4/subnetworks/prod-tenant-1-subnet"
    )
    error_message = "host_project_numbers must retain prod-landing alongside spoke project numbers and resolve shared_subnet."
  }
}

run "vmseries_custom_family_and_bastion_zone_prefers_c_when_present" {
  command   = plan
  state_key = "vmseries_custom_family_and_bastion_zone_prefers_c_when_present"

  override_module {
    target = module.vdss-host-project
    outputs = {
      id         = "projects/test-net-vdss-host"
      name       = "test-net-vdss-host"
      number     = "100000000001"
      project_id = "test-net-vdss-host"
      service_agents = {
        compute = {
          iam_email = "serviceAccount:service-100000000001@compute-system.iam.gserviceaccount.com"
        }
        secretmanager = {
          iam_email = "serviceAccount:service-100000000001@gcp-sa-secretmanager.iam.gserviceaccount.com"
        }
      }
      tag_keys   = {}
      tag_values = {}
    }
  }

  override_data {
    target = data.google_compute_zones.available
    values = {
      names = ["us-east4-a", "us-east4-b"]
    }
  }

  override_data {
    target = data.google_compute_zones.bastion
    values = {
      names = ["us-east4-a", "us-east4-b", "us-east4-c"]
    }
  }

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
    null                = null
  }

  variables {
    vmseries_image      = "vmseries-flex-bundle2-112"
    vmseries_image_name = null
  }

  assert {
    condition     = data.google_compute_image.vmseries.filter == "family=vmseries-flex-bundle2-112"
    error_message = "Setting vmseries_image_name = null with a custom vmseries_image family must query family only."
  }

  assert {
    condition = (
      local._bastion_zone == "us-east4-c" &&
      module.bastion-vm.login_command == "gcloud compute ssh --project test-net-vdss-host --zone us-east4-c management-bastion"
    )
    error_message = "Bastion zone must stay <region>-c when <region>-c exists in available zones."
  }
}

run "bastion_zone_falls_back_to_first_available_zone_without_c" {
  command   = plan
  state_key = "bastion_zone_falls_back_to_first_available_zone_without_c"

  override_module {
    target = module.vdss-host-project
    outputs = {
      id         = "projects/test-net-vdss-host"
      name       = "test-net-vdss-host"
      number     = "100000000001"
      project_id = "test-net-vdss-host"
      service_agents = {
        compute = {
          iam_email = "serviceAccount:service-100000000001@compute-system.iam.gserviceaccount.com"
        }
        secretmanager = {
          iam_email = "serviceAccount:service-100000000001@gcp-sa-secretmanager.iam.gserviceaccount.com"
        }
      }
      tag_keys   = {}
      tag_values = {}
    }
  }

  override_data {
    target = data.google_compute_zones.available
    values = {
      names = ["us-west8-a", "us-west8-b"]
    }
  }

  override_data {
    target = data.google_compute_zones.bastion
    values = {
      names = ["us-west8-a", "us-west8-b"]
    }
  }

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
    null                = null
  }

  variables {
    regions = {
      primary = "us-west8"
    }
    subnets = {
      landing = [
        { name = "landing-default", ip_cidr_range = "10.64.0.0/24", region = "us-west8" },
      ]
      dmz = [
        { name = "dmz-default", ip_cidr_range = "10.64.128.0/24", region = "us-west8" },
      ]
      mgmt = [
        { name = "mgmt-default", ip_cidr_range = "10.64.129.0/24", region = "us-west8" },
      ]
      prod = [
        { name = "prod-tenant-1-subnet", ip_cidr_range = "10.201.0.0/16", region = "us-west8", tenant = "ten-1" },
      ]
      int = [
        { name = "int-tenant-1-subnet", ip_cidr_range = "10.150.0.0/16", region = "us-west8", tenant = "ten-1" },
      ]
      test = [
        { name = "test-tenant-1-subnet", ip_cidr_range = "10.100.0.0/16", region = "us-west8", tenant = "ten-1" },
      ]
      staging = [
        { name = "staging-tenant-1-subnet", ip_cidr_range = "10.120.0.0/16", region = "us-west8", tenant = "ten-1" },
      ]
    }
  }

  assert {
    condition = (
      local._bastion_zone == "us-west8-a" &&
      module.bastion-vm.login_command == "gcloud compute ssh --project test-net-vdss-host --zone us-west8-a management-bastion"
    )
    error_message = "Bastion zone must fall back to the first available zone when <region>-c is absent."
  }
}

run "vmseries_explicit_image_upgrade" {
  command   = plan
  state_key = "vmseries_explicit_image_upgrade"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
    null                = null
  }

  variables {
    vmseries_image      = "vmseries-112"
    vmseries_image_name = "vmseries-flex-byol-1126"
  }

  assert {
    condition = (
      data.google_compute_image.vmseries.filter == "name=vmseries-flex-byol-1126 AND family=vmseries-112"
    )
    error_message = "Explicit vmseries_image_name upgrade must combine name and family filters."
  }
}

run "vmseries_name_only_lookup" {
  command   = plan
  state_key = "vmseries_name_only_lookup"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
    null                = null
  }

  variables {
    vmseries_image      = null
    vmseries_image_name = "vmseries-flex-byol-1126"
  }

  assert {
    condition = (
      data.google_compute_image.vmseries.filter == "name=vmseries-flex-byol-1126"
    )
    error_message = "Setting vmseries_image = null with vmseries_image_name set must query name only."
  }
}

run "rejects_both_vmseries_image_and_name_null" {
  command   = plan
  state_key = "rejects_both_vmseries_image_and_name_null"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
    null                = null
  }

  variables {
    vmseries_image      = null
    vmseries_image_name = null
  }

  expect_failures = [
    data.google_compute_image.vmseries,
  ]
}

run "rejects_invalid_vmseries_image" {
  command   = plan
  state_key = "rejects_invalid_vmseries_image"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
    null                = null
  }

  variables {
    vmseries_image = "vmseries-112 OR name=*"
  }

  expect_failures = [
    var.vmseries_image,
  ]
}

run "rejects_invalid_vmseries_image_name" {
  command   = plan
  state_key = "rejects_invalid_vmseries_image_name"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
    null                = null
  }

  variables {
    vmseries_image_name = "vmseries-flex-byol-1120 OR name=*"
  }

  expect_failures = [
    var.vmseries_image_name,
  ]
}

run "rejects_missing_proxy_subnets_entry" {
  command   = plan
  state_key = "rejects_missing_proxy_subnets_entry"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
    null                = null
  }

  variables {
    proxy_subnets = {
      prod = "10.1.1.0/24"
      int  = "10.1.2.0/24"
      test = "10.1.3.0/24"
    }
  }

  expect_failures = [
    var.proxy_subnets,
  ]
}

run "rejects_empty_proxy_subnets_entry" {
  command   = plan
  state_key = "rejects_empty_proxy_subnets_entry"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
    null                = null
  }

  variables {
    proxy_subnets = {
      prod    = "10.1.1.0/24"
      int     = "10.1.2.0/24"
      test    = "10.1.3.0/24"
      staging = "   "
    }
  }

  expect_failures = [
    var.proxy_subnets,
  ]
}
