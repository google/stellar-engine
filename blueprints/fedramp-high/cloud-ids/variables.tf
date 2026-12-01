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

variable "create_service_networking_connection" {
  description = "Whether to create a new Service Networking private IP allocation and VPC peering connection for Cloud IDS. Leave false when Stage 2 already configures Private Services Access on the target VPC, such as 2-networking-a-fedramp with psa_ranges configured or 2-networking-b-il5-ngfw, or set true when deploying onto a VPC without an existing servicenetworking.googleapis.com peering connection."
  type        = bool
  default     = false
}

variable "ids_name" {
  description = "Name for IDS."
  type        = string
}

variable "ids_private_ip_prefix_length" {
  description = "The length of the IDS Private IP Prefix."
  type        = number
  default     = 24
}

variable "main_project_id" {
  description = "Main project ID."
  type        = string
}

variable "network_name" {
  description = "The name of the existing VPC network to use."
  type        = string
}

variable "network_project_id" {
  description = "The Landing Project ID."
  type        = string
}

variable "packet_mirroring_policy_name" {
  description = "Name of packet mirror policy."
  type        = string
  default     = "cnap-packet-mirror"
}

variable "prefix" {
  description = "Prefix for naming resources in this blueprint."
  type        = string
  default     = "cnap"
}

variable "region" {
  description = "Google Cloud Region."
  type        = string
  default     = "us-east4"
}

variable "severity" {
  description = "Impact of an incident on a system."
  type        = string
  default     = "INFORMATIONAL"
}

variable "subnetwork_list" {
  description = "Additional subnetworks to monitor with Cloud IDS, merged additively with subnetwork_name. Set subnetwork_name to null when mirroring only subnetwork_list."
  type        = list(any)
  default     = null
}

variable "subnetwork_name" {
  description = "Primary subnetwork to mirror within the specified VPC network and region, merged additively with subnetwork_list. Set to null when mirroring only subnetwork_list."
  type        = string
  nullable    = true
  default     = "prod-tenant-1-subnet"
}
