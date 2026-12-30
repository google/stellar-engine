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

test {
  parallel = true
}

mock_provider "google" {}

mock_provider "google" {
  alias = "billing"
}

mock_provider "google-beta" {}

mock_provider "google-beta" {
  alias = "billing"
}

mock_provider "external" {}

mock_provider "tls" {}

mock_provider "random" {}

mock_provider "time" {}

mock_provider "local" {}

mock_provider "null" {}

variables {
  alert_email = "admin@example.com"
  automation = {
    outputs_bucket = "test-outputs-bucket"
  }
  billing_account = {
    id = "000000-AAAAAA-000000"
  }
  cidrs = {
    healthchecks = ["35.191.0.0/16"]
    iap          = ["35.235.240.0/20"]
  }
  envs_folders = {
    Prod = { admin = "group:prod-admins@example.com" }
  }
  folder_ids = {
    networking = "folders/123456789012"
  }
  organization = {
    domain      = "example.com"
    id          = 123456789012
    customer_id = "C00000000"
  }
  prefix = "test"
  proxy_subnets = {
    Prod = "10.1.1.0/24"
  }
  regions = {
    primary = "us-east4"
  }
  subnets = {
    landing = [
      {
        name          = "landing-default"
        ip_cidr_range = "10.64.0.0/24"
        region        = "us-east4"
      },
    ]
    dmz = [
      {
        name          = "dmz-default"
        ip_cidr_range = "10.64.128.0/24"
        region        = "us-east4"
      },
    ]
    mgmt = [
      {
        name          = "mgmt-default"
        ip_cidr_range = "10.64.129.0/24"
        region        = "us-east4"
      },
    ]
    prod = [
      {
        name          = "prod-tenant-1-subnet"
        ip_cidr_range = "10.201.0.0/16"
        region        = "us-east4"
        tenant        = "ten-1"
      },
    ]
  }
  tenant_accounts = {
    prod-ten-1 = {
      tenant          = "ten-1"
      env             = "Prod"
      main_project    = "test-prod-ten-1"
      admin_principal = "group:ten-1-admins@example.com"
    }
  }
}

run "ngfw_bootstrap_bucket_clears_legacy_convenience_roles" {
  command   = plan
  state_key = "ngfw_bootstrap_bucket_clears_legacy_convenience_roles"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    tls                 = tls
    random              = random
    time                = time
    local               = local
    null                = null
  }

  assert {
    condition = (
      length(local._ngfw_bootstrap_bucket_iam["roles/storage.legacyObjectOwner"]) == 0 &&
      length(local._ngfw_bootstrap_bucket_iam["roles/storage.legacyObjectReader"]) == 0 &&
      length(local._ngfw_bootstrap_bucket_iam["roles/storage.legacyBucketOwner"]) == 0 &&
      length(local._ngfw_bootstrap_bucket_iam["roles/storage.legacyBucketReader"]) == 0 &&
      !contains(keys(local._ngfw_bootstrap_bucket_iam), "roles/storage.objectAdmin")
    )
    error_message = "Expected ngfw-bootstrap-bucket to evict all legacy GCS convenience roles and omit roles/storage.objectAdmin when service_accounts is unset."
  }

  assert {
    condition     = !contains(keys(local._ngfw_bootstrap_bucket_iam), "roles/storage.objectViewer")
    error_message = "Expected ngfw-bootstrap-bucket module IAM not to collide with google_storage_bucket_iam_binding.binding on roles/storage.objectViewer."
  }

  assert {
    condition     = google_storage_bucket_iam_binding.binding["primary"].role == "roles/storage.objectViewer"
    error_message = "Expected google_storage_bucket_iam_binding.binding to keep least-privilege roles/storage.objectViewer."
  }
}

run "ngfw_bootstrap_bucket_binds_networking_service_accounts" {
  command   = plan
  state_key = "ngfw_bootstrap_bucket_binds_networking_service_accounts"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    tls                 = tls
    random              = random
    time                = time
    local               = local
    null                = null
  }

  variables {
    service_accounts = {
      data-platform-dev    = null
      data-platform-prod   = null
      gke-dev              = null
      gke-prod             = null
      networking           = "networking-rw@test-iac-0.iam.gserviceaccount.com"
      networking-r         = "networking-ro@test-iac-0.iam.gserviceaccount.com"
      project-factory-dev  = null
      project-factory-prod = null
    }
  }

  assert {
    condition = (
      length(local._ngfw_bootstrap_bucket_iam["roles/storage.legacyObjectOwner"]) == 0 &&
      length(local._ngfw_bootstrap_bucket_iam["roles/storage.legacyObjectReader"]) == 0 &&
      local._ngfw_bootstrap_bucket_iam["roles/storage.legacyBucketOwner"] == tolist(["serviceAccount:networking-rw@test-iac-0.iam.gserviceaccount.com"]) &&
      local._ngfw_bootstrap_bucket_iam["roles/storage.objectAdmin"] == ["serviceAccount:networking-rw@test-iac-0.iam.gserviceaccount.com"] &&
      local._ngfw_bootstrap_bucket_iam["roles/storage.legacyBucketReader"] == tolist(["serviceAccount:networking-ro@test-iac-0.iam.gserviceaccount.com"]) &&
      !contains(keys(local._ngfw_bootstrap_bucket_iam), "roles/storage.objectViewer")
    )
    error_message = "Expected ngfw-bootstrap-bucket to bind exact networking and networking-r SA members when provided."
  }
}
