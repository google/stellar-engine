/**
 * Copyright 2025 Google LLC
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

variable "access_end_day" {
  description = "The day of the week when access ends, evaluated using CEL getDayOfWeek() where 0 is Sunday, 1 is Monday, ..., 6 is Saturday (0-6)."
  type        = number
  default     = 5
  validation {
    condition     = var.access_end_day >= 0 && var.access_end_day <= 6
    error_message = "access_end_day must be an integer between 0 (Sunday) and 6 (Saturday)."
  }
}

variable "access_end_hour" {
  description = "The last hour (0-23) in the configured access_time_zone (default America/New_York) during which access is allowed. Inclusive: minutes are ignored, so 17 allows access through 17:59 and closes it at 18:00."
  type        = number
  default     = 21
}

variable "access_expiration_timestamp" {
  description = "The timestamp when access expires (RFC 3339 format, e.g. 2028-01-01T00:00:00Z)."
  type        = string
  default     = "2028-01-01T00:00:00Z"
  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]+)?Z$", var.access_expiration_timestamp))
    error_message = "access_expiration_timestamp must be a valid RFC 3339 UTC timestamp (YYYY-MM-DDTHH:MM:SSZ)."
  }
}

variable "access_policy_number" {
  description = "There can only be one Access Policy per GCP Org. Use gcloud access-context-manager policies list --organization <org-number> to list it."
  type        = number
}

variable "access_start_day" {
  description = "The day of the week when access starts, evaluated using CEL getDayOfWeek() where 0 is Sunday, 1 is Monday, ..., 6 is Saturday (0-6)."
  type        = number
  default     = 1
  validation {
    condition     = var.access_start_day >= 0 && var.access_start_day <= 6
    error_message = "access_start_day must be an integer between 0 (Sunday) and 6 (Saturday)."
  }
}

variable "access_start_hour" {
  description = "The hour (0-23) in the configured access_time_zone (default America/New_York) when access starts."
  type        = number
  default     = 7
}

variable "access_time_zone" {
  description = "The timezone for time-based access controls (e.g. America/New_York)."
  type        = string
  default     = "America/New_York"
  validation {
    condition     = can(regex("^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)*$", var.access_time_zone))
    error_message = "access_time_zone must be a valid IANA timezone identifier without quotes or special characters."
  }
}

variable "acl_idp_type" {
  description = "The Identity Provider type for Discovery Engine ACLs. Options: 'GSUITE', 'THIRD_PARTY', 'GOOGLE_CLOUD_IDENTITY'."
  type        = string
  default     = "GOOGLE_CLOUD_IDENTITY"
  validation {
    condition     = contains(["GSUITE", "THIRD_PARTY", "GOOGLE_CLOUD_IDENTITY"], var.acl_idp_type)
    error_message = "The acl_idp_type value must be either 'GSUITE', 'THIRD_PARTY', or 'GOOGLE_CLOUD_IDENTITY'."
  }
}

variable "acl_workforce_pool_name" {
  description = "The resource name of the Workforce Identity Pool (required if acl_idp_type is 'THIRD_PARTY'). Format: locations/global/workforcePools/<pool_id>."
  type        = string
  default     = ""
}

variable "acl_workforce_provider_id" {
  description = "The ID of the Workforce Identity Pool Provider (required if acl_idp_type is 'THIRD_PARTY'). Format: <provider_id> (without acl_workforce_pool_name prefix)."
  type        = string
  default     = ""
}

variable "admin_group" {
  description = "The email address of the admin user group for Gemini Enterprise."
  type        = string
}

variable "allowed_ip_ranges" {
  description = "The IP range to allow traffic from."
  type        = list(string)
  default     = []
}

variable "analytics_kms_key_id" {
  description = "Optional regional Cloud KMS key resource ID in var.region for encrypting the Analytics Artifact Registry repository and Cloud Build staging and logs bucket when enable_analytics is true."
  type        = string
  default     = null
}

variable "bq_data_store_configs" {
  description = "A map of configurations for BigQuery Data Stores. If create_dataset is true, it creates the dataset. Schema provides the structure for the data."
  type = map(object({
    dataset_id     = string
    table_id       = string
    create_dataset = bool
    schema         = optional(string)
    display_name   = optional(string)
  }))
  default = {}
}

variable "cert_management_choice" {
  description = "Certificate management choice for external deployments: 'google_managed' or 'self_managed'."
  type        = string
  default     = "self_managed"
  validation {
    condition     = contains(["google_managed", "self_managed"], var.cert_management_choice)
    error_message = "Allowed values for cert_management_choice are 'google_managed' or 'self_managed'."
  }
}

variable "cloud_armor_request_body_limit" {
  description = "Maximum request body size, based on the Content-Length header, allowed through the Cloud Armor policy. Regional policies only inspect the first 8KB of the body with preconfigured WAF rules, so larger requests are denied to prevent WAF bypass via oversized payloads. Uses cloud_armor_waf_preview when set; when cloud_armor_waf_preview is null, runs in preview only if every WAF rule in data/cloudarmor.yaml is in preview. Set to null to disable."
  type        = string
  default     = "8KB"
  validation {
    condition     = var.cloud_armor_request_body_limit == null || var.cloud_armor_request_body_limit == "8KB"
    error_message = "Request body limit must be null or 8KB, regional policies do not support larger request body inspection sizes."
  }
}

variable "cloud_armor_waf_preview" {
  description = "Optional override for Cloud Armor WAF preview mode across OWASP rules and the request body size limit rule. When null, uses per-rule preview values from data/cloudarmor.yaml (false by default)."
  type        = bool
  default     = null
}

variable "compliance_regime" {
  description = "Compliance regime this environment is deployed in (e.g. FEDRAMP_MODERATE, FEDRAMP_HIGH, IL4, IL5, NONE)."
  type        = string
  default     = "NONE"
  validation {
    condition = contains([
      "FEDRAMP_MODERATE",
      "FEDRAMP_HIGH",
      "IL4",
      "IL5",
      "NONE"
    ], var.compliance_regime)
    error_message = "Allowed values for compliance_regime are FEDRAMP_MODERATE, FEDRAMP_HIGH, IL4, IL5, and NONE."
  }
}

variable "create_data_stores" {
  description = "Whether to create example Data Stores (BigQuery, GCS) and associated CMEK config."
  type        = bool
  default     = true
}

variable "create_expire_access" {
  description = "Whether to create the Expiration access level."
  type        = bool
  default     = true
}

variable "create_ip_based_access" {
  description = "Whether to create the IP-based access level."
  type        = bool
  default     = true
}

variable "create_lenient_device_access" {
  description = "Whether to create the Lenient device access level."
  type        = bool
  default     = true
}

variable "create_moderate_device_access" {
  description = "Whether to create the Moderate device access level."
  type        = bool
  default     = true
}

variable "create_strict_device_access" {
  description = "Whether to create the Strict device access level."
  type        = bool
  default     = true
}

variable "create_time_access" {
  description = "Whether to create the Time-based access level."
  type        = bool
  default     = true
}

variable "create_us_access" {
  description = "Whether to create the US-only access level."
  type        = bool
  default     = true
}

variable "custom_domain" {
  description = "The fully qualified domain name (FQDN) to use for the Google-managed certificate."
  type        = string
  default     = ""
}

variable "deployment_type" {
  description = "Type of deployment: 'internal', 'external', or 'none'."
  type        = string
  # Default to external as per original design.
  default = "external"
  validation {
    condition     = contains(["internal", "external", "none"], var.deployment_type)
    error_message = "Allowed values for deployment_type are 'internal', 'external', or 'none'."
  }
}

variable "domain" {
  description = "FQDN for the load-balancer hosted apps, where the subdomain will be prepended to."
  type        = string
}

variable "enable_analytics" {
  description = "Enable analytics for Gemini Enterprise via Discovery Engine Audit Logs."
  type        = bool
  default     = false
}

variable "enable_chrome_enterprise_premium" {
  description = "Enable Chrome Enterprise Premium features (e.g., Zero Trust)."
  type        = bool
  default     = false
}

variable "enable_data_store_cmek" {
  description = "Whether to encrypt Data Stores with CMEK. If false, Google-managed keys will be used."
  type        = bool
  default     = true
}

variable "environment" {
  description = "The environment identifier (e.g. prod, dev, staging)."
  type        = string
}

variable "gcs_data_store_configs" {
  description = "A map of configurations for Google Cloud Storage (GCS) Data Stores. If create_bucket is true, the script will create the bucket."
  type = map(object({
    name          = string
    create_bucket = bool
    display_name  = optional(string)
  }))
  default = {}
}

variable "gcs_lifecycle_delete_age_days" {
  description = "Optional age in days after which objects in Terraform-managed GCS data store buckets are deleted. Null disables object expiration lifecycle rules."
  type        = number
  default     = null
  validation {
    condition     = var.gcs_lifecycle_delete_age_days == null || var.gcs_lifecycle_delete_age_days > 0
    error_message = "gcs_lifecycle_delete_age_days must be null or a positive number of days."
  }
}

variable "gemini_apps" {
  description = "A map of Gemini Enterprise Search Application configurations."
  type = map(object({
    display_name                          = string
    company_name                          = string
    gcs_data_store_keys                   = optional(list(string), [])
    bq_data_store_keys                    = optional(list(string), [])
    external_data_store_ids               = optional(list(string), [])
    enable_agent_sharing                  = optional(bool, false)
    enable_agent_sharing_without_approval = optional(bool, false)
    enable_audit_logs                     = optional(bool, false)
    enable_model_armor                    = optional(bool, false)
  }))
  default = {}
}

variable "gemini_enterprise_gcs_bucket_name" {
  description = "The name of the GCS bucket to be used as the data source for the Discovery Engine Data Connector."
  type        = string
  default     = "your-bucket-name-placeholder"
}

variable "geolocation" {
  description = "Location for Discovery Engine resources (us, eu, or global)."
  type        = string
  default     = "us"
}

variable "internal_lb_subnet_range" {
  description = "The IP CIDR range for the internal load balancer subnet."
  type        = string
  default     = "10.10.10.0/24"
}

variable "kms_key_id" {
  description = "The full resource name of an existing Cloud KMS key to use for CMEK (e.g. projects/p/locations/l/keyRings/r/cryptoKeys/k). When null or empty, Stage 0 skips CMEK IAM bindings and falls back to Google-managed encryption."
  type        = string
  default     = null
}

variable "lenient_device_access_levels" {
  description = "List of Access Levels to include in the Lenient Device Policy."
  type        = list(string)
  default     = []
}

variable "main_project_id" {
  description = "The GCP Project name."
  type        = string
}

variable "moderate_device_access_levels" {
  description = "List of Access Levels to include in the Moderate Device Policy."
  type        = list(string)
  default     = []
}

variable "network_project_id" {
  description = "The Project ID where the Shared VPC resides (Host Project). Required if use_shared_vpc is true."
  type        = string
  default     = ""
}

variable "prefix" {
  description = "Prefix for naming resources in this blueprint."
  type        = string
  default     = "cnap"
}

variable "region" {
  description = "GCP Region to deploy into."
  type        = string
}

variable "shared_vpc_network_name" {
  description = "The name of the existing Shared VPC network. Required if use_shared_vpc is true."
  type        = string
  default     = ""
}

variable "shared_vpc_proxy_subnet_name" {
  description = "The name of the existing proxy-only subnetwork to use. Required if use_shared_vpc is true."
  type        = string
  default     = ""
}

variable "shared_vpc_subnet_name" {
  description = "The name of the existing subnetwork to use. Required if use_shared_vpc is true."
  type        = string
  default     = ""
}

variable "strict_device_access_levels" {
  description = "List of Access Levels to include in the Strict Device Policy."
  type        = list(string)
  default     = []
}

variable "tenant" {
  description = "The tenant identifier (e.g. g4g)."
  type        = string
}

variable "terraform_state_bucket" {
  description = "Optional name of an existing GCS Terraform state bucket to look up. When null or empty, Stage 0 skips the bucket data lookup and outputs null for tf_state_bucket_name."
  type        = string
  default     = null
}

variable "use_shared_vpc" {
  description = "Whether to use an existing Shared VPC instead of creating a new one."
  type        = bool
  default     = false
}

variable "user_groups" {
  description = "A list of email addresses or principal sets for the Gemini Enterprise users group."
  type        = list(string)
}
