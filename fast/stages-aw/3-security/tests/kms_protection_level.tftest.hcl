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

mock_provider "local" {}

mock_provider "time" {}

variables {
  alert_email = "admin@example.com"
  automation = {
    outputs_bucket = "test-bucket"
  }
  billing_account = {
    id = "000000-AAAAAA-000000"
  }
  envs_folders = {
    Prod = { admin = "group:prod-admins@example.com" }
  }
  folder_ids = {
    security = "folders/123456789012"
  }
  organization = {
    domain      = "example.com"
    id          = 123456789012
    customer_id = "C00000000"
  }
  prefix = "test"
  regions = {
    primary = "us-east4"
  }
  service_accounts = {
    data-platform-dev    = "dp-dev@example.iam.gserviceaccount.com"
    data-platform-prod   = "dp-prod@example.iam.gserviceaccount.com"
    project-factory-dev  = "pf-dev@example.iam.gserviceaccount.com"
    project-factory-prod = "pf-prod@example.iam.gserviceaccount.com"
  }
  tenant_accounts = {}
}

run "unset_version_template_inherits_software_protection_level" {
  command   = plan
  state_key = "unset_version_template_inherits_software_protection_level"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  variables {
    kms_protection_level = "SOFTWARE"
    kms_keys = {
      default = {
        rotation_period = "7776000s"
        locations       = ["us", "us-east4"]
      }
    }
  }

  assert {
    condition     = local.kms_locations_keys["us-east4"]["default"].version_template.protection_level == "SOFTWARE"
    error_message = "Expected default key with unset version_template to inherit SOFTWARE protection level."
  }

  assert {
    condition     = module.dev-sec-kms["us-east4"].keys["default"].version_template[0].protection_level == "SOFTWARE"
    error_message = "Expected dev KMS key to plan with SOFTWARE protection level."
  }

  assert {
    condition     = module.prod-sec-kms["us-east4"].keys["default"].version_template[0].protection_level == "SOFTWARE"
    error_message = "Expected prod KMS key to plan with SOFTWARE protection level."
  }
}

run "unset_version_template_inherits_hsm_and_explicit_overrides" {
  command   = plan
  state_key = "unset_version_template_inherits_hsm_and_explicit_overrides"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  variables {
    kms_protection_level = "HSM"
    kms_keys = {
      default = {
        rotation_period = "7776000s"
        locations       = ["us-east4"]
      }
      override = {
        rotation_period = "7776000s"
        locations       = ["us-east4"]
        version_template = {
          algorithm        = "GOOGLE_SYMMETRIC_ENCRYPTION"
          protection_level = "SOFTWARE"
        }
      }
    }
  }

  assert {
    condition     = module.prod-sec-kms["us-east4"].keys["default"].version_template[0].protection_level == "HSM"
    error_message = "Expected default key to inherit HSM protection level."
  }

  assert {
    condition     = module.prod-sec-kms["us-east4"].keys["override"].version_template[0].protection_level == "SOFTWARE"
    error_message = "Expected explicit version_template to override stage kms_protection_level."
  }
}

run "omitted_locations_defaults_to_primary_region" {
  command   = plan
  state_key = "omitted_locations_defaults_to_primary_region"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  variables {
    regions = {
      primary = "us-west1"
    }
    kms_keys = {
      default = {
        rotation_period = "7776000s"
      }
    }
  }

  assert {
    condition     = toset(local.kms_locations) == toset(["us-west1"])
    error_message = "Expected omitted locations to default to [var.regions.primary]."
  }

  assert {
    condition     = toset(keys(module.dev-sec-kms)) == toset(["us-west1"])
    error_message = "Expected dev KMS keyrings only in var.regions.primary."
  }

  assert {
    condition     = toset(keys(module.prod-sec-kms)) == toset(["us-west1"])
    error_message = "Expected prod KMS keyrings only in var.regions.primary."
  }

  assert {
    condition     = contains(keys(local.kms_locations_keys["us-west1"]), "default")
    error_message = "Expected default key under us-west1 in kms_locations_keys."
  }
}

run "explicit_locations_and_empty_list_override_primary_region" {
  command   = plan
  state_key = "explicit_locations_and_empty_list_override_primary_region"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  variables {
    regions = {
      primary = "us-west1"
    }
    kms_keys = {
      primary_default = {
        rotation_period = "7776000s"
      }
      explicit_multi = {
        rotation_period = "7776000s"
        locations       = ["us", "us-central1"]
      }
      disabled = {
        rotation_period = "7776000s"
        locations       = []
      }
    }
  }

  assert {
    condition     = toset(local.kms_locations) == toset(["us", "us-central1", "us-west1"])
    error_message = "Expected omitted locations to use primary region and explicit locations to override."
  }

  assert {
    condition     = toset(keys(local.kms_locations_keys["us-west1"])) == toset(["primary_default"])
    error_message = "Expected only primary_default in us-west1."
  }

  assert {
    condition     = toset(keys(local.kms_locations_keys["us"])) == toset(["explicit_multi"])
    error_message = "Expected only explicit_multi in us."
  }

  assert {
    condition     = toset(keys(local.kms_locations_keys["us-central1"])) == toset(["explicit_multi"])
    error_message = "Expected only explicit_multi in us-central1."
  }
}

run "post_quantum_software_keys_beside_hsm_default" {
  command   = plan
  state_key = "post_quantum_software_keys_beside_hsm_default"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  variables {
    kms_protection_level = "HSM"
    kms_keys = {
      default = {
        locations = ["us-east4"]
      }
      symmetric_algorithm_only = {
        locations = ["us-east4"]
        version_template = {
          algorithm = "GOOGLE_SYMMETRIC_ENCRYPTION"
        }
      }
      pq_sign_87 = {
        locations = ["us-east4"]
        purpose   = "ASYMMETRIC_SIGN"
        version_template = {
          algorithm        = "PQ_SIGN_ML_DSA_87"
          protection_level = "SOFTWARE"
        }
      }
      pq_sign = {
        locations = ["us-east4"]
        purpose   = "ASYMMETRIC_SIGN"
        version_template = {
          algorithm        = "PQ_SIGN_ML_DSA_65"
          protection_level = "SOFTWARE"
        }
      }
      mac = {
        locations = ["us-east4"]
        purpose   = "MAC"
        version_template = {
          algorithm = "HMAC_SHA256"
        }
      }
      raw = {
        locations = ["us-east4"]
        purpose   = "RAW_ENCRYPT_DECRYPT"
        version_template = {
          algorithm = "AES_256_GCM"
        }
      }
    }
  }

  assert {
    condition = (
      module.prod-sec-kms["us-east4"].keys["default"].version_template[0].protection_level == "HSM" &&
      module.prod-sec-kms["us-east4"].keys["default"].version_template[0].algorithm == "GOOGLE_SYMMETRIC_ENCRYPTION" &&
      module.prod-sec-kms["us-east4"].keys["default"].purpose == "ENCRYPT_DECRYPT" &&
      module.prod-sec-kms["us-east4"].keys["default"].rotation_period == "7776000s"
    )
    error_message = "Expected a key without version_template to keep the HSM symmetric default and the 90-day rotation period."
  }

  assert {
    condition = (
      module.prod-sec-kms["us-east4"].keys["symmetric_algorithm_only"].version_template[0].protection_level == "HSM" &&
      module.prod-sec-kms["us-east4"].keys["symmetric_algorithm_only"].rotation_period == "7776000s"
    )
    error_message = "Expected a version_template without protection_level to default to HSM."
  }

  assert {
    condition = (
      module.prod-sec-kms["us-east4"].keys["pq_sign_87"].purpose == "ASYMMETRIC_SIGN" &&
      module.prod-sec-kms["us-east4"].keys["pq_sign_87"].version_template[0].algorithm == "PQ_SIGN_ML_DSA_87" &&
      module.prod-sec-kms["us-east4"].keys["pq_sign_87"].version_template[0].protection_level == "SOFTWARE" &&
      module.prod-sec-kms["us-east4"].keys["pq_sign_87"].rotation_period == null
    )
    error_message = "Expected the ML-DSA-87 key to plan at SOFTWARE with no rotation period."
  }

  assert {
    condition = (
      module.dev-sec-kms["us-east4"].keys["pq_sign_87"].version_template[0].protection_level == "SOFTWARE" &&
      module.dev-sec-kms["us-east4"].keys["default"].version_template[0].protection_level == "HSM"
    )
    error_message = "Expected dev keys to match prod protection levels."
  }

  assert {
    condition = (
      module.prod-sec-kms["us-east4"].keys["pq_sign"].purpose == "ASYMMETRIC_SIGN" &&
      module.prod-sec-kms["us-east4"].keys["pq_sign"].version_template[0].algorithm == "PQ_SIGN_ML_DSA_65" &&
      module.prod-sec-kms["us-east4"].keys["pq_sign"].version_template[0].protection_level == "SOFTWARE" &&
      module.prod-sec-kms["us-east4"].keys["pq_sign"].rotation_period == null
    )
    error_message = "Expected the ML-DSA-65 key to plan at SOFTWARE with no rotation period."
  }

  assert {
    condition = (
      module.prod-sec-kms["us-east4"].keys["mac"].purpose == "MAC" &&
      module.prod-sec-kms["us-east4"].keys["mac"].version_template[0].algorithm == "HMAC_SHA256" &&
      module.prod-sec-kms["us-east4"].keys["mac"].rotation_period == null
    )
    error_message = "Expected the HMAC_SHA256 MAC key to plan with no rotation period."
  }

  assert {
    condition = (
      module.prod-sec-kms["us-east4"].keys["raw"].purpose == "RAW_ENCRYPT_DECRYPT" &&
      module.prod-sec-kms["us-east4"].keys["raw"].version_template[0].algorithm == "AES_256_GCM" &&
      module.prod-sec-kms["us-east4"].keys["raw"].rotation_period == null
    )
    error_message = "Expected the AES_256_GCM RAW_ENCRYPT_DECRYPT key to plan with no rotation period."
  }
}

run "non_symmetric_purpose_requires_version_template" {
  command   = plan
  state_key = "non_symmetric_purpose_requires_version_template"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  variables {
    kms_protection_level = "HSM"
    kms_keys = {
      pq_sign = {
        locations = ["us-east4"]
        purpose   = "ASYMMETRIC_SIGN"
      }
    }
  }

  expect_failures = [
    var.kms_keys,
  ]
}

run "non_symmetric_purpose_rejects_rotation_period" {
  command   = plan
  state_key = "non_symmetric_purpose_rejects_rotation_period"

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    local               = local
    time                = time
  }

  variables {
    kms_protection_level = "HSM"
    kms_keys = {
      pq_sign = {
        locations       = ["us-east4"]
        purpose         = "ASYMMETRIC_SIGN"
        rotation_period = "7776000s"
        version_template = {
          algorithm        = "PQ_SIGN_ML_DSA_65"
          protection_level = "SOFTWARE"
        }
      }
    }
  }

  expect_failures = [
    var.kms_keys,
  ]
}
