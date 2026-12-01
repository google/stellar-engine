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

variable "binary_authorization_mode" {
  description = "Binary Authorization mode for the Cloud Run service."
  type        = string
  default     = "default"
  validation {
    condition     = contains(["default", "policy", "disabled"], var.binary_authorization_mode)
    error_message = "Allowed values for binary_authorization_mode are 'default', 'policy', or 'disabled'."
  }
}

variable "binary_authorization_policy" {
  description = "The full resource name of the Binary Authorization policy (e.g., 'projects/YOUR_PROJECT_ID/policies/YOUR_POLICY_ID')."
  type        = string
  default     = null
  validation {
    condition     = var.binary_authorization_policy == null || can(regex("^projects/[^/]+/policies/[^/]+$", var.binary_authorization_policy))
    error_message = "If specified, binary_authorization_policy must match projects/PROJECT_ID/policies/POLICY_ID."
  }
}

variable "container_image" {
  description = "Container image to be hosted on cloud run."
  type        = string
}

variable "core_project_id" {
  description = "Core project ID."
  type        = string
}

variable "cpu" {
  description = "Sets the CPU limit. 1000m = 1 vCPU."
  type        = string
  default     = "1000m"
}

variable "cpu_idle" {
  description = "Allows the container to scale to zero."
  type        = bool
  default     = true
}

variable "deletion_protection" {
  description = "Prevent Terraform from destroying the Cloud Run service or job."
  type        = bool
  default     = true
}

variable "env_vars" {
  description = "Environment variables for the Cloud Run service or job."
  type        = map(string)
  default     = {}
  sensitive   = true
}

variable "ingress" {
  description = "Ingress settings."
  type        = string
  default     = "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
}

variable "is_job" {
  description = "Set to true to create a job instead of a service."
  type        = bool
  default     = false
}

variable "kms_key_name" {
  description = "Short name of the existing KMS crypto key (for example `my-key`), not the full resource path. It is looked up in the key ring named by `kms_keyring_name`."
  type        = string
}

variable "kms_keyring_name" {
  description = "KMS Keyring."
  type        = string
}

variable "main_project_id" {
  description = "Main Project ID."
  type        = string
}

variable "memory" {
  description = "Sets the memory limit. 512Mi = 512MiB."
  type        = string
  default     = "512Mi"
}

variable "name" {
  description = "Name of the cloud run instance to be created."
  type        = string
}

variable "port" {
  description = "Mapping of port number and port name to open."
  type        = number
  default     = 8080
}

variable "region" {
  description = "Google Cloud Region."
  type        = string
}
