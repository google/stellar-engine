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
mock_provider "archive" {}
mock_provider "time" {}

override_data {
  target = data.google_project.current
  values = {
    number = "123456789012"
  }
}

override_data {
  target = data.google_storage_project_service_account.gcs_sa
  values = {
    email_address = "service-123456789012@gs-project-accounts.iam.gserviceaccount.com"
    member        = "serviceAccount:service-123456789012@gs-project-accounts.iam.gserviceaccount.com"
  }
}

override_resource {
  target = google_project_service_identity.artifactregistry
  values = {
    email  = "service-123456789012@gcp-sa-artifactregistry.iam.gserviceaccount.com"
    member = "serviceAccount:service-123456789012@gcp-sa-artifactregistry.iam.gserviceaccount.com"
  }
}

override_resource {
  target = google_project_service_identity.cloudfunctions
  values = {
    email  = "service-123456789012@gcf-admin-robot.iam.gserviceaccount.com"
    member = "serviceAccount:service-123456789012@gcf-admin-robot.iam.gserviceaccount.com"
  }
}

override_resource {
  target = google_project_service_identity.run
  values = {
    email  = "service-123456789012@serverless-robot-prod.iam.gserviceaccount.com"
    member = "serviceAccount:service-123456789012@serverless-robot-prod.iam.gserviceaccount.com"
  }
}

variables {
  main_project_id = "my-functions-project"
  function_name   = "my_function_00"
  bucket_name     = "my-functions-bucket-00"
  region          = "us-east4"
  kms_key_name    = "projects/my-kms-project/locations/us-east4/keyRings/my-kr/cryptoKeys/default"
}

run "plan_cloud_function_v2" {
  command = apply

  assert {
    condition     = google_project_service_identity.cloudfunctions.service == "cloudfunctions.googleapis.com"
    error_message = "Expected Cloud Functions service identity."
  }

  assert {
    condition     = google_project_service_identity.artifactregistry.service == "artifactregistry.googleapis.com"
    error_message = "Expected Artifact Registry service identity."
  }

  assert {
    condition     = google_project_service_identity.run.service == "run.googleapis.com"
    error_message = "Expected Cloud Run service identity."
  }

  assert {
    condition     = time_sleep.kms_iam_propagation.create_duration == "60s"
    error_message = "Expected 60s KMS IAM propagation delay."
  }

  assert {
    condition     = google_cloud_run_v2_service_iam_member.cloud_invoker.name == "my-function-00"
    error_message = "Expected invoker IAM binding name to normalize underscores to hyphens."
  }

  assert {
    condition     = length(google_kms_crypto_key_iam_member.cloud_storage) == 5
    error_message = "Expected five KMS service-agent grants."
  }

  assert {
    condition     = google_kms_crypto_key_iam_member.cloud_storage["compute"].member == "serviceAccount:service-123456789012@compute-system.iam.gserviceaccount.com"
    error_message = "Expected compute service agent KMS binding."
  }

  assert {
    condition     = google_kms_crypto_key_iam_member.cloud_storage["storage"].member == "serviceAccount:service-123456789012@gs-project-accounts.iam.gserviceaccount.com"
    error_message = "Expected Cloud Storage service agent KMS binding."
  }

  assert {
    condition     = module.cloud-function.function.kms_key_name == "projects/my-kms-project/locations/us-east4/keyRings/my-kr/cryptoKeys/default"
    error_message = "Expected CMEK key name on Cloud Function."
  }

  assert {
    condition     = module.cloud-function.function.build_config[0].service_account == "projects/my-functions-project/serviceAccounts/cf-runner-sa@my-functions-project.iam.gserviceaccount.com"
    error_message = "Expected dedicated cf-runner-sa build service account ID."
  }

  assert {
    condition     = module.cloud-function.function.build_config[0].source[0].storage_source[0].bucket == "my-functions-bucket-00"
    error_message = "Expected default function source bucket to use module.bucket.name."
  }

  assert {
    condition     = module.cloud-function.function.service_config[0].binary_authorization_policy == "default"
    error_message = "Expected default Binary Authorization policy on Cloud Function."
  }

  assert {
    condition     = module.cloud-function.function.service_config[0].ingress_settings == "ALLOW_INTERNAL_AND_GCLB"
    error_message = "Expected ALLOW_INTERNAL_AND_GCLB ingress settings on Cloud Function."
  }

  assert {
    condition     = module.cloud-function.function.service_config[0].available_cpu == "1"
    error_message = "Expected default available_cpu of 1."
  }

  assert {
    condition     = module.cloud-function.function.service_config[0].service_account_email == "cf-runner-sa@my-functions-project.iam.gserviceaccount.com"
    error_message = "Expected default runtime service account to use cf-runner-sa."
  }
}

run "plan_custom_bundle_and_options" {
  command = plan

  variables {
    bundle_config = {
      path = "gs://external-release-bucket/releases/fn-v1.zip"
    }
    description = "Custom compliance function"
    environment_variables = {
      APP_ENV = "production"
    }
    function_cpu = 2
    labels = {
      environment = "production"
      team        = "platform"
    }
    secrets = {
      API_TOKEN = {
        project_id = "my-secrets-project"
        secret     = "api-token"
        versions   = ["1"]
        is_volume  = false
      }
    }
    service_account = "custom-runner@my-functions-project.iam.gserviceaccount.com"
  }

  assert {
    condition     = module.cloud-function.function.build_config[0].source[0].storage_source[0].bucket == "external-release-bucket"
    error_message = "Expected gs:// bundle_config to set storage_source.bucket from the URI."
  }

  assert {
    condition     = module.cloud-function.function.build_config[0].source[0].storage_source[0].object == "releases/fn-v1.zip"
    error_message = "Expected gs:// bundle_config to strip bucket prefix from storage_source.object."
  }

  assert {
    condition     = module.cloud-function.function.description == "Custom compliance function"
    error_message = "Expected custom function description."
  }

  assert {
    condition     = module.cloud-function.function.service_config[0].environment_variables["APP_ENV"] == "production"
    error_message = "Expected custom environment_variables on Cloud Function."
  }

  assert {
    condition     = module.cloud-function.function.service_config[0].available_cpu == "2"
    error_message = "Expected custom function_cpu to map to available_cpu."
  }

  assert {
    condition     = module.cloud-function.function.labels["team"] == "platform"
    error_message = "Expected custom labels on Cloud Function."
  }

  assert {
    condition     = one([for s in module.cloud-function.function.service_config[0].secret_environment_variables : s.secret if s.key == "API_TOKEN"]) == "api-token"
    error_message = "Expected secrets input to wire secret_environment_variables."
  }

  assert {
    condition     = module.cloud-function.function.service_config[0].service_account_email == "custom-runner@my-functions-project.iam.gserviceaccount.com"
    error_message = "Expected custom service_account override on Cloud Function."
  }
}
