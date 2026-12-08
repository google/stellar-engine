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
  project_id = "my-project"
  keyring = {
    location = "us-east4"
    name     = "test-keyring"
  }
}

run "plan_key_encapsulation_keys" {
  command = plan

  variables {
    keys = {
      key-ml-kem = {
        purpose = "KEY_ENCAPSULATION"
        version_template = {
          algorithm        = "ML_KEM_768"
          protection_level = "SOFTWARE"
        }
      }
      key-x-wing = {
        purpose = "KEY_ENCAPSULATION"
        version_template = {
          algorithm        = "KEM_XWING"
          protection_level = "SOFTWARE"
        }
      }
    }
  }

  assert {
    condition     = google_kms_crypto_key.default["key-ml-kem"].purpose == "KEY_ENCAPSULATION"
    error_message = "Expected the ML-KEM key to use the KEY_ENCAPSULATION purpose."
  }

  assert {
    condition     = google_kms_crypto_key.default["key-ml-kem"].version_template[0].algorithm == "ML_KEM_768"
    error_message = "Expected the ML-KEM key to use the ML_KEM_768 algorithm."
  }

  assert {
    condition     = google_kms_crypto_key.default["key-x-wing"].purpose == "KEY_ENCAPSULATION"
    error_message = "Expected the X-Wing key to use the KEY_ENCAPSULATION purpose."
  }

  assert {
    condition     = google_kms_crypto_key.default["key-x-wing"].version_template[0].algorithm == "KEM_XWING"
    error_message = "Expected the X-Wing key to use the KEM_XWING algorithm."
  }

  assert {
    condition = alltrue([
      for k in ["key-ml-kem", "key-x-wing"] :
      google_kms_crypto_key.default[k].version_template[0].protection_level == "SOFTWARE"
    ])
    error_message = "Expected key encapsulation keys to use the SOFTWARE protection level."
  }
}

run "plan_post_quantum_signing_key" {
  command = plan

  variables {
    keys = {
      key-ml-dsa = {
        purpose = "ASYMMETRIC_SIGN"
        version_template = {
          algorithm        = "PQ_SIGN_ML_DSA_65"
          protection_level = "SOFTWARE"
        }
      }
    }
  }

  assert {
    condition     = google_kms_crypto_key.default["key-ml-dsa"].purpose == "ASYMMETRIC_SIGN"
    error_message = "Expected the ML-DSA key to use the ASYMMETRIC_SIGN purpose."
  }

  assert {
    condition     = google_kms_crypto_key.default["key-ml-dsa"].version_template[0].algorithm == "PQ_SIGN_ML_DSA_65"
    error_message = "Expected the ML-DSA key to use the PQ_SIGN_ML_DSA_65 algorithm."
  }

  assert {
    condition     = google_kms_crypto_key.default["key-ml-dsa"].version_template[0].protection_level == "SOFTWARE"
    error_message = "Expected the ML-DSA key to use the SOFTWARE protection level."
  }
}

run "reject_invalid_purpose" {
  command = plan

  variables {
    keys = {
      key-invalid = {
        purpose = "KEY_AGREEMENT"
      }
    }
  }

  expect_failures = [
    var.keys,
  ]
}
