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

variable "attributes" {
  description = "Attributes for the Pub/Sub message published by the Cloud Scheduler job. At least one of non-empty `data` or `attributes` must be set."
  type        = map(string)
  default     = null
}

variable "data" {
  description = "Message payload to send as the Pub/Sub message body. Base64-encoded by Terraform unless `data_is_base64` is true. At least one of non-empty `data` or `attributes` must be set."
  type        = string
  default     = null
  sensitive   = true
  validation {
    condition = (
      (var.data != null && var.data != "") ||
      length(var.attributes == null ? {} : var.attributes) > 0
    )
    error_message = "Cloud Scheduler Pub/Sub targets require either a non-empty data payload or at least one entry in attributes."
  }
}

variable "data_is_base64" {
  description = "Set to true when `data` is already base64-encoded to avoid double encoding."
  type        = bool
  default     = false
}

variable "description" {
  description = "Description of the Cloud Scheduler job."
  type        = string
}

variable "gcp_region" {
  description = "The Google Cloud region where the Cloud Scheduler job will be deployed."
  type        = string
}

variable "kms_key_name" {
  description = "The full resource path of the existing Cloud KMS CryptoKey used for CMEK on the Pub/Sub topic. This key is assumed to be in the `core_project_id`."
  type        = string
  default     = null
}

variable "main_project_id" {
  description = "The Google Cloud Project ID where the Cloud Scheduler job will be created."
  type        = string
}

variable "max_backoff_duration" {
  description = "The maximum amount of time to wait before retrying a failed attempt, as a duration string (e.g., '5s', '2m', '1h')."
  type        = string
  default     = null
}

variable "max_doublings" {
  description = "The maximum number of times to double the retry delay, up to `max_retry_duration`."
  type        = number
  default     = null
}

variable "max_retry_duration" {
  description = "The maximum cumulative time in which retries are attempted, as a duration string."
  type        = string
  default     = null
}

variable "min_backoff_duration" {
  description = "The minimum amount of time to wait before retrying a failed attempt, as a duration string."
  type        = string
  default     = null
}

variable "name" {
  description = "The name of the Cloud Scheduler job."
  type        = string
}

variable "retry_count" {
  description = "The number of attempts that the system will make to run the job if the first attempt fails. Retries are attempted over a longer period of time than the schedule."
  type        = number
  default     = null
}

variable "schedule" {
  description = "The schedule in the [Crontab format](https://en.wikipedia.org/wiki/Cron#CRON_expression) (e.g., '*/2 * * * *' for every two minutes)."
  type        = string
}

variable "topic_id" {
  description = "The full resource path of the existing Pub/Sub topic (e.g., `projects/<PROJECT_ID>/topics/<TOPIC_NAME>`) to which messages will be published."
  type        = string
  validation {
    condition     = can(regex("^projects/[^/]+/topics/[^/]+$", var.topic_id))
    error_message = "topic_id must match projects/<PROJECT_ID>/topics/<TOPIC_NAME>."
  }
}
