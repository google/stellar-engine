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
  cicd_repositories    = null
  kms_protection_level = null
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

run "default_il5_disables_ssm" {
  command   = plan
  state_key = "default_il5_disables_ssm"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
  }

  assert {
    condition     = length(local.ssm_repositories) == 0
    error_message = "Expected no SSM repositories by default in IL5."
  }

  assert {
    condition     = length(module.automation-tf-cicd-repo) == 0
    error_message = "Expected no SSM instance module when no SSM repositories are configured."
  }

  assert {
    condition     = output.automation.ssm_instance == null
    error_message = "Expected automation.ssm_instance output to be null when SSM is disabled."
  }
}

run "ssm_rejected_in_il4" {
  command   = plan
  state_key = "ssm_rejected_in_il4"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
  }

  variables {
    assured_workloads = {
      regime   = "IL4"
      location = "us-east4"
    }
    cicd_repositories = {
      bootstrap = {
        name = "fast-bootstrap"
        type = "ssm"
      }
    }
  }

  expect_failures = [
    var.cicd_repositories,
  ]
}

run "ssm_rejected_in_il5" {
  command   = plan
  state_key = "ssm_rejected_in_il5"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
  }

  variables {
    assured_workloads = {
      regime   = "IL5"
      location = "us-east4"
    }
    cicd_repositories = {
      bootstrap = {
        name = "fast-bootstrap"
        type = "ssm"
      }
    }
  }

  expect_failures = [
    var.cicd_repositories,
  ]
}

run "ssm_enabled_in_fedramp_high" {
  command   = plan
  state_key = "ssm_enabled_in_fedramp_high"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
  }

  variables {
    assured_workloads = {
      regime   = "FEDRAMP_HIGH"
      location = "us-east4"
    }
    cicd_repositories = {
      bootstrap = {
        name   = "fast-bootstrap"
        type   = "ssm"
        branch = "main"
      }
      resman = {
        name   = "fast-resman"
        type   = "ssm"
        branch = "main"
      }
    }
  }

  assert {
    condition     = length(module.automation-tf-cicd-repo) == 1
    error_message = "Expected one SSM instance module when SSM repositories are configured in FEDRAMP_HIGH."
  }

  assert {
    condition = (
      output.automation.ssm_instance.id == "test-prod-ssm-instance"
      && output.automation.ssm_instance.location == "us-central1"
      && output.automation.ssm_instance.branch_protection == {
        enabled                   = false
        minimum_approvals_count   = 1
        require_comments_resolved = true
        require_linear_history    = false
      }
    )
    error_message = "Expected default SSM instance metadata with branch protection."
  }

  assert {
    condition = (
      module.automation-tf-cicd-sa["bootstrap"].email == "prod-bootstrap-cicd-1@test-prod-iac-core-0.iam.gserviceaccount.com"
      && module.automation-tf-cicd-r-sa["bootstrap"].email == "prod-bootstrap-cicd-1r@test-prod-iac-core-0.iam.gserviceaccount.com"
      && module.automation-tf-cicd-sa["resman"].email == "prod-resman-cicd-1@test-prod-iac-core-0.iam.gserviceaccount.com"
      && module.automation-tf-cicd-r-sa["resman"].email == "prod-resman-cicd-1r@test-prod-iac-core-0.iam.gserviceaccount.com"
    )
    error_message = "Expected Stage 0 CI/CD service accounts to follow prod-<stage>-cicd-1 / -1r naming without deployment prefix."
  }

  assert {
    condition = (
      contains(keys(google_storage_bucket_object.workflows), "bootstrap")
      && contains(keys(google_storage_bucket_object.workflows), "resman")
      && contains(keys(google_storage_bucket_object.triggers), "bootstrap")
      && contains(keys(google_storage_bucket_object.triggers), "resman")
      && strcontains(local.cicd_triggers["bootstrap"], "includedGitRefs: \"^main$\"")
      && strcontains(local.cicd_triggers["bootstrap"], "_TF_PROVIDERS_FILE: 0-bootstrap-r-providers.tf")
    )
    error_message = "Expected Cloud Build workflow and SSM trigger objects for bootstrap and resman."
  }
}
