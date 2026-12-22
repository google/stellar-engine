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

variable "bucket_force_destroy" {
  description = "Delete every object version in both buckets on terraform destroy. Objects under an event-based hold or retention policy still block deletion. Keep false outside short-lived test projects."
  type        = bool
  default     = false
  nullable    = false
}

variable "client_principals" {
  description = "IAM principals that encrypt and decrypt objects. Encrypting also needs Cloud KMS decapsulate, so each gets `roles/cloudkms.decapsulator` on the key, `roles/storage.objectCreator` and `roles/storage.objectViewer` on the data bucket, and `roles/storage.objectViewer` on the vault bucket. Any client can decrypt every object of an epoch it can encrypt in. Use `user:`, `group:`, `serviceAccount:`, `domain:`, `principal://` or `principalSet://` identifiers."
  type        = list(string)
  default     = []
  nullable    = false
  validation {
    condition = alltrue([
      for p in var.client_principals : can(regex(
        "^((user|group|serviceAccount|domain):[^\\s:]+|principal(Set)?://iam\\.googleapis\\.com/\\S+)$",
        p
      ))
    ])
    error_message = "Each client principal must use a user:, group:, serviceAccount:, domain:, principal:// or principalSet:// prefix. allUsers and allAuthenticatedUsers are not accepted."
  }
}

variable "environment" {
  description = "Environment token in resource names, such as `dev` or `prod`."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9]{0,7}$", var.environment))
    error_message = "environment must be 1 to 8 lowercase letters or digits, starting with a letter."
  }
}

variable "kem_algorithm" {
  description = "Cloud KMS key encapsulation algorithm of the key. `ML_KEM_1024`, the default, is the CNSA 2.0 key establishment algorithm. `KEM_XWING` is the X-Wing hybrid of ML-KEM-768 and X25519, which is not a CNSA 2.0 algorithm. Choose it before the first apply: a key version keeps the algorithm it was created with, so changing it later does not convert existing versions."
  type        = string
  default     = "ML_KEM_1024"
  nullable    = false
  validation {
    condition     = contains(["ML_KEM_1024", "KEM_XWING"], var.kem_algorithm)
    error_message = "kem_algorithm must be ML_KEM_1024 or KEM_XWING."
  }
}

variable "location" {
  description = "Cloud KMS key ring and Cloud Storage bucket location, such as `us-east4`."
  type        = string
  validation {
    condition     = can(regex("^[a-z]+[a-z0-9-]*[a-z0-9]$", var.location))
    error_message = "location must be a lowercase Google Cloud region or multi-region, such as us-east4."
  }
}

variable "name" {
  description = "Purpose token in resource names. The key ring is `<prefix>-<environment>-<name>`, the data bucket is `<prefix>-<environment>-<name>-0` and the vault bucket is `<prefix>-<environment>-<name>-vault-0`."
  type        = string
  default     = "pqc-envelope"
  nullable    = false
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,36}[a-z0-9]$", var.name))
    error_message = "name must be 2 to 38 lowercase letters, digits or hyphens, starting with a letter and not ending with a hyphen, so the vault bucket name stays within 63 characters."
  }
}

variable "noncurrent_version_retention_days" {
  description = "Days after which the data bucket deletes noncurrent object versions. Set null to keep them. A kept version opens only while its epoch vault and key version exist."
  type        = number
  default     = 30
  validation {
    condition = (
      var.noncurrent_version_retention_days == null
      || can(regex("^[1-9][0-9]*$", tostring(var.noncurrent_version_retention_days)))
    )
    error_message = "noncurrent_version_retention_days must be a whole number of days, 1 or more, or null."
  }
}

variable "prefix" {
  description = "Organization or landing zone prefix of 7 characters or fewer, as in docs/naming-convention.md."
  type        = string
  validation {
    condition     = can(regex("^[a-z]([a-z0-9-]{0,5}[a-z0-9])?$", var.prefix))
    error_message = "prefix must be 1 to 7 lowercase letters, digits or hyphens, starting with a letter and not ending with a hyphen."
  }
}

variable "project_id" {
  description = "Existing project ID that hosts the key ring and the buckets."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a valid Google Cloud project ID."
  }
}

variable "storage_encryption_key" {
  description = "Cloud KMS key ID of an existing symmetric `ENCRYPT_DECRYPT` key that becomes the default customer-managed encryption key (CMEK) of both buckets, such as `projects/my-kms-project/locations/us-east4/keyRings/my-ring/cryptoKeys/my-key`. Set it where `gcp.restrictNonCmekServices` covers `storage.googleapis.com`, as on IL5 Assured Workloads folders. The key must be in the bucket location, and the blueprint grants the Cloud Storage service agent `roles/cloudkms.cryptoKeyEncrypterDecrypter` on it. The key encapsulation key cannot serve, because Cloud Storage CMEK needs a symmetric key."
  type        = string
  default     = null
  validation {
    condition = (
      var.storage_encryption_key == null
      || can(regex(
        "^projects/[^/\\s]+/locations/[^/\\s]+/keyRings/[^/\\s]+/cryptoKeys/[^/\\s]+$",
        var.storage_encryption_key
      ))
    )
    error_message = "storage_encryption_key must be a Cloud KMS key ID such as projects/<project>/locations/<location>/keyRings/<key ring>/cryptoKeys/<key>, or null."
  }
}

variable "vault_admin_principals" {
  description = "IAM principals that create epoch vaults with vault-init. Each gets `roles/cloudkms.publicKeyViewer` and `roles/cloudkms.decapsulator` on the key, and `roles/storage.objectCreator` and `roles/storage.objectViewer` on the vault bucket. Use `user:`, `group:`, `serviceAccount:`, `domain:`, `principal://` or `principalSet://` identifiers."
  type        = list(string)
  default     = []
  nullable    = false
  validation {
    condition = alltrue([
      for p in var.vault_admin_principals : can(regex(
        "^((user|group|serviceAccount|domain):[^\\s:]+|principal(Set)?://iam\\.googleapis\\.com/\\S+)$",
        p
      ))
    ])
    error_message = "Each vault admin principal must use a user:, group:, serviceAccount:, domain:, principal:// or principalSet:// prefix. allUsers and allAuthenticatedUsers are not accepted."
  }
}

variable "vault_protection" {
  description = "Protection of the vault bucket against deleting or replacing vaults. `event_based_hold` places an event-based hold on every new vault, which only a principal with `storage.objects.update` can release. `retention_period` adds an unlocked bucket retention policy in seconds."
  type = object({
    event_based_hold = optional(bool, true)
    retention_period = optional(number)
  })
  default  = {}
  nullable = false
  validation {
    condition = (
      var.vault_protection.retention_period == null
      || can(regex("^[1-9][0-9]*$", tostring(var.vault_protection.retention_period)))
    )
    error_message = "vault_protection.retention_period must be a whole number of seconds, 1 or more, or null."
  }
}
