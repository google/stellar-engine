/**
 * Copyright 2026 Google LLC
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

# tfdoc:file:description Opt-in dedicated guardrail pipeline identity.

locals {
  _gp_enabled = var.guardrail_pipeline.enabled
  # Organization IAM is skipped in folder mode, where Stage 0 does not
  # manage organization bindings; see guardrail_pipeline_org_prerequisites.
  _gp_org_iam = local._gp_enabled && var.deploy_org_resources.iam
  _gp_cicd = (
    local._gp_enabled ? var.guardrail_pipeline.cicd_repository : null
  )
  _gp_deny_roles = (
    local._gp_enabled &&
    var.guardrail_pipeline.manage_iam_deny &&
    local._provision_org_deny_roles
  )
  _gp_sa_email = try(module.automation-tf-policy-sa[0].email, null)
  _gp_r_sa_email = try(
    module.automation-tf-policy-r-sa[0].email, null
  )
  _gp_cicd_sa_email = try(
    module.automation-tf-policy-cicd-sa[0].email, null
  )
  _gp_cicd_r_sa_email = try(
    module.automation-tf-policy-cicd-r-sa[0].email, null
  )
  # Roles tagAdmin, tagUser, and tagViewer are authoritative on the
  # organization in organization-iam.tf, so they go in the authoritative
  # list to avoid fighting the module.organization bindings.
  _gp_apply_org_roles = {
    authoritative = (
      var.guardrail_pipeline.manage_tags
      ? [
        "roles/resourcemanager.tagAdmin",
        "roles/resourcemanager.tagUser",
      ]
      : []
    )
    additive = [
      "roles/orgpolicy.policyAdmin",
      "roles/resourcemanager.organizationViewer",
    ]
  }
  _gp_plan_org_roles = {
    authoritative = (
      var.guardrail_pipeline.manage_tags
      ? ["roles/resourcemanager.tagViewer"]
      : []
    )
    additive = [
      "roles/orgpolicy.policyViewer",
      "roles/resourcemanager.organizationViewer",
    ]
  }
  _gp_apply_deny_role = (
    var.guardrail_pipeline.manage_iam_deny
    ? [local.org_deny_roles.admin]
    : []
  )
  _gp_plan_deny_role = (
    var.guardrail_pipeline.manage_iam_deny
    ? [local.org_deny_roles.reviewer]
    : []
  )
  _gp_apply_org_roles_required = concat(
    local._gp_apply_org_roles.authoritative,
    local._gp_apply_org_roles.additive,
    local._gp_apply_deny_role
  )
  _gp_plan_org_roles_required = concat(
    local._gp_plan_org_roles.authoritative,
    local._gp_plan_org_roles.additive,
    local._gp_plan_deny_role
  )
  _gp_apply_org_roles_granted = concat(
    local._gp_org_iam ? local._gp_apply_org_roles.authoritative : [],
    local._gp_org_iam ? local._gp_apply_org_roles.additive : [],
    local._gp_deny_roles ? local._gp_apply_deny_role : []
  )
  _gp_plan_org_roles_granted = concat(
    local._gp_org_iam ? local._gp_plan_org_roles.authoritative : [],
    local._gp_org_iam ? local._gp_plan_org_roles.additive : [],
    local._gp_deny_roles ? local._gp_plan_deny_role : []
  )
  _gp_iam_principals = [
    for e in compact([
      local._gp_sa_email,
      local._gp_r_sa_email,
      local._gp_cicd_sa_email,
      local._gp_cicd_r_sa_email,
      ]) : format(
      "principal://iam.googleapis.com/projects/-/serviceAccounts/%s", e
    )
  ]
  # Merged into _iam_bindings in organization.tf so cli repo.py keeps reading
  # local.iam_sa_bindings as a static HCL map.
  guardrail_pipeline_org_iam_sa_bindings = !local._gp_org_iam ? {} : {
    (module.automation-tf-policy-sa[0].iam_email)   = local._gp_apply_org_roles
    (module.automation-tf-policy-r-sa[0].iam_email) = local._gp_plan_org_roles
  }
  # Merged into the organization-scoped deny role sets in iam-deny.tf.
  guardrail_pipeline_deny_admin_members = (
    local._gp_deny_roles ? [module.automation-tf-policy-sa[0].iam_email] : []
  )
  guardrail_pipeline_deny_reviewer_members = (
    local._gp_deny_roles
    ? [module.automation-tf-policy-r-sa[0].iam_email]
    : []
  )
  # Exempted only from the state bucket and service account impersonation
  # deny rules, not from the platform logging, SIEM, or secret rules.
  guardrail_pipeline_deny_exception_principals = local._gp_iam_principals
  # Protected from gcp-devops impersonation and resman-0 SA admin in
  # automation.tf.
  guardrail_pipeline_sa_emails = compact([
    local._gp_sa_email,
    local._gp_r_sa_email,
    local._gp_cicd_sa_email,
    local._gp_cicd_r_sa_email,
  ])
  # Excluded from the resman-0 conditional storage admin grant.
  guardrail_pipeline_gcs_buckets = (
    local._gp_enabled ? ["${local.prefix}-iac-core-policy-0"] : []
  )
  guardrail_pipeline_lockdown_gcs_buckets = !local._gp_enabled ? {} : {
    policy = {
      id   = module.automation-tf-policy-gcs[0].bucket.id
      name = module.automation-tf-policy-gcs[0].name
    }
  }
  guardrail_pipeline_org_prerequisites = !local._gp_enabled ? {} : {
    (module.automation-tf-policy-sa[0].iam_email) = sort(setsubtract(
      local._gp_apply_org_roles_required,
      local._gp_apply_org_roles_granted
    ))
    (module.automation-tf-policy-r-sa[0].iam_email) = sort(setsubtract(
      local._gp_plan_org_roles_required,
      local._gp_plan_org_roles_granted
    ))
  }
  guardrail_pipeline_providers = !local._gp_enabled ? {} : {
    "0-policy" = templatefile(local._tpl_providers, {
      backend_extra     = null
      bucket            = module.automation-tf-policy-gcs[0].name
      name              = "policy"
      sa                = module.automation-tf-policy-sa[0].email
      bootstrap_project = module.automation-project.project_id
    })
    "0-policy-r" = templatefile(local._tpl_providers, {
      backend_extra     = null
      bucket            = module.automation-tf-policy-gcs[0].name
      name              = "policy"
      sa                = module.automation-tf-policy-r-sa[0].email
      bootstrap_project = module.automation-project.project_id
    })
  }
  guardrail_pipeline_cicd_workflows = local._gp_cicd == null ? {} : {
    policy = templatefile(
      "${path.module}/templates/workflow-${local._gp_cicd.type}.yaml", {
        audiences = local.cicd_providers[
          local._gp_cicd.identity_provider
        ].audiences
        identity_provider = local.cicd_providers[
          local._gp_cicd.identity_provider
        ].name
        outputs_bucket = module.automation-tf-output-gcs.name
        service_accounts = {
          apply = local._gp_cicd_sa_email
          plan  = local._gp_cicd_r_sa_email
        }
        stage_name = "policy"
        tf_providers_files = {
          apply = "0-policy-providers.tf"
          plan  = "0-policy-r-providers.tf"
        }
        tf_var_files = [
          "0-bootstrap.auto.tfvars.json",
          "0-globals.auto.tfvars.json",
        ]
      }
    )
  }
  guardrail_pipeline = !local._gp_enabled ? null : {
    bucket = module.automation-tf-policy-gcs[0].name
    cicd_service_accounts = local._gp_cicd == null ? null : {
      apply = local._gp_cicd_sa_email
      plan  = local._gp_cicd_r_sa_email
    }
    org_role_prerequisites = local.guardrail_pipeline_org_prerequisites
    providers_files = {
      apply = "0-policy-providers.tf"
      plan  = "0-policy-r-providers.tf"
    }
    service_accounts = {
      apply = local._gp_sa_email
      plan  = local._gp_r_sa_email
    }
  }
  _gp_cicd_wif_branch = (
    local._gp_cicd == null ? [] : (
      local._gp_cicd.branch == null ? [] : [
        format(
          local.cicd_providers[
            local._gp_cicd.identity_provider
          ].principal_branch,
          google_iam_workload_identity_pool.default[0].name,
          local._gp_cicd.name,
          local._gp_cicd.branch
        )
      ]
    )
  )
  _gp_cicd_wif_repo = local._gp_cicd == null ? [] : [
    format(
      local.cicd_providers[local._gp_cicd.identity_provider].principal_repo,
      google_iam_workload_identity_pool.default[0].name,
      local._gp_cicd.name
    )
  ]
}

# state bucket for the guardrail pipeline, locked down like Stage 0 buckets

module "automation-tf-policy-gcs" {
  source        = "../../../modules/gcs"
  count         = local._gp_enabled ? 1 : 0
  project_id    = module.automation-project.project_id
  name          = "iac-core-policy-0"
  prefix        = local.prefix
  location      = local.locations.gcs
  storage_class = local.gcs_storage_class
  versioning    = true
  force_destroy = var.force_destroy
  iam = merge(
    local.state_bucket_legacy_object_roles,
    local.state_bucket_managers,
    {
      "roles/storage.legacyBucketReader" = [
        module.automation-tf-bootstrap-r-sa.iam_email,
        module.automation-tf-policy-r-sa[0].iam_email,
      ]
      "roles/storage.objectAdmin" = [
        module.automation-tf-policy-sa[0].iam_email,
      ]
      "roles/storage.objectViewer" = [
        module.automation-tf-policy-r-sa[0].iam_email,
      ]
    }
  )
  depends_on     = [module.organization, module.gcs-kms]
  encryption_key = module.gcs-kms.keys.gcs.id
}

# apply and read-only plan service accounts for the guardrail pipeline

module "automation-tf-policy-sa" {
  source       = "../../../modules/iam-service-account"
  count        = local._gp_enabled ? 1 : 0
  project_id   = module.automation-project.project_id
  name         = "policy-0"
  display_name = "Terraform guardrail pipeline service account."
  prefix       = local.prefix
  # allow only the guardrail CI/CD SA to impersonate this SA
  iam = {
    "roles/iam.serviceAccountTokenCreator" = compact([
      try(module.automation-tf-policy-cicd-sa[0].iam_email, null)
    ])
  }
  iam_project_roles = {
    (module.automation-project.project_id) = [
      "roles/serviceusage.serviceUsageConsumer"
    ]
  }
}

module "automation-tf-policy-r-sa" {
  source       = "../../../modules/iam-service-account"
  count        = local._gp_enabled ? 1 : 0
  project_id   = module.automation-project.project_id
  name         = "policy-0r"
  display_name = "Terraform guardrail pipeline service account (read-only)."
  prefix       = local.prefix
  # allow only the guardrail CI/CD plan SA to impersonate this SA
  iam = {
    "roles/iam.serviceAccountTokenCreator" = compact([
      try(module.automation-tf-policy-cicd-r-sa[0].iam_email, null)
    ])
  }
  iam_project_roles = {
    (module.automation-project.project_id) = [
      "roles/serviceusage.serviceUsageConsumer"
    ]
  }
}

# CI/CD SAs impersonated through Workload Identity Federation, following
# the Stage 0 plan and apply split: the apply SA trusts a single branch,
# the plan SA trusts the whole repository

module "automation-tf-policy-cicd-sa" {
  source       = "../../../modules/iam-service-account"
  count        = local._gp_cicd == null ? 0 : 1
  project_id   = module.automation-project.project_id
  name         = "policy-1"
  display_name = "Terraform CI/CD guardrail pipeline service account."
  prefix       = local.prefix
  iam = {
    "roles/iam.workloadIdentityUser" = local._gp_cicd_wif_branch
  }
  iam_project_roles = {
    (module.automation-project.project_id) = ["roles/logging.logWriter"]
  }
  iam_storage_roles = {
    (module.automation-tf-output-gcs.name) = ["roles/storage.objectViewer"]
  }
}

module "automation-tf-policy-cicd-r-sa" {
  source     = "../../../modules/iam-service-account"
  count      = local._gp_cicd == null ? 0 : 1
  project_id = module.automation-project.project_id
  name       = "policy-1r"
  display_name = (
    "Terraform CI/CD guardrail pipeline service account (read-only)."
  )
  prefix = local.prefix
  iam = {
    "roles/iam.workloadIdentityUser" = local._gp_cicd_wif_repo
  }
  iam_project_roles = {
    (module.automation-project.project_id) = ["roles/logging.logWriter"]
  }
  iam_storage_roles = {
    (module.automation-tf-output-gcs.name) = ["roles/storage.objectViewer"]
  }
}
