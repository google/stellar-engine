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

# tfdoc:file:description Networking stage resources.

locals {
  # FAST-specific IAM
  _network_folder_fast_iam = merge(
    {
      # read-write (apply) automation service account
      "roles/logging.admin"                  = [module.branch-network-sa.iam_email]
      "roles/owner"                          = [module.branch-network-sa.iam_email]
      "roles/resourcemanager.folderAdmin"    = [module.branch-network-sa.iam_email]
      "roles/resourcemanager.projectCreator" = [module.branch-network-sa.iam_email]
      "roles/compute.xpnAdmin"               = [module.branch-network-sa.iam_email]
      # read-only (plan) automation service account
      "roles/viewer"                       = [module.branch-network-r-sa.iam_email]
      "roles/resourcemanager.folderViewer" = [module.branch-network-r-sa.iam_email]
    },
    !var.iam_deny_guardrails.enabled ? {} : {
      "roles/resourcemanager.tagViewer" = [
        module.branch-network-r-sa.iam_email,
      ]
    }
  )
  # deep-merge FAST-specific IAM with user-provided bindings in var.folder_iam
  _network_folder_iam = merge(
    var.folder_iam.network,
    {
      for role, principals in local._network_folder_fast_iam :
      role => distinct(concat(principals, lookup(var.folder_iam.network, role, [])))
    }
  )
}

module "branch-network-folder" {
  source = "../../../modules/folder"
  parent = var.common_services_folder
  name   = "Networking"
  iam_by_principals = {
    (local.principals.gcp-vpc-network-admins) = [
      # owner and viewer roles are broad and might grant unwanted access
      # replace them with more selective custom roles for production deployments
      "roles/editor",
    ]
  }
  iam          = local._network_folder_iam
  tag_bindings = null
}

# automation service account

module "branch-network-sa" {
  source       = "../../../modules/iam-service-account"
  project_id   = var.automation.project_id
  name         = "prod-resman-net-0"
  display_name = "Terraform resman networking service account."
  prefix       = var.prefix
  iam = {
    "roles/iam.serviceAccountTokenCreator" = compact([
      try(module.branch-network-sa-cicd[0].iam_email, null)
    ])
  }
  iam_project_roles = {
    (var.automation.project_id) = ["roles/serviceusage.serviceUsageConsumer"]
  }
  iam_storage_roles = {
    (var.automation.outputs_bucket) = ["roles/storage.objectAdmin"]
  }
}

# automation read-only service account

module "branch-network-r-sa" {
  source       = "../../../modules/iam-service-account"
  project_id   = var.automation.project_id
  name         = "prod-resman-net-0r"
  display_name = "Terraform resman networking service account (read-only)."
  prefix       = var.prefix
  iam = {
    "roles/iam.serviceAccountTokenCreator" = compact([
      try(module.branch-network-r-sa-cicd[0].iam_email, null)
    ])
  }
  iam_project_roles = {
    (var.automation.project_id) = ["roles/serviceusage.serviceUsageConsumer"]
  }
  iam_storage_roles = {
    (var.automation.outputs_bucket) = [local.custom_roles["storage_viewer"]]
  }
}

# folder-scoped storage roles for Stage 2 bucket management after closing
# GCS legacy convenience bindings on buckets under the Networking folder

resource "google_folder_iam_member" "branch_network_storage_object_user" {
  folder = module.branch-network-folder.id
  role   = "roles/storage.objectUser"
  member = module.branch-network-sa.iam_email
}

resource "google_folder_iam_member" "branch_network_r_storage_viewer" {
  for_each = toset(distinct([
    local.custom_roles["storage_viewer"],
    "roles/iam.securityReviewer",
  ]))
  folder = module.branch-network-folder.id
  role   = each.value
  member = module.branch-network-r-sa.iam_email
}

# automation bucket

module "branch-network-gcs" {
  source        = "../../../modules/gcs"
  project_id    = var.automation.project_id
  name          = "prod-resman-net-0"
  prefix        = var.prefix
  location      = var.regions.primary
  storage_class = local.gcs_storage_class
  versioning    = true
  force_destroy = var.force_destroy
  iam = merge(
    local.state_bucket_legacy_object_roles,
    local.state_bucket_managers,
    {
      "roles/storage.objectAdmin"  = [module.branch-network-sa.iam_email]
      "roles/storage.objectViewer" = [module.branch-network-r-sa.iam_email]
    }
  )

  encryption_key = local.gcs_kms_key
}
