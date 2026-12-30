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
    app = {
      admin_principal  = "group:gcp-devops@example.com"
      descriptive_name = "Application tenant"
      locations        = { gcs = "us-east4", kms = "us-east4" }
    }
    ext = {
      admin_principal  = "group:gcp-ext-tenant@example.com"
      descriptive_name = "External tenant"
      locations        = { gcs = "us-east4", kms = "us-east4" }
    }
  }
}

run "disabled_by_default_plans_no_folder_org_policies" {
  command   = plan
  state_key = "disabled_by_default_plans_no_folder_org_policies"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  assert {
    condition     = length(terraform_data.folder_org_policy_validation) == 0
    error_message = "Expected no folder org policy validation resource when the factories are disabled."
  }

  assert {
    condition = alltrue(concat(
      [for k, v in local.folder_org_policy_paths.envs : v == null],
      [for k, v in local.folder_org_policy_paths.tenants : v == null]
    ))
    error_message = "Expected every folder org policy factory path to be null by default."
  }

  assert {
    condition = alltrue(concat(
      [for k, v in module.branch-envs-folders : length(v.organization_policies_ids) == 0],
      [for k, v in module.tenant-top-folders : length(v.organization_policies_ids) == 0]
    ))
    error_message = "Expected zero org policies on environment and tenant folders by default."
  }
}

run "env_folder_factory_attaches_policies" {
  command   = plan
  state_key = "env_folder_factory_attaches_policies"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        envs = "tests/fixtures/folder-org-policies/valid/envs"
      }
    }
  }

  assert {
    condition     = length(terraform_data.folder_org_policy_validation) == 1
    error_message = "Expected the folder org policy validation resource when a factory path is set."
  }

  assert {
    condition     = local.folder_org_policy_paths.envs["Prod"] == "tests/fixtures/folder-org-policies/valid/envs/prod"
    error_message = "Expected the Prod environment folder to read the lowercased prod subdirectory."
  }

  assert {
    condition = (
      toset(keys(module.branch-envs-folders["Prod"].organization_policies_ids)) ==
      toset(["compute.managed.disableNonFIPSMachineTypes", "compute.managed.vmCanIpForward"])
    )
    error_message = "Expected the Prod environment folder to receive the factory policies, including the dry-run managed constraint."
  }

  assert {
    condition = alltrue([
      for k, v in module.tenant-top-folders : length(v.organization_policies_ids) == 0
    ])
    error_message = "Expected the environment factory to leave tenant folders unchanged."
  }
}

run "tenant_folder_factory_attaches_matching_tenant_only" {
  command   = plan
  state_key = "tenant_folder_factory_attaches_matching_tenant_only"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        tenants = "tests/fixtures/folder-org-policies/valid/tenants"
      }
    }
  }

  assert {
    condition = (
      toset(keys(module.tenant-top-folders["Prod-app"].organization_policies_ids)) ==
      toset(["gcp.restrictServiceUsage", "iam.workloadIdentityPoolAwsAccounts"])
    )
    error_message = "Expected the Prod-app tenant folder to receive the prod-app factory policies."
  }

  assert {
    condition     = length(module.tenant-top-folders["Prod-ext"].organization_policies_ids) == 0
    error_message = "Expected tenant folders without a factory subdirectory to receive no policies."
  }

  assert {
    condition     = length(module.branch-envs-folders["Prod"].organization_policies_ids) == 0
    error_message = "Expected the tenant factory to leave environment folders unchanged."
  }
}

run "tenant_inline_org_policies_apply_to_every_env_folder" {
  command   = plan
  state_key = "tenant_inline_org_policies_apply_to_every_env_folder"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    envs_folders = {
      Prod = {}
      Test = {}
    }
    tenants = {
      app = {
        admin_principal  = "group:gcp-devops@example.com"
        descriptive_name = "Application tenant"
        locations        = { gcs = "us-east4", kms = "us-east4" }
        org_policies = {
          "iam.workloadIdentityPoolAwsAccounts" = {
            inherit_from_parent = false
            rules               = [{ deny = { all = true } }]
          }
        }
      }
      ext = {
        admin_principal  = "group:gcp-ext-tenant@example.com"
        descriptive_name = "External tenant"
        locations        = { gcs = "us-east4", kms = "us-east4" }
      }
    }
  }

  assert {
    condition     = length(terraform_data.folder_org_policy_validation) == 1
    error_message = "Expected inline tenant org policies to enable plan-time validation."
  }

  assert {
    condition = alltrue([
      for k in ["Prod-app", "Test-app"] :
      toset(keys(module.tenant-top-folders[k].organization_policies_ids)) == toset(["iam.workloadIdentityPoolAwsAccounts"])
    ])
    error_message = "Expected inline tenant org policies on every environment folder of the tenant."
  }

  assert {
    condition = alltrue([
      for k in ["Prod-ext", "Test-ext"] :
      length(module.tenant-top-folders[k].organization_policies_ids) == 0
    ])
    error_message = "Expected tenants without inline org policies to receive none."
  }
}

run "folder_mode_keeps_folder_scoped_factories" {
  command   = plan
  state_key = "folder_mode_keeps_folder_scoped_factories"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    deploy_org_resources = {
      audit_config            = false
      custom_roles            = false
      iam                     = false
      logging_settings        = false
      logging_sinks           = false
      org_policies            = false
      workforce_identity_pool = false
    }
    factories_config = {
      folder_org_policies = {
        envs    = "tests/fixtures/folder-org-policies/valid/envs"
        tenants = "tests/fixtures/folder-org-policies/valid/tenants"
      }
    }
  }

  assert {
    condition = (
      length(module.branch-envs-folders["Prod"].organization_policies_ids) == 2 &&
      length(module.tenant-top-folders["Prod-app"].organization_policies_ids) == 2
    )
    error_message = "Expected folder-scoped factories to apply when deploy_org_resources disables organization-level resources."
  }
}

run "invalid_factory_path_rejected" {
  command   = plan
  state_key = "invalid_factory_path_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        envs = "tests/fixtures/folder-org-policies/missing"
      }
    }
  }

  expect_failures = [var.factories_config]
}

run "unknown_folder_subdirectory_rejected" {
  command   = plan
  state_key = "unknown_folder_subdirectory_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        envs = "tests/fixtures/folder-org-policies/unknown-folder/envs"
      }
    }
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}

run "aw_internal_constraint_in_factory_rejected" {
  command   = plan
  state_key = "aw_internal_constraint_in_factory_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        tenants = "tests/fixtures/folder-org-policies/aw-internal/tenants"
      }
    }
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}

run "aw_internal_constraint_inline_rejected" {
  command   = plan
  state_key = "aw_internal_constraint_inline_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    tenants = {
      app = {
        admin_principal  = "group:gcp-devops@example.com"
        descriptive_name = "Application tenant"
        locations        = { gcs = "us-east4", kms = "us-east4" }
        org_policies = {
          "dry_run:sql.restrictNoncompliantResourceCreation" = {
            rules = [{ enforce = false }]
          }
        }
      }
    }
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}

run "ineligible_dry_run_constraint_rejected" {
  command   = plan
  state_key = "ineligible_dry_run_constraint_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        tenants = "tests/fixtures/folder-org-policies/ineligible-dry-run/tenants"
      }
    }
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}

run "placeholder_in_factory_rejected" {
  command   = plan
  state_key = "placeholder_in_factory_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        tenants = "tests/fixtures/folder-org-policies/placeholder/tenants"
      }
    }
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}

run "placeholder_inline_rejected" {
  command   = plan
  state_key = "placeholder_inline_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    tenants = {
      app = {
        admin_principal  = "group:gcp-devops@example.com"
        descriptive_name = "Application tenant"
        locations        = { gcs = "us-east4", kms = "us-east4" }
        org_policies = {
          "iam.workloadIdentityPoolProviders" = {
            rules = [{ allow = { values = ["https://<ALLOWED_DOMAIN>"] } }]
          }
        }
      }
    }
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}

run "explicit_null_factory_and_tenant_policies_plan_zero" {
  command   = plan
  state_key = "explicit_null_factory_and_tenant_policies_plan_zero"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = null
    }
    tenants = {
      app = {
        admin_principal  = "group:gcp-devops@example.com"
        descriptive_name = "Application tenant"
        locations        = { gcs = "us-east4", kms = "us-east4" }
        org_policies     = null
      }
      ext = {
        admin_principal  = "group:gcp-ext-tenant@example.com"
        descriptive_name = "External tenant"
        locations        = { gcs = "us-east4", kms = "us-east4" }
      }
    }
  }

  assert {
    condition     = length(terraform_data.folder_org_policy_validation) == 0
    error_message = "Expected zero validation resources when folder_org_policies and tenant org_policies are null."
  }

  assert {
    condition = alltrue(concat(
      [for k, v in local.folder_org_policy_paths.envs : v == null],
      [for k, v in local.folder_org_policy_paths.tenants : v == null]
    ))
    error_message = "Expected null folder org policy paths when folder_org_policies is null."
  }

  assert {
    condition = alltrue(concat(
      [for k, v in module.branch-envs-folders : length(v.organization_policies_ids) == 0],
      [for k, v in module.tenant-top-folders : length(v.organization_policies_ids) == 0]
    ))
    error_message = "Expected zero org policies when folder_org_policies and tenant org_policies are null."
  }
}

run "explicit_null_tenant_org_policies_with_factory_enabled" {
  command   = plan
  state_key = "explicit_null_tenant_org_policies_with_factory_enabled"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        envs    = null
        tenants = "tests/fixtures/folder-org-policies/valid/tenants"
      }
    }
    tenants = {
      app = {
        admin_principal  = "group:gcp-devops@example.com"
        descriptive_name = "Application tenant"
        locations        = { gcs = "us-east4", kms = "us-east4" }
        org_policies     = null
      }
      ext = {
        admin_principal  = "group:gcp-ext-tenant@example.com"
        descriptive_name = "External tenant"
        locations        = { gcs = "us-east4", kms = "us-east4" }
        org_policies     = null
      }
    }
  }

  assert {
    condition = (
      toset(keys(module.tenant-top-folders["Prod-app"].organization_policies_ids)) ==
      toset(["gcp.restrictServiceUsage", "iam.workloadIdentityPoolAwsAccounts"])
    )
    error_message = "Expected null inline tenant org_policies to keep factory policies working."
  }

  assert {
    condition     = length(module.tenant-top-folders["Prod-ext"].organization_policies_ids) == 0
    error_message = "Expected tenant with null inline org_policies and no factory folder to have zero policies."
  }
}

run "empty_env_factory_path_rejected" {
  command   = plan
  state_key = "empty_env_factory_path_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        envs = ""
      }
    }
  }

  expect_failures = [var.factories_config]
}

run "empty_tenant_factory_path_rejected" {
  command   = plan
  state_key = "empty_tenant_factory_path_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        tenants = ""
      }
    }
  }

  expect_failures = [var.factories_config]
}

run "whitespace_env_factory_path_rejected" {
  command   = plan
  state_key = "whitespace_env_factory_path_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        envs = "   "
      }
    }
  }

  expect_failures = [var.factories_config]
}

run "malformed_yaml_factory_rejected" {
  command   = plan
  state_key = "malformed_yaml_factory_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        envs = "tests/fixtures/folder-org-policies/malformed-yaml/envs"
      }
    }
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}

run "comment_only_yaml_factory_rejected" {
  command   = plan
  state_key = "comment_only_yaml_factory_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        envs = "tests/fixtures/folder-org-policies/comment-only/envs"
      }
    }
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}

run "non_map_yaml_factory_rejected" {
  command   = plan
  state_key = "non_map_yaml_factory_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        tenants = "tests/fixtures/folder-org-policies/non-map-yaml/tenants"
      }
    }
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}

run "unexpected_factory_file_rejected" {
  command   = plan
  state_key = "unexpected_factory_file_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        envs = "tests/fixtures/folder-org-policies/unexpected-file/envs"
      }
    }
  }

  assert {
    condition = toset(local._fop_unexpected_files) == toset([
      "envs/prod/extra.yml",
      "envs/prod/nested/sub_policy.yaml",
      "envs/top_level.yaml",
    ])
    error_message = "Expected unexpected YAML and YML files to be detected across top-level, nested, and .yml paths."
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}

run "scalar_constraint_value_rejected" {
  command   = plan
  state_key = "scalar_constraint_value_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        tenants = "tests/fixtures/folder-org-policies/scalar-constraint/tenants"
      }
    }
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}

run "null_rules_yaml_factory_rejected" {
  command   = plan
  state_key = "null_rules_yaml_factory_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        tenants = "tests/fixtures/folder-org-policies/null-rules/tenants"
      }
    }
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}

run "malformed_managed_dry_run_key_rejected" {
  command   = plan
  state_key = "malformed_managed_dry_run_key_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        tenants = "tests/fixtures/folder-org-policies/malformed-dry-run/tenants"
      }
    }
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}

run "compute_data_managed_pack_mixed_kms_rules_accepted" {
  command   = plan
  state_key = "compute_data_managed_pack_mixed_kms_rules_accepted"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        envs = "tests/fixtures/folder-org-policies/pqc-kms-pack/envs"
      }
    }
  }

  assert {
    condition = file("tests/fixtures/folder-org-policies/pqc-kms-pack/envs/prod/managed_policy.yaml") == replace(
      file("../../assets/org-policy-packs/compute-data-managed/managed_policy.yaml"),
      "<ORGANIZATION_ID>",
      tostring(var.organization.id)
    )
    error_message = "The fixture must equal the pack with <ORGANIZATION_ID> replaced by the test organization ID."
  }

  assert {
    condition = (
      length(local._fop_invalid_yaml_files) == 0 &&
      length(local._fop_placeholder_keys) == 0 &&
      local.folder_org_policy_paths.envs["Prod"] == "tests/fixtures/folder-org-policies/pqc-kms-pack/envs/prod"
    )
    error_message = "Expected the pack with mixed conditional and unconditional rules to pass the factory guards."
  }

  assert {
    condition = (
      toset(keys(module.branch-envs-folders["Prod"].organization_policies_ids)) ==
      toset([
        "cloudkms.allowedProtectionLevels",
        "compute.managed.disableNonFIPSMachineTypes",
        "compute.managed.disableVmsWithContainerStartupAgent",
        "compute.managed.vmCanIpForward",
        "dataflow.managed.disableUsePublicIps",
      ])
    )
    error_message = "Expected the Prod environment folder to receive every pack policy, including cloudkms.allowedProtectionLevels."
  }
}

# Stage 1 passes each folder factory path to modules/folder, whose plan
# exposes the rendered rules that the stage outputs only as policy IDs.
run "folder_module_factory_keeps_mixed_kms_rules" {
  command   = plan
  state_key = "folder_module_factory_keeps_mixed_kms_rules"

  module {
    source = "../../../modules/folder"
  }

  providers = {
    google      = google
    google-beta = google-beta
  }

  variables {
    id            = "folders/123456789012"
    folder_create = false
    factories_config = {
      org_policies = "tests/fixtures/folder-org-policies/pqc-kms-pack/envs/prod"
    }
  }

  assert {
    condition     = length(google_org_policy_policy.default["cloudkms.allowedProtectionLevels"].spec[0].rules) == 2
    error_message = "Expected both cloudkms.allowedProtectionLevels rules on the folder org policy."
  }

  assert {
    condition = (
      google_org_policy_policy.default["cloudkms.allowedProtectionLevels"].spec[0].rules[0].values[0].allowed_values == tolist(["SOFTWARE"]) &&
      google_org_policy_policy.default["cloudkms.allowedProtectionLevels"].spec[0].rules[0].condition[0].expression == "resource.matchTag('123456789012/pqc-kms', 'software-keys')" &&
      google_org_policy_policy.default["cloudkms.allowedProtectionLevels"].spec[0].rules[0].condition[0].title == "pqc-software-keys"
    )
    error_message = "Expected the first rule to allow SOFTWARE only under the pqc-kms/software-keys tag condition."
  }

  assert {
    condition = (
      google_org_policy_policy.default["cloudkms.allowedProtectionLevels"].spec[0].rules[1].values[0].allowed_values == tolist(["HSM"]) &&
      length(google_org_policy_policy.default["cloudkms.allowedProtectionLevels"].spec[0].rules[1].condition) == 0
    )
    error_message = "Expected the second rule to allow HSM without a condition."
  }
}

run "string_rules_yaml_factory_rejected" {
  command   = plan
  state_key = "string_rules_yaml_factory_rejected"

  providers = {
    google              = google
    google-beta         = google-beta
    google.billing      = google.billing
    google-beta.billing = google-beta.billing
  }

  variables {
    factories_config = {
      folder_org_policies = {
        tenants = "tests/fixtures/folder-org-policies/string-rules/tenants"
      }
    }
  }

  expect_failures = [terraform_data.folder_org_policy_validation]
}
