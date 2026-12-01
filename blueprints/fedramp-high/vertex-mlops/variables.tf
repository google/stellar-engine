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


variable "bucket_name" {
  description = "GCS bucket name to store the Vertex AI artifacts."
  type        = string
  default     = null
}

variable "dataset_name" {
  description = "BigQuery Dataset to store the training data."
  type        = string
  default     = null
}

variable "deletion_protection" {
  description = "Prevent Terraform from destroying data storage resources (storage buckets, GKE clusters, CloudSQL instances) in this blueprint. When this field is set in Terraform state, a terraform destroy or terraform apply that would delete data storage resources will fail."
  type        = bool
  default     = true
  nullable    = false
}

variable "labels" {
  description = "Labels to be assigned at project level."
  type        = map(string)
  default     = {}
}

variable "network_config" {
  description = "Shared VPC network configurations to use. Set attach to false when reusing an existing project already attached to the Shared VPC host project; defaults to true when creating a new project and false when reusing one."
  type = object({
    attach             = optional(bool)
    network_project_id = string
    network_name       = string
    subnetwork_name    = string
  })
  validation {
    condition     = var.network_config != null
    error_message = "Network config must be set."
  }
  nullable = false
}

variable "notebooks" {
  description = "Vertex AI Workbench instances to be deployed, keyed by name."
  type = map(object({
    type             = optional(string, "USER_MANAGED")
    machine_type     = optional(string, "n1-standard-4")
    internal_ip_only = optional(bool, true)
    owner            = optional(string)
  }))
  validation {
    condition = alltrue([
    for k, v in var.notebooks : v.type == "USER_MANAGED"])
    error_message = "All `type` must be `USER_MANAGED`. Google-managed notebooks reached end of life and provider 8 removed `google_notebooks_runtime`."
  }
  validation {
    condition = alltrue([
    for k, v in var.notebooks : v.internal_ip_only == true])
    error_message = "All notebooks must have `internal_ip_only` set to `true`."
  }
}

variable "prefix" {
  description = "Prefix used for various resource creation."
  type        = string
  default     = null
}

variable "project_config" {
  description = "Provide 'billing_account_id' value if project creation is needed, uses existing 'project_id' if null. Parent is in 'folders/nnn' or 'organizations/nnn' format."
  type = object({
    billing_account_id = optional(string)
    parent             = optional(string)
    project_id         = string
  })
  validation {
    condition     = var.project_config.project_id != null
    error_message = "Project id must be set."
  }
  nullable = false
}

variable "region" {
  description = "Region used for regional resources."
  type        = string
  default     = "us-central1"
}

variable "service_agents_config" {
  description = "Service agent IAM options for the Vertex AI project."
  type = object({
    create_primary_agents   = optional(bool, true)
    grant_default_roles     = optional(bool, true)
    skip_iam                = optional(list(string), [])
    skip_lazy_vertex_agents = optional(bool, true)
  })
  default  = {}
  nullable = false
  validation {
    condition = alltrue([
      for agent in var.service_agents_config.skip_iam :
      contains(local._service_agent_names, agent)
    ])
    error_message = join(" ", [
      "service_agents_config.skip_iam entries must match canonical",
      "service agent names in modules/project/service-agents.yaml.",
    ])
  }
}

variable "service_encryption_keys" {
  description = "Cloud KMS to use to encrypt different services. Key location should match service region."
  type = object({
    aiplatform = optional(string)
    bq         = optional(string)
    notebooks  = optional(string)
    storage    = optional(string)
  })
  default  = {}
  nullable = false
}
