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

mock_provider "tls" {}

mock_provider "random" {}

mock_provider "time" {}

mock_provider "local" {}

mock_provider "null" {}

variables {
  alert_email = "admin@example.com"
  automation = {
    outputs_bucket = "test-outputs-bucket"
  }
  billing_account = {
    id = "000000-AAAAAA-000000"
  }
  cidrs = {
    healthchecks = ["35.191.0.0/16"]
    iap          = ["35.235.240.0/20"]
  }
  envs_folders = {
    Prod = { admin = "group:prod-admins@example.com" }
    Int  = { admin = "group:int-admins@example.com" }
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
    Prod = "10.1.1.0/24"
    Int  = "10.1.2.0/24"
  }
  regions = {
    primary = "us-east4"
  }
  subnets = {
    landing = [
      {
        name          = "landing-default"
        ip_cidr_range = "10.64.0.0/24"
        region        = "us-east4"
      },
    ]
    dmz = [
      {
        name          = "dmz-default"
        ip_cidr_range = "10.64.128.0/24"
        region        = "us-east4"
      },
    ]
    mgmt = [
      {
        name          = "mgmt-default"
        ip_cidr_range = "10.64.129.0/24"
        region        = "us-east4"
      },
    ]
    prod = [
      {
        name          = "prod-tenant-1-subnet"
        ip_cidr_range = "10.201.0.0/16"
        region        = "us-east4"
        tenant        = "ten-1"
      },
    ]
    int = [
      {
        name          = "int-tenant-1-subnet"
        ip_cidr_range = "10.150.0.0/16"
        region        = "us-east4"
        tenant        = "ten-1"
      },
    ]
  }
  tenant_accounts = {
    prod-ten-1 = {
      tenant          = "ten-1"
      env             = "Prod"
      main_project    = "test-prod-ten-1"
      admin_principal = "group:ten-1-admins@example.com"
    }
    int-ten-1 = {
      tenant          = "ten-1"
      env             = "Int"
      main_project    = "test-int-ten-1"
      admin_principal = "group:ten-1-admins@example.com"
    }
  }
}

run "default_disabled_creates_no_psa_vpc_sc" {
  command   = plan
  state_key = "default_disabled_creates_no_psa_vpc_sc"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    tls                 = tls
    random              = random
    time                = time
    local               = local
    null                = null
  }

  assert {
    condition     = length(google_service_networking_vpc_service_controls.psa) == 0
    error_message = "Default enable_psa_vpc_sc = false must create zero PSA VPC-SC resources."
  }
}

run "enabled_with_default_psa_peering_covers_all_envs" {
  command   = plan
  state_key = "enabled_with_default_psa_peering_covers_all_envs"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    tls                 = tls
    random              = random
    time                = time
    local               = local
    null                = null
  }

  variables {
    enable_psa_vpc_sc = true
  }

  assert {
    condition     = toset(keys(google_service_networking_vpc_service_controls.psa)) == toset(["Prod", "Int"])
    error_message = "Enabling PSA VPC-SC must cover every environment spoke VPC."
  }

  assert {
    condition     = google_service_networking_vpc_service_controls.psa["Prod"].project == "test-prod-net-host"
    error_message = "Prod PSA VPC-SC project must match the Prod spoke host project ID."
  }

  assert {
    condition     = google_service_networking_vpc_service_controls.psa["Prod"].network == "prod-spoke-0"
    error_message = "Prod PSA VPC-SC network must use the spoke VPC short name."
  }

  assert {
    condition     = google_service_networking_vpc_service_controls.psa["Int"].project == "test-int-net-host"
    error_message = "Int PSA VPC-SC project must match the Int spoke host project ID."
  }

  assert {
    condition     = google_service_networking_vpc_service_controls.psa["Int"].network == "int-spoke-0"
    error_message = "Int PSA VPC-SC network must use the spoke VPC short name."
  }

  assert {
    condition = alltrue([
      for v in values(google_service_networking_vpc_service_controls.psa) :
      v.service == "servicenetworking.googleapis.com" && v.enabled == true
    ])
    error_message = "Every PSA VPC-SC resource must target servicenetworking.googleapis.com with enabled = true."
  }
}

run "enabled_with_explicit_psa_ranges_covers_all_envs" {
  command   = plan
  state_key = "enabled_with_explicit_psa_ranges_covers_all_envs"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    tls                 = tls
    random              = random
    time                = time
    local               = local
    null                = null
  }

  variables {
    enable_psa_vpc_sc = true
    psa_ranges = {
      dev  = [{ ranges = { default = "10.250.4.0/22" } }]
      prod = [{ ranges = { default = "10.250.0.0/22" } }]
    }
  }

  assert {
    condition     = length(google_service_networking_connection.default) == 0
    error_message = "Explicit psa_ranges for dev and prod must skip default psc.tf peerings."
  }

  assert {
    condition     = toset(keys(google_service_networking_vpc_service_controls.psa)) == toset(["Prod", "Int"])
    error_message = "PSA VPC-SC must still cover every spoke VPC when modules/net-vpc manages PSA peerings."
  }

  assert {
    condition = alltrue([
      for v in values(google_service_networking_vpc_service_controls.psa) :
      v.service == "servicenetworking.googleapis.com" && v.enabled == true
    ])
    error_message = "Every explicit-PSA VPC-SC resource must target servicenetworking.googleapis.com with enabled = true."
  }
}

run "enabled_skips_env_with_only_non_servicenetworking_producer" {
  command   = plan
  state_key = "enabled_skips_env_with_only_non_servicenetworking_producer"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    tls                 = tls
    random              = random
    time                = time
    local               = local
    null                = null
  }

  variables {
    enable_psa_vpc_sc = true
    psa_ranges = {
      int = [{
        ranges           = { int-psa = "10.250.4.0/22" }
        service_producer = "cloudsql.googleapis.com"
      }]
    }
  }

  assert {
    condition     = toset(keys(google_service_networking_connection.default)) == toset(["Prod"])
    error_message = "Only Prod should use default-peering when int sets custom psa_ranges."
  }

  assert {
    condition     = toset(keys(google_service_networking_vpc_service_controls.psa)) == toset(["Prod"])
    error_message = "PSA VPC-SC must skip Int when its psa_ranges only target a non-servicenetworking producer."
  }
}

run "enabled_supports_exact_case_and_explicit_empty_opt_out" {
  command   = plan
  state_key = "enabled_supports_exact_case_and_explicit_empty_opt_out"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    tls                 = tls
    random              = random
    time                = time
    local               = local
    null                = null
  }

  variables {
    enable_psa_vpc_sc = true
    psa_ranges = {
      dev = [{
        ranges           = { dev-psa = "10.250.12.0/22" }
        service_producer = "cloudsql.googleapis.com"
      }]
      Int = []
    }
  }

  assert {
    condition     = toset(keys(google_service_networking_connection.default)) == toset(["Int"])
    error_message = "Explicit exact-case Int = [] must opt out of dev fallback and use default-peering."
  }

  assert {
    condition     = toset(keys(google_service_networking_vpc_service_controls.psa)) == toset(["Int"])
    error_message = "PSA VPC-SC must cover Int (default servicenetworking peering) and skip Prod (dev fallback with custom producer)."
  }
}
