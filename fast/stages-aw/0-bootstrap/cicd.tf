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

# tfdoc:file:description Workload Identity Federation configurations for CI/CD.

locals {
  cicd_providers = {
    for k, v in google_iam_workload_identity_pool_provider.default :
    k => {
      audiences = concat(
        try(v.oidc[0].allowed_audiences, null) == null
        ? []
        : v.oidc[0].allowed_audiences,
        ["https://iam.googleapis.com/${v.name}"]
      )
      issuer     = local.workload_identity_providers[k].issuer
      issuer_uri = try(v.oidc[0].issuer_uri, null)
      name       = v.name
      principal_branch = try(
        local.workload_identity_providers[k].principal_branch, null
      )
      principal_repo = try(
        local.workload_identity_providers[k].principal_repo, null
      )
    }
  }
  cicd_repositories = {
    for k, v in coalesce(var.cicd_repositories, {}) : k => v
    if(
      v != null
      &&
      (
        try(v.type, null) == "ssm"
        ||
        contains(
          keys(local.workload_identity_providers),
          coalesce(try(v.identity_provider, null), ":")
        )
      )
      &&
      fileexists(
        format("${path.module}/templates/workflow-%s.yaml", try(v.type, ""))
      )
    )
  }
  _cicd_sa_iam = {
    for k, v in local.cicd_repositories : k => (
      v.type == "ssm"
      # SSM repo SA: allow SSM service agent to mint tokens and allow self actAs for Cloud Build
      ? {
        "roles/iam.serviceAccountTokenCreator" = [
          module.automation-project.service_agents["sourcemanager"].iam_email
        ]
        "roles/iam.serviceAccountUser" = [
          "serviceAccount:${var.env}-${k}-cicd-1@${module.automation-project.project_id}.iam.gserviceaccount.com"
        ]
      }
      # impersonated via workload identity federation for external repos
      : {
        "roles/iam.workloadIdentityUser" = (
          v.branch == null
          ? []
          : [
            format(
              local.cicd_providers[v.identity_provider].principal_branch,
              google_iam_workload_identity_pool.default[0].name,
              v.name,
              v.branch
            )
          ]
        )
      }
    )
  }
  _cicd_r_sa_iam = {
    for k, v in local.cicd_repositories : k => (
      v.type == "ssm"
      # allow the SSM repo SA (<stage>-cicd-1) to launch PR plan builds as <stage>-cicd-1r
      ? {
        "roles/iam.serviceAccountUser" = [
          module.automation-tf-cicd-sa[k].iam_email
        ]
      }
      # impersonated via workload identity federation for external repos
      : {
        "roles/iam.workloadIdentityUser" = [
          format(
            local.cicd_providers[v.identity_provider].principal_repo,
            google_iam_workload_identity_pool.default[0].name,
            v.name
          )
        ]
      }
    )
  }
  cicd_workflow_providers = {
    bootstrap   = "0-bootstrap-providers.tf"
    bootstrap_r = "0-bootstrap-r-providers.tf"
    resman      = "1-resman-providers.tf"
    resman_r    = "1-resman-r-providers.tf"
  }
  cicd_workflow_var_files = {
    bootstrap = []
    resman = [
      "0-bootstrap.auto.tfvars.json",
      "0-globals.auto.tfvars.json"
    ]
  }
  ssm_repositories = {
    for k, v in local.cicd_repositories : k => v if v.type == "ssm"
  }
  ssm_instance_id = "${local.prefix}-ssm-instance"
}

# secure source manager instance and repository

module "automation-tf-cicd-repo" {
  source      = "../../../modules/secure-source-manager-instance"
  for_each    = length(local.ssm_repositories) > 0 ? { 0 = true } : {}
  project_id  = module.automation-project.project_id
  location    = var.ssm_config.location
  instance_id = local.ssm_instance_id
  kms_key     = var.ssm_config.kms_key
  private_configs = {
    is_private = var.ssm_config.is_private
    ca_pool_id = var.ssm_config.ca_pool_id
  }
  iam_bindings_additive = {
    resman_repo_creator = {
      member = module.automation-tf-resman-sa.iam_email
      role   = "roles/securesourcemanager.instanceRepositoryCreator"
    }
  }
  repositories = {
    for k, v in local.ssm_repositories : v.name => {
      description     = "FAST Secure Source Manager repository for ${k} stage."
      service_account = module.automation-tf-cicd-sa[k].email
      initial_config = {
        default_branch = coalesce(v.branch, "main")
      }
      branch_rules = !var.ssm_config.branch_protection.enabled ? {} : {
        default = {
          allow_stale_reviews       = false
          include_pattern           = coalesce(v.branch, "main")
          minimum_approvals_count   = var.ssm_config.branch_protection.minimum_approvals_count
          require_comments_resolved = var.ssm_config.branch_protection.require_comments_resolved
          require_linear_history    = var.ssm_config.branch_protection.require_linear_history
          require_pull_request      = true
        }
      }
      iam = {
        "roles/securesourcemanager.repoAdmin" = [
          k == "bootstrap"
          ? module.automation-tf-bootstrap-sa.iam_email
          : module.automation-tf-resman-sa.iam_email
        ]
        "roles/securesourcemanager.repoReader" = concat(
          [
            module.automation-tf-cicd-sa[k].iam_email,
            module.automation-tf-cicd-r-sa[k].iam_email,
          ],
          k == "bootstrap"
          ? [module.automation-tf-bootstrap-r-sa.iam_email]
          : [module.automation-tf-resman-r-sa.iam_email]
        )
      }
    }
  }
  depends_on = [module.automation-tf-cicd-sa]
}

# SAs used by CI/CD workflows to impersonate automation SAs

module "automation-tf-cicd-sa" {
  source       = "../../../modules/iam-service-account"
  for_each     = local.cicd_repositories
  project_id   = module.automation-project.project_id
  name         = "${each.key}-cicd-1"
  display_name = "Terraform CI/CD ${each.key} service account."
  prefix       = var.env
  iam          = local._cicd_sa_iam[each.key]
  iam_project_roles = {
    (module.automation-project.project_id) = each.value.type == "ssm" ? [
      "roles/cloudbuild.builds.editor",
      "roles/logging.logWriter",
      "roles/securesourcemanager.instanceAccessor",
      "roles/serviceusage.serviceUsageConsumer",
    ] : ["roles/logging.logWriter"]
  }
  iam_storage_roles = {
    (module.automation-tf-output-gcs.name) = ["roles/storage.objectViewer"]
  }
}

module "automation-tf-cicd-r-sa" {
  source       = "../../../modules/iam-service-account"
  for_each     = local.cicd_repositories
  project_id   = module.automation-project.project_id
  name         = "${each.key}-cicd-1r"
  display_name = "Terraform CI/CD ${each.key} service account (read-only)."
  prefix       = var.env
  iam          = local._cicd_r_sa_iam[each.key]
  iam_project_roles = {
    (module.automation-project.project_id) = compact([
      "roles/logging.logWriter",
      each.value.type == "ssm" ? "roles/securesourcemanager.instanceAccessor" : null,
    ])
  }
  iam_storage_roles = {
    (module.automation-tf-output-gcs.name) = ["roles/storage.objectViewer"]
  }
}
