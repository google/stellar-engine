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
  logging = {
    project_id     = "se-prod-audit-logs-0"
    project_number = "200000000001"
  }
  prefix = "se"
  shared_vpc_host_projects = {
    dev  = "se-dev-net-host-0"
    prod = "se-prod-net-host-0"
  }
}

# 1a. Automation SA keyless impersonation and WIF IAM bindings plan cleanly.
run "plan_automation_sa_impersonation_and_wif_iam" {
  command   = plan
  state_key = "plan_automation_sa_impersonation_and_wif_iam"

  variables {
    tenants = {
      beta = {
        descriptive_name = "Beta Prod"
        environment      = "prod"
        lifecycle_state  = "active"
        automation = {
          service_accounts = {
            rw = {
              description = "Beta read/write automation."
              iam = {
                "roles/iam.serviceAccountTokenCreator" = [
                  "group:beta-prod-admins@example.com",
                ]
                "roles/iam.workloadIdentityUser" = [
                  "principalSet://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/ci/attribute.repository/example/beta",
                ]
              }
            }
            ro = {
              description = "Beta read-only automation."
              iam = {
                "roles/iam.serviceAccountUser" = [
                  "serviceAccount:ci-plan@test-iac-core-0.iam.gserviceaccount.com",
                ]
              }
            }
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
      contains(
        keys(local.pf_folders["prod/beta"].automation.service_accounts["rw"].iam),
        "roles/iam.serviceAccountTokenCreator"
      ) &&
      contains(
        keys(local.pf_folders["prod/beta"].automation.service_accounts["rw"].iam),
        "roles/iam.workloadIdentityUser"
      ) &&
      contains(
        keys(local.pf_folders["prod/beta"].automation.service_accounts["ro"].iam),
        "roles/iam.serviceAccountUser"
      )
    )
    error_message = "Expected allowlisted automation SA impersonation/WIF IAM."
  }

  assert {
    condition = (
      local.pf_folders[
        "prod/beta"
      ].automation.bucket.iam["roles/storage.legacyObjectOwner"] == [] &&
      local.pf_folders[
        "prod/beta"
      ].automation.bucket.iam["roles/storage.legacyObjectReader"] == []
    )
    error_message = "Expected tf-state bucket to evict legacy object roles."
  }
}

# 1b. Reject non-allowlisted roles on automation.service_accounts.*.iam.
run "reject_automation_sa_non_allowlisted_role" {
  command   = plan
  state_key = "reject_automation_sa_non_allowlisted_role"

  variables {
    tenants = {
      bad = {
        environment     = "dev"
        lifecycle_state = "active"
        automation = {
          service_accounts = {
            rw = {
              iam = {
                "roles/iam.serviceAccountAdmin" = [
                  "group:bad-admins@example.com",
                ]
              }
            }
          }
        }
        projects = {
          app-0 = {}
        }
      }
    }
  }

  expect_failures = [
    var.tenants,
  ]
}

# 1c. Reject public or org-wide principals on automation.service_accounts.*.iam.
run "reject_automation_sa_unsafe_member" {
  command   = plan
  state_key = "reject_automation_sa_unsafe_member"

  variables {
    tenants = {
      bad = {
        environment     = "dev"
        lifecycle_state = "active"
        automation = {
          service_accounts = {
            rw = {
              iam = {
                "roles/iam.serviceAccountTokenCreator" = [
                  "allUsers",
                ]
              }
            }
          }
        }
        projects = {
          app-0 = {}
        }
      }
    }
  }

  expect_failures = [
    var.tenants,
  ]
}

# 2a. external_gate creates stage-owned project shells and reuses them.
run "plan_external_gate_creates_shells_and_reuses_projects" {
  command   = plan
  state_key = "plan_external_gate_creates_shells_and_reuses_projects"

  variables {
    billing_account      = null
    billing_linkage_mode = "external_gate"
  }

  assert {
    condition = (
      contains(keys(google_project.tenant_project_shells), "dev/acme/app-0") &&
      contains(keys(google_project.tenant_project_shells), "dev/acme/data-0") &&
      google_project.tenant_project_shells["dev/acme/app-0"].project_id == (
        "se-dev-acme-app-0"
      ) &&
      google_project.tenant_project_shells["dev/acme/app-0"].auto_create_network == true &&
      google_project.tenant_project_shells["dev/acme/app-0"].deletion_policy == "PREVENT" &&
      contains(keys(module.tenant-projects), "dev/acme/app-0")
    )
    error_message = "Expected external_gate shells and reused tenant projects."
  }
}

# 2b. billing_enabled = false in external_gate holds project config cleanly.
run "plan_external_gate_billing_enabled_false_holds_project_config" {
  command   = plan
  state_key = "plan_external_gate_billing_enabled_false_holds_project_config"

  variables {
    billing_account      = null
    billing_linkage_mode = "external_gate"
    tenants = {
      gated = {
        descriptive_name = "Gated Dev"
        environment      = "dev"
        lifecycle_state  = "active"
        projects = {
          pending-0 = {
            billing_enabled = false
            services        = ["bigquery.googleapis.com"]
            kms_services = {
              "bigquery.googleapis.com" = ["us-east4-tenant"]
            }
            service_accounts = {
              pending-sa = {}
            }
          }
          ready-0 = {
            billing_enabled = true
            services        = ["logging.googleapis.com"]
          }
        }
      }
    }
  }

  assert {
    condition = (
      contains(
        keys(google_project.tenant_project_shells),
        "dev/gated/pending-0"
      ) &&
      !contains(keys(module.tenant-projects), "dev/gated/pending-0") &&
      contains(keys(module.tenant-projects), "dev/gated/ready-0") &&
      !contains(keys(local.tenant_bigquery_projects), "dev/gated/pending-0") &&
      !contains(
        keys(local.tenant_workload_sas),
        "dev/gated/pending-0/pending-sa"
      ) &&
      output.tenant_projects["dev/gated/pending-0"] == "se-dev-gated-pending-0" &&
      output.tenant_projects["dev/gated/ready-0"] == "se-dev-gated-ready-0"
    )
    error_message = "Expected billing_enabled = false to create shell only."
  }
}

# 2d. Reject billing_enabled = false when billing_linkage_mode is managed.
run "reject_billing_enabled_false_in_managed_mode" {
  command   = plan
  state_key = "reject_billing_enabled_false_in_managed_mode"

  variables {
    tenants = {
      bad = {
        environment     = "dev"
        lifecycle_state = "active"
        projects = {
          app-0 = {
            billing_enabled = false
          }
        }
      }
    }
  }

  expect_failures = [
    var.tenants,
  ]
}

# 3a. Enabling aiplatform.googleapis.com skips non-primary lazy Vertex agents.
run "plan_vertex_ai_auto_skips_lazy_service_agents" {
  command   = plan
  state_key = "plan_vertex_ai_auto_skips_lazy_service_agents"

  variables {
    tenants = {
      ml = {
        environment     = "dev"
        lifecycle_state = "active"
        projects = {
          vertex-0 = {
            services = [
              "aiplatform.googleapis.com",
              "logging.googleapis.com",
            ]
          }
        }
      }
    }
  }

  assert {
    condition = (
      length(local._lazy_vertex_service_agents) == 18 &&
      !contains(local._lazy_vertex_service_agents, "aiplatform") &&
      contains(
        local.tenant_projects["dev/ml/vertex-0"].service_agents_config.skip_iam,
        "aiplatform-cc"
      ) &&
      contains(
        local.tenant_projects["dev/ml/vertex-0"].service_agents_config.skip_iam,
        "vertex-shtune"
      ) &&
      contains(
        local.tenant_projects["dev/ml/vertex-0"].service_agents_config.skip_iam,
        "vertex-rag"
      ) &&
      !contains(
        local.tenant_projects["dev/ml/vertex-0"].service_agents_config.skip_iam,
        "aiplatform"
      ) &&
      local.tenant_projects["dev/ml/vertex-0"].service_agents_config.grant_service_agent_editor == false &&
      length(
        local.tenant_projects["dev/acme/app-0"].service_agents_config.skip_iam
      ) == 0
    )
    error_message = "Expected lazy Vertex JIT agents skipped while keeping primary."
  }
}

# 3b. Stage-level and per-project service_agents_config.skip_iam merge cleanly.
run "plan_custom_service_agents_skip_iam_override" {
  command   = plan
  state_key = "plan_custom_service_agents_skip_iam_override"

  variables {
    service_agents_config = {
      skip_iam                = ["logging"]
      skip_lazy_vertex_agents = false
    }
    tenants = {
      ml = {
        environment     = "dev"
        lifecycle_state = "active"
        projects = {
          vertex-0 = {
            services = ["aiplatform.googleapis.com"]
            service_agents_config = {
              skip_iam = ["vertex-shtune"]
            }
          }
        }
      }
    }
  }

  assert {
    condition = (
      contains(
        local.tenant_projects["dev/ml/vertex-0"].service_agents_config.skip_iam,
        "logging"
      ) &&
      contains(
        local.tenant_projects["dev/ml/vertex-0"].service_agents_config.skip_iam,
        "vertex-shtune"
      ) &&
      !contains(
        local.tenant_projects["dev/ml/vertex-0"].service_agents_config.skip_iam,
        "aiplatform-cc"
      )
    )
    error_message = "Expected stage and project skip_iam overrides to merge."
  }
}

# 3c. Reject unknown service agent name in service_agents_config.skip_iam.
run "reject_unknown_service_agent_in_skip_iam" {
  command   = plan
  state_key = "reject_unknown_service_agent_in_skip_iam"

  variables {
    tenants = {
      bad = {
        environment     = "dev"
        lifecycle_state = "active"
        projects = {
          app-0 = {
            service_agents_config = {
              skip_iam = ["nonexistent-agent"]
            }
          }
        }
      }
    }
  }

  expect_failures = [
    var.tenants,
  ]
}

# 4a. Opt-in delegated projectIamAdmin defaults to Stage 0 SoD tenant roles.
run "plan_delegated_project_iam_admin_default_sod_roles" {
  command   = plan
  state_key = "plan_delegated_project_iam_admin_default_sod_roles"

  variables {
    custom_roles = {
      organization_iam_admin = (
        "organizations/123456789012/roles/organizationIamAdmin"
      )
      tenant_key_manager = (
        "organizations/123456789012/roles/tenantKeyManager"
      )
      tenant_project_admin = (
        "organizations/123456789012/roles/tenantProjectAdmin"
      )
      tenant_readonly = "organizations/123456789012/roles/tenantReadOnly"
    }
    delegated_project_iam_admin = {
      enabled = true
    }
    tenants = {
      delta = {
        environment     = "dev"
        lifecycle_state = "active"
        delegated_iam_admin_principals = [
          "group:delta-admins@example.com",
        ]
        projects = {
          app-0 = {
            delegated_iam_admin_principals = [
              "serviceAccount:delta-ci@test-iac-core-0.iam.gserviceaccount.com",
            ]
          }
        }
      }
    }
  }

  assert {
    condition = (
      length(
        local.tenant_projects["dev/delta/app-0"].effective_iam_bindings_additive
      ) == 2 &&
      local._delegated_iam_condition_expression == join("", [
        "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly([",
        "'organizations/123456789012/roles/tenantKeyManager',",
        "'organizations/123456789012/roles/tenantProjectAdmin',",
        "'organizations/123456789012/roles/tenantReadOnly'",
        "])",
      ]) &&
      !strcontains(
        local._delegated_iam_condition_expression,
        "organizationIamAdmin"
      ) &&
      length(
        local.tenant_projects["dev/acme/app-0"].effective_iam_bindings_additive
      ) == 0
    )
    error_message = "Expected conditional delegated projectIamAdmin for SoD roles."
  }
}

# 4b. Opt-in delegated projectIamAdmin accepts explicit safe role allowlist.
run "plan_delegated_project_iam_admin_custom_allowlist" {
  command   = plan
  state_key = "plan_delegated_project_iam_admin_custom_allowlist"

  variables {
    custom_roles = {
      tenant_readonly = "organizations/123456789012/roles/tenantReadOnly"
    }
    delegated_project_iam_admin = {
      enabled = true
      allowed_roles = [
        "roles/viewer",
        "$custom_roles:tenant_readonly",
        "roles/bigquery.dataViewer",
      ]
    }
    tenants = {
      delta = {
        environment                    = "dev"
        lifecycle_state                = "active"
        delegated_iam_admin_principals = ["group:delta-admins@example.com"]
        projects = {
          app-0 = {}
        }
      }
    }
  }

  assert {
    condition = local._delegated_iam_condition_expression == join("", [
      "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly([",
      "'organizations/123456789012/roles/tenantReadOnly',",
      "'roles/bigquery.dataViewer',",
      "'roles/viewer'",
      "])",
    ])
    error_message = "Expected sorted resolved custom allowlist in CEL condition."
  }
}

# 4c. Reject delegated_iam_admin_principals when stage capability is off.
run "reject_delegated_iam_principals_when_disabled" {
  command   = plan
  state_key = "reject_delegated_iam_principals_when_disabled"

  variables {
    tenants = {
      bad = {
        environment                    = "dev"
        lifecycle_state                = "active"
        delegated_iam_admin_principals = ["group:bad-admins@example.com"]
        projects = {
          app-0 = {}
        }
      }
    }
  }

  expect_failures = [
    var.tenants,
  ]
}

# 4d. Reject forbidden role in delegated_project_iam_admin even if exempted.
run "reject_delegated_iam_admin_forbidden_role" {
  command   = plan
  state_key = "reject_delegated_iam_admin_forbidden_role"

  variables {
    allowed_privileged_roles = ["roles/owner"]
    delegated_project_iam_admin = {
      enabled       = true
      allowed_roles = ["roles/owner"]
    }
  }

  expect_failures = [
    var.delegated_project_iam_admin,
  ]
}

# 4e. Reject serviceAgent role in delegated_project_iam_admin.
run "reject_delegated_iam_admin_service_agent_role" {
  command   = plan
  state_key = "reject_delegated_iam_admin_service_agent_role"

  variables {
    delegated_project_iam_admin = {
      enabled       = true
      allowed_roles = ["roles/compute.serviceAgent"]
    }
  }

  expect_failures = [
    var.delegated_project_iam_admin,
  ]
}

# 4f. Reject delegated_project_iam_admin enabled with zero resolved roles.
run "reject_delegated_iam_admin_enabled_without_roles" {
  command   = plan
  state_key = "reject_delegated_iam_admin_enabled_without_roles"

  variables {
    delegated_project_iam_admin = {
      enabled = true
    }
  }

  expect_failures = [
    terraform_data.tenant_validation,
  ]
}

# 4g. Reject public principal in delegated_iam_admin_principals.
run "reject_delegated_iam_admin_public_principal" {
  command   = plan
  state_key = "reject_delegated_iam_admin_public_principal"

  variables {
    delegated_project_iam_admin = {
      enabled       = true
      allowed_roles = ["roles/viewer"]
    }
    tenants = {
      bad = {
        environment                    = "dev"
        lifecycle_state                = "active"
        delegated_iam_admin_principals = ["allUsers"]
        projects = {
          app-0 = {}
        }
      }
    }
  }

  expect_failures = [
    var.tenants,
  ]
}

# 5a. Opt-in per-tenant logging provisions CMEK bucket, SIEM topic, and sinks.
run "plan_tenant_logging_bucket_and_siem_pubsub" {
  command   = plan
  state_key = "plan_tenant_logging_bucket_and_siem_pubsub"

  override_data {
    target = data.google_logging_project_settings.tenant_logging["se-prod-audit-logs-0"]
    values = {
      kms_service_account_id = "service-200000000001@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }

  variables {
    tenants = {
      obs = {
        descriptive_name = "Obs Dev"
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
          app-0 = {
            services = ["logging.googleapis.com"]
          }
        }
      }
    }
  }

  assert {
    condition = (
      contains(keys(local.tenant_logging), "dev/obs") &&
      contains(keys(local.tenant_logging_siem), "dev/obs") &&
      local.tenant_logging["dev/obs"].bucket_name == "se-dev-obs-logs" &&
      local.tenant_logging["dev/obs"].bucket_kms_key == (
        var.kms_keys["us-east4-tenant"]
      ) &&
      local.tenant_logging["dev/obs"].siem_topic_name == "se-dev-obs-siem-tier1" &&
      google_kms_crypto_key_iam_member.tenant_log_bucket_cmek[
        "se-prod-audit-logs-0|projects/sec-0/locations/us-east4/keyRings/t/cryptoKeys/k"
      ].role == "roles/cloudkms.cryptoKeyEncrypterDecrypter" &&
      google_kms_crypto_key_iam_member.tenant_siem_pubsub_cmek[
        "se-prod-audit-logs-0|projects/sec-0/locations/us-east4/keyRings/t/cryptoKeys/k"
        ].member == (
        "serviceAccount:service-200000000001@gcp-sa-pubsub.iam.gserviceaccount.com"
      ) &&
      time_sleep.tenant_log_bucket_cmek_propagation[
        "se-prod-audit-logs-0|projects/sec-0/locations/us-east4/keyRings/t/cryptoKeys/k"
      ].create_duration == "60s" &&
      time_sleep.tenant_siem_pubsub_cmek_propagation[
        "se-prod-audit-logs-0|projects/sec-0/locations/us-east4/keyRings/t/cryptoKeys/k"
      ].create_duration == "60s" &&
      contains(keys(module.tenant-log-buckets), "dev/obs") &&
      contains(keys(module.tenant-siem-pubsub), "dev/obs") &&
      contains(keys(module.tenant-logging-folder-sinks), "dev/obs") &&
      contains(keys(output.tenant_log_buckets), "dev/obs") &&
      contains(keys(output.tenant_log_sinks), "dev/obs") &&
      output.tenant_siem_pubsub["dev/obs"].topic_id == (
        "projects/se-prod-audit-logs-0/topics/se-dev-obs-siem-tier1"
      )
    )
    error_message = "Expected CMEK log bucket, SIEM Pub/Sub, KMS IAM, and sinks."
  }
}

# 5b. Logging stays completely off by default or when enabled = false.
run "plan_tenant_logging_disabled_creates_zero_resources" {
  command   = plan
  state_key = "plan_tenant_logging_disabled_creates_zero_resources"

  variables {
    tenants = {
      quiet = {
        environment     = "dev"
        lifecycle_state = "active"
        logging = {
          enabled = false
        }
        projects = {
          app-0 = {}
        }
      }
    }
  }

  assert {
    condition = (
      length(local.tenant_logging) == 0 &&
      length(local.tenant_logging_siem) == 0 &&
      length(output.tenant_log_buckets) == 0 &&
      length(output.tenant_log_sinks) == 0 &&
      length(output.tenant_siem_pubsub) == 0
    )
    error_message = "Expected zero logging resources when disabled."
  }
}

# 5c. Reject global logging location.
run "reject_tenant_logging_global_location" {
  command   = plan
  state_key = "reject_tenant_logging_global_location"

  variables {
    tenants = {
      bad = {
        environment     = "dev"
        lifecycle_state = "active"
        logging = {
          enabled        = true
          bucket_kms_key = "us-east4-tenant"
          location       = "global"
        }
        projects = {
          app-0 = {}
        }
      }
    }
  }

  expect_failures = [
    var.tenants,
  ]
}

# 5d. Reject enabled tenant logging without any CMEK key.
run "reject_tenant_logging_without_cmek" {
  command   = plan
  state_key = "reject_tenant_logging_without_cmek"

  variables {
    automation = {
      outputs_bucket = "test-iac-core-outputs-0"
      project_id     = "test-iac-core-0"
    }
    tenants = {
      bad = {
        environment     = "dev"
        lifecycle_state = "active"
        logging = {
          enabled = true
        }
        projects = {
          app-0 = {}
        }
      }
    }
  }

  expect_failures = [
    var.tenants,
  ]
}

# 5e. Reject public subscriber on tenant SIEM Pub/Sub topic.
run "reject_tenant_logging_public_siem_subscriber" {
  command   = plan
  state_key = "reject_tenant_logging_public_siem_subscriber"

  variables {
    tenants = {
      bad = {
        environment     = "dev"
        lifecycle_state = "active"
        logging = {
          enabled        = true
          bucket_kms_key = "us-east4-tenant"
          siem_pubsub = {
            enabled     = true
            subscribers = ["allUsers"]
          }
        }
        projects = {
          app-0 = {}
        }
      }
    }
  }

  expect_failures = [
    var.tenants,
  ]
}

# 5f. Reject duplicate logging bucket names in the same project and location.
run "reject_duplicate_tenant_log_bucket_names" {
  command   = plan
  state_key = "reject_duplicate_tenant_log_bucket_names"

  variables {
    tenants = {
      one = {
        environment     = "dev"
        lifecycle_state = "active"
        logging = {
          enabled        = true
          bucket_name    = "shared-log-bucket"
          bucket_kms_key = "us-east4-tenant"
        }
        projects = {
          app-0 = {}
        }
      }
      two = {
        environment     = "dev"
        lifecycle_state = "active"
        logging = {
          enabled        = true
          bucket_name    = "shared-log-bucket"
          bucket_kms_key = "us-east4-tenant"
        }
        projects = {
          app-0 = {}
        }
      }
    }
  }

  expect_failures = [
    terraform_data.tenant_validation,
  ]
}

# 6. YAML manifest exercises all new Stage 4 capabilities end to end.
run "plan_yaml_all_enhancements_end_to_end" {
  command   = plan
  state_key = "plan_yaml_all_enhancements_end_to_end"

  override_data {
    target = data.google_logging_project_settings.tenant_logging["se-prod-audit-logs-0"]
    values = {
      kms_service_account_id = "service-200000000001@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }

  variables {
    custom_roles = {
      tenant_key_manager = (
        "organizations/123456789012/roles/tenantKeyManager"
      )
      tenant_project_admin = (
        "organizations/123456789012/roles/tenantProjectAdmin"
      )
      tenant_readonly = "organizations/123456789012/roles/tenantReadOnly"
    }
    delegated_project_iam_admin = {
      enabled = true
    }
    factories_config = {
      tenants_data_path = "tests/fixtures/enhancements"
    }
  }

  assert {
    condition = (
      contains(
        keys(local.pf_folders["dev/nova"].automation.service_accounts["rw"].iam),
        "roles/iam.workloadIdentityUser"
      ) &&
      contains(
        local.tenant_projects["dev/nova/ml-0"].service_agents_config.skip_iam,
        "logging"
      ) &&
      contains(
        local.tenant_projects["dev/nova/ml-0"].service_agents_config.skip_iam,
        "aiplatform-cc"
      ) &&
      length(
        local.tenant_projects["dev/nova/ml-0"].effective_iam_bindings_additive
      ) == 1 &&
      contains(keys(local.tenant_logging), "dev/nova") &&
      contains(keys(local.tenant_logging_siem), "dev/nova")
    )
    error_message = "Expected YAML manifest enhancements to plan end to end."
  }
}
