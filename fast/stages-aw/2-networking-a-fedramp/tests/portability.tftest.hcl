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

variables {
  alert_email = "admin@example.com"
  assured_workloads = {
    regime = "FEDRAMP_HIGH"
    folder = "folders/123456789012"
  }
  automation = {
    outputs_bucket = "test-bucket"
  }
  billing_account = {
    id = "000000-AAAAAA-000000"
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
    primary = "us-west1"
  }
  service_accounts = {
    data-platform-dev    = "dp-dev@test-automation.iam.gserviceaccount.com"
    data-platform-prod   = "dp-prod@test-automation.iam.gserviceaccount.com"
    gke-dev              = "gke-dev@test-automation.iam.gserviceaccount.com"
    gke-prod             = "gke-prod@test-automation.iam.gserviceaccount.com"
    project-factory-dev  = "pf-dev@test-automation.iam.gserviceaccount.com"
    project-factory-prod = "pf-prod@test-automation.iam.gserviceaccount.com"
  }
  subnets = {
    hub = [
      { name = "hub-default", ip_cidr_range = "10.64.0.0/24", region = "us-west1" },
    ]
    prod = [
      { name = "prod-tenant-1-subnet", ip_cidr_range = "10.202.0.0/16", region = "us-west1", tenant = "ten-1" },
    ]
    int = [
      { name = "int-tenant-1-subnet", ip_cidr_range = "10.30.0.0/16", region = "us-west1", tenant = "ten-1" },
    ]
    test = [
      { name = "test-tenant-1-subnet", ip_cidr_range = "10.40.0.0/16", region = "us-west1", tenant = "ten-1" },
    ]
    staging = [
      { name = "staging-tenant-1-subnet", ip_cidr_range = "10.50.0.0/16", region = "us-west1", tenant = "ten-1" },
    ]
  }
  tenant_accounts = {
    Prod-ten-1 = {
      tenant          = "ten-1"
      env             = "prod"
      main_project    = "test-prod-ten-1"
      admin_principal = "group:ten-1-admins@example.com"
    }
    Int-ten-1 = {
      tenant          = "ten-1"
      env             = "int"
      main_project    = "test-int-ten-1"
      admin_principal = "group:ten-1-admins@example.com"
    }
  }
}

run "psc_service_directory_defaults_to_primary_region_and_envs_portability" {
  command   = plan
  state_key = "psc_service_directory_defaults_to_primary_region_and_envs_portability"

  override_resource {
    target          = module.env-spoke-vpc["Prod"].google_compute_subnetwork.subnetwork["us-west1/prod-tenant-1-subnet"]
    override_during = plan
    values = {
      self_link = "https://www.googleapis.com/compute/v1/projects/test-prod-net-host/regions/us-west1/subnetworks/prod-tenant-1-subnet"
    }
  }

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
  }

  variables {
    centralized_egress = {
      enabled = true
    }
  }

  assert {
    condition = (
      local._psc_service_directory_registration.region == "us-west1" &&
      local._psc_service_directory_registration.namespace == null &&
      length(module.hub-psc-addresses) == 1 &&
      contains(keys(module.env-psc-addresses), "Prod") &&
      length(module.egress-psc-addresses) == 1
    )
    error_message = "PSC Google APIs Service Directory registration must default to regions.primary across hub, spoke, and egress endpoints."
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
      module.env-spoke-vpc["Prod"].subnets_proxy_only["us-west1/proxy-us-west1"].ip_cidr_range == "10.1.1.0/24" &&
      module.env-spoke-vpc["Int"].subnets_proxy_only["us-west1/proxy-us-west1"].ip_cidr_range == "10.1.2.0/24" &&
      module.env-spoke-vpc["Test"].subnets_proxy_only["us-west1/proxy-us-west1"].ip_cidr_range == "10.1.3.0/24" &&
      module.env-spoke-vpc["Staging"].subnets_proxy_only["us-west1/proxy-us-west1"].ip_cidr_range == "10.1.4.0/24"
    )
    error_message = "proxy_subnets must resolve both lowercased and exact-case keys."
  }

  assert {
    condition = (
      toset(local._spoke_svc_projects["Prod"]) == toset(["test-prod-ten-1"]) &&
      toset(local._spoke_svc_projects["Int"]) == toset(["test-int-ten-1"]) &&
      toset(keys(google_compute_subnetwork_iam_member.allow_admin_principals)) == toset([
        "test-prod-ten-1-us-west1",
        "test-int-ten-1-us-west1",
      ])
    )
    error_message = "shared_vpc_service_projects and allow_admin_principals must match tenant_accounts case-insensitively."
  }

  assert {
    condition     = local.envs["Prod"].shared_subnet == "https://www.googleapis.com/compute/v1/projects/test-prod-net-host/regions/us-west1/subnetworks/prod-tenant-1-subnet"
    error_message = "local.envs.Prod.shared_subnet must resolve the primary-region tenant subnet self_link."
  }
}

run "psc_service_directory_explicit_override_and_lowercase_proxy_precedence" {
  command   = plan
  state_key = "psc_service_directory_explicit_override_and_lowercase_proxy_precedence"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
  }

  variables {
    centralized_egress = {
      enabled = true
    }
    proxy_subnets = {
      prod    = "10.10.1.0/24"
      Prod    = "10.99.1.0/24"
      int     = "10.10.2.0/24"
      test    = "10.10.3.0/24"
      staging = "10.10.4.0/24"
    }
    psc_google_apis = {
      enabled = true
      service_directory_registration = {
        namespace = "custom-sd-ns"
        region    = "us-east4"
      }
    }
  }

  assert {
    condition = (
      local._psc_service_directory_registration.namespace == "custom-sd-ns" &&
      local._psc_service_directory_registration.region == "us-east4"
    )
    error_message = "Explicit psc_google_apis.service_directory_registration.region must override regions.primary."
  }

  assert {
    condition     = module.env-spoke-vpc["Prod"].subnets_proxy_only["us-west1/proxy-us-west1"].ip_cidr_range == "10.10.1.0/24"
    error_message = "Lowercased proxy_subnets key must take precedence over exact-case fallback when both exist."
  }
}

run "rejects_missing_proxy_subnets_entry" {
  command   = plan
  state_key = "rejects_missing_proxy_subnets_entry"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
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
