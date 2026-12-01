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

# tfdoc:file:description Automation project and resources.

locals {
  automation_project_iam_bindings_additive = {
    serviceusage_bootstrap_r = {
      member = module.automation-tf-bootstrap-r-sa.iam_email
      role   = "roles/serviceusage.serviceUsageConsumer"
    }
    serviceusage_resman = {
      member = module.automation-tf-resman-sa.iam_email
      role   = "roles/serviceusage.serviceUsageConsumer"
    }
    serviceusage_resman_r = {
      member = module.automation-tf-resman-r-sa.iam_email
      role   = "roles/serviceusage.serviceUsageConsumer"
    }
  }
  _bootstrap_gcs_bucket = "${local.prefix}-iac-core-bootstrap-0"
  _bootstrap_user_principal = (
    var.bootstrap_user != null ? "user:${var.bootstrap_user}" : null
  )
  _checklist_gcs_bucket = "${local.prefix}-iac-core-checklist-0"
  _protected_stage0_sa_emails = compact([
    module.automation-tf-bootstrap-sa.email,
    module.automation-tf-bootstrap-r-sa.email,
    module.automation-tf-resman-sa.email,
    module.automation-tf-resman-r-sa.email,
    try(module.automation-tf-cicd-sa["bootstrap"].email, null),
    try(module.automation-tf-cicd-r-sa["bootstrap"].email, null),
    try(module.automation-tf-cicd-sa["resman"].email, null),
    try(module.automation-tf-cicd-r-sa["resman"].email, null),
  ])
  _exclude_stage0_sa_expression = format(
    "!(%s)",
    join(" || ", [
      for email in local._protected_stage0_sa_emails :
      format("resource.name.endsWith('/serviceAccounts/%s')", email)
    ])
  )
  _resman_storage_admin_expression = format(
    join(" ", [
      "resource.service != 'storage.googleapis.com' ||",
      "(resource.type != 'storage.googleapis.com/Object' &&",
      "!(resource.name == 'projects/_/buckets/%s' ||",
      "resource.name.startsWith('projects/_/buckets/%s/') ||",
      "resource.name == 'projects/_/buckets/%s' ||",
      "resource.name.startsWith('projects/_/buckets/%s/')))",
    ]),
    local._bootstrap_gcs_bucket,
    local._bootstrap_gcs_bucket,
    local._checklist_gcs_bucket,
    local._checklist_gcs_bucket
  )
  # GCS binds projectViewer/Editor/Owner convenience values to the legacy
  # object roles on bucket creation, letting basic roles on iac-core-0 read
  # or write tfstate. Clear them so only explicit grants reach objects.
  state_bucket_legacy_object_roles = {
    "roles/storage.legacyObjectOwner"  = []
    "roles/storage.legacyObjectReader" = []
  }
  # Pin legacyBucketOwner/Reader to Stage 0 SAs to evict convenience values
  # while keeping buckets.get/setIamPolicy and initial bootstrap_user apply
  # intact.
  state_bucket_managers = {
    "roles/storage.legacyBucketOwner" = compact([
      module.automation-tf-bootstrap-sa.iam_email,
      local._bootstrap_user_principal,
    ])
    "roles/storage.legacyBucketReader" = [
      module.automation-tf-bootstrap-r-sa.iam_email,
    ]
  }
  cicd_resman_sa   = try(module.automation-tf-cicd-sa["resman"].iam_email, "")
  cicd_resman_r_sa = try(module.automation-tf-cicd-r-sa["resman"].iam_email, "")
}

module "automation-project" {
  source                  = "../../../modules/project"
  billing_account         = var.billing_account.id
  name                    = "iac-core-0"
  default_service_account = "deprivilege"
  deletion_policy         = var.project_deletion_policies.automation
  lien_reason             = "Protected by default as a core project."
  parent = coalesce(
    var.project_parent_ids.automation, module.branch-common-services-folder.folder.name
  )
  prefix = local.prefix
  contacts = (
    var.bootstrap_user != null ? {} : local.essential_contacts
  )
  # human (groups) IAM bindings
  iam_by_principals = {
    (local.principals.gcp-organization-admins) = [
      "roles/iam.serviceAccountTokenCreator",
      "roles/iam.workloadIdentityPoolAdmin"
    ]
  }
  # machine (service accounts) IAM bindings
  iam = {
    "roles/browser" = [
      module.automation-tf-resman-r-sa.iam_email
    ]
    "roles/owner" = compact([
      module.automation-tf-bootstrap-sa.iam_email,
      local._bootstrap_user_principal
    ])
    "roles/cloudbuild.builds.viewer" = [
      module.automation-tf-resman-r-sa.iam_email
    ]
    # Grant getIamPolicy without project-wide object read so plan SAs can
    # inspect bucket IAM policies without reading sibling-stage tfstate.
    "roles/iam.securityReviewer" = [
      module.automation-tf-bootstrap-r-sa.iam_email,
      module.automation-tf-resman-r-sa.iam_email
    ]
    # roles/iam.serviceAccountAdmin is granted conditionally in iam_bindings
    # to protect Stage 0 bootstrap and resman service accounts.
    "roles/iam.serviceAccountViewer" = [
      module.automation-tf-resman-r-sa.iam_email
    ]
    "roles/iam.workloadIdentityPoolAdmin" = [
      module.automation-tf-resman-sa.iam_email
    ]
    "roles/iam.workloadIdentityPoolViewer" = [
      module.automation-tf-resman-r-sa.iam_email
    ]
    "roles/securesourcemanager.repoCreator" = [
      module.automation-tf-resman-sa.iam_email
    ]
    # roles/storage.admin is granted conditionally in iam_bindings to exclude
    # Stage 0 bootstrap/checklist buckets and object reads across stages.
    "roles/viewer" = [
      module.automation-tf-bootstrap-r-sa.iam_email,
      module.automation-tf-resman-r-sa.iam_email
    ]
  }
  iam_bindings = {
    delegated_grants_resman = {
      members = [module.automation-tf-resman-sa.iam_email]
      role    = "roles/resourcemanager.projectIamAdmin"
      condition = {
        title       = "resman_delegated_grant"
        description = "Resource manager service account delegated grant."
        expression = format(
          "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly([%s])",
          join(",", formatlist("'%s'", [
            "roles/cloudbuild.builds.editor",
            "roles/logging.logWriter",
            "roles/securesourcemanager.instanceAccessor",
            "roles/serviceusage.serviceUsageConsumer",
          ]))
        )
      }
    }
    sa_admin_scoped = {
      members = [
        local.principals.gcp-devops,
        module.automation-tf-resman-sa.iam_email,
      ]
      role = "roles/iam.serviceAccountAdmin"
      condition = {
        title       = "exclude_stage0_sa"
        description = "Prevent modifying Stage 0 bootstrap and resman SAs."
        expression  = local._exclude_stage0_sa_expression
      }
    }
    sa_token_creator_devops = {
      members = [local.principals.gcp-devops]
      role    = "roles/iam.serviceAccountTokenCreator"
      condition = {
        title       = "exclude_stage0_sa_impersonation"
        description = "Prevent gcp-devops from impersonating Stage 0 SAs."
        expression  = local._exclude_stage0_sa_expression
      }
    }
    storage_admin_resman = {
      members = [module.automation-tf-resman-sa.iam_email]
      role    = "roles/storage.admin"
      condition = {
        title       = "exclude_bootstrap_buckets_and_objects"
        description = "Exclude bootstrap/checklist buckets and GCS objects."
        expression  = local._resman_storage_admin_expression
      }
    }
  }
  iam_bindings_additive = local.automation_project_iam_bindings_additive
  org_policies = var.bootstrap_user != null ? {} : {
    "compute.skipDefaultNetworkCreation" = {
      rules = [{ enforce = true }]
    }
    "iam.automaticIamGrantsForDefaultServiceAccounts" = {
      rules = [{ enforce = true }]
    }
    "iam.disableServiceAccountKeyCreation" = {
      rules = [{ enforce = true }]
    }
  }
  services = concat(
    [
      "accesscontextmanager.googleapis.com",
      "assuredworkloads.googleapis.com",
      "bigquery.googleapis.com",
      "bigqueryreservation.googleapis.com",
      "bigquerystorage.googleapis.com",
      "billingbudgets.googleapis.com",
      "cloudasset.googleapis.com",
      "cloudbilling.googleapis.com",
      "cloudkms.googleapis.com",
      "cloudquotas.googleapis.com",
      "cloudresourcemanager.googleapis.com",
      "essentialcontacts.googleapis.com",
      "iam.googleapis.com",
      "iamcredentials.googleapis.com",
      "monitoring.googleapis.com",
      "orgpolicy.googleapis.com",
      "pubsub.googleapis.com",
      "servicenetworking.googleapis.com",
      "serviceusage.googleapis.com",
      "stackdriver.googleapis.com",
      "storage-component.googleapis.com",
      "storage.googleapis.com",
      "sts.googleapis.com"
    ],
    length(local.ssm_repositories) > 0 ? ["securesourcemanager.googleapis.com"] : [],
    # enable specific service only after org policies have been applied
    var.bootstrap_user != null ? [] : [
      "cloudbuild.googleapis.com",
      "compute.googleapis.com",
      "container.googleapis.com",
    ]
  )
  depends_on = [module.organization-logging]
}

moved {
  from = google_compute_project_metadata.metadata-automation
  to   = google_compute_project_metadata.metadata_automation
}

resource "google_compute_project_metadata" "metadata_automation" {
  project = module.automation-project.project_id
  metadata = {
    block-project-ssh-keys = "TRUE" # CIS Compliance Benchmark 4.3
    enable-oslogin         = "TRUE" # CIS Compliance Benchmark 4.4
  }
}

# output files bucket

module "automation-tf-output-gcs" {
  source        = "../../../modules/gcs"
  project_id    = module.automation-project.project_id
  name          = "iac-core-outputs-0"
  prefix        = local.prefix
  location      = local.locations.gcs
  storage_class = local.gcs_storage_class
  versioning    = true
  force_destroy = var.force_destroy
  # Close legacy convenience roles while preserving additive iam_storage_roles
  # grants attached by Stage 0 and Stage 1 service accounts.
  iam = merge(
    local.state_bucket_legacy_object_roles,
    local.state_bucket_managers
  )
  iam_bindings_additive = local._bootstrap_user_principal == null ? {} : {
    bootstrap_user_admin = {
      member = local._bootstrap_user_principal
      role   = "roles/storage.admin"
    }
  }
  depends_on     = [module.organization, module.gcs-kms]
  encryption_key = module.gcs-kms.keys.gcs.id
}

# this stage's bucket and service account

module "automation-tf-bootstrap-gcs" {
  source        = "../../../modules/gcs"
  project_id    = module.automation-project.project_id
  name          = "iac-core-bootstrap-0"
  prefix        = local.prefix
  location      = local.locations.gcs
  storage_class = local.gcs_storage_class
  versioning    = true
  force_destroy = var.force_destroy
  iam = merge(
    local.state_bucket_legacy_object_roles,
    local.state_bucket_managers,
    {
      "roles/storage.objectAdmin" = compact([
        module.automation-tf-bootstrap-sa.iam_email,
        local._bootstrap_user_principal,
      ])
      "roles/storage.objectViewer" = [
        module.automation-tf-bootstrap-r-sa.iam_email,
      ]
    }
  )
  depends_on     = [module.organization]
  encryption_key = module.gcs-kms.keys.gcs.id
}

module "automation-tf-bootstrap-sa" {
  source       = "../../../modules/iam-service-account"
  project_id   = module.automation-project.project_id
  name         = "bootstrap-0"
  display_name = "Terraform organization bootstrap service account."
  prefix       = local.prefix
  # allow SA used by CI/CD workflow to impersonate this SA
  iam = {
    "roles/iam.serviceAccountTokenCreator" = compact([
      try(module.automation-tf-cicd-sa["bootstrap"].iam_email, null)
    ])
  }
  iam_storage_roles = {
    (module.automation-tf-output-gcs.name) = ["roles/storage.admin"]
  }
}

module "automation-tf-bootstrap-r-sa" {
  source       = "../../../modules/iam-service-account"
  project_id   = module.automation-project.project_id
  name         = "bootstrap-0r"
  display_name = "Terraform organization bootstrap service account (read-only)."
  prefix       = local.prefix
  # allow SA used by CI/CD workflow to impersonate this SA
  iam = {
    "roles/iam.serviceAccountTokenCreator" = compact([
      try(module.automation-tf-cicd-r-sa["bootstrap"].iam_email, null)
    ])
  }
  # we grant organization roles here as IAM bindings have precedence over
  # custom roles in the organization module, so these need to depend on it
  iam_organization_roles = var.deploy_org_resources.iam && var.deploy_org_resources.custom_roles ? {
    (var.organization.id) = [
      local.custom_roles["organization_admin_viewer"],
      local.custom_roles["tag_viewer"]
    ]
  } : {}
  iam_storage_roles = {
    (module.automation-tf-output-gcs.name) = [
      var.deploy_org_resources.custom_roles
      ? local.custom_roles["storage_viewer"]
      : "roles/storage.objectViewer"
    ]
  }
}

# resource hierarchy stage's bucket and service account

module "automation-tf-resman-gcs" {
  source        = "../../../modules/gcs"
  project_id    = module.automation-project.project_id
  name          = "iac-core-resman-0"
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
        module.automation-tf-resman-r-sa.iam_email,
      ]
      "roles/storage.objectAdmin" = [
        module.automation-tf-resman-sa.iam_email,
      ]
      "roles/storage.objectViewer" = [
        module.automation-tf-resman-r-sa.iam_email,
      ]
    }
  )
  depends_on     = [module.organization, module.gcs-kms]
  encryption_key = module.gcs-kms.keys.gcs.id
}

module "automation-tf-resman-sa" {
  source       = "../../../modules/iam-service-account"
  project_id   = module.automation-project.project_id
  name         = "resman-0"
  display_name = "Terraform stage 1 resman service account."
  prefix       = local.prefix
  # allow SA used by CI/CD workflow to impersonate this SA
  # we use additive IAM to allow tenant CI/CD SAs to impersonate it
  iam_bindings_additive = (
    local.cicd_resman_sa == "" ? {} : {
      cicd_token_creator = {
        member = local.cicd_resman_sa
        role   = "roles/iam.serviceAccountTokenCreator"
      }
    }
  )
  iam_storage_roles = {
    (module.automation-tf-output-gcs.name) = ["roles/storage.admin"]
  }
}

module "automation-tf-resman-r-sa" {
  source       = "../../../modules/iam-service-account"
  project_id   = module.automation-project.project_id
  name         = "resman-0r"
  display_name = "Terraform stage 1 resman service account (read-only)."
  prefix       = local.prefix
  # allow SA used by CI/CD workflow to impersonate this SA
  # we use additive IAM to allow tenant CI/CD SAs to impersonate it
  iam_bindings_additive = (
    local.cicd_resman_r_sa == "" ? {} : {
      cicd_token_creator = {
        member = local.cicd_resman_r_sa
        role   = "roles/iam.serviceAccountTokenCreator"
      }
    }
  )
  # we grant organization roles here as IAM bindings have precedence over
  # custom roles in the organization module, so these need to depend on it
  iam_organization_roles = var.deploy_org_resources.iam && var.deploy_org_resources.custom_roles ? {
    (var.organization.id) = [
      local.custom_roles["organization_admin_viewer"],
      local.custom_roles["tag_viewer"]
    ]
  } : {}
  iam_storage_roles = {
    (module.automation-tf-output-gcs.name) = [
      var.deploy_org_resources.custom_roles
      ? local.custom_roles["storage_viewer"]
      : "roles/storage.objectViewer"
    ]
  }
}
