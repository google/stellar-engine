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

output "bucket_name" {
  description = "Name of the data bucket that stores the sealed objects."
  value       = module.gcs.name
}

output "key_id" {
  description = "Fully qualified ID of the key encapsulation key."
  value       = google_kms_crypto_key.kem.id
  depends_on  = [google_kms_crypto_key_iam_binding.kem]
}

output "key_version_name_pattern" {
  description = "Key version resource name with a `{version}` placeholder. Replace it with the version number, which is 1 for the version created at deploy."
  value       = "${google_kms_crypto_key.kem.id}/cryptoKeyVersions/{version}"
  depends_on  = [google_kms_crypto_key_iam_binding.kem]
}

output "vault_bucket_name" {
  description = "Name of the vault bucket that stores one vault per epoch."
  value       = module.gcs-vault.name
}
