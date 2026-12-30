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
  assured_workloads = {
    regime   = "IL5"
    location = "us-east4"
  }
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

run "folder_mode_defaults_skip_custom_constraints_and_policies" {
  command   = plan
  state_key = "folder_mode_defaults_skip_custom_constraints_and_policies"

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
    deploy_org_resources = {
      org_policies = false
    }
  }

  assert {
    condition     = local.deploy_org_policy_custom_constraints == false
    error_message = "Expected org_policy_custom_constraints to inherit org_policies = false when unset."
  }

  assert {
    condition     = length(module.organization.custom_constraint_ids) == 0
    error_message = "Expected no org-level custom constraints when org_policy_custom_constraints defaults to false."
  }

  assert {
    condition     = !contains(keys(local._root_folder_org_policies), "custom.kmsRotation")
    error_message = "Expected custom.kmsRotation to remain excluded from folder policies by default."
  }

  assert {
    condition     = !contains(keys(local._root_folder_org_policies), "custom.restrictFirewallRanges")
    error_message = "Expected custom.restrictFirewallRanges to remain excluded from folder policies by default."
  }
}

run "org_custom_constraints_decoupled_from_org_policy_enforcement" {
  command   = plan
  state_key = "org_custom_constraints_decoupled_from_org_policy_enforcement"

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
    deploy_org_resources = {
      org_policies                  = false
      org_policy_custom_constraints = true
    }
  }

  assert {
    condition     = local.deploy_org_policy_custom_constraints == true
    error_message = "Expected explicit org_policy_custom_constraints = true to override org_policies = false."
  }

  assert {
    condition     = contains(keys(module.organization.custom_constraint_ids), "custom.kmsRotation")
    error_message = "Expected module.organization to create custom.kmsRotation constraint."
  }

  assert {
    condition     = contains(keys(module.organization.custom_constraint_ids), "custom.kmsRotationRequired")
    error_message = "Expected module.organization to create custom.kmsRotationRequired constraint."
  }

  assert {
    condition     = contains(keys(module.organization.custom_constraint_ids), "custom.restrictFirewallRanges")
    error_message = "Expected module.organization to create custom.restrictFirewallRanges constraint."
  }

  assert {
    condition     = contains(keys(local._root_folder_org_policies), "custom.kmsRotation")
    error_message = "Expected folder policies to enforce custom.kmsRotation when custom constraints are deployed."
  }

  assert {
    condition     = contains(keys(local._root_folder_org_policies), "custom.restrictFirewallRanges")
    error_message = "Expected folder policies to enforce custom.restrictFirewallRanges when custom constraints are deployed."
  }

  assert {
    condition     = !contains(keys(local.tfvars.deploy_org_resources), "org_policy_custom_constraints")
    error_message = "Expected local.tfvars.deploy_org_resources contract to preserve the 7 downstream keys."
  }
}

run "enclave_can_enforce_preexisting_org_custom_constraints_on_folder" {
  command   = plan
  state_key = "enclave_can_enforce_preexisting_org_custom_constraints_on_folder"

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
    deploy_org_resources = {
      org_policies                  = false
      org_policy_custom_constraints = false
    }
    org_policies_config = {
      enforce_custom_constraints_on_folder = true
    }
  }

  assert {
    condition     = length(module.organization.custom_constraint_ids) == 0
    error_message = "Expected module.organization to skip creating custom constraints when org_policy_custom_constraints = false."
  }

  assert {
    condition     = contains(keys(local._root_folder_org_policies), "custom.kmsRotation")
    error_message = "Expected opt-in enforce_custom_constraints_on_folder to enforce custom.kmsRotation on folder."
  }

  assert {
    condition     = contains(keys(local._root_folder_org_policies), "custom.restrictFirewallRanges")
    error_message = "Expected opt-in enforce_custom_constraints_on_folder to enforce custom.restrictFirewallRanges on folder."
  }
}

run "org_policies_enabled_can_skip_custom_constraint_creation" {
  command   = plan
  state_key = "org_policies_enabled_can_skip_custom_constraint_creation"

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
    deploy_org_resources = {
      org_policies                  = true
      org_policy_custom_constraints = false
    }
  }

  assert {
    condition     = local.deploy_org_policy_custom_constraints == false
    error_message = "Expected explicit org_policy_custom_constraints = false to disable custom constraint creation."
  }

  assert {
    condition     = length(module.organization.custom_constraint_ids) == 0
    error_message = "Expected module.organization to skip creating custom constraints when org_policy_custom_constraints = false."
  }
}
