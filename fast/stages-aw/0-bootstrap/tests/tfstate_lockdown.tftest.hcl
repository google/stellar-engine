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

mock_provider "local" {}

mock_provider "null" {}

mock_provider "time" {}

variables {
  alert_email = "admin@example.com"
  assured_workloads = {
    regime   = "COMPLIANCE_REGIME_UNSPECIFIED"
    location = "us-east4"
  }
  billing_account = {
    id = "000000-AAAAAA-000000"
  }
  bootstrap_project    = "test-bootstrap-0"
  kms_protection_level = "HSM"
  organization = {
    domain      = "example.com"
    id          = 123456789012
    customer_id = "C00000000"
  }
  prefix = "test"
  regions = {
    primary = "us-east4"
  }
}

run "steady_state_locks_down_buckets_and_stage0_sa_cel" {
  command   = plan
  state_key = "steady_state_locks_down_buckets_and_stage0_sa_cel"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  assert {
    condition     = local._bootstrap_gcs_bucket == module.automation-tf-bootstrap-gcs.name
    error_message = "Expected _bootstrap_gcs_bucket local to match automation-tf-bootstrap-gcs.name."
  }

  assert {
    condition = (
      length(local.state_bucket_legacy_object_roles["roles/storage.legacyObjectOwner"]) == 0 &&
      length(local.state_bucket_legacy_object_roles["roles/storage.legacyObjectReader"]) == 0
    )
    error_message = "Expected Stage 0 state buckets to empty legacyObjectOwner and legacyObjectReader."
  }

  assert {
    condition = (
      tolist(local.state_bucket_managers["roles/storage.legacyBucketOwner"]) == tolist([
        module.automation-tf-bootstrap-sa.iam_email
      ]) &&
      tolist(local.state_bucket_managers["roles/storage.legacyBucketReader"]) == tolist([
        module.automation-tf-bootstrap-r-sa.iam_email
      ])
    )
    error_message = "Expected steady-state legacyBucketOwner/Reader to pin strictly to bootstrap-0 and bootstrap-0r."
  }

  assert {
    condition = (
      strcontains(local._resman_storage_admin_expression, "resource.service != 'storage.googleapis.com'") &&
      strcontains(local._resman_storage_admin_expression, "resource.type != 'storage.googleapis.com/Object'") &&
      strcontains(local._resman_storage_admin_expression, "projects/_/buckets/${module.automation-tf-bootstrap-gcs.name}") &&
      strcontains(local._resman_storage_admin_expression, "projects/_/buckets/${local._checklist_gcs_bucket}")
    )
    error_message = "Expected resman-0 storage admin CEL to exclude bootstrap and checklist buckets and GCS objects."
  }

  assert {
    condition = (
      length(local._protected_stage0_sa_emails) == 4 &&
      strcontains(local._exclude_stage0_sa_expression, "/serviceAccounts/${module.automation-tf-bootstrap-sa.email}") &&
      strcontains(local._exclude_stage0_sa_expression, "/serviceAccounts/${module.automation-tf-bootstrap-r-sa.email}") &&
      strcontains(local._exclude_stage0_sa_expression, "/serviceAccounts/${module.automation-tf-resman-sa.email}") &&
      strcontains(local._exclude_stage0_sa_expression, "/serviceAccounts/${module.automation-tf-resman-r-sa.email}")
    )
    error_message = "Expected Stage 0 SA exclusion CEL to protect bootstrap-0, bootstrap-0r, resman-0, and resman-0r."
  }

  assert {
    condition     = length(regexall("&&|\\|\\||![^=]", local._exclude_stage0_sa_expression)) <= 12
    error_message = "Expected Stage 0 SA exclusion CEL to stay within IAM's 12 logical operator limit."
  }

  assert {
    condition     = length(regexall("&&|\\|\\||![^=]", local._resman_storage_admin_expression)) <= 12
    error_message = "Expected resman storage admin CEL to stay within IAM's 12 logical operator limit."
  }
}

run "initial_bootstrap_user_keeps_temporary_bucket_access" {
  command   = plan
  state_key = "initial_bootstrap_user_keeps_temporary_bucket_access"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    bootstrap_user = "bootstrap-admin@example.com"
  }

  assert {
    condition = contains(
      local.state_bucket_managers["roles/storage.legacyBucketOwner"],
      "user:bootstrap-admin@example.com"
    )
    error_message = "Expected bootstrap_user in legacyBucketOwner during initial bootstrap apply."
  }

  assert {
    condition     = local._bootstrap_user_principal == "user:bootstrap-admin@example.com"
    error_message = "Expected _bootstrap_user_principal to populate when bootstrap_user is set."
  }
}

run "cicd_repositories_excluded_within_cel_operator_limit" {
  command   = plan
  state_key = "cicd_repositories_excluded_within_cel_operator_limit"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  override_resource {
    target          = google_iam_workload_identity_pool.default
    override_during = plan
    values = {
      name = "projects/111111111111/locations/global/workloadIdentityPools/test-prod-bootstrap"
    }
  }

  override_resource {
    target          = google_iam_workload_identity_pool_provider.default
    override_during = plan
    values = {
      name = "projects/111111111111/locations/global/workloadIdentityPools/test-prod-bootstrap/providers/github-ci"
    }
  }

  variables {
    deploy_org_resources = {
      custom_roles = false
    }
    federated_identity_providers = {
      github-ci = {
        attribute_condition = "attribute.repository_owner==\"example-org\""
        issuer              = "github"
      }
    }
    cicd_repositories = {
      bootstrap = {
        branch            = "main"
        identity_provider = "github-ci"
        name              = "example-org/bootstrap"
        type              = "github"
      }
      resman = {
        branch            = "main"
        identity_provider = "github-ci"
        name              = "example-org/resman"
        type              = "github"
      }
    }
  }

  assert {
    condition = (
      length(local._protected_stage0_sa_emails) == 8 &&
      strcontains(local._exclude_stage0_sa_expression, "/serviceAccounts/${module.automation-tf-cicd-sa["bootstrap"].email}") &&
      strcontains(local._exclude_stage0_sa_expression, "/serviceAccounts/${module.automation-tf-cicd-r-sa["bootstrap"].email}") &&
      strcontains(local._exclude_stage0_sa_expression, "/serviceAccounts/${module.automation-tf-cicd-sa["resman"].email}") &&
      strcontains(local._exclude_stage0_sa_expression, "/serviceAccounts/${module.automation-tf-cicd-r-sa["resman"].email}")
    )
    error_message = "Expected Stage 0 SA exclusion CEL to protect bootstrap and resman CI/CD apply/plan SAs."
  }

  assert {
    condition     = length(regexall("&&|\\|\\||![^=]", local._exclude_stage0_sa_expression)) == 8
    error_message = "Expected De Morgan Stage 0 SA exclusion CEL to use exactly 8 logical operators for 8 SAs (<= 12 limit)."
  }
}
