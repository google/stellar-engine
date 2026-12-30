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
mock_provider "google-beta" {}

mock_provider "google" {
  alias = "billing"
}

mock_provider "google-beta" {
  alias = "billing"
}

variables {
  alert_email = "alerts@example.com"
  assured_workloads = {
    regime   = "IL5"
    location = "us"
    folder   = "folders/123456789012"
  }
  automation = {
    outputs_bucket               = "test-outputs-bucket"
    project_id                   = "test-automation"
    project_number               = "123456789012"
    federated_identity_pool      = null
    federated_identity_providers = {}
    service_accounts = {
      resman   = "resman@test-automation.iam.gserviceaccount.com"
      resman-r = "resman-r@test-automation.iam.gserviceaccount.com"
    }
  }
  billing_account = {
    id = "000000-AAAAAA-000000"
  }
  common_services_folder = "folders/123456789012"
  custom_roles = {
    gcve_network_admin            = "organizations/123456789012/roles/gcveNetworkAdmin"
    organization_admin_viewer     = "organizations/123456789012/roles/organizationAdminViewer"
    service_project_network_admin = "organizations/123456789012/roles/serviceProjectNetworkAdmin"
    storage_viewer                = "organizations/123456789012/roles/storage_viewer"
  }
  envs_folders = {
    Prod = { admin = "gcp-organization-admins@example.com" }
  }
  fast_features = {
    data_platform   = true
    envs            = true
    gcve            = true
    gke             = true
    project_factory = true
    sandbox         = true
    teams           = true
  }
  organization = {
    domain      = "example.com"
    id          = 123456789012
    customer_id = "C00000000"
  }
  prefix = "test"
  regime_mapping = {
    IL5 = "il5"
  }
  regions = {
    primary = "us-east4"
  }
  team_folders = {
    alpha = {
      descriptive_name         = "Alpha"
      iam_by_principals        = {}
      impersonation_principals = []
    }
  }
  tenants = {
    app = {
      admin_principal  = "group:app-admins@example.com"
      descriptive_name = "App Tenant"
    }
  }
}

run "all_stage1_buckets_and_network_folder_storage_roles_plan_cleanly" {
  command   = plan
  state_key = "all_stage1_buckets_and_network_folder_storage_roles_plan_cleanly"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  assert {
    condition = (
      length(local.state_bucket_legacy_object_roles["roles/storage.legacyObjectOwner"]) == 0 &&
      length(local.state_bucket_legacy_object_roles["roles/storage.legacyObjectReader"]) == 0
    )
    error_message = "Expected Stage 1 state buckets to clear legacyObjectOwner and legacyObjectReader."
  }

  assert {
    condition = (
      local.state_bucket_managers["roles/storage.legacyBucketOwner"] == [
        "serviceAccount:resman@test-automation.iam.gserviceaccount.com"
      ] &&
      local.state_bucket_managers["roles/storage.legacyBucketReader"] == [
        "serviceAccount:resman-r@test-automation.iam.gserviceaccount.com"
      ]
    )
    error_message = "Expected Stage 1 legacyBucketOwner/Reader to pin strictly to resman and resman-r."
  }

  assert {
    condition = (
      google_folder_iam_member.branch_network_storage_object_user.role == "roles/storage.objectUser" &&
      google_folder_iam_member.branch_network_storage_object_user.member == module.branch-network-sa.iam_email
    )
    error_message = "Expected branch-network-sa to receive folder-scoped roles/storage.objectUser on Networking."
  }

  assert {
    condition = (
      contains(keys(google_folder_iam_member.branch_network_r_storage_viewer), "organizations/123456789012/roles/storage_viewer") &&
      contains(keys(google_folder_iam_member.branch_network_r_storage_viewer), "roles/iam.securityReviewer")
    )
    error_message = "Expected branch-network-r-sa to receive storage_viewer and iam.securityReviewer on Networking."
  }

  assert {
    condition = alltrue([
      module.branch-network-gcs.name != "",
      module.branch-security-gcs.name != "",
      module.branch-pf-dev-gcs[0].name != "",
      module.branch-pf-prod-gcs[0].name != "",
      module.branch-dp-dev-gcs[0].name != "",
      module.branch-dp-prod-gcs[0].name != "",
      module.branch-gke-dev-gcs[0].name != "",
      module.branch-gke-prod-gcs[0].name != "",
      module.branch-gcve-dev-gcs[0].name != "",
      module.branch-gcve-prod-gcs[0].name != "",
      module.branch-sandbox-gcs[0].name != "",
      module.branch-teams-gcs[0].name != "",
      module.branch-teams-team-gcs["alpha"].name != "",
      module.tenant-core-gcs["Prod-app"].name != "",
      module.tenant-self-iac-gcs-outputs["Prod-app"].name != "",
      module.tenant-self-iac-gcs-states["Prod-app"].name != "",
    ])
    error_message = "Expected all 16 Stage 1 GCS buckets to plan cleanly with locked-down IAM."
  }
}

run "network_folder_storage_viewer_falls_back_when_custom_roles_null" {
  command   = plan
  state_key = "network_folder_storage_viewer_falls_back_when_custom_roles_null"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    custom_roles = null
  }

  assert {
    condition = (
      contains(keys(google_folder_iam_member.branch_network_r_storage_viewer), "roles/storage.objectViewer") &&
      contains(keys(google_folder_iam_member.branch_network_r_storage_viewer), "roles/iam.securityReviewer")
    )
    error_message = "Expected branch-network-r-sa folder roles to fall back to roles/storage.objectViewer plus roles/iam.securityReviewer when custom_roles is null."
  }
}

run "tenant_self_iac_buckets_keep_resman_teardown_grant_outside_bucket_iam" {
  command   = plan
  state_key = "tenant_self_iac_buckets_keep_resman_teardown_grant_outside_bucket_iam"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  assert {
    condition = (
      local._tenant_self_iac_bucket_names["Prod-app"] == [
        module.tenant-self-iac-gcs-outputs["Prod-app"].name,
        module.tenant-self-iac-gcs-states["Prod-app"].name,
      ]
    )
    error_message = "Expected the teardown condition bucket names to match the tenant IaC bucket module names."
  }

  assert {
    condition = (
      google_project_iam_custom_role.tenant_self_iac_bucket_teardown["Prod-app"].project == module.tenant-self-iac-projects["Prod-app"].project_id &&
      toset(google_project_iam_custom_role.tenant_self_iac_bucket_teardown["Prod-app"].permissions) == toset([
        "storage.buckets.delete",
        "storage.buckets.get",
        "storage.buckets.getIamPolicy",
        "storage.buckets.setIamPolicy",
        "storage.objects.delete",
        "storage.objects.list",
      ])
    )
    error_message = "Expected the tenant IaC teardown role to hold only bucket teardown permissions and no storage.objects.get."
  }

  assert {
    condition = (
      google_project_iam_member.tenant_self_iac_bucket_teardown["Prod-app"].project == module.tenant-self-iac-projects["Prod-app"].project_id &&
      google_project_iam_member.tenant_self_iac_bucket_teardown["Prod-app"].member == "serviceAccount:resman@test-automation.iam.gserviceaccount.com" &&
      google_project_iam_member.tenant_self_iac_bucket_teardown["Prod-app"].condition[0].expression == join(" || ", [
        "resource.name == 'projects/_/buckets/test-prod-app-iac-outputs-0'",
        "resource.name.startsWith('projects/_/buckets/test-prod-app-iac-outputs-0/')",
        "resource.name == 'projects/_/buckets/test-prod-app-iac-0'",
        "resource.name.startsWith('projects/_/buckets/test-prod-app-iac-0/')",
      ])
    )
    error_message = "Expected resman to get the teardown role on the tenant IaC project, scoped to the outputs and state buckets."
  }
}
