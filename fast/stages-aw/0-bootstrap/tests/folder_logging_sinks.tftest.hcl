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

run "folder_logging_sinks_skip_org_only_workspace_sink" {
  command   = plan
  state_key = "folder_logging_sinks_skip_org_only_workspace_sink"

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
      logging_sinks = false
    }
  }

  assert {
    condition     = !contains(keys(local.active_log_sinks), "workspace-audit-logs")
    error_message = "Expected workspace-audit-logs to be skipped when deploy_org_resources.logging_sinks = false."
  }

  assert {
    condition     = !contains(keys(module.log-export-logbucket), "workspace-audit-logs")
    error_message = "Expected workspace-audit-logs logging bucket not to be created in folder sink mode."
  }

  assert {
    condition = (
      contains(keys(local.all_logging_sinks), "audit-logs") &&
      contains(keys(local.all_logging_sinks), "vpc-sc") &&
      contains(keys(local.all_logging_sinks), "empty-audit-logs")
    )
    error_message = "Expected non-org-only audit sinks to remain active in folder sink mode."
  }
}

run "org_logging_sinks_keep_workspace_sink" {
  command   = plan
  state_key = "org_logging_sinks_keep_workspace_sink"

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
      logging_sinks = true
    }
  }

  assert {
    condition     = contains(keys(local.active_log_sinks), "workspace-audit-logs")
    error_message = "Expected workspace-audit-logs to remain active when deploy_org_resources.logging_sinks = true."
  }

  assert {
    condition     = contains(keys(module.log-export-logbucket), "workspace-audit-logs")
    error_message = "Expected workspace-audit-logs logging bucket to remain created in org sink mode."
  }
}
