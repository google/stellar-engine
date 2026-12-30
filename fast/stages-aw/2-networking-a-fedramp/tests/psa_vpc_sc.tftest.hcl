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
    hub = [
      { name = "hub-default", ip_cidr_range = "10.64.0.0/24", region = "us-east4" },
    ]
    prod = [
      { name = "prod-tenant-1-subnet", ip_cidr_range = "10.202.0.0/16", region = "us-east4", tenant = "ten-1" },
    ]
    int = [
      { name = "int-tenant-1-subnet", ip_cidr_range = "10.30.0.0/16", region = "us-east4", tenant = "ten-1" },
    ]
  }
  tenant_accounts = {
    Prod-ten-1 = {
      tenant          = "ten-1"
      env             = "Prod"
      main_project    = "test-prod-ten-1"
      admin_principal = "group:ten-1-admins@example.com"
    }
    Int-ten-1 = {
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
  }

  variables {
    psa_ranges = {
      prod = [{ ranges = { default = "10.250.0.0/22" } }]
    }
  }

  assert {
    condition     = length(google_service_networking_vpc_service_controls.psa) == 0
    error_message = "Default enable_psa_vpc_sc = false must create zero PSA VPC-SC resources."
  }
}

run "enabled_without_psa_ranges_creates_no_psa_vpc_sc" {
  command   = plan
  state_key = "enabled_without_psa_ranges_creates_no_psa_vpc_sc"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
  }

  variables {
    enable_psa_vpc_sc = true
  }

  assert {
    condition     = length(google_service_networking_vpc_service_controls.psa) == 0
    error_message = "Enabling PSA VPC-SC without psa_ranges must create zero resources."
  }
}

run "enabled_attaches_only_to_envs_with_servicenetworking_psa" {
  command   = plan
  state_key = "enabled_attaches_only_to_envs_with_servicenetworking_psa"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
  }

  variables {
    enable_psa_vpc_sc = true
    psa_ranges = {
      prod = [{ ranges = { default = "10.250.0.0/22" } }]
      int = [{
        ranges           = { custom = "10.250.4.0/22" }
        service_producer = "custom-producer.googleapis.com"
      }]
    }
  }

  assert {
    condition     = toset(keys(google_service_networking_vpc_service_controls.psa)) == toset(["Prod"])
    error_message = "PSA VPC-SC must attach only to environments with a servicenetworking.googleapis.com PSA peering."
  }

  assert {
    condition     = google_service_networking_vpc_service_controls.psa["Prod"].project == "test-prod-net-host"
    error_message = "PSA VPC-SC project must match the spoke host project ID."
  }

  assert {
    condition     = google_service_networking_vpc_service_controls.psa["Prod"].network == "prod-spoke-0"
    error_message = "PSA VPC-SC network must use the spoke VPC short name."
  }

  assert {
    condition     = google_service_networking_vpc_service_controls.psa["Prod"].service == "servicenetworking.googleapis.com"
    error_message = "PSA VPC-SC service must be servicenetworking.googleapis.com."
  }

  assert {
    condition     = google_service_networking_vpc_service_controls.psa["Prod"].enabled == true
    error_message = "PSA VPC-SC must set enabled = true."
  }
}
