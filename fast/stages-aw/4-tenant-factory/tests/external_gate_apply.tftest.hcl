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
