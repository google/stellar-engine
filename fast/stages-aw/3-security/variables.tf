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
  # tfdoc:variable:source 0-bootstrap
  description = "Email to receive log alerts."
  type        = string
}

variable "assured_workloads" {
  # tfdoc:variable:source 1-resman
  description = "Configuration for Assured Workloads."
  type = object({
    regime   = optional(string)
    location = optional(string)
    folder   = optional(string)
  })
  nullable = false
  default  = {}
}

variable "automation" {
  # tfdoc:variable:source 0-bootstrap
  description = "Automation resources created by the bootstrap stage."
  type = object({
    outputs_bucket = string
  })
}

variable "billing_account" {
  # tfdoc:variable:source 0-bootstrap
  description = "Billing account id. If billing account is not part of the same org set `is_org_level` to false."
  type = object({
    id           = string
    is_org_level = optional(bool, true)
  })
  validation {
    condition     = var.billing_account.is_org_level != null
    error_message = "Invalid `null` value for `billing_account.is_org_level`."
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

variable "common_services_folder" {
  # tfdoc:variable:source 0-bootstrap
  description = "Common services folder where non-tenant related resources should be kept."
  type        = string
  default     = null
}

variable "custom_roles" {
  # tfdoc:variable:source 0-bootstrap
  description = "Custom roles defined at the org level, in key => id format."
  type = object({
    gcve_network_admin            = string
    organization_admin_viewer     = string
    service_project_network_admin = string
    storage_viewer                = string
  })
  default = null
}

variable "envs_folders" {
  # tfdoc:variable:source 1-resman
  description = "List of environments to be created for projects to go into."
  type = map(object({
    admin = optional(string)
  }))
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

variable "factories_config" {
  description = "Paths to folders that enable factory functionality."
  type = object({
    vpc_sc = optional(object({
      access_levels       = optional(string, "data/vpc-sc/access-levels")
      egress_policies     = optional(string, "data/vpc-sc/egress-policies")
      ingress_policies    = optional(string, "data/vpc-sc/ingress-policies")
      perimeters          = optional(string)
      restricted_services = optional(string, "data/vpc-sc/restricted-services.yaml")
    }), {})
  })
  nullable = false
  default  = {}
}

variable "fast_features" {
  # tfdoc:variable:source 0-bootstrap
  description = "Selective control for top-level FAST features."
  type = object({
    data_platform   = optional(bool, false)
    gke             = optional(bool, false)
    gcve            = optional(bool, false)
    project_factory = optional(bool, false)
    sandbox         = optional(bool, false)
    teams           = optional(bool, false)
    envs            = optional(bool, false)
  })
  default  = {}
  nullable = false
}

variable "folder_ids" {
  # tfdoc:variable:source 1-resman
  description = "Folder name => id mappings, the 'security' folder name must exist."
  type = object({
    security = string
  })
}

variable "gcp_ranges" {
  # tfdoc:variable:source 2-networking
  description = "GCP address ranges configuration."
  type        = any
  default     = null
}

variable "groups" {
  # tfdoc:variable:source 0-bootstrap
  description = "IAM groups configuration."
  type        = any
  default     = null
}

variable "iam_deny_guardrails" {
  description = "Opt-in IAM v2 Deny baseline guardrails locking down Access Context Manager and VPC Service Controls mutations. Requires roles/iam.denyAdmin for apply and roles/iam.denyReviewer for read-only plan bound at the organization scope rather than on folders or projects."
  type = object({
    enabled                  = optional(bool, false)
    exception_principals     = optional(list(string), [])
    parent                   = optional(string)
    security_service_account = optional(string)
  })
  default  = {}
  nullable = false
  validation {
    condition = (
      !var.iam_deny_guardrails.enabled ||
      length(var.iam_deny_guardrails.exception_principals) > 0 ||
      try(
        length(
          trimspace(var.iam_deny_guardrails.security_service_account)
        ) > 0,
        false
      ) ||
      try(length(trimspace(var.service_accounts.security)) > 0, false)
    )
    error_message = "When iam_deny_guardrails.enabled is true, at least one exception principal must be configured in exception_principals, security_service_account, or service_accounts.security to prevent locking out all Access Context Manager administrators."
  }
  validation {
    condition = alltrue([
      for p in var.iam_deny_guardrails.exception_principals :
      startswith(p, "principal://") || startswith(p, "principalSet://")
    ])
    error_message = "Every entry in iam_deny_guardrails.exception_principals must use an IAM v2 principal identifier starting with principal:// or principalSet://."
  }
  validation {
    condition = (
      var.iam_deny_guardrails.security_service_account == null ||
      can(regex(
        "^[^@\\s]+@[^@\\s]+\\.iam\\.gserviceaccount\\.com$",
        coalesce(var.iam_deny_guardrails.security_service_account, "")
      ))
    )
    error_message = "When set, iam_deny_guardrails.security_service_account must be a valid Google Cloud service account email."
  }
  validation {
    condition = (
      var.iam_deny_guardrails.parent == null ||
      can(regex(
        "^(organizations|folders)/[0-9]+$",
        coalesce(var.iam_deny_guardrails.parent, "")
      ))
    )
    error_message = "When set, iam_deny_guardrails.parent must be in organizations/<id> or folders/<id> format."
  }
}

variable "kms_keys" {
  description = "KMS keys to create, keyed by name. Keys whose purpose is not ENCRYPT_DECRYPT must set version_template and must not set rotation_period."
  type = map(object({
    # Unset on ENCRYPT_DECRYPT keys defaults to 7776000s in main.tf.
    rotation_period = optional(string)
    labels          = optional(map(string))
    # Omitted locations default to [var.regions.primary] in main.tf.
    locations                     = optional(list(string))
    purpose                       = optional(string, "ENCRYPT_DECRYPT")
    skip_initial_version_creation = optional(bool, false)
    version_template = optional(object({
      algorithm        = string
      protection_level = optional(string, "HSM")
    }))

    iam = optional(map(list(string)), {})
    iam_bindings = optional(map(object({
      members = list(string)
      role    = string
      condition = optional(object({
        expression  = string
        title       = string
        description = optional(string)
      }))
    })), {})
    iam_bindings_additive = optional(map(object({
      member = string
      role   = string
      condition = optional(object({
        expression  = string
        title       = string
        description = optional(string)
      }))
    })), {})
  }))
  default  = {}
  nullable = false
  validation {
    condition = alltrue([
      for k, v in var.kms_keys :
      v.purpose == "ENCRYPT_DECRYPT" || v.version_template != null
    ])
    error_message = "Keys whose purpose is not ENCRYPT_DECRYPT must set version_template with their algorithm."
  }
  validation {
    condition = alltrue([
      for k, v in var.kms_keys :
      v.purpose == "ENCRYPT_DECRYPT" || v.rotation_period == null
    ])
    error_message = "Cloud KMS supports automatic rotation only for ENCRYPT_DECRYPT keys; remove rotation_period from keys with any other purpose."
  }
}

variable "kms_protection_level" {
  # tfdoc:variable:source 0-bootstrap
  description = "Protection level (HSM or SOFTWARE) applied to every key in kms_keys that does not set its own version_template."
  type        = string
  nullable    = true
  default     = null
}
variable "logging" {
  # tfdoc:variable:source 0-bootstrap
  description = "Log writer identities for organization / folders."
  type = object({
    project_number    = string
    writer_identities = map(string)
  })
  default = null
}

variable "organization" {
  # tfdoc:variable:source 0-bootstrap
  description = "Organization details."
  type = object({
    domain      = string
    id          = number
    customer_id = string
  })
}

variable "outputs_location" {
  description = "Path where providers, tfvars files, and lists for the following stages are written. Leave empty to disable."
  type        = string
  default     = null
}

variable "prefix" {
  # tfdoc:variable:source 0-bootstrap
  description = "Prefix used for resources that need unique names. Use 7 characters or less."
  type        = string
  validation {
    condition     = try(length(var.prefix), 0) < 8
    error_message = "Use a maximum of 7 characters for prefix."
  }
}

variable "regime_mapping" {
  # tfdoc:variable:source 0-bootstrap
  description = "Compliance regime shorthand mapping."
  type        = any
  default     = null
}

variable "regions" {
  # tfdoc:variable:source 0-bootstrap
  description = "Region definitions. Inherited from 0-bootstrap outputs. Must be specified in bootstrap terraform.tfvars."
  type = object({
    primary = string
  })
  nullable = false
}

variable "service_accounts" {
  # tfdoc:variable:source 1-resman
  description = "Automation service accounts that can assign the encrypt/decrypt roles on keys."
  type = object({
    data-platform-dev    = string
    data-platform-prod   = string
    gcve-dev             = optional(string)
    gcve-prod            = optional(string)
    gke-dev              = optional(string)
    gke-prod             = optional(string)
    project-factory-dev  = string
    project-factory-prod = string
    security             = optional(string)
    security-r           = optional(string)
  })
}

variable "tenant_accounts" {
  # tfdoc:variable:source 1-resman
  description = "Base Tenant accounts that are created for each folder, provided as a combination of environment and tenant."
  type = map(object({
    tenant          = string
    env             = string
    main_project    = string
    admin_principal = string
  }))
}

variable "vpc_sc" {
  description = "VPC SC configuration. Setting `perimeter_default.dry_run_spec` keeps the perimeter enforced and trials overridden or additive attributes in the dry-run spec."
  type = object({
    access_levels    = optional(map(any), {})
    access_policy    = optional(string)
    egress_policies  = optional(map(any), {})
    ingress_policies = optional(map(any), {})
    perimeter_default = optional(object({
      access_levels = optional(list(string), [])
      dry_run       = optional(bool, false)
      dry_run_spec = optional(object({
        access_levels                  = optional(list(string))
        additional_restricted_services = optional(list(string))
        egress_policies                = optional(list(string))
        ingress_policies               = optional(list(string))
        resources                      = optional(list(string))
        restricted_services            = optional(list(string))
        vpc_accessible_services = optional(object({
          allow_all_restricted_services = optional(bool, true)
          allowed_service_patterns = optional(map(object({
            x_goog_allowed_resources   = optional(string)
            x_googapps_allowed_domains = optional(string)
          })))
          allowed_services   = optional(list(string), [])
          enable_restriction = optional(bool, true)
        }))
      }))
      egress_policies         = optional(list(string), [])
      ignore_resource_changes = optional(bool, false)
      ingress_policies        = optional(list(string), [])
      resources               = optional(list(string), [])
      vpc_accessible_services = optional(object({
        allow_all_restricted_services = optional(bool, true)
        allowed_service_patterns = optional(map(object({
          x_goog_allowed_resources   = optional(string)
          x_googapps_allowed_domains = optional(string)
        })))
        allowed_services   = optional(list(string), [])
        enable_restriction = optional(bool, true)
      }))
    }))
    project_id_search_scope = optional(string)
    resource_discovery = optional(object({
      enabled          = optional(bool, true)
      ignore_folders   = optional(list(string), [])
      ignore_projects  = optional(list(string), [])
      include_projects = optional(list(string), [])
      parent           = optional(string)
    }), {})
  })
  default  = {}
  nullable = false
  validation {
    condition = (
      try(var.vpc_sc.perimeter_default.dry_run_spec, null) == null ||
      try(var.vpc_sc.perimeter_default.dry_run, false) != true
    )
    error_message = "Set either `perimeter_default.dry_run` to true, which enforces nothing, or `perimeter_default.dry_run_spec`, which keeps the perimeter enforced, not both."
  }
  validation {
    condition = (
      try(var.vpc_sc.perimeter_default.dry_run_spec, null) == null ||
      anytrue([
        for v in try(values(var.vpc_sc.perimeter_default.dry_run_spec), []) :
        v != null
      ])
    )
    error_message = "Set at least one attribute in `perimeter_default.dry_run_spec`, or omit it."
  }
  validation {
    condition = (
      try(
        var.vpc_sc.perimeter_default.dry_run_spec.restricted_services,
        null
      ) == null ||
      try(
        var.vpc_sc.perimeter_default.dry_run_spec[
          "additional_restricted_services"
        ],
        null
      ) == null
    )
    error_message = "Set either `dry_run_spec.restricted_services` or `dry_run_spec.additional_restricted_services`, not both."
  }
  validation {
    condition = (
      try(
        var.vpc_sc.perimeter_default.dry_run_spec[
          "additional_restricted_services"
        ],
        null
      ) == null ||
      try(
        length(
          var.vpc_sc.perimeter_default.dry_run_spec[
            "additional_restricted_services"
          ]
        ) > 0,
        false
      )
    )
    error_message = "Set `dry_run_spec.additional_restricted_services` to a non-empty list of services, or omit it."
  }
  validation {
    condition = (
      var.vpc_sc.access_policy == null ||
      can(regex("^[0-9]+$", var.vpc_sc.access_policy))
    )
    error_message = "Set `access_policy` to a numeric Access Policy ID without the `accessPolicies/` prefix, or omit it."
  }
  validation {
    condition = (
      var.vpc_sc.project_id_search_scope == null ||
      can(regex(
        "^(organizations|folders)/[0-9]+$",
        var.vpc_sc.project_id_search_scope
      ))
    )
    error_message = "Set `project_id_search_scope` in `organizations/<id>` or `folders/<id>` format, or omit it."
  }
  validation {
    condition = (
      try(var.vpc_sc.resource_discovery.parent, null) == null ||
      can(regex(
        "^(organizations|folders)/[0-9]+$",
        var.vpc_sc.resource_discovery.parent
      ))
    )
    error_message = "Set `resource_discovery.parent` in `organizations/<id>` or `folders/<id>` format, or omit it."
  }
}
