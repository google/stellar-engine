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

mock_provider "google" {}
mock_provider "google-beta" {}

variables {
  project_id  = "test-workload-0"
  prefix      = "test"
  environment = "dev"
  location    = "us-east4"
  client_principals = [
    "serviceAccount:client@test-workload-0.iam.gserviceaccount.com",
    "group:clients@example.com",
  ]
  vault_admin_principals = [
    "user:vault-admin@example.com",
  ]
}

run "plan_ml_kem_1024_key_and_bucket" {
  command = plan

  assert {
    condition     = google_kms_crypto_key.kem.purpose == "KEY_ENCAPSULATION"
    error_message = "Expected the key purpose to be KEY_ENCAPSULATION."
  }

  assert {
    condition     = google_kms_crypto_key.kem.version_template[0].algorithm == "ML_KEM_1024"
    error_message = "Expected the default key version template algorithm to be ML_KEM_1024, the CNSA 2.0 key establishment algorithm."
  }

  assert {
    condition     = google_kms_crypto_key.kem.version_template[0].protection_level == "SOFTWARE"
    error_message = "Expected SOFTWARE protection, the only level Cloud KMS offers for KEY_ENCAPSULATION."
  }

  assert {
    condition     = google_kms_crypto_key.kem.rotation_period == null
    error_message = "Expected no rotation period on the asymmetric key."
  }

  assert {
    condition     = module.kms.keyring.name == "test-dev-pqc-envelope"
    error_message = "Expected the key ring name to follow <prefix>-<environment>-<name>."
  }

  assert {
    condition     = module.gcs.name == "test-dev-pqc-envelope-0"
    error_message = "Expected the bucket name to follow <prefix>-<env>-<purpose>-<index>."
  }

  assert {
    condition     = module.gcs.bucket.uniform_bucket_level_access == true
    error_message = "Expected uniform bucket-level access."
  }

  assert {
    condition     = module.gcs.bucket.public_access_prevention == "enforced"
    error_message = "Expected public access prevention to be enforced."
  }

  assert {
    condition     = module.gcs.bucket.versioning[0].enabled == true
    error_message = "Expected object versioning to be enabled."
  }

  assert {
    condition     = module.gcs.bucket.force_destroy == false
    error_message = "Expected force_destroy to default to false."
  }

  assert {
    condition = (
      length(module.gcs.bucket.lifecycle_rule) == 1
      && one(module.gcs.bucket.lifecycle_rule[0].action).type == "Delete"
      && one(module.gcs.bucket.lifecycle_rule[0].condition).days_since_noncurrent_time == 30
    )
    error_message = "Expected the data bucket to delete noncurrent versions after 30 days by default."
  }

  assert {
    condition     = module.gcs-vault.name == "test-dev-pqc-envelope-vault-0"
    error_message = "Expected the vault bucket name to follow <prefix>-<env>-<purpose>-vault-<index>."
  }

  assert {
    condition = (
      module.gcs-vault.bucket.uniform_bucket_level_access == true
      && module.gcs-vault.bucket.public_access_prevention == "enforced"
      && module.gcs-vault.bucket.versioning[0].enabled == true
      && module.gcs-vault.bucket.force_destroy == false
    )
    error_message = "Expected the vault bucket to be private, versioned and not force-destroyed."
  }

  assert {
    condition = (
      module.gcs-vault.bucket.default_event_based_hold == true
      && length(module.gcs-vault.bucket.retention_policy) == 0
      && length(module.gcs-vault.bucket.lifecycle_rule) == 0
    )
    error_message = "Expected an event-based hold on new vaults, no retention policy and no lifecycle rule by default."
  }

  assert {
    condition = (
      local.key_iam["roles/cloudkms.decapsulator"] == tolist([
        "serviceAccount:client@test-workload-0.iam.gserviceaccount.com",
        "group:clients@example.com",
        "user:vault-admin@example.com",
      ])
      && local.key_iam["roles/cloudkms.publicKeyViewer"] == tolist([
        "user:vault-admin@example.com",
      ])
      && length(local.key_iam) == 2
    )
    error_message = "Expected clients and vault admins to get decapsulator, and vault admins publicKeyViewer, on the key."
  }

  assert {
    condition = (
      toset(keys(google_kms_crypto_key_iam_binding.kem)) == toset(keys(local.key_iam))
      && alltrue([
        for role, binding in google_kms_crypto_key_iam_binding.kem :
        binding.role == role && binding.members == toset(local.key_iam[role])
      ])
    )
    error_message = "Expected one authoritative binding on the key for each role in key_iam."
  }

  assert {
    condition = (
      length(google_kms_crypto_key_iam_member.storage_cmek) == 0
      && length(module.gcs.bucket.encryption) == 0
      && length(module.gcs-vault.bucket.encryption) == 0
    )
    error_message = "Expected no default CMEK and no Cloud Storage service agent grant when storage_encryption_key is unset."
  }

  assert {
    condition = (
      local.data_bucket_iam["roles/storage.objectCreator"] == tolist([
        "serviceAccount:client@test-workload-0.iam.gserviceaccount.com",
        "group:clients@example.com",
      ])
      && local.data_bucket_iam["roles/storage.objectViewer"] == tolist([
        "serviceAccount:client@test-workload-0.iam.gserviceaccount.com",
        "group:clients@example.com",
      ])
      && length(local.data_bucket_iam) == 2
    )
    error_message = "Expected clients to get objectCreator and objectViewer, and nobody else any role, on the data bucket."
  }

  assert {
    condition = (
      local.vault_bucket_iam["roles/storage.objectCreator"] == tolist([
        "user:vault-admin@example.com",
      ])
      && local.vault_bucket_iam["roles/storage.objectViewer"] == tolist([
        "serviceAccount:client@test-workload-0.iam.gserviceaccount.com",
        "group:clients@example.com",
        "user:vault-admin@example.com",
      ])
      && length(local.vault_bucket_iam) == 2
    )
    error_message = "Expected only vault admins to create vaults and clients to only view them."
  }

  assert {
    condition = toset(keys(google_project_service.default)) == toset([
      "cloudkms.googleapis.com",
      "storage.googleapis.com",
    ])
    error_message = "Expected the Cloud KMS and Cloud Storage APIs to be enabled."
  }
}

run "apply_outputs" {
  command = apply

  override_resource {
    target = module.kms.google_kms_key_ring.default
    values = {
      id = "projects/test-workload-0/locations/us-east4/keyRings/test-dev-pqc-envelope"
    }
  }

  override_resource {
    target = google_kms_crypto_key.kem
    values = {
      id = "projects/test-workload-0/locations/us-east4/keyRings/test-dev-pqc-envelope/cryptoKeys/kem-0"
    }
  }

  assert {
    condition     = output.key_id == "projects/test-workload-0/locations/us-east4/keyRings/test-dev-pqc-envelope/cryptoKeys/kem-0"
    error_message = "Expected key_id to be the crypto key ID."
  }

  assert {
    condition     = output.key_version_name_pattern == "projects/test-workload-0/locations/us-east4/keyRings/test-dev-pqc-envelope/cryptoKeys/kem-0/cryptoKeyVersions/{version}"
    error_message = "Expected key_version_name_pattern to append the cryptoKeyVersions placeholder."
  }

  assert {
    condition     = output.bucket_name == "test-dev-pqc-envelope-0"
    error_message = "Expected bucket_name to match the bucket."
  }

  assert {
    condition     = output.vault_bucket_name == "test-dev-pqc-envelope-vault-0"
    error_message = "Expected vault_bucket_name to match the vault bucket."
  }
}

run "plan_xwing_key" {
  command = plan

  variables {
    kem_algorithm = "KEM_XWING"
  }

  assert {
    condition = (
      google_kms_crypto_key.kem.purpose == "KEY_ENCAPSULATION"
      && google_kms_crypto_key.kem.version_template[0].algorithm == "KEM_XWING"
      && google_kms_crypto_key.kem.version_template[0].protection_level == "SOFTWARE"
    )
    error_message = "Expected a SOFTWARE KEM_XWING key encapsulation key when kem_algorithm is KEM_XWING."
  }
}

run "reject_ml_kem_768" {
  command = plan

  variables {
    kem_algorithm = "ML_KEM_768"
  }

  expect_failures = [
    var.kem_algorithm,
  ]
}

run "reject_lowercase_algorithm" {
  command = plan

  variables {
    kem_algorithm = "ml_kem_1024"
  }

  expect_failures = [
    var.kem_algorithm,
  ]
}

run "reject_non_kem_algorithm" {
  command = plan

  variables {
    kem_algorithm = "GOOGLE_SYMMETRIC_ENCRYPTION"
  }

  expect_failures = [
    var.kem_algorithm,
  ]
}

run "plan_without_principals_skips_iam" {
  command = plan

  variables {
    client_principals      = []
    vault_admin_principals = []
  }

  assert {
    condition = (
      length(local.key_iam) == 0
      && length(local.data_bucket_iam) == 0
      && length(local.vault_bucket_iam) == 0
    )
    error_message = "Expected no IAM bindings when no principals are given."
  }

  assert {
    condition     = length(google_kms_crypto_key_iam_binding.kem) == 0
    error_message = "Expected no key bindings when no principals are given."
  }
}

run "plan_storage_cmek_on_both_buckets" {
  command = plan

  variables {
    storage_encryption_key = "projects/test-kms-0/locations/us-east4/keyRings/test-ring/cryptoKeys/gcs"
  }

  override_data {
    target = data.google_project.current
    values = {
      number = "123456789012"
    }
  }

  assert {
    condition = (
      module.gcs.bucket.encryption[0].default_kms_key_name == var.storage_encryption_key
      && module.gcs-vault.bucket.encryption[0].default_kms_key_name == var.storage_encryption_key
    )
    error_message = "Expected storage_encryption_key to be the default CMEK of the data bucket and the vault bucket."
  }

  assert {
    condition = (
      google_kms_crypto_key_iam_member.storage_cmek[0].crypto_key_id == var.storage_encryption_key
      && google_kms_crypto_key_iam_member.storage_cmek[0].role == "roles/cloudkms.cryptoKeyEncrypterDecrypter"
      && google_kms_crypto_key_iam_member.storage_cmek[0].member == "serviceAccount:service-123456789012@gs-project-accounts.iam.gserviceaccount.com"
    )
    error_message = "Expected the Cloud Storage service agent of the project to get cryptoKeyEncrypterDecrypter on the CMEK key."
  }

  assert {
    condition     = google_kms_crypto_key.kem.purpose == "KEY_ENCAPSULATION"
    error_message = "Expected the key encapsulation key to stay separate from the bucket CMEK key."
  }
}

run "reject_storage_encryption_key_that_is_not_a_key_id" {
  command = plan

  variables {
    storage_encryption_key = "projects/test-kms-0/locations/us-east4/keyRings/test-ring"
  }

  expect_failures = [
    var.storage_encryption_key,
  ]
}

run "plan_vault_retention_and_kept_versions" {
  command = plan

  variables {
    noncurrent_version_retention_days = null
    vault_protection = {
      event_based_hold = false
      retention_period = 31536000
    }
  }

  assert {
    condition     = length(module.gcs.bucket.lifecycle_rule) == 0
    error_message = "Expected no lifecycle rule when noncurrent versions are kept."
  }

  assert {
    condition = (
      module.gcs-vault.bucket.default_event_based_hold == false
      && module.gcs-vault.bucket.retention_policy[0].retention_period == "31536000"
      && module.gcs-vault.bucket.retention_policy[0].is_locked == null
    )
    error_message = "Expected an unlocked retention policy and no default event-based hold."
  }
}

run "reject_fractional_noncurrent_days" {
  command = plan

  variables {
    noncurrent_version_retention_days = 1.5
  }

  expect_failures = [
    var.noncurrent_version_retention_days,
  ]
}

run "reject_zero_retention_period" {
  command = plan

  variables {
    vault_protection = {
      retention_period = 0
    }
  }

  expect_failures = [
    var.vault_protection,
  ]
}

run "reject_long_name" {
  command = plan

  variables {
    name = "a23456789012345678901234567890123456789"
  }

  expect_failures = [
    var.name,
  ]
}

run "reject_principal_without_type_prefix" {
  command = plan

  variables {
    client_principals = ["client@example.com"]
  }

  expect_failures = [
    var.client_principals,
  ]
}

run "reject_public_principal" {
  command = plan

  variables {
    vault_admin_principals = ["allUsers"]
  }

  expect_failures = [
    var.vault_admin_principals,
  ]
}

run "reject_long_prefix" {
  command = plan

  variables {
    prefix = "toolongprefix"
  }

  expect_failures = [
    var.prefix,
  ]
}
