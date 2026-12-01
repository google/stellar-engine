/**
 * Copyright 2022 Google LLC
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

# tfdoc:file:description CI/CD resources for individual teams.

# secure source manager repository

module "branch-teams-team-cicd-repo" {
  source = "../../../modules/secure-source-manager-instance"
  for_each = {
    for k, v in coalesce(local.team_cicd_repositories, {}) : k => v
    if v.cicd.type == "ssm"
  }
  project_id      = var.automation.project_id
  location        = local.ssm_instance.location
  instance_id     = local.ssm_instance.id
  instance_create = false
  repositories = {
    (each.value.cicd.name) = {
      description     = "FAST Secure Source Manager repository for team ${each.key}."
      service_account = module.branch-teams-team-sa-cicd[each.key].email
      initial_config = {
        default_branch = coalesce(each.value.cicd.branch, "main")
      }
      branch_rules = !local.ssm_instance.branch_protection.enabled ? {} : {
        default = {
          allow_stale_reviews       = false
          include_pattern           = coalesce(each.value.cicd.branch, "main")
          minimum_approvals_count   = local.ssm_instance.branch_protection.minimum_approvals_count
          require_comments_resolved = local.ssm_instance.branch_protection.require_comments_resolved
          require_linear_history    = local.ssm_instance.branch_protection.require_linear_history
          require_pull_request      = true
        }
      }
      iam = {
        "roles/securesourcemanager.repoAdmin" = [
          module.branch-teams-team-sa[each.key].iam_email,
          "serviceAccount:${var.automation.service_accounts.resman}",
        ]
        "roles/securesourcemanager.repoReader" = [
          module.branch-teams-team-sa-cicd[each.key].iam_email
        ]
      }
    }
  }
  depends_on = [module.branch-teams-team-sa-cicd]
}

# SA used by CI/CD workflows to impersonate automation SAs

module "branch-teams-team-sa-cicd" {
  source = "../../../modules/iam-service-account"
  for_each = (
    try(local.team_cicd_repositories, null) != null
    ? local.team_cicd_repositories
    : {}
  )
  project_id   = var.automation.project_id
  name         = "teams-${each.key}-cicd-1"
  prefix       = "prod"
  display_name = "Terraform CI/CD team ${each.key} service account."
  iam = (
    each.value.cicd.type == "ssm"
    # SSM repo SA: allow SSM service agent to mint tokens and allow self actAs for Cloud Build
    ? {
      "roles/iam.serviceAccountTokenCreator" = [local.ssm_service_agent_iam_email]
      "roles/iam.serviceAccountUser" = [
        "serviceAccount:prod-teams-${each.key}-cicd-1@${var.automation.project_id}.iam.gserviceaccount.com",
        "serviceAccount:${var.automation.service_accounts.resman}",
      ]
    }
    # impersonated via workload identity federation for external repos
    : {
      "roles/iam.workloadIdentityUser" = (
        each.value.cicd.branch == null
        ? []
        : [
          format(
            local.identity_providers[each.value.cicd.identity_provider].principal_branch,
            var.automation.federated_identity_pool,
            each.value.cicd.name,
            each.value.cicd.branch
          )
        ]
      )
    }
  )
  iam_project_roles = {
    (var.automation.project_id) = each.value.cicd.type == "ssm" ? [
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
