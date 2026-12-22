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

locals {
  # Every client that encrypts or decrypts recovers the epoch master key with
  # Cloud KMS decapsulate, so encrypt and decrypt need the same key role.
  # Vault administrators also read the public key to create vaults. Roles
  # with no principals are dropped so no empty authoritative binding is
  # created.
  _data_bucket_iam = {
    "roles/storage.objectCreator" = var.client_principals
    "roles/storage.objectViewer"  = var.client_principals
  }
  _key_iam = {
    "roles/cloudkms.decapsulator" = concat(
      var.client_principals, var.vault_admin_principals
    )
    "roles/cloudkms.publicKeyViewer" = var.vault_admin_principals
  }
  _vault_bucket_iam = {
    "roles/storage.objectCreator" = var.vault_admin_principals
    "roles/storage.objectViewer" = concat(
      var.client_principals, var.vault_admin_principals
    )
  }
  base_name = "${var.prefix}-${var.environment}-${var.name}"
  data_bucket_iam = {
    for role, members in local._data_bucket_iam :
    role => distinct(members) if length(members) > 0
  }
  data_lifecycle_rules = (
    var.noncurrent_version_retention_days == null ? {} : {
      delete-noncurrent = {
        action = { type = "Delete" }
        condition = {
          days_since_noncurrent_time = var.noncurrent_version_retention_days
        }
      }
    }
  )
  key_iam = {
    for role, members in local._key_iam :
    role => distinct(members) if length(members) > 0
  }
  key_name = "kem-0"
  services = toset(["cloudkms.googleapis.com", "storage.googleapis.com"])
  # Built from the project number so the member stays known at plan time.
  storage_service_agent = (
    var.storage_encryption_key == null ? null : join("", [
      "serviceAccount:service-",
      data.google_project.current[0].number,
      "@gs-project-accounts.iam.gserviceaccount.com",
    ])
  )
  vault_bucket_iam = {
    for role, members in local._vault_bucket_iam :
    role => distinct(members) if length(members) > 0
  }
}

resource "google_project_service" "default" {
  for_each           = local.services
  project            = var.project_id
  service            = each.key
  disable_on_destroy = false
}

module "kms" {
  source     = "../../../modules/kms"
  project_id = var.project_id
  keyring = {
    location = var.location
    name     = local.base_name
  }
  depends_on = [google_project_service.default]
}

# modules/kms, which is synced from Cloud Foundation Fabric, does not accept
# the KEY_ENCAPSULATION purpose yet, so the module creates the key ring and
# these resources create the key and its authoritative role bindings.
resource "google_kms_crypto_key" "kem" {
  key_ring = module.kms.keyring.id
  name     = local.key_name
  purpose  = "KEY_ENCAPSULATION"

  # Cloud KMS offers KEY_ENCAPSULATION keys at SOFTWARE protection only.
  version_template {
    algorithm        = var.kem_algorithm
    protection_level = "SOFTWARE"
  }
}

resource "google_kms_crypto_key_iam_binding" "kem" {
  for_each      = local.key_iam
  crypto_key_id = google_kms_crypto_key.kem.id
  role          = each.key
  members       = each.value
}

# Default CMEK for both buckets. Cloud Storage accepts only a symmetric
# ENCRYPT_DECRYPT key here, so the key encapsulation key cannot serve.
data "google_project" "current" {
  count      = var.storage_encryption_key == null ? 0 : 1
  project_id = var.project_id
}

# Reading the service account after enabling storage.googleapis.com creates
# the Cloud Storage service agent on a new project before the IAM grant runs.
data "google_storage_project_service_account" "default" {
  count      = var.storage_encryption_key == null ? 0 : 1
  project    = var.project_id
  depends_on = [google_project_service.default]
}

resource "google_kms_crypto_key_iam_member" "storage_cmek" {
  count         = var.storage_encryption_key == null ? 0 : 1
  crypto_key_id = var.storage_encryption_key
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = local.storage_service_agent
  depends_on    = [data.google_storage_project_service_account.default]
}

module "gcs" {
  source         = "../../../modules/gcs"
  project_id     = var.project_id
  prefix         = "${var.prefix}-${var.environment}"
  name           = "${var.name}-0"
  location       = var.location
  encryption_key = var.storage_encryption_key

  # CIS Compliance Benchmark 5.1
  public_access_prevention = "enforced"

  # CIS Compliance Benchmark 5.2
  uniform_bucket_level_access = true

  versioning      = true
  lifecycle_rules = local.data_lifecycle_rules
  force_destroy   = var.bucket_force_destroy
  iam             = local.data_bucket_iam
  depends_on = [
    google_kms_crypto_key_iam_member.storage_cmek,
    google_project_service.default,
  ]
}

# Vaults live apart from the data so that clients, which can create data
# objects, cannot create or replace a vault.
module "gcs-vault" {
  source         = "../../../modules/gcs"
  project_id     = var.project_id
  prefix         = "${var.prefix}-${var.environment}"
  name           = "${var.name}-vault-0"
  location       = var.location
  encryption_key = var.storage_encryption_key

  # CIS Compliance Benchmark 5.1
  public_access_prevention = "enforced"

  # CIS Compliance Benchmark 5.2
  uniform_bucket_level_access = true

  versioning               = true
  default_event_based_hold = var.vault_protection.event_based_hold
  retention_policy = (
    var.vault_protection.retention_period == null ? null : {
      retention_period = var.vault_protection.retention_period
    }
  )
  force_destroy = var.bucket_force_destroy
  iam           = local.vault_bucket_iam
  depends_on = [
    google_kms_crypto_key_iam_member.storage_cmek,
    google_project_service.default,
  ]
}
