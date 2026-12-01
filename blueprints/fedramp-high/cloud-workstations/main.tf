# Copyright 2025 Google LLC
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
  landing_project = var.network_project_id == null ? var.main_project_id : var.network_project_id
  kms_project     = var.core_project_id == null ? var.main_project_id : var.core_project_id

  network_config = {
    network    = "projects/${local.landing_project}/global/networks/${var.network_name}"
    subnetwork = "projects/${local.landing_project}/regions/${var.region}/subnetworks/${var.subnetwork_name}"
  }
  key = "projects/${local.kms_project}/locations/${var.region}/keyRings/${var.kms_keyring_name}/cryptoKeys/${var.kms_key_name}"

  # Without an image there is nothing to pull, so the repository is ignored.
  image_repository = var.image == null ? null : var.image_repository

  workstation_default_sa = "serviceAccount:service-${data.google_project.project.number}@gcp-sa-workstations.iam.gserviceaccount.com"

  workstations = {
    for workstation, config in var.workstations : workstation => merge(
      config,
      {
        iam = (
          lookup(config, "users", null) != null ? {
            "roles/workstations.user" = config.users
          } : {}
        )
      }
    )
  }
}

# Enable the API service
resource "google_project_service" "workstations" {
  project = var.main_project_id
  for_each = toset([
    "workstations.googleapis.com",
    "compute.googleapis.com",
  ])
  service            = each.key
  disable_on_destroy = false
}

data "google_project" "project" {
  project_id = var.main_project_id
}

resource "google_project_service_identity" "workstations_sa" {
  provider   = google-beta
  project    = var.main_project_id
  service    = "workstations.googleapis.com"
  depends_on = [google_project_service.workstations]
}

resource "time_sleep" "kms_iam_propagation" {
  create_duration = "60s"
  depends_on = [
    google_project_service.workstations,
    google_project_service_identity.workstations_sa,
  ]
}

module "workstations" {
  source         = "../../../modules/workstation-cluster"
  id             = var.cluster_id
  project_id     = var.main_project_id
  location       = var.region
  network_config = local.network_config
  private_cluster_config = {
    enable_private_endpoint = true
  }
  workstation_configs = {
    (var.config_id) = {
      container = var.image == null ? null : {
        image = var.image
      }
      encryption_key = {
        kms_key                 = local.key
        kms_key_service_account = google_service_account.workstation_config_key_user.email
      }
      gce_instance = {
        machine_type                = var.machine_type
        disable_public_ip_addresses = true
        service_account             = one(module.workstation-vm-sa[*].email)
        shielded_instance_config = {
          enable_secure_boot          = true
          enable_vtpm                 = true
          enable_integrity_monitoring = true
        }
      }
      workstations = local.workstations
    }
  }
  depends_on = [
    google_kms_crypto_key_iam_member.workstations_sa_kms_permissions,
    google_kms_crypto_key_iam_member.workstations_agent_kms_viewer,
    google_kms_crypto_key_iam_member.compute_sa_kms_permissions,
    google_artifact_registry_repository_iam_member.artifact_registry_reader,
    google_compute_subnetwork_iam_member.network_user,
    module.workstation-vm-sa
  ]
}