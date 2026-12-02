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
  repositories = merge([
    for f in try(fileset("data/", "*.yaml"), []) :
    yamldecode(file("data/${f}"))
  ]...)

  docker_registries = merge(google_artifact_registry_repository.docker_repos, { "docker-hub" = google_artifact_registry_repository.docker_hub })
  required_apis = toset(concat(
    ["artifactregistry.googleapis.com"],
    (
      var.enable_container_scanning
      ? ["containerscanning.googleapis.com"]
      : []
    ),
  ))
}

data "google_project" "project" {
  project_id = var.main_project_id
}

data "google_kms_key_ring" "default" {
  name     = var.kms_keyring_name
  location = var.region
  project  = var.core_project_id
}

data "google_kms_crypto_key" "default" {
  name     = var.kms_key_name
  key_ring = data.google_kms_key_ring.default.id
}

resource "google_project_service_identity" "artifact_registry_agent" {
  provider = google-beta
  project  = var.main_project_id
  service  = "artifactregistry.googleapis.com"

  depends_on = [
    google_project_service.api
  ]
}

resource "google_project_service" "api" {
  for_each           = local.required_apis
  project            = data.google_project.project.id
  service            = each.value
  disable_on_destroy = false
}

moved {
  from = google_artifact_registry_repository.yum-repos
  to   = google_artifact_registry_repository.yum_repos
}

resource "google_artifact_registry_repository" "yum_repos" {
  project       = data.google_project.project.project_id
  location      = var.region
  for_each      = local.repositories.yum
  repository_id = each.key
  description   = "Remote copy of ${each.key}"
  format        = "YUM"
  mode          = "REMOTE_REPOSITORY"
  remote_repository_config {
    description = "Upstream repository for ${each.key}"
    yum_repository {
      public_repository {
        repository_base = each.value.remote.base
        repository_path = each.value.remote.path
      }
    }
  }
  kms_key_name = data.google_kms_crypto_key.default.id
  depends_on = [
    google_project_service.api,
    google_kms_crypto_key_iam_member.artifact_registry_crypto_key
  ]
}

moved {
  from = google_artifact_registry_repository.docker-hub
  to   = google_artifact_registry_repository.docker_hub
}

resource "google_artifact_registry_repository" "docker_hub" {
  project       = data.google_project.project.project_id
  location      = var.region
  repository_id = "docker-hub"
  description   = "Pull through registry for Docker Hub"
  format        = "DOCKER"
  mode          = "REMOTE_REPOSITORY"
  remote_repository_config {
    disable_upstream_validation = false
    description                 = "docker hub"
    docker_repository {
      public_repository = "DOCKER_HUB"
    }
  }

  kms_key_name = data.google_kms_crypto_key.default.id
  depends_on = [
    google_project_service.api,
    google_kms_crypto_key_iam_member.artifact_registry_crypto_key
  ]
}

moved {
  from = google_artifact_registry_repository.docker-repos
  to   = google_artifact_registry_repository.docker_repos
}

resource "google_artifact_registry_repository" "docker_repos" {
  project       = data.google_project.project.project_id
  location      = var.region
  for_each      = local.repositories.docker
  repository_id = each.key
  description   = "Remote copy of ${each.key}"
  format        = "DOCKER"
  mode          = "REMOTE_REPOSITORY"
  remote_repository_config {
    description = "Upstream repository for ${each.key}"
    docker_repository {
      custom_repository {
        uri = each.value.remote.uri
      }
    }
  }
  kms_key_name = data.google_kms_crypto_key.default.id
  depends_on = [
    google_project_service.api,
    google_kms_crypto_key_iam_member.artifact_registry_crypto_key
  ]
}

moved {
  from = google_artifact_registry_repository.docker-repos-developer
  to   = google_artifact_registry_repository.docker_repos_developer
}

resource "google_artifact_registry_repository" "docker_repos_developer" {
  for_each = var.developer_registries

  project       = data.google_project.project.project_id
  location      = var.region
  repository_id = each.key
  description   = "Developer repo for ${each.key}"
  format        = "DOCKER"
  kms_key_name  = data.google_kms_crypto_key.default.id
  depends_on = [
    google_project_service.api,
    google_kms_crypto_key_iam_member.artifact_registry_crypto_key
  ]
}

resource "google_kms_crypto_key_iam_member" "artifact_registry_crypto_key" {
  crypto_key_id = data.google_kms_crypto_key.default.id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = google_project_service_identity.artifact_registry_agent.member
  depends_on = [
    google_project_service_identity.artifact_registry_agent
  ]
}

moved {
  from = google_artifact_registry_repository_iam_binding.writer-permissions
  to   = google_artifact_registry_repository_iam_binding.writer_permissions
}

# Grant all the writers access to the developer based registries
resource "google_artifact_registry_repository_iam_binding" "writer_permissions" {
  for_each   = var.developer_registries
  project    = google_artifact_registry_repository.docker_repos_developer[each.key].project
  location   = google_artifact_registry_repository.docker_repos_developer[each.key].location
  repository = google_artifact_registry_repository.docker_repos_developer[each.key].name
  role       = "roles/artifactregistry.writer"
  members    = coalesce(each.value.writers, [])
}

moved {
  from = google_artifact_registry_repository_iam_binding.reader-permissions
  to   = google_artifact_registry_repository_iam_binding.reader_permissions
}

# Grant all the readers access to the developer based registries
resource "google_artifact_registry_repository_iam_binding" "reader_permissions" {
  for_each   = var.developer_registries
  project    = google_artifact_registry_repository.docker_repos_developer[each.key].project
  location   = google_artifact_registry_repository.docker_repos_developer[each.key].location
  repository = google_artifact_registry_repository.docker_repos_developer[each.key].name
  role       = "roles/artifactregistry.reader"
  members    = coalesce(each.value.readers, [])
}

