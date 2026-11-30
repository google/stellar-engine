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

##  Copyright 2023 Google LLC
##
##  Licensed under the Apache License, Version 2.0 (the "License");
##  you may not use this file except in compliance with the License.
##  You may obtain a copy of the License at
##
##      https://www.apache.org/licenses/LICENSE-2.0
##
##  Unless required by applicable law or agreed to in writing, software
##  distributed under the License is distributed on an "AS IS" BASIS,
##  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
##  See the License for the specific language governing permissions and
##  limitations under the License.



output "ids_endpoint_severity" {
  description = "IDS endpoint severity."
  value       = google_cloud_ids_endpoint.ids_endpoint.severity
}

output "ids_name" {
  description = "Name of the Cloud IDS endpoint."
  value       = var.ids_name
}

output "ids_private_ip_range_name" {
  description = "Private IP range name created for Cloud IDS, or null when create_service_networking_connection is false."
  value       = try(google_compute_global_address.ids_private_ip[0].name, null)
}

output "mirrored_subnetworks" {
  description = "Normalized self-links of subnetworks mirrored to the Cloud IDS endpoint."
  value       = [for s in google_compute_packet_mirroring.cloud_ids_packet_mirroring.mirrored_resources[0].subnetworks : s.url]
}

output "packet_mirroring_policy_name" {
  description = "Name of the packet mirroring policy."
  value       = var.packet_mirroring_policy_name
}