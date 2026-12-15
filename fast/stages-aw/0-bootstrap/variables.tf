/**
 * Copyright 2024 Google LLC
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

variable "alert_email" {
  description = "Email to receive log alerts."
  type        = string
}

variable "assured_workloads" {
  description = "Configuration for Assured Workloads. Set `existing_folder_id` in `folders/<id>` format to adopt a pre-created enclave folder instead of creating a workload or folder. Before setting `existing_folder_id` on an existing deployment, release `google_assured_workloads_workload.primary[0]` or `module.no-compliance-folder[0]` from state using `moved` and `removed` blocks with `destroy = false`. Match `regime` to the adopted folder's compliance posture when `deploy_org_resources.org_policies` is `false`, and expect authoritative folder IAM and audit config management when `deploy_org_resources.iam` or `audit_config` is `false`."
  type = object({
    regime                       = string
    location                     = string
    provisioned_resources_parent = optional(string, "")
    existing_folder_id           = optional(string)
  })
  nullable = false
  default = {
    regime   = "IL5"
    location = "us"
  }
  validation {
    condition = (
      can(regex("^[A-Z][A-Z0-9_]*$", var.assured_workloads.regime))
    )
    error_message = "assured_workloads.regime must be an uppercase Assured Workloads compliance regime identifier."
  }
  validation {
    condition = (
      var.assured_workloads.provisioned_resources_parent == "" ||
      can(regex(
        "^folders/[0-9]+$",
        var.assured_workloads.provisioned_resources_parent
      ))
    )
    error_message = "assured_workloads.provisioned_resources_parent must be empty or in folders/<id> format."
  }
  validation {
    condition = (
      var.assured_workloads.existing_folder_id == null ||
      can(regex("^folders/[0-9]+$", var.assured_workloads.existing_folder_id))
    )
    error_message = "assured_workloads.existing_folder_id must be null or match ^folders/[0-9]+$."
  }
  validation {
    condition = (
      var.assured_workloads.existing_folder_id == null ||
      var.assured_workloads.existing_folder_id == "" ||
      var.assured_workloads.provisioned_resources_parent == ""
    )
    error_message = "assured_workloads.existing_folder_id and assured_workloads.provisioned_resources_parent cannot both be set."
  }
}

variable "billing_account" {
  description = "Billing account id. If billing account is not part of the same org set `is_org_level` to `false`. To disable handling of billing IAM roles set `no_iam` to `true`."
  type = object({
    id           = string
    is_org_level = optional(bool, true)
    no_iam       = optional(bool, false)
  })
  nullable = false
}

variable "billing_budget_amount" {
  description = "Optional Budget configuration for the AW folder. Includes amount and optional threshold rules (defaults to 0.5, 0.75, 0.9). If null, no budget will be created."
  type = object({
    amount          = number
    threshold_rules = optional(list(number), [0.5, 0.75, 0.9])
  })
  default = null
}

variable "billing_kms_key" {
  description = "Optional Cloud KMS CryptoKey ID for the billing export BigQuery dataset. Defaults to the Stage 0 logging KMS key in regions.primary."
  type        = string
  default     = null
  validation {
    condition = (
      var.billing_kms_key == null
      ? true
      : can(regex(
        format(
          "^projects/[^/]+/locations/%s/keyRings/[^/]+/cryptoKeys/[^/]+$",
          var.regions.primary
        ),
        var.billing_kms_key
      ))
    )
    error_message = "billing_kms_key must be a full CryptoKey ID whose /locations/<region>/ segment matches regions.primary."
  }
}

variable "billing_override" {
  description = "Optional billing override configuration. If set, disables service account impersonation for project billing linkage and runs under the user account using the specified quota projects."
  type = object({
    project         = string
    billing_project = string
  })
  default = null
}

variable "bootstrap_project" {
  description = "Bootstrap project ID."
  type        = string
}

variable "bootstrap_user" {
  description = "Email of the nominal user running this stage for the first time. Set it only for the initial applies on local state: while it is set, Stage 0 drops organization policies and essential contacts, so an apply with it after state migration destroys them."
  type        = string
  default     = null
}

variable "cicd_repositories" {
  description = "CI/CD repository configuration. Identity providers reference keys in the `federated_identity_providers` variable. Set to null to disable, or set individual repositories to null if not needed."
  type = object({
    bootstrap = optional(object({
      name              = string
      type              = string
      branch            = optional(string)
      identity_provider = optional(string)
    }))
    resman = optional(object({
      name              = string
      type              = string
      branch            = optional(string)
      identity_provider = optional(string)
    }))
  })
  default = null
  validation {
    condition = alltrue([
      for k, v in coalesce(var.cicd_repositories, {}) :
      v == null || try(v.name, null) != null
    ])
    error_message = "Non-null repositories need a non-null name."
  }
  validation {
    condition = alltrue([
      for k, v in coalesce(var.cicd_repositories, {}) :
      v == null || (
        try(v.identity_provider, null) != null
        ||
        try(v.type, null) == "ssm"
      )
    ])
    error_message = "Non-null repositories need a non-null provider unless type is 'ssm'."
  }
  validation {
    condition = alltrue([
      for k, v in coalesce(var.cicd_repositories, {}) :
      v == null || (
        contains(["github", "gitlab", "ssm"], coalesce(try(v.type, null), "null"))
      )
    ])
    error_message = "Invalid repository type, supported types: 'github' 'gitlab' or 'ssm'."
  }
  validation {
    condition = (
      !contains(["IL4", "IL5"], var.assured_workloads.regime)
      || !anytrue([
        for k, v in coalesce(var.cicd_repositories, {}) : try(v.type, null) == "ssm"
      ])
    )
    error_message = "Secure Source Manager ('ssm') is not supported in IL4 or IL5 compliance regimes. Use 'github' or 'gitlab' instead."
  }
  validation {
    condition = alltrue([
      for _, v in coalesce(var.cicd_repositories, {}) : (
        v == null ||
        try(v.type, null) == "sourcerepo" ||
        try(v.identity_provider, null) == null ||
        !contains(
          keys(var.federated_identity_providers),
          v.identity_provider
        ) ||
        contains(
          ["github", "gitlab"],
          try(
            var.federated_identity_providers[v.identity_provider].issuer,
            ""
          )
        )
      )
    ])
    error_message = "CI/CD repositories must reference a 'github' or 'gitlab' federated_identity_providers entry; for self-hosted instances set issuer to 'github' or 'gitlab' and override custom_settings.issuer_uri."
  }
}

variable "custom_roles" {
  description = "Map of role names => list of permissions to additionally create at the organization level."
  type        = map(list(string))
  nullable    = false
  default     = {}
}

variable "deploy_org_resources" {
  description = "Selective control for deploying organization-level resources. `org_policy_custom_constraints` defaults to `org_policies` when unset, allowing org-level custom constraint definitions to be managed independently from org-level policy enforcement."
  type = object({
    audit_config                  = optional(bool, true)
    custom_roles                  = optional(bool, true)
    iam                           = optional(bool, true)
    logging_settings              = optional(bool, true)
    logging_sinks                 = optional(bool, true)
    org_policies                  = optional(bool, true)
    org_policy_custom_constraints = optional(bool)
    workforce_identity_pool       = optional(bool, true)
  })
  nullable = false
  default  = {}
}

variable "enable_tenant_sod_roles" {
  description = "Create optional organization-level separation-of-duties custom roles for tenant operations from data/custom-roles-sod when deploy_org_resources.custom_roles is true."
  type        = bool
  nullable    = false
  default     = false
}

variable "enclaves" {
  description = "Optional Layer 0b enclaves delegated from Layer 0a (`deploy_org_resources.iam = true`). Each entry creates or adopts an enclave folder, optionally provisions a folder-scoped Access Context Manager policy, and manages targeted least-privilege organization, folder, scoped Access Policy, and billing handoff bindings."
  type = map(object({
    billing_account_id = optional(string)
    enclave_folder = object({
      compliance_regime               = optional(string, "IL5")
      display_name                    = optional(string)
      enable_sovereign_controls       = optional(bool)
      existing_folder_id              = optional(string)
      labels                          = optional(map(string), {})
      location                        = optional(string, "us-east4")
      parent                          = optional(string)
      violation_notifications_enabled = optional(bool, true)
    })
    enclave_service_accounts = optional(object({
      bootstrap           = optional(string)
      bootstrap_ro        = optional(string)
      extra_billing_users = optional(list(string), [])
      networking          = optional(string)
      resman              = optional(string)
      resman_ro           = optional(string)
      security            = optional(string)
      security_ro         = optional(string)
    }), {})
    folder_iam_bindings_additive = optional(map(object({
      member = string
      role   = string
      condition = optional(object({
        expression  = string
        title       = string
        description = optional(string)
      }))
    })), {})
    org_handoff_grants = optional(object({
      grant_assured_workloads_admin    = optional(bool, false)
      grant_assured_workloads_reader   = optional(bool, false)
      grant_billing_user               = optional(bool, true)
      grant_folder_security_reviewer   = optional(bool, true)
      grant_iam_deny_roles             = optional(bool, false)
      grant_org_policy_roles           = optional(bool, false)
      grant_security_cloudasset_viewer = optional(bool, true)
      networking_lro_role              = optional(string, "roles/compute.orgFirewallPolicyUser")
    }), {})
    scoped_access_policy = optional(object({
      admin_role         = optional(string, "roles/accesscontextmanager.policyEditor")
      existing_policy_id = optional(string)
      extra_admins       = optional(list(string), [])
      extra_readers      = optional(list(string), [])
      title              = optional(string)
    }))
  }))
  default  = {}
  nullable = false
  validation {
    condition     = length(var.enclaves) == 0 || var.deploy_org_resources.iam
    error_message = "Configuring enclaves requires deploy_org_resources.iam to be true (run enclave delegation from Layer 0a)."
  }
  validation {
    condition = alltrue([
      for k in keys(var.enclaves) :
      can(regex("^[a-z]([a-z0-9-]{0,28}[a-z0-9])?$", k))
    ])
    error_message = "Each enclaves map key must be 1 to 30 lowercase alphanumeric characters or hyphens, starting with a letter and ending with a letter or digit."
  }
  validation {
    condition = alltrue([
      for _, v in var.enclaves : (
        v != null &&
        v.enclave_folder != null &&
        v.enclave_service_accounts != null &&
        v.folder_iam_bindings_additive != null &&
        v.org_handoff_grants != null
      )
    ])
    error_message = "Each enclaves entry must define non-null enclave_folder, enclave_service_accounts, folder_iam_bindings_additive, and org_handoff_grants objects."
  }
  validation {
    condition = alltrue([
      for _, v in var.enclaves : (
        v == null ||
        v.billing_account_id == null ||
        can(regex("^[0-9A-F]{6}-[0-9A-F]{6}-[0-9A-F]{6}$", v.billing_account_id))
      )
    ])
    error_message = "Each enclaves.*.billing_account_id must be null or match XXXXXX-XXXXXX-XXXXXX."
  }
  validation {
    condition = alltrue([
      for _, v in var.enclaves : (
        v == null || v.enclave_folder == null ||
        v.enclave_folder.existing_folder_id == null ||
        can(regex("^folders/[0-9]+$", v.enclave_folder.existing_folder_id))
      )
    ])
    error_message = "Each enclaves.*.enclave_folder.existing_folder_id must be null or match folders/<digits>."
  }
  validation {
    condition = alltrue([
      for _, v in var.enclaves : (
        v == null || v.enclave_folder == null ||
        v.enclave_folder.existing_folder_id != null || (
          v.enclave_folder.display_name != null &&
          length(trimspace(v.enclave_folder.display_name)) >= 1 &&
          length(v.enclave_folder.display_name) <= 30
        )
      )
    ])
    error_message = "Each enclaves.*.enclave_folder.display_name (1-30 characters) is required when existing_folder_id is null."
  }
  validation {
    condition = alltrue([
      for _, v in var.enclaves : (
        v == null || v.enclave_folder == null ||
        v.enclave_folder.parent == null ||
        can(regex("^folders/[0-9]+$", v.enclave_folder.parent))
      )
    ])
    error_message = "Each enclaves.*.enclave_folder.parent must be null or match folders/<digits>."
  }
  validation {
    condition = alltrue([
      for _, v in var.enclaves : (
        v == null || v.enclave_folder == null ||
        v.enclave_folder.existing_folder_id == null ||
        v.enclave_folder.parent == null
      )
    ])
    error_message = "enclaves.*.enclave_folder.parent cannot be set when adopting existing_folder_id."
  }
  validation {
    condition = alltrue([
      for _, v in var.enclaves : (
        v == null || v.enclave_folder == null ||
        can(regex("^[A-Z][A-Z0-9_]*$", v.enclave_folder.compliance_regime))
      )
    ])
    error_message = "Each enclaves.*.enclave_folder.compliance_regime must be an uppercase Assured Workloads compliance regime identifier."
  }
  validation {
    condition = alltrue(flatten([
      for _, v in var.enclaves : (
        v == null || v.enclave_service_accounts == null
        ? []
        : [
          for member in compact(concat(
            [
              v.enclave_service_accounts.bootstrap,
              v.enclave_service_accounts.bootstrap_ro,
              v.enclave_service_accounts.networking,
              v.enclave_service_accounts.resman,
              v.enclave_service_accounts.resman_ro,
              v.enclave_service_accounts.security,
              v.enclave_service_accounts.security_ro,
            ],
            coalesce(v.enclave_service_accounts.extra_billing_users, [])
          )) : can(regex("^serviceAccount:[^@[:space:]]+@[^@[:space:]]+\\.[^@[:space:]]+$", member))
        ]
      )
    ]))
    error_message = "Every principal in enclaves.*.enclave_service_accounts must be formatted as serviceAccount:<email>."
  }
  validation {
    condition = alltrue([
      for _, v in var.enclaves : (
        v == null || v.org_handoff_grants == null ||
        v.org_handoff_grants.networking_lro_role == null ||
        can(regex("^(roles/[A-Za-z0-9._-]+|organizations/[0-9]+/roles/[A-Za-z0-9_.]{3,64})$", v.org_handoff_grants.networking_lro_role))
      )
    ])
    error_message = "Each enclaves.*.org_handoff_grants.networking_lro_role must be null, a predefined role (roles/<name>), or an organization custom role (organizations/<id>/roles/<name>)."
  }
  validation {
    condition = alltrue([
      for _, v in var.enclaves : (
        v == null || v.scoped_access_policy == null ||
        contains([
          "roles/accesscontextmanager.policyEditor",
          "roles/accesscontextmanager.policyAdmin",
        ], v.scoped_access_policy.admin_role)
      )
    ])
    error_message = "Each enclaves.*.scoped_access_policy.admin_role must be roles/accesscontextmanager.policyEditor or roles/accesscontextmanager.policyAdmin."
  }
  validation {
    condition = alltrue([
      for _, v in var.enclaves : (
        v == null || v.scoped_access_policy == null ||
        v.scoped_access_policy.existing_policy_id == null ||
        can(regex("^[0-9]+$", v.scoped_access_policy.existing_policy_id))
      )
    ])
    error_message = "Each enclaves.*.scoped_access_policy.existing_policy_id must be a numeric Access Policy ID without the accessPolicies/ prefix."
  }
  validation {
    condition = alltrue([
      for _, v in var.enclaves : (
        v == null || v.scoped_access_policy == null ||
        v.scoped_access_policy.existing_policy_id != null || (
          v.scoped_access_policy.title != null &&
          length(trimspace(v.scoped_access_policy.title)) > 0
        )
      )
    ])
    error_message = "Each enclaves.*.scoped_access_policy.title is required when existing_policy_id is null."
  }
  validation {
    condition = alltrue(flatten([
      for _, v in var.enclaves : (
        v == null || v.scoped_access_policy == null
        ? []
        : [
          for member in concat(
            coalesce(v.scoped_access_policy.extra_admins, []),
            coalesce(v.scoped_access_policy.extra_readers, [])
          ) : can(regex("^(?:serviceAccount|user|group):[^@[:space:]]+@[^@[:space:]]+\\.[^@[:space:]]+$", member))
        ]
      )
    ]))
    error_message = "Every principal in enclaves.*.scoped_access_policy.extra_admins and extra_readers must start with serviceAccount:, user:, or group:."
  }
}

variable "env" {
  description = "Short environment identifier combined with prefix for globally unique resource names."
  type        = string
  default     = "prod"
  nullable    = false
  validation {
    condition     = can(regex("^[a-z]([a-z0-9-]{0,4}[a-z0-9])?$", var.env))
    error_message = "Environment must be 1 to 6 lowercase alphanumeric characters or hyphens, starting with a letter and ending with a letter or digit."
  }
}

variable "essential_contacts" {
  description = "Email or map of emails to notification category lists used for essential contacts, unset if null or empty."
  type        = any
  default     = {}
  validation {
    condition = (
      var.essential_contacts == null ||
      can(tostring(var.essential_contacts)) ||
      can({ for k, v in tomap(var.essential_contacts) : k => tolist(v) })
    )
    error_message = "essential_contacts must be null, a single email string, or a map of email strings to notification category lists."
  }
}

variable "existing_custom_roles" {
  description = "Pre-existing organization custom role IDs in key => organizations/<id>/roles/<role_id> format passed through when deploy_org_resources.custom_roles is false."
  type        = map(string)
  nullable    = false
  default     = {}
  validation {
    condition = alltrue([
      for _, v in var.existing_custom_roles : can(regex(
        "^organizations/[0-9]+/roles/[a-zA-Z0-9_.]{3,64}$",
        v
      ))
    ])
    error_message = "Each existing_custom_roles value must match organizations/<id>/roles/<role_id>."
  }
  validation {
    condition = (
      !var.deploy_org_resources.custom_roles ||
      length(var.existing_custom_roles) == 0
    )
    error_message = "existing_custom_roles can only be set when deploy_org_resources.custom_roles is false."
  }
}

variable "factories_config" {
  description = "Configuration for the resource factories or external data."
  type = object({
    checklist_data    = optional(string)
    checklist_org_iam = optional(string)
    custom_roles      = optional(string, "data/custom-roles")
    org_policy        = optional(string, "data/org-policies")
  })
  nullable = false
  default  = {}
}

variable "fast_features" {
  description = "Selective control for top-level FAST features."
  type = object({
    data_platform   = optional(bool, false)
    gcve            = optional(bool, false)
    gke             = optional(bool, false)
    project_factory = optional(bool, false)
    sandbox         = optional(bool, false)
    teams           = optional(bool, false)
    envs            = optional(bool, false)
  })
  default  = {}
  nullable = false
}

variable "federated_identity_providers" {
  description = "Workload Identity Federation providers."
  type = map(object({
    attribute_condition = optional(string)
    issuer              = string
    custom_settings = optional(object({
      issuer_uri = optional(string)
      audiences  = optional(list(string), [])
      jwks_json  = optional(string)
    }), {})
    attribute_mapping = optional(map(string))
    audiences         = optional(list(string))
  }))
  default  = {}
  nullable = false
  validation {
    condition = alltrue([
      for _, v in var.federated_identity_providers : (
        v.issuer == null ||
        v.issuer == "" ||
        (
          v.attribute_mapping == null &&
          contains(["github", "gitlab"], v.issuer)
        ) ||
        (
          v.attribute_mapping != null &&
          contains(keys(v.attribute_mapping), "google.subject")
        )
      )
    ])
    error_message = "Custom OIDC providers and custom attribute_mapping overrides must define a 'google.subject' entry."
  }
}

variable "force_destroy" {
  description = "Toggles force_destroy for GCS buckets."
  type        = bool
  default     = false
}

variable "groups" {
  # https://cloud.google.com/docs/enterprise/setup-checklist
  description = "Group names or IAM-format principals to grant organization-level permissions. If just the name is provided, the 'group:' principal and organization domain are interpolated."
  type = object({
    gcp-billing-admins      = optional(string, "gcp-billing-admins")
    gcp-devops              = optional(string, "gcp-devops")
    gcp-vpc-network-admins  = optional(string, "gcp-vpc-network-admins")
    gcp-organization-admins = optional(string, "gcp-organization-admins")
    gcp-security-admins     = optional(string, "gcp-security-admins")
    # aliased to gcp-devops as the checklist does not create it
    gcp-support = optional(string, "gcp-devops")
  })
  nullable = false
  default  = {}
}

variable "iam" {
  description = "Organization-level custom IAM settings in role => [principal] format."
  type        = map(list(string))
  nullable    = false
  default     = {}
}

variable "iam_bindings_additive" {
  description = "Organization-level custom additive IAM bindings. Keys are arbitrary."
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

variable "iam_by_principals" {
  description = "Authoritative IAM binding in {PRINCIPAL => [ROLES]} format. Principals need to be statically defined to avoid cycle errors. Merged internally with the `iam` variable."
  type        = map(list(string))
  default     = {}
  nullable    = false
}

variable "iam_deny_guardrails" {
  description = "Opt-in platform Secure Tag taxonomy and IAM v2 Deny guardrails protecting Stage 0 logging, SIEM Pub/Sub, Secret Manager, state buckets, and platform service accounts. Requires roles/iam.denyAdmin for apply and roles/iam.denyReviewer for read-only plan bound at the organization scope rather than on folders or projects, plus roles/resourcemanager.tagAdmin and roles/resourcemanager.tagUser for tag management."
  type = object({
    additional_deny_admin_members         = optional(list(string), [])
    additional_deny_reviewer_members      = optional(list(string), [])
    attachment_scope                      = optional(string, "folder")
    create_tags                           = optional(bool, true)
    enabled                               = optional(bool, false)
    exception_principals                  = optional(list(string), [])
    platform_logging_protection           = optional(bool, true)
    platform_sa_impersonation_lockdown    = optional(bool, false)
    platform_secret_protection            = optional(bool, true)
    platform_siem_pubsub_protection       = optional(bool, true)
    provision_org_iam_roles               = optional(bool, false)
    sa_impersonation_exception_principals = optional(list(string), [])
    state_bucket_exception_principals     = optional(list(string), [])
    tags = optional(object({
      bucket_lockdown_key               = optional(string, "iac-bucket-lockdown")
      bucket_lockdown_value             = optional(string, "protected")
      existing_bucket_lockdown_value_id = optional(string)
      existing_scope_platform_value_id  = optional(string)
      scope_key                         = optional(string, "scope")
      scope_platform_value              = optional(string, "platform")
    }), {})
    tfstate_bucket_lockdown = optional(bool, true)
  })
  default  = {}
  nullable = false
  validation {
    condition = contains(
      ["folder", "organization"],
      var.iam_deny_guardrails.attachment_scope
    )
    error_message = "iam_deny_guardrails.attachment_scope must be 'folder' or 'organization'."
  }
  validation {
    condition = (
      !(
        var.iam_deny_guardrails.enabled &&
        var.iam_deny_guardrails.attachment_scope == "organization"
      ) ||
      var.deploy_org_resources.iam
    )
    error_message = "Setting iam_deny_guardrails.attachment_scope to 'organization' requires deploy_org_resources.iam to be true."
  }
  validation {
    condition = alltrue([
      for p in concat(
        var.iam_deny_guardrails.exception_principals,
        var.iam_deny_guardrails.state_bucket_exception_principals,
        var.iam_deny_guardrails.sa_impersonation_exception_principals
      ) : startswith(p, "principal://") || startswith(p, "principalSet://")
    ])
    error_message = "Every entry in iam_deny_guardrails exception principal lists must use an IAM v2 principal identifier starting with principal:// or principalSet://."
  }
  validation {
    condition = alltrue([
      for m in concat(
        var.iam_deny_guardrails.additional_deny_admin_members,
        var.iam_deny_guardrails.additional_deny_reviewer_members
        ) : anytrue([
          startswith(m, "user:"),
          startswith(m, "group:"),
          startswith(m, "serviceAccount:"),
          startswith(m, "principal:"),
          startswith(m, "principalSet:"),
      ])
    ])
    error_message = "Every entry in additional_deny_admin_members and additional_deny_reviewer_members must use a valid IAM member prefix (user:, group:, serviceAccount:, principal:, or principalSet:)."
  }
  validation {
    condition = (
      var.iam_deny_guardrails.tags != null &&
      can(regex(
        "^[a-zA-Z0-9_.-]+$",
        var.iam_deny_guardrails.tags.scope_key
      )) &&
      can(regex(
        "^[a-zA-Z0-9_.-]+$",
        var.iam_deny_guardrails.tags.scope_platform_value
      )) &&
      can(regex(
        "^[a-zA-Z0-9_.-]+$",
        var.iam_deny_guardrails.tags.bucket_lockdown_key
      )) &&
      can(regex(
        "^[a-zA-Z0-9_.-]+$",
        var.iam_deny_guardrails.tags.bucket_lockdown_value
      )) &&
      (
        var.iam_deny_guardrails.tags.scope_key !=
        var.iam_deny_guardrails.tags.bucket_lockdown_key
      )
    )
    error_message = "Platform tag key and value short names must match ^[a-zA-Z0-9_.-]+$ and scope_key must differ from bucket_lockdown_key."
  }
  validation {
    condition = (
      var.iam_deny_guardrails.tags == null || (
        (
          var.iam_deny_guardrails.tags.existing_scope_platform_value_id == null ||
          can(regex(
            "^tagValues/[0-9]+$",
            var.iam_deny_guardrails.tags.existing_scope_platform_value_id
          ))
        ) &&
        (
          var.iam_deny_guardrails.tags.existing_bucket_lockdown_value_id == null ||
          can(regex(
            "^tagValues/[0-9]+$",
            var.iam_deny_guardrails.tags.existing_bucket_lockdown_value_id
          ))
        )
      )
    )
    error_message = "Existing tag value IDs must use the tagValues/<numeric_id> format."
  }
  validation {
    condition = (
      !(
        var.iam_deny_guardrails.enabled &&
        var.iam_deny_guardrails.platform_sa_impersonation_lockdown
      ) ||
      length(var.iam_deny_guardrails.exception_principals) > 0 ||
      length(
        var.iam_deny_guardrails.sa_impersonation_exception_principals
      ) > 0 ||
      try(length(trimspace(var.bootstrap_user)) > 0, false)
    )
    error_message = "When iam_deny_guardrails.enabled and platform_sa_impersonation_lockdown are both true, specify bootstrap_user or at least one operator or CI/CD principal in exception_principals or sa_impersonation_exception_principals to prevent impersonation lockout."
  }
}

variable "kms_protection_level" {
  description = "KMS protection level."
  type        = string
  default     = null
  nullable    = true
  validation {
    condition     = var.kms_protection_level == null || contains(["SOFTWARE", "HSM"], var.kms_protection_level)
    error_message = "KMS protection level must be null, \"SOFTWARE\", or \"HSM\"."
  }
}

variable "locations" {
  description = "Optional locations for GCS, BigQuery, and logging buckets created here."
  type = object({
    bq      = optional(string, "US")
    gcs     = optional(string, "US")
    logging = optional(string, "global")
    pubsub  = optional(list(string), [])
    kms     = optional(string, "US")
  })
  nullable = false
  default  = {}
}

# See https://cloud.google.com/architecture/exporting-stackdriver-logging-for-security-and-access-analytics
# for additional logging filter examples

variable "log_sinks" {
  description = "Org-level log sinks, in name => {type, filter, exclusions, subscriptions} format. Valid types: 'logging' (routes to Cloud Logging bucket with 365-day default retention), 'pubsub' (routes to Pub/Sub topic with 7-day default retention; requires an active consumer to avoid log loss), 'storage' (routes to GCS bucket), 'bigquery' (routes to BigQuery dataset)."
  type = map(object({
    exclusions = optional(map(string), {})
    filter     = string
    subscriptions = optional(map(object({
      ack_deadline_seconds       = optional(number, 60)
      expiration_policy_ttl      = optional(string, "")
      message_retention_duration = optional(string, "604800s")
      subscribers                = optional(list(string), [])
    })), {})
    type = string
  }))
  default = {

    audit-logs = {
      filter = "logName:\"/logs/cloudaudit.googleapis.com%2Factivity\" OR logName:\"/logs/cloudaudit.googleapis.com%2Fsystem_event\" OR protoPayload.metadata.@type=\"type.googleapis.com/google.cloud.audit.TransparencyLog\""
      type   = "logging"
    }
    vpc-sc = {
      filter = "protoPayload.metadata.@type=\"type.googleapis.com/google.cloud.audit.VpcServiceControlAuditMetadata\""
      type   = "logging"
    }
    workspace-audit-logs = {
      filter = "logName:\"/logs/cloudaudit.googleapis.com%2Fdata_access\" and protoPayload.serviceName:\"login.googleapis.com\""
      type   = "logging"
    }

    # CIS Compliance Benchmark 2.2
    empty-audit-logs = {
      filter = ""
      type   = "logging"
    }
  }
  validation {
    condition = alltrue([
      for k, v in var.log_sinks :
      contains(["bigquery", "logging", "pubsub", "storage"], v.type)
    ])
    error_message = "Type must be one of 'bigquery', 'logging', 'pubsub', 'storage'."
  }
  validation {
    condition = alltrue([
      for k, v in var.log_sinks : (
        v.type == "pubsub" ||
        length(v.subscriptions == null ? {} : v.subscriptions) == 0
      )
    ])
    error_message = "Subscriptions can only be configured on log sinks with type 'pubsub'."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.log_sinks : [
        for sk, sv in(v.subscriptions == null ? {} : v.subscriptions) : (
          sv.ack_deadline_seconds == null
          ? true
          : (
            sv.ack_deadline_seconds >= 10 &&
            sv.ack_deadline_seconds <= 600
          )
        )
      ]
    ]))
    error_message = "Subscription ack_deadline_seconds must be between 10 and 600."
  }
}

variable "logging_bucket_retention" {
  description = "Retention period (in days) for the Cloud Logging buckets created for organization log exports."
  type        = number
  default     = 365
}

variable "logging_kms_key" {
  description = "value of the KMS key used for logging."
  type        = string
  default     = null
}

variable "monitoring_project" {
  description = "Optional central Cloud Monitoring scoping project configuration. Set to null to disable."
  type = object({
    deletion_policy     = optional(string)
    monitored_projects  = optional(list(string), [])
    name                = optional(string, "monitoring-0")
    parent_id           = optional(string)
    scope_core_projects = optional(bool, true)
  })
  default = null
  validation {
    condition = (
      var.monitoring_project == null
      ? true
      : (
        var.monitoring_project.deletion_policy == null ||
        contains(
          ["ABANDON", "DELETE", "PREVENT"],
          var.monitoring_project.deletion_policy
        )
      )
    )
    error_message = "monitoring_project.deletion_policy must be one of 'ABANDON', 'DELETE', 'PREVENT'."
  }
}

variable "org_policies_config" {
  description = "Organization policies customization."
  type = object({
    constraints = optional(object({
      allowed_policy_member_domains = optional(list(string), [])
      allowed_vpc_peering_producers = optional(list(string), ["under:folders/832634261155"])
    }), {})
    enforce_custom_constraints_on_folder = optional(bool, false)
    import_defaults                      = optional(bool, false)
    tag_name                             = optional(string, "org-policies")
    tag_values = optional(map(object({
      description = optional(string, "Managed by the Terraform organization module.")
      iam         = optional(map(list(string)), {})
      id          = optional(string)
    })), {})
  })
  default = {}
}

variable "organization" {
  description = "Organization details."
  type = object({
    id          = number
    domain      = optional(string)
    customer_id = optional(string)
  })
}

variable "outputs_location" {
  description = "Enable writing provider, tfvars and CI/CD workflow files to local filesystem. Leave null to disable."
  type        = string
  default     = null
}

variable "prefix" {
  description = "Prefix used for resources that need unique names. Use 7 characters or less."
  type        = string
  validation {
    condition     = try(length(var.prefix), 0) <= 7
    error_message = "Use a maximum of 7 characters for prefix."
  }
}

variable "project_deletion_policies" {
  description = "Deletion policy of each Stage 0 project. Use ABANDON for projects that you create outside Terraform and import, so terraform destroy leaves them in place."
  type = object({
    automation = optional(string, "DELETE")
    billing    = optional(string, "DELETE")
    logging    = optional(string, "DELETE")
    monitoring = optional(string, "DELETE")
  })
  nullable = false
  default  = {}
  validation {
    condition = alltrue([
      for v in values(var.project_deletion_policies) :
      contains(["ABANDON", "DELETE", "PREVENT"], v)
    ])
    error_message = "Each project deletion policy must be one of 'ABANDON', 'DELETE', 'PREVENT'."
  }
}

variable "project_parent_ids" {
  description = "Optional parents for projects created here in folders/nnnnnnn format. Null values will use the organization as parent."
  type = object({
    automation = optional(string)
    billing    = optional(string)
    logging    = optional(string)
    monitoring = optional(string)
  })
  default  = {}
  nullable = false
}

variable "regime_mapping" {
  description = "Mapping of compliance regime names to short codes."
  type        = map(string)
  default = {
    "COMPLIANCE_REGIME_UNSPECIFIED" = "CRU"
    "IL2"                           = "IL2"
    "IL4"                           = "IL4"
    "IL5"                           = "IL5"
    "FEDRAMP_HIGH"                  = "FRH"
    "FEDRAMP_MODERATE"              = "FRM"
    # other compliance regimes supported by google
    "CJIS"                                              = "CJIS"
    "US_REGIONAL_ACCESS"                                = "USRE"
    "HIPAA"                                             = "HIPAA"
    "HITRUST"                                           = "HITRUST"
    "EU_REGIONS_AND_SUPPORT"                            = "EURS"
    "CA_REGIONS_AND_SUPPORT"                            = "CARS"
    "ITAR"                                              = "ITAR"
    "AU_REGIONS_AND_US_SUPPORT"                         = "AUUSRS"
    "ASSURED_WORKLOADS_FOR_PARTNERS"                    = "PART"
    "ISR_REGIONS"                                       = "ISR"
    "ISR_REGIONS_AND_SUPPORT"                           = "ISRSUPP"
    "CA_PROTECTED_B"                                    = "CA_PROT_B"
    "JP_REGIONS_AND_SUPPORT"                            = "JP_REGIONS"
    "KSA_REGIONS_AND_SUPPORT_WITH_SOVEREIGNTY_CONTROLS" = "KSA_SOV"
    "REGIONAL_CONTROLS"                                 = "REGIONAL"
    "HEALTHCARE_AND_LIFE_SCIENCES_CONTROLS"             = "HCLS"
    "HEALTHCARE_AND_LIFE_SCIENCES_CONTROLS_US_SUPPORT"  = "HCLS_US"
    "IRS_1075"                                          = "IRS_1075"
    "CANADA_CONTROLLED_GOODS"                           = "CAGOODS"
  }
}

variable "regions" {
  description = "Region definitions. Must be specified in terraform.tfvars. Example: us-east4 for FedRAMP High compliance."
  type = object({
    primary = string
  })
  nullable = false
  default = {
    primary = "us-east4"
  }
}

variable "siem_export" {
  description = "Optional multi-tier, multi-region Pub/Sub SIEM log export configuration. Set to null to disable."
  type = object({
    ack_deadline_seconds       = optional(number, 60)
    expiration_policy_ttl      = optional(string, "")
    kms_keys                   = optional(map(string), {})
    manage_kms_iam             = optional(bool, true)
    message_retention_duration = optional(string, "604800s")
    regions                    = list(string)
    tiers = map(object({
      exclusions  = optional(map(string), {})
      filter      = string
      subscribers = optional(list(string), [])
    }))
  })
  default = null
  validation {
    condition = (
      var.siem_export == null
      ? true
      : (
        var.siem_export.ack_deadline_seconds == null
        ? true
        : (
          var.siem_export.ack_deadline_seconds >= 10 &&
          var.siem_export.ack_deadline_seconds <= 600
        )
      )
    )
    error_message = "siem_export.ack_deadline_seconds must be between 10 and 600."
  }
  validation {
    condition = (
      var.siem_export == null
      ? true
      : length(var.siem_export.regions) > 0
    )
    error_message = "siem_export.regions must contain at least one region."
  }
  validation {
    condition = (
      var.siem_export == null
      ? true
      : (
        length(var.siem_export.regions) ==
        length(distinct(var.siem_export.regions))
      )
    )
    error_message = "siem_export.regions must not contain duplicate regions."
  }
  validation {
    condition = (
      var.siem_export == null
      ? true
      : length(var.siem_export.tiers) > 0
    )
    error_message = "siem_export.tiers must contain at least one tier."
  }
  validation {
    condition = (
      var.siem_export == null
      ? true
      : alltrue([
        for region in var.siem_export.regions : (
          region == var.regions.primary ||
          try(
            length(trimspace(var.siem_export.kms_keys[region])) > 0,
            false
          )
        )
      ])
    )
    error_message = "Every region in siem_export.regions other than regions.primary must have a regional KMS key in siem_export.kms_keys."
  }
  validation {
    condition = (
      var.siem_export == null
      ? true
      : alltrue([
        for region, key in(
          var.siem_export.kms_keys == null ? {} : var.siem_export.kms_keys
          ) : (
          key == null
          ? false
          : can(regex(
            format(
              "^projects/[^/]+/locations/%s/keyRings/[^/]+/cryptoKeys/[^/]+$",
              region
            ),
            key
          ))
        )
      ])
    )
    error_message = "Each siem_export.kms_keys entry must be a full CryptoKey ID whose /locations/<region>/ segment matches its map key."
  }
  validation {
    condition = (
      var.siem_export == null
      ? true
      : alltrue([
        for pair in setproduct(
          keys(var.siem_export.tiers),
          var.siem_export.regions
        ) : !contains(keys(var.log_sinks), "siem-${pair[0]}-${pair[1]}")
      ])
    )
    error_message = "SIEM export sink names ('siem-<tier>-<region>') must not collide with keys in log_sinks."
  }
}

variable "ssm_config" {
  description = "Optional Secure Source Manager instance configuration. Defaults location to 'us-central1' (in the US, SSM supports 'us-central1' and 'us-east1') and default-branch protection opt-in via branch_protection.enabled."
  type = object({
    branch_protection = optional(object({
      enabled                   = optional(bool, false)
      minimum_approvals_count   = optional(number, 1)
      require_comments_resolved = optional(bool, true)
      require_linear_history    = optional(bool, false)
    }), {})
    ca_pool_id = optional(string)
    is_private = optional(bool, false)
    kms_key    = optional(string)
    location   = optional(string, "us-central1")
  })
  nullable = false
  default  = {}
}

variable "workforce_identity_pool" {
  description = "Workforce Identity Federation pool configuration."
  type = object({
    display_name     = optional(string)
    description      = optional(string)
    disabled         = optional(bool, false)
    session_duration = optional(string)
  })
  default = null
  validation {
    condition = (
      try(var.workforce_identity_pool.display_name, null) == null ||
      length(var.workforce_identity_pool.display_name) <= 32
    )
    error_message = "workforce_identity_pool.display_name must not exceed 32 characters."
  }
  validation {
    condition = (
      try(var.workforce_identity_pool.session_duration, null) == null ||
      (
        can(regex("^[1-9][0-9]*s$", var.workforce_identity_pool.session_duration)) &&
        try(tonumber(trimsuffix(var.workforce_identity_pool.session_duration, "s")), 0) >= 900 &&
        try(tonumber(trimsuffix(var.workforce_identity_pool.session_duration, "s")), 0) <= 43200
      )
    )
    error_message = "workforce_identity_pool.session_duration must be between 900s and 43200s."
  }
}
