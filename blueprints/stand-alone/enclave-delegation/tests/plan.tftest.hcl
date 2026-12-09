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
      name = "organizations/123456789012/locations/us-east4/workloads/aw-1111"
      resources = [
        {
          resource_id   = 222222222222
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }
  mock_resource "google_folder" {
    defaults = {
      id   = "folders/333333333333"
      name = "folders/333333333333"
    }
  }
  mock_resource "google_access_context_manager_access_policy" {
    defaults = {
      name = "5555555555"
    }
  }
}

mock_provider "google-beta" {}

variables {
  organization_id    = "123456789012"
  billing_account_id = "000000-AAAAAA-000000"
  enclave_folder = {
    compliance_regime  = "IL5"
    existing_folder_id = "folders/998877665544"
    location           = "us-east4"
  }
}

run "existing_folder_with_scoped_access_policy_and_handoff_grants" {
  command = apply

  variables {
    scoped_access_policy = {
      title         = "acmedev-dev-vpc-sc"
      extra_admins  = ["group:enclave-sec-admins@example.com"]
      extra_readers = ["group:enclave-auditors@example.com"]
    }
    enclave_service_accounts = {
      bootstrap    = "serviceAccount:acmedev-dev-bootstrap-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      bootstrap_ro = "serviceAccount:acmedev-dev-bootstrap-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      resman       = "serviceAccount:acmedev-dev-resman-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      resman_ro    = "serviceAccount:acmedev-dev-resman-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      networking   = "serviceAccount:acmedev-prod-resman-net-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      security     = "serviceAccount:acmedev-security-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      security_ro  = "serviceAccount:acmedev-security-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
    }
  }

  assert {
    condition     = output.enclave_folder_id == "folders/998877665544"
    error_message = "Expected enclave_folder_id to match existing_folder_id."
  }

  assert {
    condition     = output.assured_workload_name == null
    error_message = "Expected assured_workload_name to be null when adopting an existing folder."
  }

  assert {
    condition     = length(module.scoped-access-policy) == 1
    error_message = "Expected scoped-access-policy module to be instantiated."
  }

  assert {
    condition = (
      module.scoped-access-policy[0].access_policy.parent == "organizations/123456789012" &&
      module.scoped-access-policy[0].access_policy.title == "acmedev-dev-vpc-sc" &&
      tolist(module.scoped-access-policy[0].access_policy.scopes) == tolist(["folders/998877665544"]) &&
      output.scoped_access_policy_id == "5555555555"
    )
    error_message = "Expected scoped AccessPolicy to target organizations/123456789012 and scope strictly to folders/998877665544."
  }

  assert {
    condition = (
      length(output.scoped_access_policy_iam_binding_keys) == 4 &&
      contains(output.scoped_access_policy_iam_binding_keys, "admin_serviceAccount_acmedev-security-0_acmedev-dev-iac-core-0_iam_gserviceaccount_com") &&
      contains(output.scoped_access_policy_iam_binding_keys, "reader_serviceAccount_acmedev-security-0r_acmedev-dev-iac-core-0_iam_gserviceaccount_com")
    )
    error_message = "Expected delegated admin and reader IAM bindings on the scoped AccessPolicy."
  }

  assert {
    condition = alltrue([
      for _, b in local._scoped_access_policy_iam_bindings_additive :
      contains([
        "roles/accesscontextmanager.policyEditor",
        "roles/accesscontextmanager.policyReader",
      ], b.role)
    ])
    error_message = "Expected least-privilege policyEditor and policyReader roles on the scoped AccessPolicy by default."
  }

  assert {
    condition = alltrue([
      for _, b in local._org_iam_bindings_additive :
      b.role != "roles/accesscontextmanager.policyAdmin" &&
      b.role != "roles/assuredworkloads.admin" &&
      b.role != "roles/assuredworkloads.reader"
    ])
    error_message = "Expected zero org-level ACM admin or Assured Workloads grants when adopting an existing folder."
  }

  assert {
    condition = (
      contains(output.org_iam_binding_keys, "bootstrap_orgpolicy_admin") &&
      contains(output.org_iam_binding_keys, "resman_orgpolicy_admin") &&
      contains(output.org_iam_binding_keys, "bootstrap_ro_orgpolicy_viewer") &&
      contains(output.org_iam_binding_keys, "resman_ro_orgpolicy_viewer") &&
      contains(output.org_iam_binding_keys, "networking_org_firewall_lro") &&
      contains(output.org_iam_binding_keys, "security_cloudasset_viewer")
    )
    error_message = "Expected targeted org handoff bindings for orgpolicy, networking LROs, and security CAI viewer."
  }

  assert {
    condition = (
      contains(output.folder_iam_binding_keys, "bootstrap_ro_security_reviewer") &&
      contains(output.folder_iam_binding_keys, "resman_ro_security_reviewer")
    )
    error_message = "Expected additive folder roles/iam.securityReviewer bindings for read-only SAs."
  }

  assert {
    condition     = length(output.billing_iam_binding_keys) == 4
    error_message = "Expected additive roles/billing.user bindings for bootstrap, resman, networking, and security SAs."
  }

  assert {
    condition = (
      output.stage0_bootstrap_tfvars.assured_workloads.existing_folder_id == "folders/998877665544" &&
      output.stage0_bootstrap_tfvars.deploy_org_resources.org_policy_custom_constraints == false &&
      output.stage3_security_vpc_sc_tfvars.access_policy == "5555555555" &&
      output.stage3_security_vpc_sc_tfvars.project_id_search_scope == "folders/998877665544" &&
      output.stage3_security_vpc_sc_tfvars.resource_discovery.parent == "folders/998877665544"
    )
    error_message = "Expected Stage 0 and Stage 3 handoff outputs to reference folders/998877665544 and policy 5555555555."
  }
}

run "phase1_create_assured_workloads_folder_and_scoped_policy_without_sas" {
  command = apply

  variables {
    enclave_folder = {
      compliance_regime = "IL5"
      display_name      = "StellarEngine-acmedev-dev"
      location          = "US-EAST4"
      parent            = "folders/112233445566"
    }
    enclave_service_accounts = {}
    scoped_access_policy = {
      title = "acmedev-dev-vpc-sc"
    }
  }

  assert {
    condition     = length(module.org-handoff-iam) == 0
    error_message = "Expected zero org-handoff-iam modules during Phase 1 before SAs exist."
  }

  assert {
    condition     = length(module.billing-handoff-iam) == 0
    error_message = "Expected zero billing-handoff-iam modules during Phase 1 before SAs exist."
  }

  assert {
    condition = (
      output.enclave_folder_id == "folders/222222222222" &&
      output.assured_workload_name == "organizations/123456789012/locations/us-east4/workloads/aw-1111" &&
      tolist(module.scoped-access-policy[0].access_policy.scopes) == tolist(["folders/222222222222"]) &&
      length(output.scoped_access_policy_iam_binding_keys) == 0
    )
    error_message = "Expected Phase 1 AW creation to wire CONSUMER_FOLDER folders/222222222222 into the scoped AccessPolicy."
  }

  assert {
    condition = (
      local._create_aw_folder == true &&
      output.stage0_bootstrap_tfvars.assured_workloads.location == "us-east4" &&
      output.stage0_bootstrap_tfvars.assured_workloads.regime == "IL5"
    )
    error_message = "Expected Phase 1 AW creation with lowercase normalized location."
  }
}

run "standard_folder_with_existing_scoped_policy_and_optional_grants" {
  command = apply

  variables {
    enclave_folder = {
      compliance_regime = "COMPLIANCE_REGIME_UNSPECIFIED"
      display_name      = "StellarEngine-acmedev-nonreg"
      location          = "us-east4"
    }
    scoped_access_policy = {
      admin_role         = "roles/accesscontextmanager.policyAdmin"
      existing_policy_id = "1234567890"
    }
    org_handoff_grants = {
      grant_assured_workloads_reader = true
      grant_iam_deny_roles           = true
      networking_lro_role            = "organizations/123456789012/roles/tenantNetworkAdmin"
    }
    enclave_service_accounts = {
      bootstrap    = "serviceAccount:acmedev-dev-bootstrap-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      bootstrap_ro = "serviceAccount:acmedev-dev-bootstrap-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      networking   = "serviceAccount:acmedev-prod-resman-net-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      security     = "serviceAccount:acmedev-security-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
    }
  }

  assert {
    condition = (
      local._create_aw_folder == false &&
      local._create_folder == true &&
      output.enclave_folder_id == "folders/333333333333" &&
      output.assured_workload_name == null
    )
    error_message = "Expected COMPLIANCE_REGIME_UNSPECIFIED to create a standard folder instead of Assured Workloads."
  }

  assert {
    condition     = output.scoped_access_policy_id == "1234567890"
    error_message = "Expected existing_policy_id to pass through to scoped_access_policy_id."
  }

  assert {
    condition     = output.stage3_security_vpc_sc_tfvars.access_policy == "1234567890"
    error_message = "Expected Stage 3 handoff output to surface existing scoped access policy ID."
  }

  assert {
    condition = (
      contains(output.org_iam_binding_keys, "bootstrap_aw_reader") &&
      contains(output.org_iam_binding_keys, "bootstrap_ro_aw_reader") &&
      contains(output.org_iam_binding_keys, "bootstrap_iam_deny_admin") &&
      contains(output.org_iam_binding_keys, "bootstrap_ro_iam_deny_reviewer") &&
      local._org_iam_bindings_additive["networking_org_firewall_lro"].role == "organizations/123456789012/roles/tenantNetworkAdmin"
    )
    error_message = "Expected optional AW reader, IAM Deny, and custom tenantNetworkAdmin LRO grants."
  }
}

run "reject_parent_with_existing_folder_id" {
  command = plan

  variables {
    enclave_folder = {
      existing_folder_id = "folders/998877665544"
      parent             = "folders/112233445566"
    }
  }

  expect_failures = [
    var.enclave_folder,
  ]
}

run "reject_access_policy_prefix_in_existing_policy_id" {
  command = plan

  variables {
    scoped_access_policy = {
      existing_policy_id = "accessPolicies/1234567890"
    }
  }

  expect_failures = [
    var.scoped_access_policy,
  ]
}

run "reject_non_numeric_organization_id" {
  command = plan

  variables {
    organization_id = "organizations/123456789012"
  }

  expect_failures = [
    var.organization_id,
  ]
}

run "reject_invalid_scoped_access_policy_admin_role" {
  command = plan

  variables {
    scoped_access_policy = {
      title      = "acmedev-dev-vpc-sc"
      admin_role = "roles/owner"
    }
  }

  expect_failures = [
    var.scoped_access_policy,
  ]
}
