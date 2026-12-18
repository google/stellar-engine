/**
 * Copyright 2023 Google LLC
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

locals {
  essential_contacts = (
    var.essential_contacts == null
    ? {}
    : try(
      { for k, v in tomap(var.essential_contacts) : k => tolist(v) },
      tostring(var.essential_contacts) == "" ? {} : { (tostring(var.essential_contacts)) = ["ALL"] }
    )
  )
  # additive IAM binding for delegated KMS admins
  kms_restricted_admin_template = {
    role = "roles/cloudkms.admin"
    condition = {
      title       = "kms_sa_delegated_grants"
      description = "Automation service account delegated grants."
      expression = format(
        <<-EOT
           api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly([%s]) &&
           resource.type == 'cloudkms.googleapis.com/CryptoKey'
        EOT
        , join(",", formatlist("'%s'", [
          "roles/cloudkms.cryptoKeyEncrypterDecrypter",
          "roles/cloudkms.cryptoKeyEncrypterDecrypterViaDelegation"
        ]))
      )
    }
  }

  _kms_key_locations = {
    for k, v in var.kms_keys : k => (
      v.locations == null ? [var.regions.primary] : v.locations
    )
  }
  # list of locations with keys
  kms_locations = distinct(flatten(values(local._kms_key_locations)))
  # map { location -> { key_name -> key_details } }
  # Keys that do not set their own version_template inherit the stage-wide
  # protection level here. modules/kms only honours version_template per key
  # (its keyring object is {location, name}), so this is the only place the
  # stage can apply var.kms_protection_level.
  # Cloud KMS rotates only ENCRYPT_DECRYPT keys and rejects a rotation period
  # on any other purpose, so only ENCRYPT_DECRYPT keys get a period, 90 days
  # (CIS Compliance Benchmark 1.10) when unset.
  kms_locations_keys = {
    for loc in local.kms_locations :
    loc => {
      for k, v in var.kms_keys :
      k => merge(v, {
        rotation_period = (
          v.purpose == "ENCRYPT_DECRYPT"
          ? (v.rotation_period == null ? "7776000s" : v.rotation_period)
          : null
        )
        version_template = (
          v.version_template != null
          ? v.version_template
          : var.kms_protection_level == null
          ? null
          : {
            algorithm        = "GOOGLE_SYMMETRIC_ENCRYPTION"
            protection_level = var.kms_protection_level
          }
        )
      })
      if contains(local._kms_key_locations[k], loc)
    }
  }
  project_services = [
    "cloudkms.googleapis.com",
    "secretmanager.googleapis.com",
    "stackdriver.googleapis.com"
  ]
}

module "folder" {
  source = "../../../modules/folder"
  parent = coalesce(
    var.common_services_folder,
    var.assured_workloads.folder,
    "organizations/${var.organization.id}"
  )
  name          = "Security"
  folder_create = var.folder_ids.security == null
  id            = var.folder_ids.security
  contacts      = local.essential_contacts
}
