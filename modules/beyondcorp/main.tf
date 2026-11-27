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
  # The name attribute already holds the full access level path, and IAM
  # exposes the access levels of a request as a list of those full paths.
  _access_level = (
    google_access_context_manager_access_level.endpoint_verified.name
  )
  iap_condition_expression = (
    "\"${local._access_level}\" in request.auth.access_levels"
  )
}

data "google_access_context_manager_access_policy" "existing_policy" {
  parent = "organizations/${var.organization_id}"
}

resource "google_project_service" "required_apis" {
  for_each = toset([
    "accesscontextmanager.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "compute.googleapis.com",
    "iap.googleapis.com",
  ])
  project = var.project_id
  service = each.key

  disable_on_destroy = false
}

# Access Level for Device Endpoint Verification
resource "google_access_context_manager_access_level" "endpoint_verified" {
  parent = "accessPolicies/${data.google_access_context_manager_access_policy.existing_policy.id}"
  title  = var.policy_title
  name   = var.endpoint_name
  basic {
    conditions {
      device_policy {
        allowed_encryption_statuses = ["ENCRYPTED"]
        require_screen_lock         = true
      }
    }
  }
}

# IAP Backend Service
resource "google_compute_backend_service" "iap_backend" {
  name        = "iap-backend-service"
  project     = var.project_id
  description = "Backend for IAP-secured resources"

  iap {
    enabled              = true
    oauth2_client_id     = var.oauth_client_id
    oauth2_client_secret = var.oauth_client_secret
  }

  depends_on = [google_project_service.required_apis]
}

# IAM Binding for IAP Secured Resources
resource "google_project_iam_member" "iap_user" {
  project = var.project_id
  role    = "roles/iap.httpsResourceAccessor"
  member  = var.iap_user_email

  condition {
    title       = "endpoint_verified"
    description = "Requires the endpoint verification access level."
    expression  = local.iap_condition_expression
  }
}