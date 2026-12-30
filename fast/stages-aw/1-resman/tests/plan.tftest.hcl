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
  cicd_repositories      = null
  common_services_folder = "folders/123456789012"
  envs_folders = {
    Prod = { admin = "gcp-organization-admins@example.com" }
  }
  fast_features = {
    envs = true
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
  tenants = {
    empty = {
      admin_principal  = "group:gcp-devops@example.com"
      descriptive_name = "Empty GCS location"
      locations        = { gcs = "", kms = "us-east4" }
    }
    gnull = {
      admin_principal  = "group:gcp-devops@example.com"
      descriptive_name = "Null GCS location"
      locations        = { gcs = null, kms = "us-east4" }
    }
    lnull = {
      admin_principal  = "group:gcp-devops@example.com"
      descriptive_name = "Null locations"
      locations        = null
    }
    multi = {
      admin_principal  = "group:gcp-devops@example.com"
      descriptive_name = "Multi-region GCS location"
      locations        = { gcs = "US", kms = "us" }
    }
    omit = {
      admin_principal  = "group:gcp-devops@example.com"
      descriptive_name = "Omitted locations"
    }
    reg = {
      admin_principal  = "group:gcp-devops@example.com"
      descriptive_name = "Regional GCS location"
      locations        = { gcs = "us-central1", kms = "us-east4" }
    }
  }
}

# The stage declares no google-beta resource in its root module, so the run
# maps every provider explicitly to keep child modules on the mocks.
run "plan_tenant_gcs_locations" {
  command   = plan
  state_key = "plan_tenant_gcs_locations"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  assert {
    condition = local.gcs_locations == {
      empty = "us-east4"
      gnull = "us-east4"
      lnull = "us-east4"
      multi = "US"
      omit  = "us-east4"
      reg   = "us-central1"
    }
    error_message = "Expected null, empty, and omitted tenant GCS locations to fall back to regions.primary, and explicit locations to apply."
  }

  assert {
    condition = alltrue([
      for k, v in local.tenant_envs : alltrue([
        for bucket in [
          module.tenant-core-gcs[k].bucket,
          module.tenant-self-iac-gcs-outputs[k].bucket,
          module.tenant-self-iac-gcs-states[k].bucket,
        ] : bucket.location == local.gcs_locations[v.tenant]
      ])
    ])
    error_message = "Expected every tenant bucket to use the resolved tenant GCS location."
  }

  assert {
    condition = alltrue([
      for k, v in local.tenant_envs : alltrue([
        for bucket in [
          module.tenant-core-gcs[k].bucket,
          module.tenant-self-iac-gcs-outputs[k].bucket,
          module.tenant-self-iac-gcs-states[k].bucket,
        ] : bucket.storage_class == (v.tenant == "multi" ? "MULTI_REGIONAL" : "REGIONAL")
      ])
    ])
    error_message = "Expected tenant buckets to be REGIONAL unless the tenant sets a multi-region GCS location."
  }
}

run "plan_envs_folders_without_admin" {
  command   = plan
  state_key = "plan_envs_folders_without_admin"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    envs_folders = {
      Prod = {}
      Test = { admin = null }
    }
  }

  assert {
    condition     = toset(keys(module.branch-envs-folders)) == toset(["Prod", "Test"])
    error_message = "Expected envs_folders to plan cleanly when admin is omitted or null."
  }
}

run "ssm_cicd_rejected_in_il5" {
  command   = plan
  state_key = "ssm_cicd_rejected_in_il5"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    cicd_repositories = {
      networking = {
        name = "fast-networking"
        type = "ssm"
      }
    }
  }

  expect_failures = [
    var.cicd_repositories,
  ]
}

run "ssm_team_cicd_rejected_in_il4" {
  command   = plan
  state_key = "ssm_team_cicd_rejected_in_il4"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    assured_workloads = {
      regime   = "IL4"
      location = "us"
      folder   = "folders/123456789012"
    }
    regime_mapping = {
      IL4 = "il4"
    }
    team_folders = {
      alpha = {
        descriptive_name         = "Team Alpha"
        iam_by_principals        = {}
        impersonation_principals = []
        cicd = {
          name = "fast-team-alpha"
          type = "ssm"
        }
      }
    }
  }

  expect_failures = [
    var.team_folders,
  ]
}

run "ssm_cicd_in_fedramp_high" {
  command   = plan
  state_key = "ssm_cicd_in_fedramp_high"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    assured_workloads = {
      regime   = "FEDRAMP_HIGH"
      location = "us"
      folder   = "folders/123456789012"
    }
    regime_mapping = {
      FEDRAMP_HIGH = "frh"
    }
    automation = {
      outputs_bucket               = "test-outputs-bucket"
      project_id                   = "test-automation"
      project_number               = "123456789012"
      federated_identity_pool      = null
      federated_identity_providers = {}
      ssm_instance = {
        id       = "test-prod-ssm-instance"
        location = "us-central1"
      }
      service_accounts = {
        resman   = "resman@test-automation.iam.gserviceaccount.com"
        resman-r = "resman-r@test-automation.iam.gserviceaccount.com"
      }
    }
    cicd_repositories = {
      networking = {
        name   = "fast-networking"
        type   = "ssm"
        branch = "main"
      }
      security = {
        name   = "fast-security"
        type   = "ssm"
        branch = "main"
      }
    }
  }

  assert {
    condition = (
      length(module.branch-network-cicd-repo) == 1
      && length(module.branch-security-cicd-repo) == 1
    )
    error_message = "Expected SSM repository modules for networking and security in FEDRAMP_HIGH."
  }

  assert {
    condition = (
      module.branch-network-sa-cicd[0].email == "prod-resman-net-cicd-1@test-automation.iam.gserviceaccount.com"
      && module.branch-network-r-sa-cicd[0].email == "prod-resman-net-cicd-1r@test-automation.iam.gserviceaccount.com"
      && module.branch-security-sa-cicd[0].email == "prod-resman-sec-cicd-1@test-automation.iam.gserviceaccount.com"
      && module.branch-security-r-sa-cicd[0].email == "prod-resman-sec-cicd-1r@test-automation.iam.gserviceaccount.com"
    )
    error_message = "Expected Stage 1 CI/CD service accounts to follow prod-resman-<branch>-cicd-1 / -1r naming without deployment prefix."
  }

  assert {
    condition = (
      contains(keys(google_storage_bucket_object.workflows), "networking")
      && contains(keys(google_storage_bucket_object.workflows), "security")
      && contains(keys(google_storage_bucket_object.triggers), "networking")
      && contains(keys(google_storage_bucket_object.triggers), "security")
      && strcontains(local.cicd_workflows["networking"], "sha256sum -c -")
      && strcontains(local.cicd_workflows["networking"], "_TF_VERSION: 1.17.2")
      && strcontains(local.cicd_triggers["networking"], "eventType: pull_request")
      && strcontains(local.cicd_triggers["networking"], "includedGitRefs: \"^main$\"")
    )
    error_message = "Expected Cloud Build workflow and SSM trigger objects for networking and security."
  }
}

run "ssm_team_triggers_and_workflow" {
  command   = plan
  state_key = "ssm_team_triggers_and_workflow"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    assured_workloads = {
      regime   = "FEDRAMP_HIGH"
      location = "us"
      folder   = "folders/123456789012"
    }
    regime_mapping = {
      FEDRAMP_HIGH = "frh"
    }
    fast_features = {
      envs  = true
      teams = true
    }
    automation = {
      outputs_bucket               = "test-outputs-bucket"
      project_id                   = "test-automation"
      project_number               = "123456789012"
      federated_identity_pool      = null
      federated_identity_providers = {}
      ssm_instance = {
        id       = "test-prod-ssm-instance"
        location = "us-central1"
      }
      service_accounts = {
        resman   = "resman@test-automation.iam.gserviceaccount.com"
        resman-r = "resman-r@test-automation.iam.gserviceaccount.com"
      }
    }
    team_folders = {
      alpha = {
        descriptive_name         = "Team Alpha"
        iam_by_principals        = {}
        impersonation_principals = []
        cicd = {
          name   = "fast-team-alpha"
          type   = "ssm"
          branch = "release.1"
        }
      }
    }
  }

  assert {
    condition = (
      strcontains(local.team_cicd_triggers["alpha"], "eventType: push")
      && strcontains(local.team_cicd_triggers["alpha"], "includedGitRefs: \"^release.1$\"")
      && strcontains(local.team_cicd_workflows["alpha"], "sha256sum -c -")
    )
    error_message = "Expected team SSM triggers and SHA-256 verified workflow."
  }
}
