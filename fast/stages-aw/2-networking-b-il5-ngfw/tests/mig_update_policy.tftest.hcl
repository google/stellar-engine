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
mock_provider "external" {}
mock_provider "local" {}
mock_provider "random" {}
mock_provider "time" {}
mock_provider "tls" {}

override_data {
  target = data.external.openssl
  values = {
    result = {
      hash = "$5$testsalt$testhashvalue"
    }
  }
}

variables {
  alert_email     = "admin@example.com"
  automation      = { outputs_bucket = "test-bucket" }
  billing_account = { id = "000000-AAAAAA-000000" }
  cidrs = {
    healthchecks = ["35.191.0.0/16", "130.211.0.0/22"]
    iap          = ["35.235.240.0/20"]
  }
  envs_folders = {}
  folder_ids   = { networking = "folders/123456789012" }
  organization = { domain = "example.com", id = 123456789012, customer_id = "C00000000" }
  prefix       = "test"
  regions      = { primary = "us-east4" }
  subnets = {
    landing = [{ name = "landing-default", ip_cidr_range = "10.64.0.0/24", region = "us-east4" }]
    dmz     = [{ name = "dmz-default", ip_cidr_range = "10.64.128.0/24", region = "us-east4" }]
    mgmt    = [{ name = "mgmt-default", ip_cidr_range = "10.64.129.0/24", region = "us-east4" }]
  }
  tenant_accounts = {}
}

run "defaults_preserve_legacy_update_policy" {
  command   = plan
  state_key = "defaults_preserve_legacy_update_policy"

  override_module {
    target = module.vdss-host-project
    outputs = {
      id         = "test-net-vdss-host"
      name       = "test-net-vdss-host"
      number     = "123456789012"
      project_id = "test-net-vdss-host"
      service_agents = {
        compute       = { iam_email = "serviceAccount:service-123456789012@compute-system.iam.gserviceaccount.com" }
        secretmanager = { iam_email = "serviceAccount:service-123456789012@gcp-sa-secretmanager.iam.gserviceaccount.com" }
      }
      tag_values = {}
    }
  }

  override_data {
    target          = data.google_compute_zones.available
    override_during = plan
    values = {
      names = ["us-east4-a", "us-east4-b", "us-east4-c"]
    }
  }

  assert {
    condition = (
      local._ngfw_mig_update_policies["primary"].type == "PROACTIVE" &&
      local._ngfw_mig_update_policies["primary"].minimal_action == "REPLACE" &&
      local._ngfw_mig_update_policies["primary"].min_ready_sec == 300 &&
      local._ngfw_mig_update_policies["primary"].max_surge.fixed == length(local.nva_zones["primary"]) &&
      local._ngfw_mig_update_policies["primary"].max_surge.fixed == 2 &&
      local._ngfw_mig_update_policies["primary"].max_unavailable.fixed == 0 &&
      local._ngfw_mig_update.most_disruptive_action == null &&
      local._ngfw_mig_update.replacement_method == null &&
      local._ngfw_mig_update.max_surge_fixed == null &&
      local._ngfw_mig_zones_valid["primary"]
    )
    error_message = "Default NGFW MIG update policy must preserve legacy PROACTIVE REPLACE and 2-zone surge."
  }
}

run "opportunistic_greenfield_plan_passes_through" {
  command   = plan
  state_key = "opportunistic_greenfield_plan_passes_through"

  variables {
    ngfw_mig_update_policy = {
      type                   = "OPPORTUNISTIC"
      minimal_action         = "REFRESH"
      most_disruptive_action = "RESTART"
      replacement_method     = null
      min_ready_sec          = 600
      max_surge_fixed        = 4
      max_unavailable_fixed  = 0
    }
  }

  assert {
    condition = (
      local._ngfw_mig_update_policies["primary"].type == "OPPORTUNISTIC" &&
      local._ngfw_mig_update_policies["primary"].minimal_action == "REFRESH" &&
      local._ngfw_mig_update_policies["primary"].most_disruptive_action == "RESTART" &&
      local._ngfw_mig_update_policies["primary"].replacement_method == null &&
      local._ngfw_mig_update_policies["primary"].min_ready_sec == 600 &&
      local._ngfw_mig_update_policies["primary"].max_surge.fixed == 4 &&
      local._ngfw_mig_update_policies["primary"].max_unavailable.fixed == 0
    )
    error_message = "OPPORTUNISTIC update policy must pass all fields through on greenfield plan."
  }
}

run "recreate_greenfield_plan_passes_through" {
  command   = plan
  state_key = "recreate_greenfield_plan_passes_through"

  variables {
    ngfw_mig_update_policy = {
      replacement_method    = "RECREATE"
      max_surge_fixed       = 0
      max_unavailable_fixed = 2
    }
  }

  assert {
    condition = (
      local._ngfw_mig_update_policies["primary"].type == "PROACTIVE" &&
      local._ngfw_mig_update_policies["primary"].minimal_action == "REPLACE" &&
      local._ngfw_mig_update_policies["primary"].min_ready_sec == 300 &&
      local._ngfw_mig_update_policies["primary"].replacement_method == "RECREATE" &&
      local._ngfw_mig_update_policies["primary"].max_surge.fixed == 0 &&
      local._ngfw_mig_update_policies["primary"].max_unavailable.fixed == 2
    )
    error_message = "RECREATE policy must pass through while keeping unset defaults."
  }
}

run "rejects_invalid_update_type" {
  command   = plan
  state_key = "rejects_invalid_update_type"
  variables {
    ngfw_mig_update_policy = { type = "ROLLING" }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_invalid_minimal_action" {
  command   = plan
  state_key = "rejects_invalid_minimal_action"
  variables {
    ngfw_mig_update_policy = { minimal_action = "REBOOT" }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_invalid_most_disruptive_action" {
  command   = plan
  state_key = "rejects_invalid_most_disruptive_action"
  variables {
    ngfw_mig_update_policy = { most_disruptive_action = "DELETE" }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_empty_most_disruptive_action" {
  command   = plan
  state_key = "rejects_empty_most_disruptive_action"
  variables {
    ngfw_mig_update_policy = { most_disruptive_action = "" }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_most_disruptive_below_minimal" {
  command   = plan
  state_key = "rejects_most_disruptive_below_minimal"
  variables {
    ngfw_mig_update_policy = {
      minimal_action         = "REPLACE"
      most_disruptive_action = "RESTART"
    }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_invalid_replacement_method" {
  command   = plan
  state_key = "rejects_invalid_replacement_method"
  variables {
    ngfw_mig_update_policy = { replacement_method = "SWAP" }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_empty_replacement_method" {
  command   = plan
  state_key = "rejects_empty_replacement_method"
  variables {
    ngfw_mig_update_policy = { replacement_method = "" }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_min_ready_sec_above_limit" {
  command   = plan
  state_key = "rejects_min_ready_sec_above_limit"
  variables {
    ngfw_mig_update_policy = { min_ready_sec = 3601 }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_fractional_max_surge" {
  command   = plan
  state_key = "rejects_fractional_max_surge"
  variables {
    ngfw_mig_update_policy = { max_surge_fixed = 2.5 }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_negative_max_unavailable" {
  command   = plan
  state_key = "rejects_negative_max_unavailable"
  variables {
    ngfw_mig_update_policy = { max_unavailable_fixed = -1 }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_surge_below_zone_count" {
  command   = plan
  state_key = "rejects_surge_below_zone_count"
  variables {
    ngfw_mig_update_policy = { max_surge_fixed = 1 }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_unavailable_below_zone_count" {
  command   = plan
  state_key = "rejects_unavailable_below_zone_count"
  variables {
    ngfw_mig_update_policy = { max_unavailable_fixed = 1 }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_zero_surge_and_unavailable" {
  command   = plan
  state_key = "rejects_zero_surge_and_unavailable"
  variables {
    ngfw_mig_update_policy = {
      max_surge_fixed       = 0
      max_unavailable_fixed = 0
    }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_recreate_with_surge" {
  command   = plan
  state_key = "rejects_recreate_with_surge"
  variables {
    ngfw_mig_update_policy = {
      replacement_method    = "RECREATE"
      max_unavailable_fixed = 2
    }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}

run "rejects_recreate_without_unavailable" {
  command   = plan
  state_key = "rejects_recreate_without_unavailable"
  variables {
    ngfw_mig_update_policy = {
      replacement_method = "RECREATE"
      max_surge_fixed    = 0
    }
  }
  expect_failures = [var.ngfw_mig_update_policy]
}
