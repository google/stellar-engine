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

mock_provider "google" {
  mock_resource "google_assured_workloads_workload" {
    defaults = {
      resources = [
        {
          resource_id   = "222222222222"
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }
  mock_data "google_logging_project_settings" {
    defaults = {
      kms_service_account_id     = "service-123456789012@gcp-sa-logging.iam.gserviceaccount.com"
      logging_service_account_id = "service-123456789012@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }
}

mock_provider "google-beta" {}
mock_provider "local" {}
mock_provider "null" {}
mock_provider "time" {}

variables {
  alert_email = "alerts@example.com"
  billing_account = {
    id = "000000-AAAAAA-000000"
  }
  bootstrap_project    = "my-bootstrap-project"
  kms_protection_level = "HSM"
  organization = {
    customer_id = "C00000000"
    domain      = "example.com"
    id          = 123456789012
  }
  prefix = "acme"
  regions = {
    primary = "us-east4"
  }
}

run "existing_folder_id_skips_aw_workload_creation" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime             = "IL5"
      location           = "us-east4"
      existing_folder_id = "folders/999999999999"
    }
    billing_budget_amount = {
      amount = 5000
    }
    deploy_org_resources = {
      audit_config            = false
      custom_roles            = false
      iam                     = false
      logging_settings        = false
      logging_sinks           = false
      org_policies            = false
      workforce_identity_pool = false
    }
  }

  assert {
    condition     = length(google_assured_workloads_workload.primary) == 0
    error_message = "Expected existing_folder_id to skip creating google_assured_workloads_workload.primary."
  }

  assert {
    condition     = length(module.no-compliance-folder) == 0
    error_message = "Expected existing_folder_id to skip creating module.no-compliance-folder."
  }

  assert {
    condition     = local.assured_workload_folder == "folders/999999999999"
    error_message = "Expected local.assured_workload_folder to use existing_folder_id."
  }

  assert {
    condition     = module.root-folder-config[0].id == "folders/999999999999"
    error_message = "Expected root-folder-config to attach to existing_folder_id."
  }

  assert {
    condition     = local.tfvars.assured_workloads.folder == "folders/999999999999"
    error_message = "Expected tfvars assured_workloads.folder to export existing_folder_id."
  }

  assert {
    condition     = !contains(keys(local.tfvars.assured_workloads), "existing_folder_id")
    error_message = "Expected tfvars assured_workloads contract to keep only regime, location, and folder."
  }

  assert {
    condition     = local.folder_name == "StellarEngine-acme"
    error_message = "Expected budgets local.folder_name to fall back to enclave_display_name."
  }
}

run "existing_folder_id_skips_no_compliance_folder" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime             = "COMPLIANCE_REGIME_UNSPECIFIED"
      location           = "us-east4"
      existing_folder_id = "folders/888888888888"
    }
    deploy_org_resources = {
      audit_config            = false
      custom_roles            = false
      iam                     = false
      logging_settings        = false
      logging_sinks           = false
      org_policies            = false
      workforce_identity_pool = false
    }
  }

  assert {
    condition     = length(google_assured_workloads_workload.primary) == 0 && length(module.no-compliance-folder) == 0
    error_message = "Expected existing_folder_id to skip both AW workload and no-compliance-folder."
  }

  assert {
    condition     = local.assured_workload_folder == "folders/888888888888"
    error_message = "Expected local.assured_workload_folder to match existing_folder_id."
  }
}

run "invalid_existing_folder_id_rejected" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime             = "IL5"
      location           = "us-east4"
      existing_folder_id = "999999999999"
    }
  }

  expect_failures = [
    var.assured_workloads,
  ]
}

run "mutually_exclusive_existing_folder_and_parent_rejected" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime                       = "IL5"
      location                     = "us-east4"
      existing_folder_id           = "folders/999999999999"
      provisioned_resources_parent = "folders/111111111111"
    }
  }

  expect_failures = [
    var.assured_workloads,
  ]
}

run "omitted_existing_folder_id_preserves_workload_creation" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  override_resource {
    target          = google_assured_workloads_workload.primary
    override_during = plan
    values = {
      display_name = "StellarEngine-acme"
      resources = [
        {
          resource_id   = 222222222222
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }

  variables {
    assured_workloads = {
      regime   = "IL5"
      location = "us-east4"
    }
  }

  assert {
    condition     = length(google_assured_workloads_workload.primary) == 1
    error_message = "Expected omitting existing_folder_id to preserve AW workload creation."
  }

  assert {
    condition     = local.assured_workload_folder == "folders/222222222222"
    error_message = "Expected local.assured_workload_folder to derive from the created AW workload."
  }
}
