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

# tfdoc:file:description Billing export project and dataset.

locals {
  # used here for convenience, in organization.tf members are explicit
  billing_ext_admins = [
    local.principals.gcp-billing-admins,
    local.principals.gcp-organization-admins,
    module.automation-tf-bootstrap-sa.iam_email,
    module.automation-tf-resman-sa.iam_email
  ]

  billing_ext_viewers = [
    module.automation-tf-bootstrap-r-sa.iam_email,
    module.automation-tf-resman-r-sa.iam_email
  ]

  # Standard and Detailed Cloud Billing exports to BigQuery require only
  # bigquery.googleapis.com. Omit bigquerydatatransfer.googleapis.com on IL4
  # and IL5 regimes to minimize API surface where Data Transfer connectors
  # carry compliance restrictions.
  billing_export_services = concat(
    [
      # "cloudresourcemanager.googleapis.com",
      # "iam.googleapis.com",
      # "serviceusage.googleapis.com",
      "bigquery.googleapis.com",
      "storage.googleapis.com",
    ],
    (
      contains(
        ["IL4", "IL5", "DATA_BOUNDARY_FOR_IL4", "DATA_BOUNDARY_FOR_IL5"],
        var.assured_workloads.regime
      )
      ? []
      : ["bigquerydatatransfer.googleapis.com"]
    ),
    var.monitoring_project != null ? ["monitoring.googleapis.com"] : []
  )
  billing_kms_key = coalesce(
    var.billing_kms_key,
    module.logging-kms.key_ids["log-sink"]
  )
  billing_mode = (
    var.billing_account.no_iam
    ? null
    : var.billing_account.is_org_level ? "org" : "resource"
  )
}

# billing account in same org (IAM is in the organization.tf file)

module "billing-export-project" {
  source                  = "../../../modules/project"
  count                   = local.billing_mode == "org" ? 1 : 0
  billing_account         = var.billing_account.id
  name                    = "billing-exp-0"
  default_service_account = "deprivilege"
  deletion_policy         = var.project_deletion_policies.billing
  parent = coalesce(
    var.project_parent_ids.billing, module.branch-common-services-folder.folder.name
  )
  prefix = local.prefix
  contacts = (
    var.bootstrap_user != null ? {} : local.essential_contacts
  )
  iam = {
    "roles/owner"  = [module.automation-tf-bootstrap-sa.iam_email]
    "roles/viewer" = [module.automation-tf-bootstrap-r-sa.iam_email]
  }
  services   = local.billing_export_services
  depends_on = [module.organization-logging]
}

moved {
  from = google_compute_project_metadata.metadata-billing
  to   = google_compute_project_metadata.metadata_billing
}

resource "google_compute_project_metadata" "metadata_billing" {
  count   = local.billing_mode == "org" ? 1 : 0
  project = module.billing-export-project[0].project_id
  metadata = {
    block-project-ssh-keys = "TRUE" # CIS Compliance Benchmark 4.3
    enable-oslogin         = "TRUE" # CIS Compliance Benchmark 4.4
  }
}

data "google_bigquery_default_service_account" "bq" {
  count      = local.billing_mode == "org" ? 1 : 0
  project    = module.billing-export-project[0].project_id
  depends_on = [module.billing-export-project]
}

# IAM does not recognize a newly provisioned BigQuery encryption service agent
# right away, so wait before granting KMS access on the first apply.
resource "time_sleep" "billing_export_bq_sa" {
  count           = local.billing_mode == "org" ? 1 : 0
  create_duration = "60s"
  depends_on      = [data.google_bigquery_default_service_account.bq]
}

resource "google_kms_crypto_key_iam_member" "billing_export_bq" {
  count         = local.billing_mode == "org" ? 1 : 0
  crypto_key_id = local.billing_kms_key
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = data.google_bigquery_default_service_account.bq[0].member
  depends_on    = [time_sleep.billing_export_bq_sa]
}

module "billing-export-dataset" {
  source         = "../../../modules/bigquery-dataset"
  count          = local.billing_mode == "org" ? 1 : 0
  project_id     = module.billing-export-project[0].project_id
  id             = "billing_export"
  friendly_name  = "Billing export."
  location       = local.locations.bq
  encryption_key = local.billing_kms_key
  depends_on = [
    module.logging-kms,
    google_kms_crypto_key_iam_member.billing_export_bq,
  ]
}

# standalone billing account

resource "google_billing_account_iam_member" "billing_ext_admin" {
  for_each = toset(
    local.billing_mode == "resource" ? local.billing_ext_admins : []
  )
  billing_account_id = var.billing_account.id
  role               = "roles/billing.admin"
  member             = each.key
}

resource "google_billing_account_iam_member" "billing_ext_viewer" {
  for_each = toset(
    local.billing_mode == "resource" ? local.billing_ext_viewers : []
  )
  billing_account_id = var.billing_account.id
  role               = "roles/billing.viewer"
  member             = each.key
}

# delegated Layer 0b enclave billing users

resource "google_billing_account_iam_member" "enclave_billing_user" {
  for_each           = local._enclave_billing_iam_bindings
  billing_account_id = each.value.billing_account_id
  role               = each.value.role
  member             = each.value.member
}
