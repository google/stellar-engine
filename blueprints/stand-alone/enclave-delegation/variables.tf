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

variable "billing_account_id" {
  description = "Optional Cloud Billing account ID (XXXXXX-XXXXXX-XXXXXX) on which additive roles/billing.user handoff bindings are granted to project-creating enclave service accounts."
  type        = string
  default     = null
  validation {
    condition = (
      var.billing_account_id == null ||
      can(regex("^[0-9A-F]{6}-[0-9A-F]{6}-[0-9A-F]{6}$", var.billing_account_id))
    )
    error_message = "billing_account_id must be null or match XXXXXX-XXXXXX-XXXXXX."
  }
}

variable "enclave_folder" {
  description = "Target enclave folder configuration. Set `existing_folder_id` to delegate an existing folder, or leave it null to create either an Assured Workloads folder or a standard folder (`compliance_regime = 'COMPLIANCE_REGIME_UNSPECIFIED'`)."
  type = object({
    compliance_regime               = optional(string, "IL5")
    display_name                    = optional(string)
    enable_sovereign_controls       = optional(bool)
    existing_folder_id              = optional(string)
    labels                          = optional(map(string), {})
    location                        = optional(string, "us-east4")
    parent                          = optional(string)
    violation_notifications_enabled = optional(bool, true)
  })
  nullable = false
  validation {
    condition = (
      var.enclave_folder.existing_folder_id == null ||
      can(regex("^folders/[0-9]+$", var.enclave_folder.existing_folder_id))
    )
    error_message = "enclave_folder.existing_folder_id must be null or match folders/<digits>."
  }
  validation {
    condition = (
      var.enclave_folder.existing_folder_id != null || (
        var.enclave_folder.display_name != null &&
        length(trimspace(var.enclave_folder.display_name)) >= 1 &&
        length(var.enclave_folder.display_name) <= 30
      )
    )
    error_message = "enclave_folder.display_name (1-30 characters) is required when enclave_folder.existing_folder_id is null."
  }
  validation {
    condition = (
      var.enclave_folder.parent == null ||
      can(regex("^folders/[0-9]+$", var.enclave_folder.parent))
    )
    error_message = "enclave_folder.parent must be null or match folders/<digits>."
  }
  validation {
    condition = (
      var.enclave_folder.existing_folder_id == null ||
      var.enclave_folder.parent == null
    )
    error_message = "enclave_folder.parent cannot be set when adopting enclave_folder.existing_folder_id."
  }
  validation {
    condition = (
      can(regex("^[A-Z][A-Z0-9_]*$", var.enclave_folder.compliance_regime))
    )
    error_message = "enclave_folder.compliance_regime must be an uppercase Assured Workloads compliance regime identifier."
  }
}

variable "enclave_service_accounts" {
  description = "Layer 0b enclave automation service accounts (in `serviceAccount:<email>` format) that receive targeted least-privilege handoff grants. Leave fields null during Phase 1 before enclave Stage 0 or Stage 1 creates them."
  type = object({
    bootstrap           = optional(string)
    bootstrap_ro        = optional(string)
    extra_billing_users = optional(list(string), [])
    networking          = optional(string)
    resman              = optional(string)
    resman_ro           = optional(string)
    security            = optional(string)
    security_ro         = optional(string)
  })
  nullable = false
  default  = {}
  validation {
    condition = alltrue([
      for member in compact(concat(
        [
          var.enclave_service_accounts.bootstrap,
          var.enclave_service_accounts.bootstrap_ro,
          var.enclave_service_accounts.networking,
          var.enclave_service_accounts.resman,
          var.enclave_service_accounts.resman_ro,
          var.enclave_service_accounts.security,
          var.enclave_service_accounts.security_ro,
        ],
        var.enclave_service_accounts.extra_billing_users
      )) : can(regex("^serviceAccount:[^@[:space:]]+@[^@[:space:]]+\\.[^@[:space:]]+$", member))
    ])
    error_message = "Every principal in enclave_service_accounts must be formatted as serviceAccount:<email>."
  }
}

variable "folder_iam_bindings_additive" {
  description = "Optional extra additive IAM bindings applied to the enclave folder. Avoid roles managed authoritatively by Stage 0 root-folder-config when Stage 0 adopts this folder via existing_folder_id."
  type = map(object({
    member = string
    role   = string
    condition = optional(object({
      expression  = string
      title       = string
      description = optional(string)
    }))
  }))
  nullable = false
  default  = {}
}

variable "org_handoff_grants" {
  description = "Fine-grained toggles controlling targeted additive organization and folder handoff IAM bindings for the enclave service accounts."
  type = object({
    grant_assured_workloads_admin    = optional(bool, false)
    grant_assured_workloads_reader   = optional(bool, false)
    grant_folder_security_reviewer   = optional(bool, true)
    grant_iam_deny_roles             = optional(bool, false)
    grant_org_policy_roles           = optional(bool, true)
    grant_security_cloudasset_viewer = optional(bool, true)
    networking_lro_role              = optional(string, "roles/compute.orgFirewallPolicyUser")
  })
  nullable = false
  default  = {}
  validation {
    condition = (
      var.org_handoff_grants.networking_lro_role == null ||
      can(regex("^(roles/[A-Za-z0-9._-]+|organizations/[0-9]+/roles/[A-Za-z0-9_.]{3,64})$", var.org_handoff_grants.networking_lro_role))
    )
    error_message = "org_handoff_grants.networking_lro_role must be null, a predefined role (roles/<name>), or an organization custom role (organizations/<id>/roles/<name>)."
  }
}

variable "organization_id" {
  description = "Numeric Google Cloud organization ID."
  type        = string
  validation {
    condition     = can(regex("^[0-9]+$", var.organization_id))
    error_message = "organization_id must be a numeric Google Cloud organization ID without the organizations/ prefix."
  }
}

variable "quota_project_id" {
  description = "Optional Google Cloud project ID used as the provider billing_project when running with Application Default Credentials."
  type        = string
  default     = null
}

variable "scoped_access_policy" {
  description = "Optional folder-scoped Access Context Manager policy configuration. Creates a policy scoped strictly to the enclave folder (or attaches delegated IAM to an existing numeric policy ID) and grants least-privilege access policy roles without organization-wide roles/accesscontextmanager.policyAdmin."
  type = object({
    admin_role         = optional(string, "roles/accesscontextmanager.policyEditor")
    existing_policy_id = optional(string)
    extra_admins       = optional(list(string), [])
    extra_readers      = optional(list(string), [])
    title              = optional(string)
  })
  default = null
  validation {
    condition = (
      var.scoped_access_policy == null ||
      contains([
        "roles/accesscontextmanager.policyEditor",
        "roles/accesscontextmanager.policyAdmin",
      ], var.scoped_access_policy.admin_role)
    )
    error_message = "scoped_access_policy.admin_role must be roles/accesscontextmanager.policyEditor or roles/accesscontextmanager.policyAdmin."
  }
  validation {
    condition = (
      var.scoped_access_policy == null ||
      var.scoped_access_policy.existing_policy_id == null ||
      can(regex("^[0-9]+$", var.scoped_access_policy.existing_policy_id))
    )
    error_message = "scoped_access_policy.existing_policy_id must be a numeric Access Policy ID without the accessPolicies/ prefix."
  }
  validation {
    condition = (
      var.scoped_access_policy == null ||
      var.scoped_access_policy.existing_policy_id != null || (
        var.scoped_access_policy.title != null &&
        length(trimspace(var.scoped_access_policy.title)) > 0
      )
    )
    error_message = "scoped_access_policy.title is required when scoped_access_policy.existing_policy_id is null."
  }
  validation {
    condition = (
      var.scoped_access_policy == null ||
      alltrue([
        for member in concat(
          var.scoped_access_policy.extra_admins,
          var.scoped_access_policy.extra_readers
        ) : can(regex("^(?:serviceAccount|user|group):[^@[:space:]]+@[^@[:space:]]+\\.[^@[:space:]]+$", member))
      ])
    )
    error_message = "Every principal in scoped_access_policy.extra_admins and extra_readers must start with serviceAccount:, user:, or group:."
  }
}
