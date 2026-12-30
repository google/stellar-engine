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

mock_provider "google" {
  alias = "billing"
}

mock_provider "google-beta" {}

mock_provider "google-beta" {
  alias = "billing"
}

mock_provider "local" {}

mock_provider "time" {}

variables {
  alert_email = "admin@example.com"
  automation = {
    outputs_bucket = "test-bucket"
  }
  billing_account = {
    id = "000000-AAAAAA-000000"
  }
  envs_folders = {
    Prod = { admin = "group:prod-admins@example.com" }
  }
  folder_ids = {
    security = "folders/123456789012"
  }
  organization = {
    domain      = "example.com"
    id          = 123456789012
    customer_id = "C00000000"
  }
  prefix = "test"
  regions = {
    primary = "us-east4"
  }
  service_accounts = {
    data-platform-dev    = "dp-dev@example.iam.gserviceaccount.com"
    data-platform-prod   = "dp-prod@example.iam.gserviceaccount.com"
    project-factory-dev  = "pf-dev@example.iam.gserviceaccount.com"
    project-factory-prod = "pf-prod@example.iam.gserviceaccount.com"
  }
  tenant_accounts = {}
}

run "default_restricted_services_includes_six_il5_apis" {
  command   = plan
  state_key = "default_restricted_services_includes_six_il5_apis"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  override_resource {
    target          = module.vpc-sc[0].google_access_context_manager_service_perimeter.regular["default"]
    override_during = plan
    values = {
      id = "regular-perimeter-proved"
    }
  }

  variables {
    vpc_sc = {
      access_policy     = "987654321"
      perimeter_default = {}
    }
  }

  assert {
    condition     = length(module.vpc-sc[0].perimeters["default"].status[0].restricted_services) == 93
    error_message = "Default restricted-services.yaml must include all 93 VPC-SC services."
  }

  assert {
    condition = alltrue([
      for s in [
        "alloydb.googleapis.com",
        "bigquerydatapolicy.googleapis.com",
        "bigquerymigration.googleapis.com",
        "cloudtasks.googleapis.com",
        "datalineage.googleapis.com",
        "dataplex.googleapis.com",
      ] : contains(module.vpc-sc[0].perimeters["default"].status[0].restricted_services, s)
    ])
    error_message = "Default restricted-services.yaml must include all 6 added IL5 VPC-SC services."
  }

  assert {
    condition     = module.vpc-sc[0].perimeters["default"].id == "regular-perimeter-proved"
    error_message = "Default ignore_resource_changes = false must instantiate regular[\"default\"]."
  }
}

run "dry_run_spec_additional_restricted_services_merges_and_deduplicates" {
  command   = plan
  state_key = "dry_run_spec_additional_restricted_services_merges_and_deduplicates"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  variables {
    vpc_sc = {
      access_policy = "987654321"
      perimeter_default = {
        dry_run_spec = {
          additional_restricted_services = [
            "pubsub.googleapis.com",
            "workflows.googleapis.com",
          ]
        }
      }
    }
  }

  assert {
    condition     = module.vpc-sc[0].perimeters["default"].use_explicit_dry_run_spec == true
    error_message = "Setting additional_restricted_services must enable use_explicit_dry_run_spec."
  }

  assert {
    condition     = length(module.vpc-sc[0].perimeters["default"].status[0].restricted_services) == 93
    error_message = "Enforced status must retain the 93 baseline services unchanged."
  }

  assert {
    condition     = !contains(module.vpc-sc[0].perimeters["default"].status[0].restricted_services, "workflows.googleapis.com")
    error_message = "Enforced status must not include dry-run additional_restricted_services."
  }

  assert {
    condition     = length(module.vpc-sc[0].perimeters["default"].spec[0].restricted_services) == 94
    error_message = "Dry-run spec must merge additional_restricted_services with distinct deduplication."
  }

  assert {
    condition     = contains(module.vpc-sc[0].perimeters["default"].spec[0].restricted_services, "workflows.googleapis.com")
    error_message = "Dry-run spec must include the newly added service."
  }

  assert {
    condition     = contains(module.vpc-sc[0].perimeters["default"].spec[0].restricted_services, "cloudtasks.googleapis.com")
    error_message = "Dry-run spec must keep baseline restricted services when using additional_restricted_services."
  }
}

run "rejects_both_restricted_services_and_additional_restricted_services" {
  command   = plan
  state_key = "rejects_both_restricted_services_and_additional_restricted_services"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  variables {
    vpc_sc = {
      access_policy = "987654321"
      perimeter_default = {
        dry_run_spec = {
          restricted_services            = ["storage.googleapis.com"]
          additional_restricted_services = ["workflows.googleapis.com"]
        }
      }
    }
  }

  expect_failures = [var.vpc_sc]
}

run "rejects_empty_additional_restricted_services" {
  command   = plan
  state_key = "rejects_empty_additional_restricted_services"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  variables {
    vpc_sc = {
      access_policy = "987654321"
      perimeter_default = {
        dry_run_spec = {
          additional_restricted_services = []
        }
      }
    }
  }

  expect_failures = [var.vpc_sc]
}

run "ignore_resource_changes_uses_additive_perimeter" {
  command   = plan
  state_key = "ignore_resource_changes_uses_additive_perimeter"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  override_resource {
    target          = module.vpc-sc[0].google_access_context_manager_service_perimeter.additive["default"]
    override_during = plan
    values = {
      id = "additive-perimeter-proved"
    }
  }

  variables {
    vpc_sc = {
      access_policy = "987654321"
      perimeter_default = {
        ignore_resource_changes = true
      }
    }
  }

  assert {
    condition     = module.vpc-sc[0].perimeters["default"].id == "additive-perimeter-proved"
    error_message = "Setting ignore_resource_changes = true must instantiate additive[\"default\"]."
  }
}

run "factories_config_perimeters_loads_yaml_alongside_default" {
  command   = plan
  state_key = "factories_config_perimeters_loads_yaml_alongside_default"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  variables {
    factories_config = {
      vpc_sc = {
        perimeters = "tests/fixtures/perimeters"
      }
    }
    vpc_sc = {
      access_policy     = "987654321"
      perimeter_default = {}
    }
  }

  assert {
    condition     = toset(keys(module.vpc-sc[0].perimeters)) == toset(["default", "secondary"])
    error_message = "factories_config.vpc_sc.perimeters must load YAML perimeters alongside default."
  }

  assert {
    condition     = contains(module.vpc-sc[0].perimeters["secondary"].status[0].restricted_services, "storage.googleapis.com")
    error_message = "YAML factory perimeter must preserve configured restricted_services."
  }
}

run "factories_config_perimeters_works_without_perimeter_default" {
  command   = plan
  state_key = "factories_config_perimeters_works_without_perimeter_default"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  variables {
    factories_config = {
      vpc_sc = {
        perimeters = "tests/fixtures/perimeters"
      }
    }
    vpc_sc = {
      access_policy = "987654321"
    }
  }

  assert {
    condition     = length(module.vpc-sc) == 1
    error_message = "Setting factories_config.vpc_sc.perimeters must enable module.vpc-sc even when perimeter_default is null."
  }

  assert {
    condition     = toset(keys(module.vpc-sc[0].perimeters)) == toset(["secondary"])
    error_message = "Standalone perimeter factory must create only YAML-defined perimeters."
  }

  assert {
    condition     = output.vpc_sc_perimeter_default == null
    error_message = "vpc_sc_perimeter_default output must be null when perimeter_default is omitted."
  }
}

run "disabled_vpc_sc_keeps_module_count_zero" {
  command   = plan
  state_key = "disabled_vpc_sc_keeps_module_count_zero"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  assert {
    condition     = length(module.vpc-sc) == 0
    error_message = "Omitting both perimeter_default and factories_config.vpc_sc.perimeters must disable module.vpc-sc."
  }
}
