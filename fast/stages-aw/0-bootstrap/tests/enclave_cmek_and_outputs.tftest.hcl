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
          resource_id   = "123456789012"
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }
  mock_resource "google_folder" {
    defaults = {
      id   = "folders/123456789012"
      name = "folders/123456789012"
    }
  }
  mock_resource "google_project" {
    defaults = {
      number = "123456789012"
    }
  }
  mock_resource "google_kms_crypto_key" {
    defaults = {
      id = "projects/test-prod-audit-logs-0/locations/us-east4/keyRings/logging/cryptoKeys/log-sink"
    }
  }
  mock_data "google_bigquery_default_service_account" {
    defaults = {
      email  = "bq-123456789012@bigquery-encryption.iam.gserviceaccount.com"
      member = "serviceAccount:bq-123456789012@bigquery-encryption.iam.gserviceaccount.com"
    }
  }
  mock_data "google_logging_project_settings" {
    defaults = {
      kms_service_account_id = "service-123456789012@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }
  mock_resource "google_logging_organization_sink" {
    defaults = {
      writer_identity = "serviceAccount:service-org-123456789012@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }
  mock_resource "google_logging_folder_sink" {
    defaults = {
      writer_identity = "serviceAccount:service-folder-123456789012@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }
}

mock_provider "google-beta" {
  mock_resource "google_folder" {
    defaults = {
      id   = "folders/123456789012"
      name = "folders/123456789012"
    }
  }
  mock_resource "google_project" {
    defaults = {
      number = "123456789012"
    }
  }
}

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
  bootstrap_project    = "test-bootstrap-0"
  kms_protection_level = "HSM"
  organization = {
    customer_id = "C00000000"
    domain      = "example.com"
    id          = 123456789012
  }
  prefix = "test"
  regions = {
    primary = "us-east4"
  }
}

run "billing_dataset_defaults_to_stage0_cmek_and_grants_bq_sa" {
  command   = plan
  state_key = "billing_dataset_defaults_to_stage0_cmek_and_grants_bq_sa"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  override_resource {
    target          = module.logging-kms.google_kms_crypto_key.default["log-sink"]
    override_during = plan
    values = {
      id = "projects/test-prod-audit-logs-0/locations/us-east4/keyRings/logging/cryptoKeys/log-sink"
    }
  }

  assert {
    condition     = module.billing-export-dataset[0].dataset.location == "us-east4"
    error_message = "Billing export dataset location must match local.locations.bq (regions.primary)."
  }

  assert {
    condition     = module.billing-export-dataset[0].dataset.default_encryption_configuration[0].kms_key_name == "projects/test-prod-audit-logs-0/locations/us-east4/keyRings/logging/cryptoKeys/log-sink"
    error_message = "Billing export dataset must wire CMEK to the Stage 0 logging KMS key by default."
  }

  assert {
    condition = (
      length(data.google_bigquery_default_service_account.bq) == 1 &&
      data.google_bigquery_default_service_account.bq[0].project == "test-prod-billing-exp-0"
    )
    error_message = "Org-level billing mode must read data.google_bigquery_default_service_account.bq for the billing export project."
  }

  assert {
    condition = (
      length(time_sleep.billing_export_bq_sa) == 1 &&
      time_sleep.billing_export_bq_sa[0].create_duration == "60s"
    )
    error_message = "Org-level billing mode must wait for BigQuery encryption service agent propagation."
  }

  assert {
    condition = (
      length(google_kms_crypto_key_iam_member.billing_export_bq) == 1 &&
      google_kms_crypto_key_iam_member.billing_export_bq[0].crypto_key_id == "projects/test-prod-audit-logs-0/locations/us-east4/keyRings/logging/cryptoKeys/log-sink" &&
      google_kms_crypto_key_iam_member.billing_export_bq[0].role == "roles/cloudkms.cryptoKeyEncrypterDecrypter"
    )
    error_message = "Billing export BigQuery encryption service agent must hold roles/cloudkms.cryptoKeyEncrypterDecrypter on the dataset CMEK key."
  }
}

run "billing_dataset_accepts_custom_regional_kms_key" {
  command   = plan
  state_key = "billing_dataset_accepts_custom_regional_kms_key"

  providers = {
    google      = google
    google-beta = google-beta
  }

  variables {
    billing_kms_key = "projects/custom-kms-0/locations/us-east4/keyRings/billing/cryptoKeys/bq"
  }

  assert {
    condition     = module.billing-export-dataset[0].dataset.default_encryption_configuration[0].kms_key_name == "projects/custom-kms-0/locations/us-east4/keyRings/billing/cryptoKeys/bq"
    error_message = "Explicit billing_kms_key must override the default Stage 0 CMEK key."
  }

  assert {
    condition     = google_kms_crypto_key_iam_member.billing_export_bq[0].crypto_key_id == "projects/custom-kms-0/locations/us-east4/keyRings/billing/cryptoKeys/bq"
    error_message = "BigQuery encryption service agent IAM grant must target the explicit billing_kms_key."
  }
}

run "billing_cmek_resources_skipped_when_not_org_billing" {
  command   = plan
  state_key = "billing_cmek_resources_skipped_when_not_org_billing"

  providers = {
    google      = google
    google-beta = google-beta
  }

  variables {
    billing_account = {
      id           = "000000-AAAAAA-000000"
      is_org_level = false
    }
  }

  assert {
    condition = (
      length(data.google_bigquery_default_service_account.bq) == 0 &&
      length(time_sleep.billing_export_bq_sa) == 0 &&
      length(google_kms_crypto_key_iam_member.billing_export_bq) == 0 &&
      length(module.billing-export-dataset) == 0
    )
    error_message = "Non-org billing mode must omit billing export BigQuery CMEK resources."
  }
}

run "billing_kms_key_rejects_mismatched_region" {
  command   = plan
  state_key = "billing_kms_key_rejects_mismatched_region"

  providers = {
    google      = google
    google-beta = google-beta
  }

  variables {
    billing_kms_key = "projects/custom-kms-0/locations/us-west1/keyRings/billing/cryptoKeys/bq"
  }

  expect_failures = [var.billing_kms_key]
}

run "existing_custom_roles_passthrough_in_enclave_mode" {
  command   = plan
  state_key = "existing_custom_roles_passthrough_in_enclave_mode"

  providers = {
    google      = google
    google-beta = google-beta
  }

  variables {
    deploy_org_resources = {
      audit_config            = false
      custom_roles            = false
      iam                     = false
      logging_settings        = false
      logging_sinks           = false
      org_policies            = false
      workforce_identity_pool = false
    }
    existing_custom_roles = {
      gcve_network_admin            = "organizations/123456789012/roles/gcveNetworkAdmin"
      organization_admin_viewer     = "organizations/123456789012/roles/organizationAdminViewer"
      organization_iam_admin        = "organizations/123456789012/roles/organizationIamAdmin"
      service_project_network_admin = "organizations/123456789012/roles/serviceProjectNetworkAdmin"
      storage_viewer                = "organizations/123456789012/roles/storage_viewer"
      tag_viewer                    = "organizations/123456789012/roles/tagViewer"
      tenant_key_manager            = "organizations/123456789012/roles/tenantKeyManager"
      tenant_network_admin          = "organizations/123456789012/roles/tenantNetworkAdmin"
    }
  }

  assert {
    condition = (
      length(module.organization.custom_role_id) == 0 &&
      length(google_organization_iam_custom_role.sod) == 0
    )
    error_message = "Enclave mode with deploy_org_resources.custom_roles = false must not create new org custom roles."
  }

  assert {
    condition = (
      output.custom_roles["tenant_key_manager"] == "organizations/123456789012/roles/tenantKeyManager" &&
      output.custom_roles["service_project_network_admin"] == "organizations/123456789012/roles/serviceProjectNetworkAdmin" &&
      local.tfvars.custom_roles["tenant_key_manager"] == "organizations/123456789012/roles/tenantKeyManager" &&
      local.tfvars.custom_roles["storage_viewer"] == "organizations/123456789012/roles/storage_viewer"
    )
    error_message = "Enclave mode with existing_custom_roles must export pre-existing custom role IDs to output.custom_roles and 0-bootstrap.auto.tfvars.json."
  }

  assert {
    condition = (
      local._root_folder_custom_role_bindings["sa_bootstrap_r_org_admin_viewer"].role == "organizations/123456789012/roles/organizationAdminViewer" &&
      local._root_folder_custom_role_bindings["sa_resman_r_tag_viewer"].role == "organizations/123456789012/roles/tagViewer" &&
      local._org_iam_admin_role == "organizations/123456789012/roles/organizationIamAdmin"
    )
    error_message = "Enclave passthrough must resolve organization_admin_viewer, tag_viewer, and organization_iam_admin custom roles."
  }

  assert {
    condition     = tolist(local._delegated_tenant_network_admin_roles) == tolist(["organizations/123456789012/roles/tenantNetworkAdmin"])
    error_message = "Enclave delegated grant must include passthrough tenant_network_admin."
  }
}

run "empty_existing_custom_roles_preserves_null_tfvars" {
  command   = plan
  state_key = "empty_existing_custom_roles_preserves_null_tfvars"

  providers = {
    google      = google
    google-beta = google-beta
  }

  variables {
    deploy_org_resources = {
      custom_roles = false
    }
  }

  assert {
    condition     = length(output.custom_roles) == 0 && local.tfvars.custom_roles == null
    error_message = "Leaving existing_custom_roles empty when deploy_org_resources.custom_roles is false must preserve empty output and null tfvars."
  }
}

run "existing_custom_roles_rejects_invalid_role_id" {
  command   = plan
  state_key = "existing_custom_roles_rejects_invalid_role_id"

  providers = {
    google      = google
    google-beta = google-beta
  }

  variables {
    deploy_org_resources = {
      custom_roles = false
    }
    existing_custom_roles = {
      storage_viewer = "roles/storage.objectViewer"
    }
  }

  expect_failures = [var.existing_custom_roles]
}

run "existing_custom_roles_rejected_when_creating_org_custom_roles" {
  command   = plan
  state_key = "existing_custom_roles_rejected_when_creating_org_custom_roles"

  providers = {
    google      = google
    google-beta = google-beta
  }

  variables {
    deploy_org_resources = {
      custom_roles = true
    }
    existing_custom_roles = {
      storage_viewer = "organizations/123456789012/roles/storage_viewer"
    }
  }

  expect_failures = [var.existing_custom_roles]
}

run "assured_workloads_parent_and_location_normalization" {
  command   = plan
  state_key = "assured_workloads_parent_and_location_normalization"

  providers = {
    google      = google
    google-beta = google-beta
  }

  variables {
    assured_workloads = {
      regime                       = "IL5"
      location                     = "US-EAST4"
      provisioned_resources_parent = "folders/987654321098"
    }
  }

  assert {
    condition     = google_assured_workloads_workload.primary[0].location == "us-east4"
    error_message = "google_assured_workloads_workload.primary must normalize location to lowercase."
  }

  assert {
    condition     = local.tfvars.assured_workloads.location == "us-east4"
    error_message = "0-bootstrap.auto.tfvars.json assured_workloads.location must be normalized to lowercase."
  }

  assert {
    condition     = google_assured_workloads_workload.primary[0].provisioned_resources_parent == "folders/987654321098"
    error_message = "google_assured_workloads_workload.primary must forward provisioned_resources_parent."
  }
}

run "no_compliance_folder_uses_delegated_parent_when_set" {
  command   = plan
  state_key = "no_compliance_folder_uses_delegated_parent_when_set"

  providers = {
    google      = google
    google-beta = google-beta
  }

  variables {
    assured_workloads = {
      regime                       = "COMPLIANCE_REGIME_UNSPECIFIED"
      location                     = "US-EAST4"
      provisioned_resources_parent = "folders/987654321098"
    }
  }

  assert {
    condition = (
      length(module.no-compliance-folder) == 1 &&
      local._no_compliance_folder_parent == "folders/987654321098"
    )
    error_message = "Non-AW fallback folder must deploy under provisioned_resources_parent when configured."
  }
}

run "no_compliance_folder_defaults_to_organization_root" {
  command   = plan
  state_key = "no_compliance_folder_defaults_to_organization_root"

  providers = {
    google      = google
    google-beta = google-beta
  }

  variables {
    assured_workloads = {
      regime   = "COMPLIANCE_REGIME_UNSPECIFIED"
      location = "us-east4"
    }
  }

  assert {
    condition = (
      length(module.no-compliance-folder) == 1 &&
      local._no_compliance_folder_parent == "organizations/123456789012"
    )
    error_message = "Non-AW fallback folder must default to the organization root when provisioned_resources_parent is empty."
  }
}

run "assured_workloads_rejects_invalid_provisioned_resources_parent" {
  command   = plan
  state_key = "assured_workloads_rejects_invalid_provisioned_resources_parent"

  providers = {
    google      = google
    google-beta = google-beta
  }

  variables {
    assured_workloads = {
      regime                       = "IL5"
      location                     = "us-east4"
      provisioned_resources_parent = "organizations/123456789012"
    }
  }

  expect_failures = [var.assured_workloads]
}

run "tfvars_exports_monitoring_and_siem_contract_when_disabled_and_enabled" {
  command   = plan
  state_key = "tfvars_exports_monitoring_and_siem_contract_when_disabled_and_enabled"

  providers = {
    google      = google
    google-beta = google-beta
  }

  assert {
    condition = (
      local.tfvars.monitoring == null &&
      output.monitoring == null &&
      length(local.tfvars.logging.siem_topics) == 0
    )
    error_message = "Disabled monitoring and SIEM must export null monitoring and empty logging.siem_topics."
  }
}

run "tfvars_exports_monitoring_and_siem_topics_when_enabled" {
  command   = plan
  state_key = "tfvars_exports_monitoring_and_siem_topics_when_enabled"

  providers = {
    google      = google
    google-beta = google-beta
  }

  override_resource {
    target          = module.monitoring-project[0].google_project.project[0]
    override_during = plan
    values = {
      number = "123456789012"
    }
  }

  variables {
    monitoring_project = {
      name = "monitoring-0"
    }
    siem_export = {
      regions = ["us-east4", "us-west1"]
      kms_keys = {
        "us-west1" = "projects/my-kms/locations/us-west1/keyRings/siem/cryptoKeys/pubsub"
      }
      tiers = {
        tier-1 = {
          filter = "logName:\"cloudaudit.googleapis.com\""
        }
        tier-2 = {
          filter = "resource.type=\"gce_firewall_rule\""
        }
      }
    }
  }

  assert {
    condition = (
      local.tfvars.monitoring != null &&
      local.tfvars.monitoring.project_id == "test-prod-monitoring-0" &&
      local.tfvars.monitoring.project_number == "123456789012" &&
      output.monitoring == local.tfvars.monitoring
    )
    error_message = "Enabled monitoring_project must export monitoring.project_id and monitoring.project_number in 0-bootstrap.auto.tfvars.json and output.monitoring."
  }

  assert {
    condition = (
      toset(keys(local.tfvars.logging.siem_topics)) == toset([
        "tier-1-us-east4",
        "tier-1-us-west1",
        "tier-2-us-east4",
        "tier-2-us-west1",
      ]) &&
      local.tfvars.logging.siem_topics["tier-1-us-east4"] == "projects/test-prod-audit-logs-0/topics/siem-tier-1-us-east4" &&
      local.tfvars.logging.siem_topics["tier-2-us-west1"] == "projects/test-prod-audit-logs-0/topics/siem-tier-2-us-west1"
    )
    error_message = "Enabled siem_export must export all regional SIEM Pub/Sub topic IDs under local.tfvars.logging.siem_topics."
  }
}
