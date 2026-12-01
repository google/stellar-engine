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

mock_provider "google" {
  mock_resource "google_assured_workloads_workload" {
    defaults = {
      resources = [
        {
          resource_id   = "123456789012"
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }
  mock_resource "google_folder" {
    defaults = {
      id   = "folders/123456789012"
      name = "folders/123456789012"
    }
  }
  mock_resource "google_project" {
    defaults = {
      number = "123456789012"
    }
  }
  mock_resource "google_storage_bucket" {
    defaults = {
      id = "test-prod-iac-core-bucket-0"
    }
  }
  mock_resource "google_tags_tag_key" {
    defaults = {
      id = "tagKeys/100000000001"
    }
  }
  mock_resource "google_tags_tag_value" {
    defaults = {
      id = "tagValues/200000000001"
    }
  }
}

mock_provider "google-beta" {
  mock_resource "google_folder" {
    defaults = {
      id   = "folders/123456789012"
      name = "folders/123456789012"
    }
  }
  mock_resource "google_project" {
    defaults = {
      number = "123456789012"
    }
  }
}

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
  bootstrap_project    = "test-bootstrap-0"
  kms_protection_level = "HSM"
  organization = {
    customer_id = "C00000000"
    domain      = "example.com"
    id          = 123456789012
  }
  prefix = "test"
  regions = {
    primary = "us-east4"
  }
}

run "default_disabled_creates_nothing" {
  command = plan

  assert {
    condition = (
      length(module.automation-tf-policy-sa) == 0 &&
      length(module.automation-tf-policy-r-sa) == 0 &&
      length(module.automation-tf-policy-cicd-sa) == 0 &&
      length(module.automation-tf-policy-cicd-r-sa) == 0 &&
      length(module.automation-tf-policy-gcs) == 0
    )
    error_message = "Default guardrail_pipeline must create zero service accounts and buckets."
  }

  assert {
    condition     = output.guardrail_pipeline == null
    error_message = "Default guardrail_pipeline output must be null."
  }

  assert {
    condition = (
      length(local.guardrail_pipeline_org_iam_sa_bindings) == 0 &&
      length(local.guardrail_pipeline_deny_exception_principals) == 0 &&
      length(local.guardrail_pipeline_sa_emails) == 0 &&
      length(local.guardrail_pipeline_providers) == 0 &&
      length(local.guardrail_pipeline_cicd_workflows) == 0
    )
    error_message = "Default guardrail_pipeline must contribute nothing to shared locals."
  }

  assert {
    condition = (
      sort(keys(local.providers)) == sort([
        "0-bootstrap", "0-bootstrap-r", "0-bootstrap-tenant",
        "1-resman", "1-resman-r",
      ]) &&
      sort(keys(local.tfvars.automation.service_accounts)) == sort([
        "bootstrap", "bootstrap-r", "resman", "resman-r",
      ])
    )
    error_message = "Default providers and tfvars service accounts must be unchanged."
  }

  assert {
    condition = local._resman_storage_admin_expression == format(
      join(" ", [
        "resource.service != 'storage.googleapis.com' ||",
        "(resource.type != 'storage.googleapis.com/Object' &&",
        "!(resource.name == 'projects/_/buckets/%s' ||",
        "resource.name.startsWith('projects/_/buckets/%s/') ||",
        "resource.name == 'projects/_/buckets/%s' ||",
        "resource.name.startsWith('projects/_/buckets/%s/')))",
      ]),
      "test-prod-iac-core-bootstrap-0",
      "test-prod-iac-core-bootstrap-0",
      "test-prod-iac-core-checklist-0",
      "test-prod-iac-core-checklist-0"
    )
    error_message = "Default resman storage admin CEL must render byte-identical to the previous expression."
  }

  assert {
    condition     = length(local._protected_stage0_sa_emails) == 4
    error_message = "Default Stage 0 SA exclusion must protect only the four Stage 0 SAs."
  }
}

run "enabled_org_mode_creates_identity_bucket_and_grants" {
  command = plan

  override_resource {
    target          = module.gcs-kms.google_kms_crypto_key.default["gcs"]
    override_during = plan
    values = {
      id = "projects/test-prod-iac-core-0/locations/us-east4/keyRings/gcs/cryptoKeys/gcs"
    }
  }

  variables {
    guardrail_pipeline = {
      enabled = true
    }
  }

  assert {
    condition = (
      module.automation-tf-policy-sa[0].email == "test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com" &&
      module.automation-tf-policy-r-sa[0].email == "test-prod-policy-0r@test-prod-iac-core-0.iam.gserviceaccount.com" &&
      length(module.automation-tf-policy-cicd-sa) == 0 &&
      length(module.automation-tf-policy-cicd-r-sa) == 0
    )
    error_message = "Enabled guardrail_pipeline must create policy-0 and policy-0r in iac-core-0 and no CI/CD SAs without cicd_repository."
  }

  assert {
    condition = (
      module.automation-tf-policy-gcs[0].name == "test-prod-iac-core-policy-0" &&
      module.automation-tf-policy-gcs[0].bucket.encryption[0].default_kms_key_name == "projects/test-prod-iac-core-0/locations/us-east4/keyRings/gcs/cryptoKeys/gcs" &&
      module.automation-tf-policy-gcs[0].bucket.versioning[0].enabled
    )
    error_message = "Guardrail state bucket must use the Stage 0 GCS CMEK key and versioning."
  }

  assert {
    condition = (
      contains(
        local.iam["roles/resourcemanager.tagAdmin"],
        "serviceAccount:test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com"
      ) &&
      contains(
        local.iam["roles/resourcemanager.tagUser"],
        "serviceAccount:test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com"
      ) &&
      contains(
        local.iam["roles/resourcemanager.tagViewer"],
        "serviceAccount:test-prod-policy-0r@test-prod-iac-core-0.iam.gserviceaccount.com"
      ) &&
      contains(
        keys(local.iam_bindings_additive),
        "roles/orgpolicy.policyAdmin-serviceAccount:test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com"
      ) &&
      contains(
        keys(local.iam_bindings_additive),
        "roles/orgpolicy.policyViewer-serviceAccount:test-prod-policy-0r@test-prod-iac-core-0.iam.gserviceaccount.com"
      )
    )
    error_message = "Enabled guardrail_pipeline must grant org policy and tag roles to policy-0 and read-only counterparts to policy-0r."
  }

  assert {
    condition = alltrue([
      for k, v in local.iam_bindings_additive :
      !contains(
        ["roles/orgpolicy.policyAdmin", "roles/resourcemanager.tagAdmin"],
        v.role
      )
      if v.member == "serviceAccount:test-prod-policy-0r@test-prod-iac-core-0.iam.gserviceaccount.com"
    ])
    error_message = "policy-0r must not receive write organization roles."
  }

  assert {
    condition = (
      alltrue([
        for role in ["roles/owner", "roles/editor"] : alltrue([
          for m in lookup(local.iam, role, []) :
          !strcontains(m, "-policy-")
        ])
      ]) &&
      alltrue([
        for k, v in local.iam_bindings_additive :
        !contains(["roles/owner", "roles/editor"], v.role)
        if strcontains(v.member, "-policy-")
      ])
    )
    error_message = "Guardrail pipeline service accounts must never receive roles/owner or roles/editor."
  }

  assert {
    condition = (
      contains(
        local.iam["roles/resourcemanager.tagAdmin"],
        "serviceAccount:test-prod-bootstrap-0@test-prod-iac-core-0.iam.gserviceaccount.com"
      ) &&
      contains(
        keys(local.iam_bindings_additive),
        "roles/orgpolicy.policyAdmin-serviceAccount:test-prod-bootstrap-0@test-prod-iac-core-0.iam.gserviceaccount.com"
      )
    )
    error_message = "Enabling guardrail_pipeline must not narrow bootstrap-0 organization roles."
  }

  assert {
    condition = (
      strcontains(local.providers["0-policy"], "bucket                      = \"test-prod-iac-core-policy-0\"") &&
      strcontains(local.providers["0-policy"], "impersonate_service_account = \"test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com\"") &&
      strcontains(local.providers["0-policy-r"], "impersonate_service_account = \"test-prod-policy-0r@test-prod-iac-core-0.iam.gserviceaccount.com\"")
    )
    error_message = "Guardrail provider files must use the policy state bucket and impersonate policy-0 or policy-0r."
  }

  assert {
    condition = (
      local.tfvars.automation.service_accounts["policy"] == "test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com" &&
      local.tfvars.automation.service_accounts["policy-r"] == "test-prod-policy-0r@test-prod-iac-core-0.iam.gserviceaccount.com" &&
      !contains(keys(local.tfvars.automation.service_accounts), "policy-1")
    )
    error_message = "0-bootstrap.auto.tfvars.json must export policy-0 and policy-0r, but no CI/CD SA, for sa_lockdown.sh when enabled."
  }

  assert {
    condition = (
      length(local._protected_stage0_sa_emails) == 6 &&
      strcontains(local._exclude_stage0_sa_expression, "/serviceAccounts/test-prod-policy-0@") &&
      strcontains(local._exclude_stage0_sa_expression, "/serviceAccounts/test-prod-policy-0r@")
    )
    error_message = "Guardrail SAs must be protected from gcp-devops impersonation and resman-0 SA admin."
  }

  assert {
    condition = (
      strcontains(local._resman_storage_admin_expression, "resource.name == 'projects/_/buckets/test-prod-iac-core-policy-0'") &&
      strcontains(local._resman_storage_admin_expression, "resource.name.startsWith('projects/_/buckets/test-prod-iac-core-policy-0/')") &&
      length(regexall("&&|\\|\\||![^=]", local._resman_storage_admin_expression)) <= 12
    )
    error_message = "resman-0 storage admin CEL must exclude the guardrail state bucket within the 12 operator limit."
  }

  assert {
    condition = (
      output.guardrail_pipeline.bucket == "test-prod-iac-core-policy-0" &&
      output.guardrail_pipeline.cicd_service_accounts == null &&
      tolist(output.guardrail_pipeline.org_role_prerequisites["serviceAccount:test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com"]) == tolist(["roles/iam.denyAdmin"]) &&
      tolist(output.guardrail_pipeline.org_role_prerequisites["serviceAccount:test-prod-policy-0r@test-prod-iac-core-0.iam.gserviceaccount.com"]) == tolist(["roles/iam.denyReviewer"])
    )
    error_message = "Without org deny provisioning, the output must list only the deny roles as prerequisites."
  }
}

run "enabled_cicd_follows_plan_apply_split" {
  command = plan

  override_resource {
    target          = google_iam_workload_identity_pool.default
    override_during = plan
    values = {
      name = "projects/111111111111/locations/global/workloadIdentityPools/test-prod-bootstrap"
    }
  }

  override_resource {
    target          = google_iam_workload_identity_pool_provider.default
    override_during = plan
    values = {
      name = "projects/111111111111/locations/global/workloadIdentityPools/test-prod-bootstrap/providers/github-ci"
    }
  }

  variables {
    deploy_org_resources = {
      custom_roles = false
    }
    federated_identity_providers = {
      github-ci = {
        attribute_condition = "attribute.repository_owner==\"example-org\""
        issuer              = "github"
      }
    }
    cicd_repositories = {
      bootstrap = {
        branch            = "main"
        identity_provider = "github-ci"
        name              = "example-org/bootstrap"
        type              = "github"
      }
      resman = {
        branch            = "main"
        identity_provider = "github-ci"
        name              = "example-org/resman"
        type              = "github"
      }
    }
    guardrail_pipeline = {
      enabled = true
      cicd_repository = {
        branch            = "main"
        identity_provider = "github-ci"
        name              = "example-org/guardrails"
        type              = "github"
      }
    }
  }

  assert {
    condition = (
      module.automation-tf-policy-cicd-sa[0].email == "test-prod-policy-1@test-prod-iac-core-0.iam.gserviceaccount.com" &&
      module.automation-tf-policy-cicd-r-sa[0].email == "test-prod-policy-1r@test-prod-iac-core-0.iam.gserviceaccount.com"
    )
    error_message = "cicd_repository must create the policy-1 and policy-1r CI/CD service accounts."
  }

  assert {
    condition = (
      tolist(local._gp_cicd_wif_branch) == tolist(["principalSet://iam.googleapis.com/projects/111111111111/locations/global/workloadIdentityPools/test-prod-bootstrap/attribute.fast_sub/repo:example-org/guardrails:ref:refs/heads/main"]) &&
      tolist(local._gp_cicd_wif_repo) == tolist(["principalSet://iam.googleapis.com/projects/111111111111/locations/global/workloadIdentityPools/test-prod-bootstrap/attribute.repository/example-org/guardrails"])
    )
    error_message = "The apply CI/CD SA must trust only the configured branch and the plan CI/CD SA the whole repository."
  }

  assert {
    condition = (
      strcontains(local.cicd_workflows["policy"], "FAST_SERVICE_ACCOUNT: test-prod-policy-1@test-prod-iac-core-0.iam.gserviceaccount.com") &&
      strcontains(local.cicd_workflows["policy"], "FAST_SERVICE_ACCOUNT_PLAN: test-prod-policy-1r@test-prod-iac-core-0.iam.gserviceaccount.com") &&
      strcontains(local.cicd_workflows["policy"], "TF_PROVIDERS_FILE: 0-policy-providers.tf") &&
      strcontains(local.cicd_workflows["policy"], "TF_PROVIDERS_FILE_PLAN: 0-policy-r-providers.tf")
    )
    error_message = "The generated guardrail workflow must use the policy CI/CD SAs and provider files."
  }

  assert {
    condition = (
      length(local._protected_stage0_sa_emails) == 12 &&
      length(regexall("&&|\\|\\||![^=]", local._exclude_stage0_sa_expression)) == 12
    )
    error_message = "All 12 Stage 0 and guardrail SAs must be protected within IAM's 12 logical operator limit."
  }
}

run "folder_mode_skips_org_grants" {
  command = plan

  variables {
    deploy_org_resources = {
      custom_roles  = false
      iam           = false
      logging_sinks = false
      org_policies  = false
    }
    guardrail_pipeline = {
      enabled = true
    }
  }

  assert {
    condition = (
      length(module.automation-tf-policy-sa) == 1 &&
      length(module.automation-tf-policy-gcs) == 1 &&
      length(local.guardrail_pipeline_org_iam_sa_bindings) == 0
    )
    error_message = "Folder mode must still create the guardrail identity and bucket but skip organization grants."
  }

  assert {
    condition = (
      alltrue([
        for role, members in local.iam :
        !contains(members, "serviceAccount:test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com")
      ]) &&
      alltrue([
        for k, v in local.iam_bindings_additive :
        !strcontains(v.member, "-policy-")
      ])
    )
    error_message = "Folder mode must not route guardrail grants to the enclave folder."
  }

  assert {
    condition = (
      tolist(output.guardrail_pipeline.org_role_prerequisites["serviceAccount:test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com"]) == tolist([
        "roles/iam.denyAdmin",
        "roles/orgpolicy.policyAdmin",
        "roles/resourcemanager.organizationViewer",
        "roles/resourcemanager.tagAdmin",
        "roles/resourcemanager.tagUser",
      ]) &&
      tolist(output.guardrail_pipeline.org_role_prerequisites["serviceAccount:test-prod-policy-0r@test-prod-iac-core-0.iam.gserviceaccount.com"]) == tolist([
        "roles/iam.denyReviewer",
        "roles/orgpolicy.policyViewer",
        "roles/resourcemanager.organizationViewer",
        "roles/resourcemanager.tagViewer",
      ])
    )
    error_message = "Folder mode must list every organization role an administrator grants out of band."
  }
}

run "iam_deny_exceptions_and_deny_roles" {
  command = plan

  override_resource {
    target          = google_assured_workloads_workload.primary
    override_during = plan
    values = {
      resources = [
        {
          resource_id   = 555555555555
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }

  override_resource {
    target          = module.automation-project.google_project.project[0]
    override_during = plan
    values = {
      number = "111111111111"
    }
  }

  variables {
    guardrail_pipeline = {
      enabled = true
    }
    iam_deny_guardrails = {
      enabled                            = true
      platform_sa_impersonation_lockdown = true
      provision_org_iam_roles            = true
      exception_principals = [
        "principalSet://goog/group/gcp-organization-admins@example.com",
      ]
    }
  }

  assert {
    condition = (
      contains(local._tfstate_bucket_exceptions, "principal://iam.googleapis.com/projects/-/serviceAccounts/test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com") &&
      contains(local._tfstate_bucket_exceptions, "principal://iam.googleapis.com/projects/-/serviceAccounts/test-prod-policy-0r@test-prod-iac-core-0.iam.gserviceaccount.com") &&
      contains(local._platform_sa_impersonation_exceptions, "principal://iam.googleapis.com/projects/-/serviceAccounts/test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com")
    )
    error_message = "Guardrail SAs must be exempt from the state bucket and SA impersonation deny rules."
  }

  assert {
    condition = alltrue([
      for p in local._platform_admin_exceptions : !strcontains(p, "-policy-")
    ])
    error_message = "Guardrail SAs must not be exempt from the platform logging, SIEM, or secret deny rules."
  }

  assert {
    condition = (
      contains(local._org_deny_admin_members, "serviceAccount:test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com") &&
      contains(local._org_deny_reviewer_members, "serviceAccount:test-prod-policy-0r@test-prod-iac-core-0.iam.gserviceaccount.com") &&
      !contains(local._org_deny_admin_members, "serviceAccount:test-prod-policy-0r@test-prod-iac-core-0.iam.gserviceaccount.com") &&
      google_organization_iam_member.deny_admin["serviceAccount:test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com"].role == "roles/iam.denyAdmin"
    )
    error_message = "Org deny provisioning must grant denyAdmin to policy-0 and denyReviewer to policy-0r."
  }

  assert {
    condition = (
      contains(local._org_deny_admin_members, "serviceAccount:test-prod-bootstrap-0@test-prod-iac-core-0.iam.gserviceaccount.com") &&
      contains(local._org_deny_admin_members, "serviceAccount:test-prod-resman-0@test-prod-iac-core-0.iam.gserviceaccount.com")
    )
    error_message = "Enabling guardrail_pipeline must keep the existing bootstrap-0 and resman-0 denyAdmin grants."
  }

  assert {
    condition = (
      local._lockdown_gcs_buckets["policy"].name == "test-prod-iac-core-policy-0" &&
      google_tags_location_tag_binding.iac_bucket_lockdown["policy"].parent == "//storage.googleapis.com/projects/_/buckets/test-prod-iac-core-policy-0"
    )
    error_message = "The guardrail state bucket must carry the bucket lockdown tag."
  }

  assert {
    condition = (
      length(output.guardrail_pipeline.org_role_prerequisites["serviceAccount:test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com"]) == 0 &&
      length(output.guardrail_pipeline.org_role_prerequisites["serviceAccount:test-prod-policy-0r@test-prod-iac-core-0.iam.gserviceaccount.com"]) == 0
    )
    error_message = "With org deny provisioning, no organization prerequisites must remain."
  }
}

run "manage_iam_deny_false_skips_deny_roles" {
  command = plan

  variables {
    guardrail_pipeline = {
      enabled         = true
      manage_iam_deny = false
      manage_tags     = false
    }
    iam_deny_guardrails = {
      enabled                 = true
      provision_org_iam_roles = true
    }
  }

  assert {
    condition = (
      !contains(local._org_deny_admin_members, "serviceAccount:test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com") &&
      !contains(local.iam["roles/resourcemanager.tagAdmin"], "serviceAccount:test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com") &&
      contains(
        keys(local.iam_bindings_additive),
        "roles/orgpolicy.policyAdmin-serviceAccount:test-prod-policy-0@test-prod-iac-core-0.iam.gserviceaccount.com"
      )
    )
    error_message = "manage_iam_deny and manage_tags false must keep only the org policy grants."
  }
}

run "cicd_repository_requires_enabled" {
  command = plan

  variables {
    federated_identity_providers = {
      github-ci = {
        issuer = "github"
      }
    }
    guardrail_pipeline = {
      cicd_repository = {
        identity_provider = "github-ci"
        name              = "example-org/guardrails"
        type              = "github"
      }
    }
  }

  expect_failures = [var.guardrail_pipeline]
}

run "cicd_repository_rejects_sourcerepo" {
  command = plan

  variables {
    federated_identity_providers = {
      github-ci = {
        issuer = "github"
      }
    }
    guardrail_pipeline = {
      enabled = true
      cicd_repository = {
        identity_provider = "github-ci"
        name              = "guardrails"
        type              = "sourcerepo"
      }
    }
  }

  expect_failures = [var.guardrail_pipeline]
}

run "cicd_repository_rejects_mismatched_provider" {
  command = plan

  variables {
    federated_identity_providers = {
      github-ci = {
        issuer = "github"
      }
    }
    guardrail_pipeline = {
      enabled = true
      cicd_repository = {
        identity_provider = "github-ci"
        name              = "example-group/guardrails"
        type              = "gitlab"
      }
    }
  }

  expect_failures = [var.guardrail_pipeline]
}
