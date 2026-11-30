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
  cicd_repositories = {
    data_platform_dev = {
      branch = "dev"
      name   = "test-dp-dev"
      type   = "sourcerepo"
    }
    data_platform_prod = {
      branch = "main"
      name   = "test-dp-prod"
      type   = "sourcerepo"
    }
    gcve_dev = {
      branch = "dev"
      name   = "test-gcve-dev"
      type   = "sourcerepo"
    }
    gcve_prod = {
      branch = "main"
      name   = "test-gcve-prod"
      type   = "sourcerepo"
    }
    gke_dev = {
      branch = "dev"
      name   = "test-gke-dev"
      type   = "sourcerepo"
    }
    gke_prod = {
      branch = "main"
      name   = "test-gke-prod"
      type   = "sourcerepo"
    }
    networking = {
      branch = "main"
      name   = "test-networking"
      type   = "sourcerepo"
    }
    project_factory_dev = {
      branch = "dev"
      name   = "test-pf-dev"
      type   = "sourcerepo"
    }
    project_factory_prod = {
      branch = "main"
      name   = "test-pf-prod"
      type   = "sourcerepo"
    }
    security = {
      branch = "main"
      name   = "test-security"
      type   = "sourcerepo"
    }
  }
  common_services_folder = "folders/123456789012"
  envs_folders = {
    Prod = { admin = "gcp-organization-admins@example.com" }
  }
  fast_features = {
    data_platform   = true
    envs            = true
    gcve            = true
    gke             = true
    project_factory = true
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
      descriptive_name         = "Alpha team"
      iam_by_principals        = {}
      impersonation_principals = []
      cicd = {
        branch            = "main"
        identity_provider = null
        name              = "test-team-alpha"
        type              = "sourcerepo"
      }
    }
  }
}

run "plan_sourcerepo_cicd_triggers" {
  command = plan

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  assert {
    condition = (
      length(module.branch-dp-dev-cicd-repo) == 1
      && length(module.branch-dp-prod-cicd-repo) == 1
      && length(module.branch-gcve-dev-cicd-repo) == 1
      && length(module.branch-gcve-prod-cicd-repo) == 1
      && length(module.branch-gke-dev-cicd-repo) == 1
      && length(module.branch-gke-prod-cicd-repo) == 1
      && length(module.branch-network-cicd-repo) == 1
      && length(module.branch-pf-dev-cicd-repo) == 1
      && length(module.branch-pf-prod-cicd-repo) == 1
      && length(module.branch-security-cicd-repo) == 1
      && length(module.branch-teams-team-cicd-repo) == 1
    )
    error_message = "Expected all 11 sourcerepo CI/CD modules across 1-resman to plan cleanly."
  }
}
