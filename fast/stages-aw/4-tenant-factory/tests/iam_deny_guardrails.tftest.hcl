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
mock_provider "time" {}

variables {
  automation = {
    kms_keys = {
      gcs = "projects/iac-0/locations/us-east4/keyRings/g/cryptoKeys/gcs"
    }
    outputs_bucket = "test-iac-core-outputs-0"
    project_id     = "test-iac-core-0"
  }
  billing_account = {
    id = "012345-67890A-BCDEF0"
  }
  environment_folders = {
    dev  = "folders/100000000001"
    test = "folders/100000000002"
    prod = "folders/100000000003"
  }
  factories_config = {
    tenants_data_path = "tests/fixtures/tenants"
  }
  kms_keys = {
    us-east4-tenant = (
      "projects/sec-0/locations/us-east4/keyRings/t/cryptoKeys/k"
    )
  }
  prefix = "se"
  shared_vpc_host_projects = {
    dev  = "se-dev-net-host-0"
    prod = "se-prod-net-host-0"
  }
}

# 1. Default (enabled = false) creates zero IAM Deny policies and empty output.
run "disabled_by_default_creates_zero_policies" {
  command   = plan
  state_key = "disabled_by_default_creates_zero_policies"

  assert {
    condition = (
      length(google_iam_deny_policy.tenant_baseline_lockdown) == 0 &&
      length(local._tenant_iam_deny_policies) == 0 &&
      length(output.iam_deny_policy_ids) == 0
    )
    error_message = "Expected zero tenant IAM Deny policies when iam_deny_guardrails.enabled is false."
  }
}

# 2. Enabled with defaults plans cleanly even when folder IDs are unknown on
#    first create (no override_resource on folders).
run "enabled_plans_cleanly_with_unknown_folder_ids" {
  command   = plan
  state_key = "enabled_plans_cleanly_with_unknown_folder_ids"

  variables {
    iam_deny_guardrails = {
      enabled               = true
      stage_service_account = "stage4-runner@test-iac-core-0.iam.gserviceaccount.com"
    }
  }

  assert {
    condition = (
      toset(keys(google_iam_deny_policy.tenant_baseline_lockdown)) == toset(["dev/acme"]) &&
      google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].name == "tenant-baseline-lockdown" &&
      length(google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules) == 3 &&
      toset(keys(output.iam_deny_policy_ids)) == toset(["dev/acme"])
    )
    error_message = "Expected consolidated policy to plan cleanly with unknown folder IDs."
  }
}

# 3. Enabled with default baseline rules creates 1 consolidated policy per
#    Stage 4 folder, isolates per-env exceptions, and excludes tenant rw/ro SAs.
run "enabled_defaults_consolidate_single_policy_per_folder" {
  command   = plan
  state_key = "enabled_defaults_consolidate_single_policy_per_folder"

  override_resource {
    target          = module.project-factory.module.folder-2["dev/acme"].google_folder.folder[0]
    override_during = plan
    values = {
      id = "folders/111111111111"
    }
  }

  override_resource {
    target          = module.project-factory.module.folder-2["prod/beta"].google_folder.folder[0]
    override_during = plan
    values = {
      id = "folders/222222222222"
    }
  }

  variables {
    iam_deny_guardrails = {
      enabled               = true
      stage_service_account = "stage4-runner@test-iac-core-0.iam.gserviceaccount.com"
      exception_principals = [
        "principalSet://goog/group/breakglass@example.com",
      ]
      env_exception_principals = {
        dev  = ["principalSet://goog/group/dev-admins@example.com"]
        Prod = ["principalSet://goog/group/prod-admins@example.com"]
      }
    }
    tenants = {
      beta = {
        descriptive_name = "Beta Prod"
        environment      = "prod"
        lifecycle_state  = "active"
        automation = {
          service_accounts = {
            rw = { description = "Beta read/write automation." }
            ro = { description = "Beta read-only automation." }
          }
        }
        projects = {
          app-0 = {
            services = ["logging.googleapis.com"]
          }
        }
      }
    }
  }

  assert {
    condition = (
      toset(keys(google_iam_deny_policy.tenant_baseline_lockdown)) == toset(["dev/acme", "prod/beta"]) &&
      toset(keys(output.iam_deny_policy_ids)) == toset(["dev/acme", "prod/beta"]) &&
      google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].name == "tenant-baseline-lockdown" &&
      google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].parent == urlencode("cloudresourcemanager.googleapis.com/folders/111111111111") &&
      google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].parent == urlencode("cloudresourcemanager.googleapis.com/folders/222222222222") &&
      length(google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules) == 3 &&
      length(google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules) == 3
    )
    error_message = "Expected 1 consolidated 3-rule tenant-baseline-lockdown policy per Stage 4 folder."
  }

  # Verify KMS split, GKE Hub 32 perms, env isolation, and exclusion of tenant rw/ro SAs.
  assert {
    condition = (
      length(google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[0].deny_rule[0].denied_permissions) == 5 &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[0].deny_rule[0].denied_permissions,
        "cloudkms.googleapis.com/cryptoKeyVersions.destroy"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[0].deny_rule[0].denied_permissions,
        "cloudkms.googleapis.com/cryptoKeyVersions.update"
      ) &&
      length(google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[1].deny_rule[0].denied_permissions) == 3 &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[1].deny_rule[0].denied_permissions,
        "cloudkms.googleapis.com/cryptoKeys.setIamPolicy"
      ) &&
      length(google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[2].deny_rule[0].denied_permissions) == 32 &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[2].deny_rule[0].denied_permissions,
        "gkehub.googleapis.com/memberships.create"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[2].deny_rule[0].denied_permissions,
        "gkehub.googleapis.com/rbacrolebindings.create"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[2].deny_rule[0].denied_permissions,
        "gkehub.googleapis.com/gateway.post"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[0].deny_rule[0].exception_principals,
        "principal://iam.googleapis.com/projects/-/serviceAccounts/stage4-runner@test-iac-core-0.iam.gserviceaccount.com"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[0].deny_rule[0].exception_principals,
        "principalSet://goog/group/prod-admins@example.com"
      ) &&
      !contains(
        google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[0].deny_rule[0].exception_principals,
        "principalSet://goog/group/dev-admins@example.com"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[0].deny_rule[0].exception_principals,
        "principalSet://goog/group/dev-admins@example.com"
      ) &&
      !contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[0].deny_rule[0].exception_principals,
        "principalSet://goog/group/prod-admins@example.com"
      ) &&
      !contains(
        google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[0].deny_rule[0].exception_principals,
        "principalSet://cloudresourcemanager.googleapis.com/folders/222222222222/type/ServiceAgent"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[1].deny_rule[0].exception_principals,
        "principalSet://cloudresourcemanager.googleapis.com/folders/222222222222/type/ServiceAgent"
      ) &&
      !contains(
        google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[1].deny_rule[0].exception_principals,
        "principal://iam.googleapis.com/projects/-/serviceAccounts/${module.project-factory.service_accounts["prod/beta/automation/rw"].email}"
      ) &&
      !contains(
        google_iam_deny_policy.tenant_baseline_lockdown["prod/beta"].rules[1].deny_rule[0].exception_principals,
        "principal://iam.googleapis.com/projects/-/serviceAccounts/${module.project-factory.service_accounts["prod/beta/automation/ro"].email}"
      )
    )
    error_message = "Expected KMS split, 32 GKE Hub perms, case-insensitive env isolation, folder ServiceAgent scoping, and zero tenant rw/ro SA auto-exemptions."
  }
}

# 4. Enabling all 5 rules adds tag-scoped SA impersonation and the exact 44
#    verified tenant_platform_boundary permissions with zero cloudbilling perms.
run "enabled_all_five_rules_with_platform_boundary_and_sa_tag" {
  command   = plan
  state_key = "enabled_all_five_rules_with_platform_boundary_and_sa_tag"

  override_resource {
    target          = module.project-factory.module.folder-2["dev/acme"].google_folder.folder[0]
    override_during = plan
    values = {
      id = "folders/111111111111"
    }
  }

  variables {
    iam_deny_guardrails = {
      enabled                       = true
      kms_key_destruction           = true
      kms_iam_lockdown              = true
      tenant_gke_fleet_registration = true
      sa_impersonation_lockdown     = true
      tenant_platform_boundary      = true
      sa_impersonation_tag = {
        key   = "111111111111/scope"
        value = "platform"
      }
      stage_service_account = "stage4-runner@test-iac-core-0.iam.gserviceaccount.com"
      exception_principals = [
        "principalSet://goog/group/breakglass@example.com",
      ]
      platform_boundary_exception_principals = [
        "principal://iam.googleapis.com/projects/-/serviceAccounts/resman@test-iac-core-0.iam.gserviceaccount.com",
      ]
    }
  }

  # Rule 3: tag-scoped SA impersonation lockdown (8 permissions).
  assert {
    condition = (
      length(google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules) == 5 &&
      length(google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[3].deny_rule[0].denied_permissions) == 8 &&
      google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[3].deny_rule[0].denial_condition[0].expression == "resource.matchTag('111111111111/scope', 'platform')" &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[3].deny_rule[0].denied_permissions,
        "iam.googleapis.com/serviceAccounts.actAs"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[3].deny_rule[0].denied_permissions,
        "iam.googleapis.com/serviceAccountKeys.create"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[3].deny_rule[0].exception_principals,
        "principalSet://cloudresourcemanager.googleapis.com/folders/111111111111/type/ServiceAgent"
      )
    )
    error_message = "Expected 5 consolidated rules with tag-scoped sa_impersonation_lockdown."
  }

  # Rule 4: exact 44 platform-boundary permissions, zero cloudbilling.*, no projects.setIamPolicy.
  assert {
    condition = (
      length(google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions) == 44 &&
      length([
        for p in google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions :
        p if startswith(p, "cloudbilling.googleapis.com/")
      ]) == 0 &&
      !contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "cloudresourcemanager.googleapis.com/projects.setIamPolicy"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "serviceusage.googleapis.com/services.enable"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "serviceusage.googleapis.com/services.disable"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "serviceusage.googleapis.com/consumerpolicy.update"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "cloudresourcemanager.googleapis.com/projects.createBillingAssignment"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "cloudresourcemanager.googleapis.com/projects.deleteBillingAssignment"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "cloudresourcemanager.googleapis.com/projects.updateLiens"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "cloudresourcemanager.googleapis.com/folders.setIamPolicy"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "networkconnectivity.googleapis.com/hubs.create"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "networkconnectivity.googleapis.com/spokes.create"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "networkconnectivity.googleapis.com/groups.acceptSpoke"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "orgpolicy.googleapis.com/policies.update"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "orgpolicy.googleapis.com/policy.set"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "iam.googleapis.com/workloadIdentityPools.create"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "iam.googleapis.com/workloadIdentityPoolProviders.create"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].denied_permissions,
        "iam.googleapis.com/workloadIdentityPoolProviderKeys.create"
      )
    )
    error_message = "Expected exact 44 verified tenant_platform_boundary permissions with zero cloudbilling.* and no projects.setIamPolicy."
  }

  # platform_boundary_exception_principals applies only to rule 4 and never leaks to rules 0..3.
  assert {
    condition = (
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].exception_principals,
        "principal://iam.googleapis.com/projects/-/serviceAccounts/resman@test-iac-core-0.iam.gserviceaccount.com"
      ) &&
      contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[4].deny_rule[0].exception_principals,
        "principalSet://cloudresourcemanager.googleapis.com/folders/111111111111/type/ServiceAgent"
      ) &&
      !contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[0].deny_rule[0].exception_principals,
        "principal://iam.googleapis.com/projects/-/serviceAccounts/resman@test-iac-core-0.iam.gserviceaccount.com"
      ) &&
      !contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[1].deny_rule[0].exception_principals,
        "principal://iam.googleapis.com/projects/-/serviceAccounts/resman@test-iac-core-0.iam.gserviceaccount.com"
      ) &&
      !contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[2].deny_rule[0].exception_principals,
        "principal://iam.googleapis.com/projects/-/serviceAccounts/resman@test-iac-core-0.iam.gserviceaccount.com"
      ) &&
      !contains(
        google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[3].deny_rule[0].exception_principals,
        "principal://iam.googleapis.com/projects/-/serviceAccounts/resman@test-iac-core-0.iam.gserviceaccount.com"
      )
    )
    error_message = "Expected platform_boundary_exception_principals to stay isolated to rule 4."
  }
}

# 5. Deduplicates duplicate stage SA, operator, and ServiceAgent exception principals.
run "deduplicates_duplicate_exception_and_service_agent_principals" {
  command   = plan
  state_key = "deduplicates_duplicate_exception_and_service_agent_principals"

  override_resource {
    target          = module.project-factory.module.folder-2["dev/acme"].google_folder.folder[0]
    override_during = plan
    values = {
      id = "folders/111111111111"
    }
  }

  variables {
    iam_deny_guardrails = {
      enabled                       = true
      kms_key_destruction           = true
      kms_iam_lockdown              = true
      tenant_gke_fleet_registration = false
      sa_impersonation_lockdown     = false
      tenant_platform_boundary      = true
      stage_service_account         = "stage4-runner@test-iac-core-0.iam.gserviceaccount.com"
      exception_principals = [
        "principal://iam.googleapis.com/projects/-/serviceAccounts/stage4-runner@test-iac-core-0.iam.gserviceaccount.com",
        "principalSet://goog/group/breakglass@example.com",
        "principalSet://cloudresourcemanager.googleapis.com/folders/111111111111/type/ServiceAgent",
      ]
      env_exception_principals = {
        dev = [
          "principalSet://goog/group/breakglass@example.com",
        ]
      }
      platform_boundary_exception_principals = [
        "principalSet://cloudresourcemanager.googleapis.com/folders/111111111111/type/ServiceAgent",
        "principal://iam.googleapis.com/projects/-/serviceAccounts/stage4-runner@test-iac-core-0.iam.gserviceaccount.com",
      ]
    }
  }

  assert {
    condition = alltrue([
      for r in google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules :
      length(r.deny_rule[0].exception_principals) == length(distinct(r.deny_rule[0].exception_principals))
      ]) && (
      length([
        for p in google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[2].deny_rule[0].exception_principals :
        p if p == "principalSet://cloudresourcemanager.googleapis.com/folders/111111111111/type/ServiceAgent"
      ]) == 1 &&
      length([
        for p in google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[2].deny_rule[0].exception_principals :
        p if p == "principal://iam.googleapis.com/projects/-/serviceAccounts/stage4-runner@test-iac-core-0.iam.gserviceaccount.com"
      ]) == 1
    )
    error_message = "Expected distinct(concat(...)) to deduplicate repeated stage SA, group, and ServiceAgent principals."
  }
}

# 6. Standalone tenant_platform_boundary with exception_principals only (no stage_service_account).
run "enabled_standalone_platform_boundary_with_exception_principals_only" {
  command   = plan
  state_key = "enabled_standalone_platform_boundary_with_exception_principals_only"

  variables {
    iam_deny_guardrails = {
      enabled                       = true
      kms_key_destruction           = false
      kms_iam_lockdown              = false
      tenant_gke_fleet_registration = false
      sa_impersonation_lockdown     = false
      tenant_platform_boundary      = true
      exception_principals = [
        "principal://goog/subject/operator@example.com",
      ]
    }
  }

  assert {
    condition = (
      length(google_iam_deny_policy.tenant_baseline_lockdown) == 1 &&
      length(google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules) == 1 &&
      length(google_iam_deny_policy.tenant_baseline_lockdown["dev/acme"].rules[0].deny_rule[0].denied_permissions) == 44
    )
    error_message = "Expected standalone tenant_platform_boundary rule with exception_principals only."
  }
}

# 7. Validation rejects lockout when enabled without stage_service_account or exception_principals.
run "rejects_enabled_without_exception_principals_or_stage_sa" {
  command   = plan
  state_key = "rejects_enabled_without_exception_principals_or_stage_sa"

  variables {
    iam_deny_guardrails = {
      enabled = true
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

# 8. Validation rejects lockout when only whitespace-only values are passed.
run "rejects_whitespace_only_stage_sa_and_exception_principal" {
  command   = plan
  state_key = "rejects_whitespace_only_stage_sa_and_exception_principal"

  variables {
    iam_deny_guardrails = {
      enabled               = true
      stage_service_account = "   "
      exception_principals  = ["   "]
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

# 9. Validation rejects enabled = true with only env_exception_principals and no global/stage SA.
run "rejects_enabled_with_env_exceptions_only_no_global_exception" {
  command   = plan
  state_key = "rejects_enabled_with_env_exceptions_only_no_global_exception"

  variables {
    iam_deny_guardrails = {
      enabled = true
      env_exception_principals = {
        dev = ["principalSet://goog/group/dev-admins@example.com"]
      }
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

# 10. Validation rejects enabled = true when all 5 rule toggles are false.
run "rejects_enabled_with_all_rules_false" {
  command   = plan
  state_key = "rejects_enabled_with_all_rules_false"

  variables {
    iam_deny_guardrails = {
      enabled                       = true
      kms_key_destruction           = false
      kms_iam_lockdown              = false
      tenant_gke_fleet_registration = false
      sa_impersonation_lockdown     = false
      tenant_platform_boundary      = false
      stage_service_account         = "stage4-runner@test-iac-core-0.iam.gserviceaccount.com"
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

# 11. Validation rejects sa_impersonation_lockdown = true without sa_impersonation_tag.
run "rejects_sa_impersonation_lockdown_without_tag" {
  command   = plan
  state_key = "rejects_sa_impersonation_lockdown_without_tag"

  variables {
    iam_deny_guardrails = {
      enabled                   = true
      sa_impersonation_lockdown = true
      stage_service_account     = "stage4-runner@test-iac-core-0.iam.gserviceaccount.com"
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

# 12. Validation rejects malformed sa_impersonation_tag (prevents CEL injection).
run "rejects_malformed_sa_impersonation_tag" {
  command   = plan
  state_key = "rejects_malformed_sa_impersonation_tag"

  variables {
    iam_deny_guardrails = {
      enabled                   = true
      sa_impersonation_lockdown = true
      stage_service_account     = "stage4-runner@test-iac-core-0.iam.gserviceaccount.com"
      sa_impersonation_tag = {
        key   = "111111111111/scope' || true #"
        value = "platform"
      }
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

# 13. Validation rejects IAM v1 principal format in exception_principals.
run "rejects_non_v2_exception_principal" {
  command   = plan
  state_key = "rejects_non_v2_exception_principal"

  variables {
    iam_deny_guardrails = {
      enabled              = true
      exception_principals = ["group:breakglass@example.com"]
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

# 14. Validation rejects IAM v1 principal format in platform_boundary_exception_principals.
run "rejects_non_v2_platform_boundary_exception_principal" {
  command   = plan
  state_key = "rejects_non_v2_platform_boundary_exception_principal"

  variables {
    iam_deny_guardrails = {
      enabled                  = true
      tenant_platform_boundary = true
      stage_service_account    = "stage4-runner@test-iac-core-0.iam.gserviceaccount.com"
      platform_boundary_exception_principals = [
        "serviceAccount:resman@test-iac-core-0.iam.gserviceaccount.com",
      ]
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

# 15. Validation rejects malformed stage_service_account email.
run "rejects_invalid_stage_service_account" {
  command   = plan
  state_key = "rejects_invalid_stage_service_account"

  variables {
    iam_deny_guardrails = {
      enabled               = true
      stage_service_account = "admin@example.com"
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}
