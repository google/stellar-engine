/**
 * Copyright 2023 Google LLC
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

variable "access_expiry_timestamp" {
  description = "Optional RFC3339 timestamp to create an expiring access level. Omitted when null."
  type        = string
  default     = null
}

variable "access_policy_number" {
  description = "There can only be one Access Policy per GCP Org. Use gcloud access-context-manager policies list --organization <org-number> to list it."
  type        = number
}

variable "cloud_armor_request_body_limit" {
  description = "Maximum request body size, based on the Content-Length header, allowed through the Cloud Armor policy. Regional policies only inspect the first 8KB of the body with preconfigured WAF rules, so larger requests are denied to prevent WAF bypass via oversized payloads. Set to null to disable."
  type        = string
  default     = "8KB"
  validation {
    condition     = var.cloud_armor_request_body_limit == null || var.cloud_armor_request_body_limit == "8KB"
    error_message = "Request body limit must be null or 8KB, regional policies do not support larger request body inspection sizes."
  }
}

variable "create_service_networking_connection" {
  description = "Whether to create a new Service Networking private IP allocation and VPC peering connection for Cloud IDS. Leave false when Stage 2 already configures Private Services Access on the target VPC, such as 2-networking-b-il5-ngfw or 2-networking-a-fedramp with psa_ranges configured, or set true when deploying onto a VPC without an existing servicenetworking.googleapis.com peering connection."
  type        = bool
  default     = false
}

variable "default_backend" {
  description = "The default backend for traffic at the load-balancer. Must match the key of one of the backends in the data/apps.yaml file."
  type        = string
}

variable "domain" {
  description = "FQDN for the load-balancer hosted apps, where the subdomain will be prepended to."
  type        = string
}

variable "enable_shared_vpc_host" {
  description = "Whether to register the VPC host project as a Shared VPC host project. Leave false when Stage 2 already configures the Shared VPC host project."
  type        = bool
  default     = false
}

variable "iap_oauth2_client" {
  description = "Optional custom OAuth client for IAP, created in the console. IAP uses a Google-managed OAuth client when this is null, which only admits users of the same organization."
  type = object({
    id     = string
    secret = string
  })
  default   = null
  sensitive = true
}

variable "ids_name" {
  description = "Name of IDS."
  type        = string
  default     = "cnap-ids"
}

variable "ids_private_ip_prefix_length" {
  description = "The length of the IDS Private IP Prefix."
  type        = number
  default     = 24
}

variable "machine_type" {
  description = "The type of machine to use."
  type        = string
  default     = "n2d-highcpu-2"
}

variable "main_project_id" {
  description = "The GCP Project name."
  type        = string
}

variable "net_project" {
  description = "Optional host project ID owning the VPC network and subnets. Defaults to network_project_id when null."
  type        = string
  nullable    = true
  default     = null
}

variable "network_name" {
  description = "Host network for IDS and GCE instance deployment."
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

variable "proxy_subnetwork_name" {
  description = "Optional name of the regional managed proxy subnetwork in the VPC host project. Defaults to proxy-<region> when null."
  type        = string
  default     = null
}

variable "region" {
  description = "GCP Region to deploy into."
  type        = string
}

variable "severity" {
  description = "Minimum threat severity to report in Cloud IDS (INFORMATIONAL, LOW, MEDIUM, HIGH, or CRITICAL)."
  type        = string
  default     = "MEDIUM"
}

variable "subnetwork_list" {
  description = "Subnet list to monitor with Cloud IDS."
  type        = list(any)
  default     = null
}

variable "subnetwork_name" {
  description = "Subnet for deploying the instances."
  type        = string
  default     = "prod-tenant-1-subnet"
}
