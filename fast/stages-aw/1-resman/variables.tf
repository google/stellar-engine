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
# defaults for variables marked with global tfdoc annotations, can be set via
# the tfvars file generated in stage 00 and stored in its outputs

variable "alert_email" {
  description = "Email to receive log alerts."
  type        = string
}

variable "assured_workloads" {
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
    outputs_bucket          = string
    project_id              = string
    project_number          = string
    federated_identity_pool = string
    federated_identity_providers = map(object({
      audiences        = list(string)
      issuer           = string
      issuer_uri       = string
      name             = string
      principal_branch = string
      principal_repo   = string
    }))
    kms_keys = optional(object({
      gcs = optional(string)
    }), {})
    service_accounts = object({
      resman   = string
      resman-r = string
    })
    ssm_instance = optional(object({
      branch_protection = optional(object({
        enabled                   = optional(bool, false)
        minimum_approvals_count   = optional(number, 1)
        require_comments_resolved = optional(bool, true)
        require_linear_history    = optional(bool, false)
      }), {})
      id       = string
      location = string
    }))
  })
}

variable "billing_account" {
  # tfdoc:variable:source 0-bootstrap
  description = "Billing account id. If billing account is not part of the same org set `is_org_level` to `false`. To disable handling of billing IAM roles set `no_iam` to `true`."
  type = object({
    id           = string
    is_org_level = optional(bool, true)
    no_iam       = optional(bool, false)
  })
  nullable = false
}

variable "billing_override" {
  description = "Optional billing override configuration. If set, disables service account impersonation for project billing linkage and runs under the user account using the specified quota projects."
  type = object({
    project         = string
    billing_project = string
  })
  default = null
}

variable "cicd_repositories" {
  description = "CI/CD repository configuration. Identity providers reference keys in the `automation.federated_identity_providers` variable. Set to null to disable, or set individual repositories to null if not needed."
  type = object({
    data_platform_dev = optional(object({
      name              = string
      type              = string
      branch            = optional(string)
      identity_provider = optional(string)
    }))
    data_platform_prod = optional(object({
      name              = string
      type              = string
      branch            = optional(string)
      identity_provider = optional(string)
    }))
    gke_dev = optional(object({
      name              = string
      type              = string
      branch            = optional(string)
      identity_provider = optional(string)
    }))
    gke_prod = optional(object({
      name              = string
      type              = string
      branch            = optional(string)
      identity_provider = optional(string)
    }))
    gcve_dev = optional(object({
      name              = string
      type              = string
      branch            = optional(string)
      identity_provider = optional(string)
    }))
    gcve_prod = optional(object({
      name              = string
      type              = string
      branch            = optional(string)
      identity_provider = optional(string)
    }))
    networking = optional(object({
      name              = string
      type              = string
      branch            = optional(string)
      identity_provider = optional(string)
    }))
    project_factory_dev = optional(object({
      name              = string
      type              = string
      branch            = optional(string)
      identity_provider = optional(string)
    }))
    project_factory_prod = optional(object({
      name              = string
      type              = string
      branch            = optional(string)
      identity_provider = optional(string)
    }))
    security = optional(object({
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
      !contains(["IL4", "IL5"], coalesce(var.assured_workloads.regime, ""))
      || !anytrue([
        for k, v in coalesce(var.cicd_repositories, {}) : try(v.type, null) == "ssm"
      ])
    )
    error_message = "Secure Source Manager ('ssm') is not supported in IL4 or IL5 compliance regimes. Use 'github' or 'gitlab' instead."
  }
}

variable "common_services_folder" {
  description = "Common services folder where non-tenant related resources should be kept."
  type        = string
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

variable "deploy_org_resources" {
  # tfdoc:variable:source 0-bootstrap
  description = "Granular control over the deployment of organization-level resources."
  type = object({
    audit_config            = optional(bool, true)
    custom_roles            = optional(bool, true)
    iam                     = optional(bool, true)
    logging_settings        = optional(bool, true)
    logging_sinks           = optional(bool, true)
    org_policies            = optional(bool, true)
    workforce_identity_pool = optional(bool, true)
  })
  nullable = false
  default  = {}
}

variable "envs_folders" {
  description = "List of environments to be created for projects to go into. The optional admin attribute is unused and kept for compatibility; manage environment folder IAM via folder_iam.envs."
  type = map(object({
    admin = optional(string)
  }))
}

variable "factories_config" {
  description = "Configuration for the resource factories or external data."
  type = object({
    checklist_data = optional(string)
    # Opt-in org policy factories for environment and tenant folders. Each
    # path holds one subdirectory per folder (lowercased envs_folders key or
    # <env>-<tenant> key) with modules/folder org policy YAML files.
    folder_org_policies = optional(object({
      envs    = optional(string)
      tenants = optional(string)
    }), {})
    org_policies = optional(string, "data/org-policies")
  })
  nullable = false
  default  = {}
  validation {
    condition = alltrue([
      for p in [
        try(var.factories_config.folder_org_policies.envs, null),
        try(var.factories_config.folder_org_policies.tenants, null),
      ] :
      p == null || (
        trimspace(p == null ? "-" : p) != "" &&
        length(fileset(
          pathexpand(
            p == null || trimspace(p == null ? "" : p) == "" ? "-" : p
          ),
          "*/*.yaml"
        )) > 0
      )
    ])
    error_message = (
      "Folder org policy path needs a directory with <folder-key>/*.yaml."
    )
  }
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

variable "folder_iam" {
  description = "Authoritative IAM for top-level folders."
  type = object({
    data_platform = optional(map(list(string)), {})
    envs          = optional(map(list(string)), {})
    gcve          = optional(map(list(string)), {})
    gke           = optional(map(list(string)), {})
    sandbox       = optional(map(list(string)), {})
    security      = optional(map(list(string)), {})
    network       = optional(map(list(string)), {})
    teams         = optional(map(list(string)), {})
    tenants       = optional(map(list(string)), {})
  })
  nullable = false
  default  = {}
}

variable "force_destroy" {
  description = "Toggles force_destroy for GCS buckets."
  type        = bool
  default     = false
}

variable "groups" {
  # tfdoc:variable:source 0-bootstrap
  # https://cloud.google.com/docs/enterprise/setup-checklist
  description = "Group names or IAM-format principals to grant organization-level permissions. If just the name is provided, the 'group:' principal and organization domain are interpolated."
  type = object({
    gcp-billing-admins      = optional(string, "gcp-billing-admins")
    gcp-devops              = optional(string, "gcp-devops")
    gcp-vpc-network-admins  = optional(string, "gcp-vpc-network-admins")
    gcp-organization-admins = optional(string, "gcp-organization-admins")
    gcp-security-admins     = optional(string, "gcp-security-admins")
  })
  nullable = false
  default  = {}
}

variable "iam_deny_guardrails" {
  description = "Opt-in IAM v2 Deny baseline guardrails applied to tenant folders. Requires roles/iam.denyAdmin for apply and roles/iam.denyReviewer for read-only plan bound at the organization scope rather than on folders or projects."
  type = object({
    enabled                                = optional(bool, false)
    env_exception_principals               = optional(map(list(string)), {})
    exception_principals                   = optional(list(string), [])
    kms_iam_lockdown                       = optional(bool, true)
    kms_key_destruction                    = optional(bool, true)
    platform_boundary_exception_principals = optional(list(string), [])
    sa_impersonation_lockdown              = optional(bool, false)
    sa_impersonation_tag = optional(object({
      key   = string
      value = string
    }))
    tenant_gke_fleet_registration = optional(bool, true)
    tenant_platform_boundary      = optional(bool, false)
  })
  default  = {}
  nullable = false
  validation {
    condition = (
      !(
        var.iam_deny_guardrails.enabled &&
        var.iam_deny_guardrails.sa_impersonation_lockdown
      ) ||
      var.iam_deny_guardrails.sa_impersonation_tag != null
    )
    error_message = "When iam_deny_guardrails.enabled and iam_deny_guardrails.sa_impersonation_lockdown are both true, iam_deny_guardrails.sa_impersonation_tag must be set to prevent an unconditional folder-wide actAs lockout."
  }
  validation {
    condition = alltrue([
      for p in concat(
        var.iam_deny_guardrails.exception_principals,
        flatten(values(var.iam_deny_guardrails.env_exception_principals)),
        var.iam_deny_guardrails.platform_boundary_exception_principals
      ) : startswith(p, "principal://") || startswith(p, "principalSet://")
    ])
    error_message = "Every entry in iam_deny_guardrails exception principals must use an IAM v2 principal identifier starting with principal:// or principalSet://."
  }
  validation {
    condition = (
      var.iam_deny_guardrails.sa_impersonation_tag == null || (
        can(regex(
          "^[a-z0-9-]+/[a-zA-Z0-9_.-]+$",
          var.iam_deny_guardrails.sa_impersonation_tag.key
        )) &&
        can(regex(
          "^[a-zA-Z0-9_.-]+$",
          var.iam_deny_guardrails.sa_impersonation_tag.value
        ))
      )
    )
    error_message = "When set, iam_deny_guardrails.sa_impersonation_tag must specify a valid namespaced tag key (<parent>/<short_name>) and tag value short name."
  }
}

variable "kms_protection_level" {
  # tfdoc:variable:source 0-bootstrap
  description = "KMS protection level."
  type        = string
  nullable    = true
  default     = null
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
  description = "Enable writing provider, tfvars and CI/CD workflow files to local filesystem. Leave null to disable."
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
  description = "Mapping of compliance regime names to short codes."
  type        = map(string)
}

variable "regions" {
  # tfdoc:variable:source 0-bootstrap
  description = "Region definitions. Inherited from 0-bootstrap outputs. Must be specified in bootstrap terraform.tfvars."
  type = object({
    primary = string
  })
  nullable = false
}

variable "team_folders" {
  description = "Team folders to be created. Format is described in a code comment."
  type = map(object({
    descriptive_name         = string
    iam_by_principals        = map(list(string))
    impersonation_principals = list(string)
    cicd = optional(object({
      branch            = optional(string)
      identity_provider = optional(string)
      name              = string
      type              = string
    }))
  }))
  default = null
  validation {
    condition = alltrue([
      for k, v in coalesce(var.team_folders, {}) :
      try(v.cicd, null) == null || (
        try(v.cicd.identity_provider, null) != null
        ||
        try(v.cicd.type, null) == "ssm"
      )
    ])
    error_message = "Non-null team CI/CD repositories need a non-null provider unless type is 'ssm'."
  }
  validation {
    condition = alltrue([
      for k, v in coalesce(var.team_folders, {}) :
      try(v.cicd, null) == null || (
        contains(["github", "gitlab", "ssm"], coalesce(try(v.cicd.type, null), "null"))
      )
    ])
    error_message = "Invalid team CI/CD repository type, supported types: 'github' 'gitlab' or 'ssm'."
  }
  validation {
    condition = (
      !contains(["IL4", "IL5"], coalesce(var.assured_workloads.regime, ""))
      || !anytrue([
        for k, v in coalesce(var.team_folders, {}) : try(v.cicd.type, null) == "ssm"
      ])
    )
    error_message = "Secure Source Manager ('ssm') is not supported in IL4 or IL5 compliance regimes. Use 'github' or 'gitlab' instead."
  }
}

variable "tenants" {
  description = "Lightweight tenant definitions."
  type = map(object({
    admin_principal  = string
    descriptive_name = string
    billing_account  = optional(string)
    compliance = optional(object({
      regime   = string
      location = string
    }))
    locations = optional(object({
      gcs = string
      kms = string
    }))
    # Inline org policies applied to every environment folder of this tenant,
    # keyed by constraint name using the modules/folder org_policies schema.
    org_policies = optional(map(object({
      inherit_from_parent = optional(bool) # for list policies only.
      reset               = optional(bool)
      rules = optional(list(object({
        allow = optional(object({
          all    = optional(bool)
          values = optional(list(string))
        }))
        deny = optional(object({
          all    = optional(bool)
          values = optional(list(string))
        }))
        enforce = optional(bool) # for boolean policies only.
        condition = optional(object({
          description = optional(string)
          expression  = optional(string)
          location    = optional(string)
          title       = optional(string)
        }), {})
        parameters = optional(string)
      })), [])
    })), {})
    organization = optional(object({
      customer_id = string
      domain      = string
      id          = number
    }))
  }))
  nullable = false
  default  = {}

  validation {
    condition     = alltrue([for k, _ in var.tenants : length(k) < 7])
    error_message = "Tenant keys must be less than 7 characters."
  }
}

variable "tenants_config" {
  description = "Lightweight tenants shared configuration. Roles will be assigned to tenant admin group and service accounts."
  type = object({
    core_folder_roles   = optional(list(string), [])
    tenant_folder_roles = optional(list(string), [])
    top_folder_roles    = optional(list(string), [])
  })
  nullable = false
  default  = {}
}
