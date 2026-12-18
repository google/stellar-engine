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
      name = "organizations/123456789012/locations/us-east4/workloads/wl-default"
      resources = [
        {
          resource_id   = "222222222222"
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }
  mock_resource "google_folder" {
    defaults = {
      id   = "folders/777777777777"
      name = "folders/777777777777"
    }
  }
  mock_resource "google_access_context_manager_access_policy" {
    defaults = {
      name = "987654321098"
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
  env                  = "org"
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

run "empty_enclaves_default_creates_zero_enclave_resources" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  assert {
    condition     = length(module.enclave-folders) == 0
    error_message = "Expected zero enclave folder modules when enclaves is empty."
  }

  assert {
    condition     = length(module.enclave-access-policies) == 0
    error_message = "Expected zero enclave Access Policy modules when enclaves is empty."
  }

  assert {
    condition     = length(google_billing_account_iam_member.enclave_billing_user) == 0
    error_message = "Expected zero enclave billing IAM bindings when enclaves is empty."
  }

  assert {
    condition     = length(local._enclave_acm_bootstrap_sa_bindings) == 0
    error_message = "Expected zero Access Context Manager bootstrap SA bindings when no scoped policy is configured."
  }

  assert {
    condition     = length(local._enclave_org_iam_authoritative) == 0 && length(local._enclave_org_iam_bindings_additive) == 0
    error_message = "Expected zero enclave org IAM bindings when enclaves is empty."
  }

  assert {
    condition     = length(output.enclaves) == 0
    error_message = "Expected empty enclaves output map when enclaves is empty."
  }

  assert {
    condition     = !contains(keys(local.tfvars), "enclaves")
    error_message = "Expected local.tfvars (0-bootstrap.auto.tfvars.json) to omit enclaves so downstream stages receive no undeclared variables."
  }
}

run "phase1_aw_folder_and_scoped_access_policy" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  override_resource {
    target          = module.enclave-folders["dev"].google_assured_workloads_workload.folder[0]
    override_during = plan
    values = {
      name = "organizations/123456789012/locations/us-east4/workloads/wl-dev"
      resources = [
        {
          resource_id   = "333333333333"
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }

  override_resource {
    target          = module.enclave-access-policies["dev"].google_access_context_manager_access_policy.default[0]
    override_during = plan
    values = {
      name = "987654321098"
    }
  }

  variables {
    enclaves = {
      dev = {
        enclave_folder = {
          compliance_regime = "FEDRAMP_HIGH"
          display_name      = "StellarEngine-acmedev-dev"
          location          = "US-EAST4"
        }
        scoped_access_policy = {
          title = "acmedev-dev-vpc-sc"
        }
      }
    }
  }

  assert {
    condition     = module.enclave-folders["dev"].id == "folders/333333333333"
    error_message = "Expected enclave-folders[\"dev\"] to resolve the Assured Workloads consumer folder ID."
  }

  assert {
    condition     = module.enclave-access-policies["dev"].id == "987654321098"
    error_message = "Expected enclave-access-policies[\"dev\"] to expose the bare numeric Access Policy ID."
  }

  assert {
    condition = (
      local._enclave_acm_bootstrap_sa_bindings["enclave_bootstrap_acm_policy_admin"].role == "roles/accesscontextmanager.policyAdmin" &&
      local._enclave_acm_bootstrap_sa_bindings["enclave_bootstrap_acm_policy_admin"].member == module.automation-tf-bootstrap-sa.iam_email &&
      local._enclave_acm_bootstrap_sa_bindings["enclave_bootstrap_r_acm_policy_reader"].role == "roles/accesscontextmanager.policyReader" &&
      local._enclave_acm_bootstrap_sa_bindings["enclave_bootstrap_r_acm_policy_reader"].member == module.automation-tf-bootstrap-r-sa.iam_email
    )
    error_message = "Expected Layer 0a bootstrap SAs to receive conditional additive Access Context Manager roles when scoped_access_policy is enabled."
  }

  assert {
    condition = (
      output.enclaves["dev"].assured_workload_name == "organizations/123456789012/locations/us-east4/workloads/wl-dev" &&
      output.enclaves["dev"].enclave_folder_id == "folders/333333333333" &&
      output.enclaves["dev"].scoped_access_policy_id == "987654321098"
    )
    error_message = "Expected enclaves[\"dev\"] outputs to expose workload name, folder ID, and scoped Access Policy ID."
  }

  assert {
    condition = (
      output.enclaves["dev"].stage0_bootstrap_tfvars.assured_workloads.existing_folder_id == "folders/333333333333" &&
      output.enclaves["dev"].stage0_bootstrap_tfvars.assured_workloads.location == "us-east4" &&
      output.enclaves["dev"].stage0_bootstrap_tfvars.assured_workloads.regime == "FEDRAMP_HIGH" &&
      alltrue([for v in values(output.enclaves["dev"].stage0_bootstrap_tfvars.deploy_org_resources) : v == false]) &&
      contains(keys(output.enclaves["dev"].stage0_bootstrap_tfvars), "existing_custom_roles")
    )
    error_message = "Expected stage0_bootstrap_tfvars to emit normalized existing_folder_id, all-false deploy_org_resources, and existing_custom_roles."
  }

  assert {
    condition = (
      output.enclaves["dev"].stage3_security_vpc_sc_tfvars.access_policy == "987654321098" &&
      output.enclaves["dev"].stage3_security_vpc_sc_tfvars.project_id_search_scope == "folders/333333333333" &&
      output.enclaves["dev"].stage3_security_vpc_sc_tfvars.resource_discovery.parent == "folders/333333333333"
    )
    error_message = "Expected stage3_security_vpc_sc_tfvars to scope access_policy and discovery strictly to the enclave."
  }

  assert {
    condition = (
      length(output.enclaves["dev"].billing_iam_binding_keys) == 0 &&
      length(output.enclaves["dev"].folder_iam_binding_keys) == 0 &&
      length(output.enclaves["dev"].org_iam_authoritative_roles) == 0 &&
      length(output.enclaves["dev"].org_iam_binding_keys) == 0 &&
      length(output.enclaves["dev"].scoped_access_policy_iam_binding_keys) == 0
    )
    error_message = "Expected Phase 1 with empty enclave_service_accounts to create zero enclave handoff IAM bindings."
  }
}

run "phase2_full_handoff_and_authoritative_aw_merge" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  override_resource {
    target          = module.enclave-folders["dev"].google_assured_workloads_workload.folder[0]
    override_during = plan
    values = {
      name = "organizations/123456789012/locations/us-east4/workloads/wl-dev"
      resources = [
        {
          resource_id   = "333333333333"
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }

  override_resource {
    target          = module.enclave-access-policies["dev"].google_access_context_manager_access_policy.default[0]
    override_during = plan
    values = {
      name = "987654321098"
    }
  }

  variables {
    enclaves = {
      dev = {
        enclave_folder = {
          compliance_regime = "FEDRAMP_HIGH"
          display_name      = "StellarEngine-acmedev-dev"
          location          = "us-east4"
        }
        scoped_access_policy = {
          title = "acmedev-dev-vpc-sc"
        }
        enclave_service_accounts = {
          bootstrap           = "serviceAccount:acmedev-dev-bootstrap-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
          bootstrap_ro        = "serviceAccount:acmedev-dev-bootstrap-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
          extra_billing_users = ["serviceAccount:acmedev-pf-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"]
          networking          = "serviceAccount:acmedev-prod-resman-net-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
          resman              = "serviceAccount:acmedev-dev-resman-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
          resman_ro           = "serviceAccount:acmedev-dev-resman-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
          security            = "serviceAccount:acmedev-security-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
          security_ro         = "serviceAccount:acmedev-prod-resman-sec-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
        }
        org_handoff_grants = {
          grant_assured_workloads_reader = true
          grant_iam_deny_roles           = true
          grant_org_policy_roles         = true
          networking_lro_role            = "organizations/123456789012/roles/tenantNetworkAdmin"
        }
      }
    }
  }

  assert {
    condition = output.enclaves["dev"].org_iam_binding_keys == tolist([
      "bootstrap_iam_deny_admin",
      "bootstrap_orgpolicy_admin",
      "bootstrap_ro_iam_deny_reviewer",
      "bootstrap_ro_orgpolicy_viewer",
      "networking_org_firewall_lro",
      "resman_orgpolicy_admin",
      "resman_ro_orgpolicy_viewer",
      "security_cloudasset_viewer",
    ])
    error_message = "Expected exact additive org IAM handoff keys for Phase 2."
  }

  assert {
    condition = (
      output.enclaves["dev"].org_iam_authoritative_roles == tolist(["roles/assuredworkloads.reader"]) &&
      contains(
        local._enclave_org_iam_authoritative["roles/assuredworkloads.reader"],
        "serviceAccount:acmedev-dev-bootstrap-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      ) &&
      contains(
        local._enclave_org_iam_authoritative["roles/assuredworkloads.reader"],
        "serviceAccount:acmedev-dev-bootstrap-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      ) &&
      !contains(
        [for _, b in local._enclave_org_iam_bindings_additive : b.role],
        "roles/assuredworkloads.reader"
      )
    )
    error_message = "Expected optional roles/assuredworkloads.reader to merge into authoritative module.organization.iam rather than additive bindings."
  }

  assert {
    condition = (
      contains(
        keys(google_organization_iam_member.deny_admin),
        "serviceAccount:acmedev-dev-bootstrap-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      ) &&
      contains(
        keys(google_organization_iam_member.deny_reviewer),
        "serviceAccount:acmedev-dev-bootstrap-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      )
    )
    error_message = "Expected opt-in grant_iam_deny_roles to bind roles/iam.denyAdmin and roles/iam.denyReviewer via iam-deny.tf at org scope."
  }

  assert {
    condition = !contains(
      [for _, b in local._enclave_org_iam_bindings_additive : b.role],
      "roles/accesscontextmanager.policyAdmin"
    )
    error_message = "Expected zero organization-wide roles/accesscontextmanager.policyAdmin grants for enclave service accounts."
  }

  assert {
    condition = (
      output.enclaves["dev"].folder_iam_binding_keys == tolist([
        "bootstrap_ro_security_reviewer",
        "resman_ro_security_reviewer",
      ])
    )
    error_message = "Expected read-only bootstrap and resman SAs to receive folder-scoped roles/iam.securityReviewer."
  }

  assert {
    condition = (
      length(output.enclaves["dev"].scoped_access_policy_iam_binding_keys) == 2 &&
      contains(
        [for _, b in local._enclave_scoped_access_policy_iam_bindings["dev"] : "${b.role}:${b.member}"],
        "roles/accesscontextmanager.policyEditor:serviceAccount:acmedev-security-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      ) &&
      contains(
        [for _, b in local._enclave_scoped_access_policy_iam_bindings["dev"] : "${b.role}:${b.member}"],
        "roles/accesscontextmanager.policyReader:serviceAccount:acmedev-prod-resman-sec-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      )
    )
    error_message = "Expected scoped Access Policy to grant policyEditor to security SA and policyReader to security_ro SA."
  }

  assert {
    condition = (
      length(google_billing_account_iam_member.enclave_billing_user) == 5 &&
      length(output.enclaves["dev"].billing_iam_binding_keys) == 5
    )
    error_message = "Expected 5 additive roles/billing.user bindings inheriting var.billing_account.id."
  }
}

run "phase2_billing_no_iam_skips_inherited_billing_bindings" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    billing_account = {
      id           = "000000-AAAAAA-000000"
      is_org_level = false
      no_iam       = true
    }
    enclaves = {
      dev = {
        enclave_folder = {
          compliance_regime = "FEDRAMP_HIGH"
          display_name      = "StellarEngine-acmedev-dev"
          location          = "us-east4"
        }
        enclave_service_accounts = {
          bootstrap = "serviceAccount:acmedev-dev-bootstrap-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
          resman    = "serviceAccount:acmedev-dev-resman-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
        }
      }
    }
  }

  assert {
    condition     = length(google_billing_account_iam_member.enclave_billing_user) == 0
    error_message = "Expected zero billing IAM bindings when billing_account.no_iam = true and enclave billing_account_id is unset."
  }

  assert {
    condition     = length(output.enclaves["dev"].billing_iam_binding_keys) == 0
    error_message = "Expected empty billing_iam_binding_keys when billing IAM is disabled."
  }

  assert {
    condition     = length(output.enclaves["dev"].org_iam_binding_keys) == 0
    error_message = "Expected default grant_org_policy_roles = false to emit zero org IAM handoff bindings when only bootstrap and resman SAs are populated."
  }
}

run "existing_folder_adoption_disables_security_reviewer_and_org_policy" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    enclaves = {
      adopted = {
        enclave_folder = {
          compliance_regime  = "IL5"
          existing_folder_id = "folders/555555555555"
          location           = "us-east4"
        }
        enclave_service_accounts = {
          bootstrap    = "serviceAccount:acmedev-dev-bootstrap-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
          bootstrap_ro = "serviceAccount:acmedev-dev-bootstrap-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
          resman       = "serviceAccount:acmedev-dev-resman-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
          resman_ro    = "serviceAccount:acmedev-dev-resman-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
        }
        org_handoff_grants = {
          grant_billing_user             = false
          grant_folder_security_reviewer = false
        }
      }
    }
  }

  assert {
    condition = (
      module.enclave-folders["adopted"].id == "folders/555555555555" &&
      output.enclaves["adopted"].assured_workload_name == null &&
      length(module.enclave-access-policies) == 0 &&
      length(local._enclave_acm_bootstrap_sa_bindings) == 0
    )
    error_message = "Expected adopted folder to skip workload creation and Access Policy creation."
  }

  assert {
    condition = (
      length(output.enclaves["adopted"].folder_iam_binding_keys) == 0 &&
      length(output.enclaves["adopted"].org_iam_binding_keys) == 0 &&
      length(output.enclaves["adopted"].billing_iam_binding_keys) == 0
    )
    error_message = "Expected disabled folder securityReviewer and billing toggles plus default grant_org_policy_roles = false to emit zero bindings."
  }
}

run "standard_folder_and_existing_access_policy_attachment" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  override_resource {
    target          = module.enclave-folders["sandbox"].google_folder.folder[0]
    override_during = plan
    values = {
      id   = "folders/777777777777"
      name = "folders/777777777777"
    }
  }

  variables {
    enclaves = {
      sandbox = {
        enclave_folder = {
          compliance_regime = "COMPLIANCE_REGIME_UNSPECIFIED"
          display_name      = "Sandbox-Enclave"
          location          = "us-east4"
          parent            = "folders/444444444444"
        }
        scoped_access_policy = {
          admin_role         = "roles/accesscontextmanager.policyAdmin"
          existing_policy_id = "112233445566"
          extra_admins       = ["group:sandbox-sec-admins@example.com"]
        }
        enclave_service_accounts = {
          security = "serviceAccount:acmesbx-security-0@acmesbx-sbx-iac-core-0.iam.gserviceaccount.com"
        }
      }
    }
  }

  assert {
    condition = (
      output.enclaves["sandbox"].assured_workload_name == null &&
      output.enclaves["sandbox"].enclave_folder_id == "folders/777777777777" &&
      output.enclaves["sandbox"].scoped_access_policy_id == "112233445566"
    )
    error_message = "Expected standard folder and existing scoped Access Policy attachment to resolve cleanly."
  }

  assert {
    condition = (
      length(output.enclaves["sandbox"].scoped_access_policy_iam_binding_keys) == 2 &&
      contains(
        [for _, b in local._enclave_scoped_access_policy_iam_bindings["sandbox"] : "${b.role}:${b.member}"],
        "roles/accesscontextmanager.policyAdmin:group:sandbox-sec-admins@example.com"
      )
    )
    error_message = "Expected existing scoped Access Policy to receive policyAdmin bindings for security SA and extra_admins."
  }
}

run "reject_enclaves_when_deploy_org_iam_false" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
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
    enclaves = {
      dev = {
        enclave_folder = {
          display_name = "StellarEngine-acmedev-dev"
        }
      }
    }
  }

  expect_failures = [
    var.enclaves,
  ]
}

run "reject_invalid_enclave_key" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    enclaves = {
      Dev_1 = {
        enclave_folder = {
          display_name = "StellarEngine-acmedev-dev"
        }
      }
    }
  }

  expect_failures = [
    var.enclaves,
  ]
}

run "reject_existing_folder_and_parent_together" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    enclaves = {
      dev = {
        enclave_folder = {
          existing_folder_id = "folders/555555555555"
          parent             = "folders/444444444444"
        }
      }
    }
  }

  expect_failures = [
    var.enclaves,
  ]
}

run "reject_access_policies_prefix_in_existing_policy_id" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    enclaves = {
      dev = {
        enclave_folder = {
          display_name = "StellarEngine-acmedev-dev"
        }
        scoped_access_policy = {
          existing_policy_id = "accessPolicies/112233445566"
        }
      }
    }
  }

  expect_failures = [
    var.enclaves,
  ]
}

run "reject_invalid_scoped_access_policy_admin_role" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    enclaves = {
      dev = {
        enclave_folder = {
          display_name = "StellarEngine-acmedev-dev"
        }
        scoped_access_policy = {
          admin_role = "roles/owner"
          title      = "acmedev-dev-vpc-sc"
        }
      }
    }
  }

  expect_failures = [
    var.enclaves,
  ]
}

run "reject_non_service_account_enclave_principal" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    enclaves = {
      dev = {
        enclave_folder = {
          display_name = "StellarEngine-acmedev-dev"
        }
        enclave_service_accounts = {
          bootstrap = "user:alice@example.com"
        }
      }
    }
  }

  expect_failures = [
    var.enclaves,
  ]
}

run "reject_missing_display_name_for_new_folder" {
  command = plan

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    enclaves = {
      dev = {
        enclave_folder = {
          compliance_regime = "FEDRAMP_HIGH"
        }
      }
    }
  }

  expect_failures = [
    var.enclaves,
  ]
}
