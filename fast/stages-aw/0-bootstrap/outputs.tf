/**
 * Copyright 2024 Google LLC
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

locals {
  _tpl_providers = "${path.module}/templates/providers.tf.tpl"
  # render CI/CD workflow templates
  cicd_triggers = {
    for k, v in local.ssm_repositories : k => templatefile(
      "${path.module}/templates/workflow-ssm-triggers.yaml", {
        branch     = v.branch
        project_id = module.automation-project.project_id
        service_accounts = {
          apply = try(module.automation-tf-cicd-sa[k].email, "")
          plan  = try(module.automation-tf-cicd-r-sa[k].email, "")
        }
        stage_name = k
        tf_providers_files = {
          apply = local.cicd_workflow_providers[k]
          plan  = local.cicd_workflow_providers["${k}_r"]
        }
      }
    )
  }
  cicd_workflows = {
    for k, v in local.cicd_repositories : k => templatefile(
      "${path.module}/templates/workflow-${v.type}.yaml", {
        # If users give a list of custom audiences we set by default the first element.
        # If no audiences are given, we set https://iam.googleapis.com/{PROVIDER_NAME}
        audiences = try(
          local.cicd_providers[v["identity_provider"]].audiences, ""
        )
        identity_provider = try(
          local.cicd_providers[v["identity_provider"]].name, ""
        )
        outputs_bucket = module.automation-tf-output-gcs.name
        service_accounts = {
          apply = try(module.automation-tf-cicd-sa[k].email, "")
          plan  = try(module.automation-tf-cicd-r-sa[k].email, "")
        }
        stage_name = k
        tf_providers_files = {
          apply = local.cicd_workflow_providers[k]
          plan  = local.cicd_workflow_providers["${k}_r"]
        }
        tf_var_files = local.cicd_workflow_var_files[k]
      }
    )
  }
  providers = {
    "0-bootstrap" = templatefile(local._tpl_providers, {
      backend_extra     = null
      bucket            = module.automation-tf-bootstrap-gcs.name
      name              = "bootstrap"
      sa                = module.automation-tf-bootstrap-sa.email
      bootstrap_project = module.automation-project.project_id
    })
    "0-bootstrap-r" = templatefile(local._tpl_providers, {
      backend_extra     = null
      bucket            = module.automation-tf-bootstrap-gcs.name
      name              = "bootstrap"
      sa                = module.automation-tf-bootstrap-r-sa.email
      bootstrap_project = module.automation-project.project_id
    })
    "1-resman" = templatefile(local._tpl_providers, {
      backend_extra     = null
      bucket            = module.automation-tf-resman-gcs.name
      name              = "resman"
      sa                = module.automation-tf-resman-sa.email
      bootstrap_project = module.automation-project.project_id
    })
    "1-resman-r" = templatefile(local._tpl_providers, {
      backend_extra     = null
      bucket            = module.automation-tf-resman-gcs.name
      name              = "resman"
      sa                = module.automation-tf-resman-r-sa.email
      bootstrap_project = module.automation-project.project_id
    })
    "0-bootstrap-tenant" = templatefile(local._tpl_providers, {
      backend_extra = join("\n", [
        "# remove the newline between quotes and set the tenant name as prefix",
        "prefix = \"",
        "\""
      ])
      bucket            = module.automation-tf-resman-gcs.name
      name              = "bootstrap-tenant"
      sa                = module.automation-tf-resman-sa.email
      bootstrap_project = module.automation-project.project_id
    })
  }
  tfvars = {
    alert_email = var.alert_email
    automation = {
      federated_identity_pool = try(
        google_iam_workload_identity_pool.default[0].name, null
      )
      federated_identity_providers = local.cicd_providers
      kms_keys = {
        gcs = module.gcs-kms.keys.gcs.id
      }
      outputs_bucket = module.automation-tf-output-gcs.name
      project_id     = module.automation-project.project_id
      project_number = module.automation-project.number
      service_accounts = {
        bootstrap   = module.automation-tf-bootstrap-sa.email
        bootstrap-r = module.automation-tf-bootstrap-r-sa.email
        resman      = module.automation-tf-resman-sa.email
        resman-r    = module.automation-tf-resman-r-sa.email
      }
      ssm_instance = length(local.ssm_repositories) == 0 ? null : {
        branch_protection = var.ssm_config.branch_protection
        id                = local.ssm_instance_id
        location          = var.ssm_config.location
      }
    }
    custom_roles = (
      var.deploy_org_resources.custom_roles || length(local.custom_roles) > 0
      ? local.custom_roles
      : null
    )
    deploy_org_resources = {
      audit_config            = var.deploy_org_resources.audit_config
      custom_roles            = var.deploy_org_resources.custom_roles
      iam                     = var.deploy_org_resources.iam
      logging_settings        = var.deploy_org_resources.logging_settings
      logging_sinks           = var.deploy_org_resources.logging_sinks
      org_policies            = var.deploy_org_resources.org_policies
      workforce_identity_pool = var.deploy_org_resources.workforce_identity_pool
    }
    logging = {
      project_id     = module.log-export-project.project_id
      project_number = module.log-export-project.number
      siem_topics = {
        for k, v in module.siem-export-pubsub : k => v.id
      }
      writer_identities = (
        var.deploy_org_resources.logging_sinks
        ? module.organization.sink_writer_identities
        : module.root-folder-config[0].sink_writer_identities
      )
    }
    monitoring = (
      var.monitoring_project == null
      ? null
      : {
        project_id     = module.monitoring-project[0].project_id
        project_number = module.monitoring-project[0].number
      }
    )
    assured_workloads = {
      regime   = var.assured_workloads.regime
      location = lower(var.assured_workloads.location)
      folder   = local.assured_workload_folder
    }
    common_services_folder = module.branch-common-services-folder.folder.name
    kms_protection_level   = local.kms_protection_level
    regions                = var.regions
  }

  tfvars_globals = {
    billing_account = var.billing_account
    fast_features   = var.fast_features
    groups          = local.principals
    organization    = var.organization
    prefix          = var.prefix
    regime_mapping  = var.regime_mapping
  }
}

output "alert_email" {
  description = "Email to receive log alerts."
  value       = var.alert_email
}

output "assured_workload" {
  description = "Assured Workload folder for the deployment."
  value       = local.assured_workload_folder
}

output "automation" {
  description = "Automation resources."
  value       = local.tfvars.automation
}

output "billing_dataset" {
  description = "BigQuery dataset prepared for billing export."
  value       = try(module.billing-export-dataset[0].id, null)
}

output "cicd_repositories" {
  description = "CI/CD repository configurations."
  value = {
    for k, v in local.cicd_repositories : k => {
      branch          = v.branch
      name            = v.name
      provider        = try(local.cicd_providers[v.identity_provider].name, null)
      service_account = try(module.automation-tf-cicd-sa[k].email, null)
    }
  }
}

output "common_services_folder" {
  description = "Common services folder where non-tenant related resources should be kept."
  value       = module.branch-common-services-folder.folder.name
}

output "custom_roles" {
  description = "Organization-level custom roles."
  value       = local.custom_roles
}

output "enclaves" {
  description = "Delegated Layer 0b enclave folders, scoped Access Policies, handoff IAM binding keys, and recommended Layer 0b tfvars snippets."
  value = {
    for k, v in var.enclaves : k => {
      assured_workload_name       = try(module.enclave-folders[k].assured_workload.name, null)
      billing_iam_binding_keys    = sort(keys(local._enclave_billing_iam_bindings_by_enclave[k]))
      enclave_folder_id           = module.enclave-folders[k].id
      folder_iam_binding_keys     = sort(keys(local._enclave_folder_iam_bindings_additive[k]))
      org_iam_authoritative_roles = sort(keys(local._enclave_org_iam_authoritative_by_enclave[k]))
      org_iam_binding_keys = sort(concat(
        keys(local._enclave_org_iam_bindings_additive_by_enclave[k]),
        v.org_handoff_grants.grant_iam_deny_roles && v.enclave_service_accounts.bootstrap != null ? ["bootstrap_iam_deny_admin"] : [],
        v.org_handoff_grants.grant_iam_deny_roles && v.enclave_service_accounts.bootstrap_ro != null ? ["bootstrap_ro_iam_deny_reviewer"] : [],
      ))
      scoped_access_policy_iam_binding_keys = sort(keys(local._enclave_scoped_access_policy_iam_bindings[k]))
      scoped_access_policy_id               = try(module.enclave-access-policies[k].id, null)
      stage0_bootstrap_tfvars = merge(
        {
          assured_workloads = {
            existing_folder_id = module.enclave-folders[k].id
            location           = lower(v.enclave_folder.location)
            regime             = v.enclave_folder.compliance_regime
          }
          deploy_org_resources = {
            audit_config                  = false
            custom_roles                  = false
            iam                           = false
            logging_settings              = false
            logging_sinks                 = false
            org_policies                  = false
            org_policy_custom_constraints = false
            workforce_identity_pool       = false
          }
        },
        length(local.custom_roles) > 0 ? {
          existing_custom_roles = local.custom_roles
        } : {}
      )
      stage3_security_vpc_sc_tfvars = {
        access_policy           = try(module.enclave-access-policies[k].id, null)
        project_id_search_scope = module.enclave-folders[k].id
        resource_discovery = {
          parent = module.enclave-folders[k].id
        }
      }
    }
  }
}

output "kms_protection_level" {
  description = "KMS protection level."
  value       = local.kms_protection_level
}

output "monitoring" {
  description = "Central Cloud Monitoring scoping project details, or null when disabled."
  value       = local.tfvars.monitoring
}

output "monitoring_project_id" {
  description = "Central Cloud Monitoring scoping project ID, or null when disabled."
  value       = try(module.monitoring-project[0].project_id, null)
}

output "outputs_bucket" {
  description = "GCS bucket where generated output files are stored."
  value       = module.automation-tf-output-gcs.name
}

output "platform_tags" {
  description = "Platform Secure Tag key and value IDs when iam_deny_guardrails is enabled, or null when disabled."
  value = !var.iam_deny_guardrails.enabled ? null : {
    iac_bucket_lockdown = {
      key_id = try(
        google_tags_tag_key.iac_bucket_lockdown[0].id,
        null
      )
      key_namespaced     = local._bucket_lockdown_tag_key_namespaced
      protected_value    = var.iam_deny_guardrails.tags.bucket_lockdown_value
      protected_value_id = local._bucket_lockdown_tag_value_id
    }
    scope = {
      key_id = try(
        google_tags_tag_key.platform_scope[0].id,
        null
      )
      key_namespaced    = local._scope_tag_key_namespaced
      platform_value    = var.iam_deny_guardrails.tags.scope_platform_value
      platform_value_id = local._scope_platform_tag_value_id
    }
  }
}

output "project_ids" {
  description = "Projects created by this stage."
  value = {
    automation     = module.automation-project.project_id
    billing-export = try(module.billing-export-project[0].project_id, null)
    log-export     = module.log-export-project.project_id
    monitoring     = try(module.monitoring-project[0].project_id, null)
  }
}

# ready to use provider configurations for subsequent stages when not using files
output "providers" {
  # tfdoc:output:consumers stage-01
  description = "Terraform provider files for this stage and dependent stages."
  sensitive   = true
  value       = local.providers
}

output "service_accounts" {
  description = "Automation service accounts created by this stage."
  value = {
    bootstrap = module.automation-tf-bootstrap-sa.email
    resman    = module.automation-tf-resman-sa.email
  }
}

output "siem_export" {
  description = "Tiered regional SIEM Pub/Sub topic and subscription IDs."
  value = {
    for k, v in module.siem-export-pubsub : k => {
      subscriptions = v.subscription_id
      topic_id      = v.id
    }
  }
}

# output "test" {
#   value = {
#     checklist               = local.checklist
#     iam_roles_authoritative = local.iam_roles_authoritative
#     iam_roles_additive      = local.iam_roles_additive
#     test                    = local.checklist
#   }
# }

# ready to use variable values for subsequent stages
output "tfvars" {
  description = "Terraform variable files for the following stages."
  sensitive   = true
  value       = local.tfvars
}

output "workforce_identity_pool" {
  description = "Workforce Identity Federation pool."
  value = {
    pool = try(
      google_iam_workforce_pool.default[0].name, null
    )
  }
}

output "workload_identity_pool" {
  description = "Workload Identity Federation pool and providers."
  value = {
    pool = try(
      google_iam_workload_identity_pool.default[0].name, null
    )
    providers = local.cicd_providers
  }
}
