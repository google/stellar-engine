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

# tfdoc:file:description CI/CD resources for the teams branch.

# secure source manager repositories

module "branch-pf-dev-cicd-repo" {
  source = "../../../modules/secure-source-manager-instance"
  for_each = (
    try(local.cicd_repositories.project_factory_dev.type, null) == "ssm"
    ? { 0 = local.cicd_repositories.project_factory_dev }
    : {}
  )
  project_id      = var.automation.project_id
  location        = local.ssm_instance.location
  instance_id     = local.ssm_instance.id
  instance_create = false
  repositories = {
    (each.value.name) = {
      description     = "FAST Secure Source Manager repository for project factory development stage."
      service_account = module.branch-pf-dev-sa-cicd[0].email
      initial_config = {
        default_branch = coalesce(each.value.branch, "main")
      }
      branch_rules = !local.ssm_instance.branch_protection.enabled ? {} : {
        default = {
          allow_stale_reviews       = false
          include_pattern           = coalesce(each.value.branch, "main")
          minimum_approvals_count   = local.ssm_instance.branch_protection.minimum_approvals_count
          require_comments_resolved = local.ssm_instance.branch_protection.require_comments_resolved
          require_linear_history    = local.ssm_instance.branch_protection.require_linear_history
          require_pull_request      = true
        }
      }
      iam = {
        "roles/securesourcemanager.repoAdmin" = compact([
          try(module.branch-pf-dev-sa[0].iam_email, ""),
          "serviceAccount:${var.automation.service_accounts.resman}",
        ])
        "roles/securesourcemanager.repoReader" = compact([
          try(module.branch-pf-dev-r-sa[0].iam_email, ""),
          try(module.branch-pf-dev-sa-cicd[0].iam_email, ""),
          try(module.branch-pf-dev-r-sa-cicd[0].iam_email, ""),
        ])
      }
    }
  }
  depends_on = [
    module.branch-pf-dev-sa-cicd,
    module.branch-pf-dev-r-sa-cicd,
  ]
}

module "branch-pf-prod-cicd-repo" {
  source = "../../../modules/secure-source-manager-instance"
  for_each = (
    try(local.cicd_repositories.project_factory_prod.type, null) == "ssm"
    ? { 0 = local.cicd_repositories.project_factory_prod }
    : {}
  )
  project_id      = var.automation.project_id
  location        = local.ssm_instance.location
  instance_id     = local.ssm_instance.id
  instance_create = false
  repositories = {
    (each.value.name) = {
      description     = "FAST Secure Source Manager repository for project factory production stage."
      service_account = module.branch-pf-prod-sa-cicd[0].email
      initial_config = {
        default_branch = coalesce(each.value.branch, "main")
      }
      branch_rules = !local.ssm_instance.branch_protection.enabled ? {} : {
        default = {
          allow_stale_reviews       = false
          include_pattern           = coalesce(each.value.branch, "main")
          minimum_approvals_count   = local.ssm_instance.branch_protection.minimum_approvals_count
          require_comments_resolved = local.ssm_instance.branch_protection.require_comments_resolved
          require_linear_history    = local.ssm_instance.branch_protection.require_linear_history
          require_pull_request      = true
        }
      }
      iam = {
        "roles/securesourcemanager.repoAdmin" = compact([
          try(module.branch-pf-prod-sa[0].iam_email, ""),
          "serviceAccount:${var.automation.service_accounts.resman}",
        ])
        "roles/securesourcemanager.repoReader" = compact([
          try(module.branch-pf-prod-r-sa[0].iam_email, ""),
          try(module.branch-pf-prod-sa-cicd[0].iam_email, ""),
          try(module.branch-pf-prod-r-sa-cicd[0].iam_email, ""),
        ])
      }
    }
  }
  depends_on = [
    module.branch-pf-prod-sa-cicd,
    module.branch-pf-prod-r-sa-cicd,
  ]
}

# read-write (apply) SAs used by CI/CD workflows to impersonate automation SAs

module "branch-pf-dev-sa-cicd" {
  source = "../../../modules/iam-service-account"
  for_each = (
    try(local.cicd_repositories.project_factory_dev.name, null) != null
    ? { 0 = local.cicd_repositories.project_factory_dev }
    : {}
  )
  project_id   = var.automation.project_id
  name         = "resman-pf-cicd-1"
  prefix       = "dev"
  display_name = "Terraform CI/CD project factory development service account."
  iam = (
    each.value.type == "ssm"
    # SSM repo SA: allow SSM service agent to mint tokens and allow self actAs for Cloud Build
    ? {
      "roles/iam.serviceAccountTokenCreator" = [local.ssm_service_agent_iam_email]
      "roles/iam.serviceAccountUser" = [
        "serviceAccount:dev-resman-pf-cicd-1@${var.automation.project_id}.iam.gserviceaccount.com",
        "serviceAccount:${var.automation.service_accounts.resman}",
      ]
    }
    # impersonated via workload identity federation for external repos
    : {
      "roles/iam.workloadIdentityUser" = (
        each.value.branch == null
        ? []
        : [
          format(
            local.identity_providers[each.value.identity_provider].principal_branch,
            var.automation.federated_identity_pool,
            each.value.name,
            each.value.branch
          )
        ]
      )
    }
  )
  iam_project_roles = {
    (var.automation.project_id) = each.value.type == "ssm" ? [
      "roles/cloudbuild.builds.editor",
      "roles/logging.logWriter",
      "roles/securesourcemanager.instanceAccessor",
      "roles/serviceusage.serviceUsageConsumer",
    ] : ["roles/logging.logWriter"]
  }
  iam_storage_roles = {
    (var.automation.outputs_bucket) = ["roles/storage.objectViewer"]
  }
}

module "branch-pf-prod-sa-cicd" {
  source = "../../../modules/iam-service-account"
  for_each = (
    try(local.cicd_repositories.project_factory_prod.name, null) != null
    ? { 0 = local.cicd_repositories.project_factory_prod }
    : {}
  )
  project_id   = var.automation.project_id
  name         = "resman-pf-cicd-1"
  prefix       = "prod"
  display_name = "Terraform CI/CD project factory production service account."
  iam = (
    each.value.type == "ssm"
    # SSM repo SA: allow SSM service agent to mint tokens and allow self actAs for Cloud Build
    ? {
      "roles/iam.serviceAccountTokenCreator" = [local.ssm_service_agent_iam_email]
      "roles/iam.serviceAccountUser" = [
        "serviceAccount:prod-resman-pf-cicd-1@${var.automation.project_id}.iam.gserviceaccount.com",
        "serviceAccount:${var.automation.service_accounts.resman}",
      ]
    }
    # impersonated via workload identity federation for external repos
    : {
      "roles/iam.workloadIdentityUser" = (
        each.value.branch == null
        ? []
        : [
          format(
            local.identity_providers[each.value.identity_provider].principal_branch,
            var.automation.federated_identity_pool,
            each.value.name,
            each.value.branch
          )
        ]
      )
    }
  )
  iam_project_roles = {
    (var.automation.project_id) = each.value.type == "ssm" ? [
      "roles/cloudbuild.builds.editor",
      "roles/logging.logWriter",
      "roles/securesourcemanager.instanceAccessor",
      "roles/serviceusage.serviceUsageConsumer",
    ] : ["roles/logging.logWriter"]
  }
  iam_storage_roles = {
    (var.automation.outputs_bucket) = ["roles/storage.objectViewer"]
  }
}

# read-only (plan) SAs used by CI/CD workflows to impersonate automation SAs

module "branch-pf-dev-r-sa-cicd" {
  source = "../../../modules/iam-service-account"
  for_each = (
    try(local.cicd_repositories.project_factory_dev.name, null) != null
    ? { 0 = local.cicd_repositories.project_factory_dev }
    : {}
  )
  project_id   = var.automation.project_id
  name         = "resman-pf-cicd-1r"
  prefix       = "dev"
  display_name = "Terraform CI/CD project factory development service account (read-only)."
  iam = (
    each.value.type == "ssm"
    # allow the SSM repo SA to launch PR plan builds as the read-only SA
    ? {
      "roles/iam.serviceAccountUser" = [
        module.branch-pf-dev-sa-cicd[0].iam_email
      ]
    }
    # impersonated via workload identity federation for external repos
    : {
      "roles/iam.workloadIdentityUser" = [
        format(
          local.identity_providers[each.value.identity_provider].principal_repo,
          var.automation.federated_identity_pool,
          each.value.name
        )
      ]
    }
  )
  iam_project_roles = {
    (var.automation.project_id) = each.value.type == "ssm" ? [
      "roles/logging.logWriter",
      "roles/securesourcemanager.instanceAccessor",
    ] : ["roles/logging.logWriter"]
  }
  iam_storage_roles = {
    (var.automation.outputs_bucket) = ["roles/storage.objectViewer"]
  }
}

module "branch-pf-prod-r-sa-cicd" {
  source = "../../../modules/iam-service-account"
  for_each = (
    try(local.cicd_repositories.project_factory_prod.name, null) != null
    ? { 0 = local.cicd_repositories.project_factory_prod }
    : {}
  )
  project_id   = var.automation.project_id
  name         = "resman-pf-cicd-1r"
  prefix       = "prod"
  display_name = "Terraform CI/CD project factory production service account (read-only)."
  iam = (
    each.value.type == "ssm"
    # allow the SSM repo SA to launch PR plan builds as the read-only SA
    ? {
      "roles/iam.serviceAccountUser" = [
        module.branch-pf-prod-sa-cicd[0].iam_email
      ]
    }
    # impersonated via workload identity federation for external repos
    : {
      "roles/iam.workloadIdentityUser" = [
        format(
          local.identity_providers[each.value.identity_provider].principal_repo,
          var.automation.federated_identity_pool,
          each.value.name
        )
      ]
    }
  )
  iam_project_roles = {
    (var.automation.project_id) = each.value.type == "ssm" ? [
      "roles/logging.logWriter",
      "roles/securesourcemanager.instanceAccessor",
    ] : ["roles/logging.logWriter"]
  }
  iam_storage_roles = {
    (var.automation.outputs_bucket) = ["roles/storage.objectViewer"]
  }
}
