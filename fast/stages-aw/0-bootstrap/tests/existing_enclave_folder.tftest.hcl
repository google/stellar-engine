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
  command   = plan
  state_key = "existing_folder_id_skips_aw_workload_creation"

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
    condition = (
      toset(keys(local.tfvars.assured_workloads)) ==
      toset(["folder", "location", "regime"])
    )
    error_message = "Expected tfvars assured_workloads contract to keep only regime, location, and folder."
  }

  assert {
    condition     = local.folder_name == "StellarEngine-acme"
    error_message = "Expected budgets local.folder_name to fall back to enclave_display_name."
  }

  assert {
    condition     = module.root-folder-config[0].folder == null
    error_message = "Expected root-folder-config to set folder_create = false and leave folder resource null."
  }

  assert {
    condition     = output.assured_workload == "folders/999999999999"
    error_message = "Expected assured_workload output to export existing_folder_id."
  }

  assert {
    condition     = google_folder_iam_audit_config.folder[0].folder == "folders/999999999999"
    error_message = "Expected folder audit config to attach to existing_folder_id."
  }
}

run "existing_folder_id_skips_no_compliance_folder" {
  command   = plan
  state_key = "existing_folder_id_skips_no_compliance_folder"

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
  command   = plan
  state_key = "invalid_existing_folder_id_rejected"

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
  command   = plan
  state_key = "mutually_exclusive_existing_folder_and_parent_rejected"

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
  command   = plan
  state_key = "omitted_existing_folder_id_preserves_workload_creation"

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

run "existing_folder_id_org_scoped_mode" {
  command   = plan
  state_key = "existing_folder_id_org_scoped_mode"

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
      location           = "US-EAST4"
      existing_folder_id = "folders/777777777777"
    }
  }

  assert {
    condition     = length(google_assured_workloads_workload.primary) == 0
    error_message = "Expected existing_folder_id to skip creating google_assured_workloads_workload.primary in org-scoped mode."
  }

  assert {
    condition     = length(module.no-compliance-folder) == 0
    error_message = "Expected existing_folder_id to skip creating module.no-compliance-folder in org-scoped mode."
  }

  assert {
    condition     = length(module.root-folder-config) == 0
    error_message = "Expected default org-scoped mode to skip creating module.root-folder-config."
  }

  assert {
    condition     = length(google_folder_iam_audit_config.folder) == 0
    error_message = "Expected default org-scoped mode to skip creating google_folder_iam_audit_config.folder."
  }

  assert {
    condition     = local.assured_workload_folder == "folders/777777777777"
    error_message = "Expected local.assured_workload_folder to use existing_folder_id in org-scoped mode."
  }

  assert {
    condition     = output.assured_workload == "folders/777777777777"
    error_message = "Expected assured_workload output to export existing_folder_id in org-scoped mode."
  }

  assert {
    condition     = local.tfvars.assured_workloads.folder == "folders/777777777777"
    error_message = "Expected tfvars assured_workloads.folder to export existing_folder_id in org-scoped mode."
  }

  assert {
    condition     = local.tfvars.assured_workloads.location == "us-east4"
    error_message = "Expected tfvars assured_workloads.location to normalize to lowercase in org-scoped mode."
  }

  assert {
    condition = (
      toset(keys(local.tfvars.assured_workloads)) ==
      toset(["folder", "location", "regime"])
    )
    error_message = "Expected tfvars assured_workloads contract to keep only regime, location, and folder in org-scoped mode."
  }
}

run "existing_folder_id_unspecified_non_prod_budget" {
  command   = plan
  state_key = "existing_folder_id_unspecified_non_prod_budget"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    env = "dev"
    assured_workloads = {
      regime             = "COMPLIANCE_REGIME_UNSPECIFIED"
      location           = "us-east4"
      existing_folder_id = "folders/888888888888"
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
    condition     = length(google_assured_workloads_workload.primary) == 0 && length(module.no-compliance-folder) == 0
    error_message = "Expected existing_folder_id to skip both AW workload and no-compliance-folder under non-prod env."
  }

  assert {
    condition     = local.assured_workload_folder == "folders/888888888888"
    error_message = "Expected local.assured_workload_folder to match existing_folder_id under non-prod env."
  }

  assert {
    condition     = local.enclave_display_name == "StellarEngine-acme-dev"
    error_message = "Expected enclave_display_name to include non-prod env suffix."
  }

  assert {
    condition     = local.folder_name == "StellarEngine-acme-dev"
    error_message = "Expected budgets local.folder_name to fall back to non-prod enclave_display_name."
  }

  assert {
    condition     = length(module.billing-account-budget) == 1
    error_message = "Expected billing budget module to be enabled when billing_budget_amount is set."
  }
}

run "empty_existing_folder_id_rejected" {
  command   = plan
  state_key = "empty_existing_folder_id_rejected"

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
      existing_folder_id = ""
    }
  }

  expect_failures = [
    var.assured_workloads,
  ]
}
