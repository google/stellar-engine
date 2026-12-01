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
mock_provider "time" {}

variables {
  billing_account      = null
  billing_linkage_mode = "external_gate"
  environment_folders = {
    dev = "folders/100000000001"
  }
  factories_config = {
    tenants_data_path = null
  }
  kms_keys = {
    us-east4-tenant = (
      "projects/sec-0/locations/us-east4/keyRings/t/cryptoKeys/k"
    )
  }
  prefix = "se"
}

# Phase 1: Create project shell with billing_enabled = false while holding
# billable service enablement and project configuration until billing links.
run "apply_external_gate_phase1_shell_only" {
  command = apply

  override_resource {
    target = module.project-factory.module.folder-2["dev/gated"].google_folder.folder[0]
    values = {
      id   = "folders/900000000010"
      name = "folders/900000000010"
    }
  }

  override_resource {
    target = google_project.tenant_project_shells["dev/gated/app-0"]
    values = {
      name   = "Gated Dev App 0"
      number = "100000000010"
    }
  }

  variables {
    tenants = {
      gated = {
        descriptive_name = "Gated Dev"
        environment      = "dev"
        lifecycle_state  = "active"
        projects = {
          app-0 = {
            billing_enabled  = false
            descriptive_name = "Gated Dev App 0"
            services         = ["logging.googleapis.com"]
          }
        }
      }
    }
  }

  assert {
    condition = (
      contains(
        keys(google_project.tenant_project_shells),
        "dev/gated/app-0"
      ) &&
      length(keys(module.tenant-projects)) == 0 &&
      output.tenant_projects["dev/gated/app-0"] == "se-dev-gated-app-0" &&
      output.tenant_project_numbers["dev/gated/app-0"] == "100000000010"
    )
    error_message = "Expected phase 1 to apply only the project shell."
  }
}

# Phase 2: After external billing linkage, flip billing_enabled to true so
# modules/project adopts the existing shell through project_reuse.
run "apply_external_gate_phase2_billing_linked_reuses_shell" {
  command = apply

  override_resource {
    target = module.project-factory.module.folder-2["dev/gated"].google_folder.folder[0]
    values = {
      id   = "folders/900000000010"
      name = "folders/900000000010"
    }
  }

  override_resource {
    target = google_project.tenant_project_shells["dev/gated/app-0"]
    values = {
      name   = "Gated Dev App 0"
      number = "100000000010"
    }
  }

  variables {
    tenants = {
      gated = {
        descriptive_name = "Gated Dev"
        environment      = "dev"
        lifecycle_state  = "active"
        projects = {
          app-0 = {
            billing_enabled  = true
            descriptive_name = "Gated Dev App 0"
            services         = ["logging.googleapis.com"]
          }
        }
      }
    }
  }

  assert {
    condition = (
      contains(
        keys(google_project.tenant_project_shells),
        "dev/gated/app-0"
      ) &&
      contains(keys(module.tenant-projects), "dev/gated/app-0") &&
      output.tenant_projects["dev/gated/app-0"] == "se-dev-gated-app-0" &&
      output.tenant_project_numbers["dev/gated/app-0"] == "100000000010"
    )
    error_message = "Expected phase 2 to adopt the shell via project_reuse."
  }
}

# Phase 3: BigQuery CMEK per-instance time_sleep trigger and logging data source
# resolve exact service account members after module.tenant-projects completes.
run "apply_bq_cmek_per_instance_sleep_and_logging_depends_on" {
  command = apply

  override_resource {
    target = module.project-factory.module.folder-2["dev/gated"].google_folder.folder[0]
    values = {
      id   = "folders/900000000010"
      name = "folders/900000000010"
    }
  }

  override_resource {
    target = google_project.tenant_project_shells["dev/gated/data-0"]
    values = {
      name   = "Gated Dev Data 0"
      number = "100000000011"
    }
  }

  override_data {
    target = data.google_bigquery_default_service_account.tenant_bq["dev/gated/data-0"]
    values = {
      email  = "bq-100000000011@bigquery-encryption.iam.gserviceaccount.com"
      member = "serviceAccount:bq-100000000011@bigquery-encryption.iam.gserviceaccount.com"
    }
  }

  override_data {
    target = data.google_logging_project_settings.tenant_logging["se-dev-gated-data-0"]
    values = {
      kms_service_account_id = "service-100000000011@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }

  override_data {
    target = data.google_project.tenant_logging["se-dev-gated-data-0"]
    values = {
      number = "100000000011"
    }
  }

  override_resource {
    target = module.tenant-logging-folder-sinks["dev/gated"].google_logging_folder_sink.sink["se-dev-gated-log-bucket"]
    values = {
      writer_identity = "serviceAccount:service-org-123456789012@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }

  override_resource {
    target = module.tenant-logging-folder-sinks["dev/gated"].google_logging_folder_sink.sink["se-dev-gated-siem-tier1"]
    values = {
      writer_identity = "serviceAccount:service-org-123456789012@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }

  variables {
    logging = {
      project_id = "se-dev-gated-data-0"
    }
    tenants = {
      gated = {
        descriptive_name = "Gated Dev"
        environment      = "dev"
        lifecycle_state  = "active"
        logging = {
          enabled        = true
          bucket_kms_key = "us-east4-tenant"
          location       = "us-east4"
          retention_days = 90
          siem_pubsub = {
            enabled  = true
            location = "us-east4"
            subscribers = [
              "serviceAccount:siem-reader@sec-0.iam.gserviceaccount.com",
            ]
          }
        }
        projects = {
          data-0 = {
            billing_enabled  = true
            descriptive_name = "Gated Dev Data 0"
            services = [
              "bigquery.googleapis.com",
              "logging.googleapis.com",
            ]
            kms_services = {
              "bigquery.googleapis.com" = ["us-east4-tenant"]
            }
          }
        }
      }
    }
  }

  assert {
    condition = (
      time_sleep.tenant_bq_sa_propagation["dev/gated/data-0"].create_duration == "60s" &&
      time_sleep.tenant_bq_sa_propagation["dev/gated/data-0"].triggers["sa_email"] == (
        "bq-100000000011@bigquery-encryption.iam.gserviceaccount.com"
      ) &&
      google_kms_crypto_key_iam_member.tenant_bigquery_cmek["dev/gated/data-0/0"].member == (
        "serviceAccount:bq-100000000011@bigquery-encryption.iam.gserviceaccount.com"
      ) &&
      google_kms_crypto_key_iam_member.tenant_log_bucket_cmek[
        "se-dev-gated-data-0|projects/sec-0/locations/us-east4/keyRings/t/cryptoKeys/k"
        ].member == (
        "serviceAccount:service-100000000011@gcp-sa-logging.iam.gserviceaccount.com"
      ) &&
      google_kms_crypto_key_iam_member.tenant_siem_pubsub_cmek[
        "se-dev-gated-data-0|projects/sec-0/locations/us-east4/keyRings/t/cryptoKeys/k"
        ].member == (
        "serviceAccount:service-100000000011@gcp-sa-pubsub.iam.gserviceaccount.com"
      )
    )
    error_message = "Expected per-instance BQ sleep trigger and tenant logging CMEK member after project apply."
  }
}
