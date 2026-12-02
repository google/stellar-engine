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

variable "cidrs" {
  description = "Named CIDR ranges to use in firewall rules."
  type        = map(list(string))
  default     = {}
  nullable    = false
}

variable "common_services_folder" {
  description = "Common services folder ID."
  type        = string
  default     = null
}

variable "custom_roles" {
  # tfdoc:variable:source 0-bootstrap
  description = "Custom roles defined at the org level, in key => id format."
  type = object({
    service_project_network_admin = string
  })
  default = null
}

variable "dns" {
  description = "DNS configuration."
  type = object({
    enable_logging = optional(bool, true)
    resolvers      = optional(list(string), [])
  })
  default  = {}
  nullable = false
}

variable "dns_forwarding_zones" {
  description = "Optional hybrid Cloud DNS forwarding zones created in the VDSS host project, keyed by zone name suffix. Root domain '.' is forbidden because it breaks Compute Engine internal DNS."
  type = map(object({
    domain          = string
    forwarders      = map(string)
    description     = optional(string, "Terraform-managed hybrid forwarding zone.")
    client_networks = optional(list(string))
  }))
  default  = {}
  nullable = false
  validation {
    condition = alltrue([
      for k, v in var.dns_forwarding_zones :
      trimspace(v.domain) != "." &&
      endswith(v.domain, ".") &&
      length(trimspace(v.domain)) > 1
    ])
    error_message = "Each dns_forwarding_zones domain must end with '.' and must not be the root zone '.'."
  }
  validation {
    condition = alltrue([
      for k, v in var.dns_forwarding_zones : length(v.forwarders) > 0
    ])
    error_message = "Each dns_forwarding_zones entry must specify at least one forwarder IPv4 address."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.dns_forwarding_zones : [
        for ip, path in v.forwarders :
        can(cidrhost("${ip}/32", 0)) && contains(["default", "private"], path)
      ]
    ]))
    error_message = "Each dns_forwarding_zones forwarder key must be a valid IPv4 address with a forwarding_path of default or private."
  }
}

variable "dns_policy_rules" {
  description = "DNS response policy rules in name => rule format."
  type = map(object({
    dns_name = string
    behavior = optional(string, "bypassResponsePolicy")
    local_data = optional(map(object({
      ttl     = optional(number)
      rrdatas = optional(list(string), [])
    })), {})
  }))
  default  = {}
  nullable = false
  validation {
    # local._psc_reserved_dns_rules in psc-google-apis.tf explains this check.
    condition = !var.psc_google_apis.enabled || alltrue([
      for k, v in var.dns_policy_rules : !(
        contains(keys(local._psc_reserved_dns_rules), k) ||
        contains(
          values(local._psc_reserved_dns_rules),
          trimsuffix(lower(v.dns_name), ".")
        ) ||
        anytrue([
          for r in flatten(values(v.local_data)[*].rrdatas) : contains(
            local._psc_pga_targets, trimsuffix(lower(trimspace(r)), ".")
          )
        ])
      )
    ])
    error_message = <<-EOT
      With psc_google_apis.enabled, dns_policy_rules must not reuse a rules
      factory key or dns_name, or point local_data at private.googleapis.com.,
      restricted.googleapis.com., or their 199.36.153.4/30 and 199.36.153.8/30
      VIPs. Remove the legacy Google APIs entries and customize Google APIs
      handling through factories_config.dns_policy_rules_file instead.
    EOT
  }
}

variable "enable_psa_vpc_sc" {
  description = "Enable VPC Service Controls on Private Services Access (servicenetworking.googleapis.com) peerings for environment spoke VPCs."
  type        = bool
  default     = false
  nullable    = false
}

variable "envs_folders" {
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
  description = "Configuration for network resource factories."
  type = object({
    data_dir              = optional(string, "data")
    dns_policy_rules_file = optional(string)
    firewall_policy_name  = optional(string)
    ncc_hubs              = optional(string)
  })
  default = {
    data_dir = "data"
  }
  nullable = false
  validation {
    condition     = var.factories_config.data_dir != null
    error_message = "Data folder needs to be non-null."
  }
  validation {
    condition = (
      !var.psc_google_apis.enabled ||
      var.factories_config.dns_policy_rules_file == null ||
      try(
        fileexists(pathexpand(var.factories_config.dns_policy_rules_file)),
        false
      )
    )
    error_message = "factories_config.dns_policy_rules_file does not exist."
  }
}

variable "fast_features" {
  description = "FAST features enabled."
  type        = any
  default     = null
}

variable "firewall_rules" {
  description = "Firewall rules for each VPC / environment spoke."
  type = map(object({
    ingress = optional(map(object({
      description          = optional(string)
      deny                 = optional(bool, false)
      source_ranges        = optional(list(string))
      sources              = optional(list(string))
      targets              = optional(list(string))
      use_service_accounts = optional(bool, false)
      rules = optional(list(object({
        protocol = string
        ports    = optional(list(string))
      })))
    })), {})
    egress = optional(map(object({
      description          = optional(string)
      deny                 = optional(bool, true)
      destination_ranges   = optional(list(string))
      targets              = optional(list(string))
      use_service_accounts = optional(bool, false)
      rules = optional(list(object({
        protocol = string
        ports    = optional(list(string))
      })))
    })), {})
  }))
  default  = {}
  nullable = false
}

variable "folder_ids" {
  # tfdoc:variable:source 1-resman
  description = "Folders to be used for the networking resources in folders/nnnnnnnnnnn format. If null, folder will be created."
  type = object({
    networking = string
    envs       = optional(map(string))
  })
}

variable "force_destroy" {
  description = "Toggles force_destroy for GCS buckets."
  type        = bool
  default     = false
}

variable "groups" {
  description = "IAM groups mapping."
  type        = any
  default     = null
}

variable "iam_deny_guardrails" {
  description = "Opt-in IAM v2 Deny baseline guardrails locking down the NGFW bootstrap bucket. Requires roles/iam.denyAdmin for apply and roles/iam.denyReviewer for read-only plan bound at the organization scope rather than on folders or projects, plus roles/resourcemanager.tagAdmin and roles/resourcemanager.tagUser for the bucket lockdown tag."
  type = object({
    enabled              = optional(bool, false)
    exception_principals = optional(list(string), [])
  })
  default  = {}
  nullable = false
  validation {
    condition = alltrue([
      for p in var.iam_deny_guardrails.exception_principals :
      startswith(p, "principal://") || startswith(p, "principalSet://")
    ])
    error_message = "Every entry in iam_deny_guardrails.exception_principals must use an IAM v2 principal identifier starting with principal:// or principalSet://."
  }
  validation {
    condition = (
      !var.iam_deny_guardrails.enabled ||
      try(length(trimspace(var.service_accounts.networking)) > 0, false) ||
      length(var.iam_deny_guardrails.exception_principals) > 0
    )
    error_message = "When iam_deny_guardrails.enabled is true, either service_accounts.networking or at least one entry in iam_deny_guardrails.exception_principals must be set to prevent locking Stage 2 out of the NGFW bootstrap bucket."
  }
}

variable "kms_protection_level" {
  # tfdoc:variable:source 0-bootstrap
  description = "Cloud KMS protection level for the VDSS keyring key (defaults to HSM when null)."
  type        = string
  nullable    = true
  default     = null
  validation {
    condition = (
      var.kms_protection_level == null ||
      contains(["SOFTWARE", "HSM"], var.kms_protection_level)
    )
    error_message = "kms_protection_level must be null, SOFTWARE, or HSM."
  }
}

variable "logging" {
  description = "Logging configuration."
  type        = any
  default     = null
}

variable "ncc_hubs" {
  description = "Network Connectivity Center hubs, groups, and spokes in hub_name => config format, merged with YAML definitions from factories_config.ncc_hubs."
  type = map(object({
    project_id      = optional(string)
    description     = optional(string)
    export_psc      = optional(bool)
    policy_mode     = optional(string)
    preset_topology = optional(string)
    labels          = optional(map(string), {})
    groups = optional(map(object({
      description = optional(string)
      labels      = optional(map(string), {})
      auto_accept = optional(list(string), [])
    })), {})
    spokes = optional(object({
      vpcs = optional(map(object({
        vpc                   = optional(string)
        name                  = optional(string)
        project_id            = optional(string)
        group                 = optional(string)
        description           = optional(string, "Terraform-managed.")
        labels                = optional(map(string), {})
        exclude_export_ranges = optional(list(string))
        include_export_ranges = optional(list(string))
      })), {})
      tunnels = optional(map(object({
        uris                       = list(string)
        name                       = optional(string)
        location                   = optional(string)
        project_id                 = optional(string)
        group                      = optional(string)
        description                = optional(string, "Terraform-managed.")
        labels                     = optional(map(string), {})
        site_to_site_data_transfer = optional(bool, false)
        include_import_ranges      = optional(list(string), ["ALL_IPV4_RANGES"])
      })), {})
      vlan_attachments = optional(map(object({
        uris                       = list(string)
        name                       = optional(string)
        location                   = optional(string)
        project_id                 = optional(string)
        group                      = optional(string)
        description                = optional(string, "Terraform-managed.")
        labels                     = optional(map(string), {})
        site_to_site_data_transfer = optional(bool, false)
        include_import_ranges      = optional(list(string), ["ALL_IPV4_RANGES"])
      })), {})
      router_appliances = optional(map(object({
        instances = list(object({
          ip_address      = string
          virtual_machine = string
        }))
        name                       = optional(string)
        location                   = optional(string)
        project_id                 = optional(string)
        group                      = optional(string)
        description                = optional(string, "Terraform-managed.")
        labels                     = optional(map(string), {})
        site_to_site_data_transfer = optional(bool, false)
        include_import_ranges      = optional(list(string), ["ALL_IPV4_RANGES"])
      })), {})
    }), {})
  }))
  default  = {}
  nullable = false
  validation {
    condition = alltrue([
      for k, v in var.ncc_hubs :
      v.policy_mode == null || contains(["CUSTOM", "PRESET"], v.policy_mode)
    ])
    error_message = "Each hub policy_mode must be null, CUSTOM, or PRESET."
  }
  validation {
    condition = alltrue([
      for k, v in var.ncc_hubs :
      v.preset_topology == null || (
        coalesce(v.policy_mode, "PRESET") == "PRESET" &&
        contains(["MESH", "STAR"], v.preset_topology)
      )
    ])
    error_message = "Each hub preset_topology must be MESH or STAR when policy_mode is PRESET, and null when policy_mode is CUSTOM."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.ncc_hubs : [
        for gk, _ in v.groups : contains(["default", "center", "edge"], gk)
      ]
    ]))
    error_message = "Each group key in ncc_hubs must be default, center, or edge."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.ncc_hubs : [
        for gk, gv in v.groups : [
          for p in gv.auto_accept : trimspace(p) != "*"
        ]
      ]
    ]))
    error_message = "NCC group auto_accept must list explicit project IDs and cannot contain wildcard '*'."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.ncc_hubs : [
        for sk, sv in v.spokes.vpcs : (
          !contains(
            [
              "mgmt", "mgmt-vpc", "vdss-mgmt-0",
              "$vpcs:mgmt", "$networks:mgmt"
            ],
            lower(coalesce(sv.vpc, sk))
          ) &&
          !endswith(lower(coalesce(sv.vpc, sk)), "/networks/vdss-mgmt-0")
        )
      ]
    ]))
    error_message = "Management VPC (mgmt-vpc / vdss-mgmt-0) must never be attached to a data-plane NCC hub."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.ncc_hubs : [
        for sk, sv in v.spokes.router_appliances : length(sv.instances) > 0
      ]
    ]))
    error_message = "Each router_appliances spoke must specify at least one instance."
  }
}

variable "ngfw_admin_password_secret" {
  description = "Opt-in NGFW password secret; raise wo_version on rotation."
  # Regional CMEK-encrypted secret with write-only versions; when enabled, the
  # ngfw_password output returns null. Write-only versions resend the password
  # only when wo_version changes, so increment wo_version whenever
  # random_password.password is replaced (for example after raising
  # ngfw_stig_config.min_password_length above 16), otherwise Secret Manager
  # keeps the previous password.
  type = object({
    enabled          = optional(bool, false)
    secret_id        = optional(string, "ngfw-admin-password")
    wo_version       = optional(number, 1)
    accessor_members = optional(list(string), [])
    deletion_policy  = optional(string, "DELETE")
  })
  default  = {}
  nullable = false
  validation {
    condition     = var.ngfw_admin_password_secret.wo_version >= 1
    error_message = "ngfw_admin_password_secret.wo_version must be at least 1."
  }
  validation {
    condition = contains(
      ["DELETE", "DISABLE", "ABANDON"],
      var.ngfw_admin_password_secret.deletion_policy
    )
    error_message = "ngfw_admin_password_secret.deletion_policy must be DELETE, DISABLE, or ABANDON."
  }
  validation {
    condition     = trimspace(var.ngfw_admin_password_secret.secret_id) != ""
    error_message = "ngfw_admin_password_secret.secret_id must be non-empty."
  }
}

variable "ngfw_byol_license" {
  description = "Regional Secret Manager reference for NGFW BYOL auth code."
  # Sources the Palo Alto VM-Series BYOL authorization code from a regional
  # Secret Manager secret instead of inline variables or checked-in files.
  # The rendered license/authcodes contents remain in Terraform state and the
  # regional bootstrap bucket, so restrict access to both storage buckets
  # strictly.
  type = object({
    project_id = optional(string)
    location   = optional(string)
    secret_id  = string
    version    = optional(string, "latest")
  })
  default = null
  validation {
    condition = (
      var.ngfw_byol_license == null
      ? true
      : try(
        can(regex(
          "^[a-zA-Z0-9_-]{1,255}$",
          var.ngfw_byol_license.secret_id
        )) &&
        !can(regex("^[A-Z][0-9]{7}$", var.ngfw_byol_license.secret_id)),
        false
      )
    )
    error_message = (
      "ngfw_byol_license.secret_id must be a Secret Manager ID, not raw code."
    )
  }
  validation {
    condition = (
      try(var.ngfw_byol_license.project_id, null) == null
      ? true
      : can(regex(
        "^[a-z][a-z0-9-]{4,28}[a-z0-9]$",
        var.ngfw_byol_license.project_id
      ))
    )
    error_message = (
      "ngfw_byol_license.project_id must be null or a valid GCP project ID."
    )
  }
  validation {
    condition = (
      try(var.ngfw_byol_license.location, null) == null
      ? true
      : can(regex(
        "^[a-z]+-[a-z]+[0-9]+$",
        var.ngfw_byol_license.location
      ))
    )
    error_message = (
      "ngfw_byol_license.location must be null or a valid GCP region."
    )
  }
  validation {
    condition = (
      var.ngfw_byol_license == null
      ? true
      : can(regex("^(latest|[1-9][0-9]*)$", var.ngfw_byol_license.version))
    )
    error_message = (
      "ngfw_byol_license.version must be latest or a positive integer string."
    )
  }
}

variable "ngfw_health_check" {
  description = "Health check configuration for NGFW managed instance groups and internal load balancers. Defaults to TCP port 22 for backward compatibility; set protocol to HTTPS with port 443 and request_path /unauth/php/health.php for dataplane health probing after adding TCP/443 health check firewall rules on landing and dmz."
  type = object({
    protocol            = optional(string, "TCP")
    port                = optional(number)
    request_path        = optional(string, "/unauth/php/health.php")
    check_interval_sec  = optional(number)
    timeout_sec         = optional(number)
    healthy_threshold   = optional(number)
    unhealthy_threshold = optional(number)
    enable_logging      = optional(bool)
    is_regional         = optional(bool, false)
  })
  default  = {}
  nullable = false
  validation {
    # bootstrap.xml disables HTTP on both dataplane management profiles.
    condition     = contains(["TCP", "HTTPS"], var.ngfw_health_check.protocol)
    error_message = "ngfw_health_check.protocol must be TCP or HTTPS."
  }
  validation {
    condition = (
      var.ngfw_health_check.port == null ||
      (var.ngfw_health_check.port >= 1 && var.ngfw_health_check.port <= 65535)
    )
    error_message = "ngfw_health_check.port must be between 1 and 65535."
  }
  validation {
    condition = (
      var.ngfw_health_check.protocol == "TCP" ||
      startswith(coalesce(var.ngfw_health_check.request_path, ""), "/")
    )
    error_message = "ngfw_health_check.request_path must start with '/'."
  }
}

variable "ngfw_ilb_config" {
  description = "Optional internal passthrough load balancer hardening and static VIP configuration for the NGFW trusted landing and untrusted DMZ frontends."
  type = object({
    connection_draining_timeout_sec = optional(number)
    failover_config = optional(object({
      disable_conn_drain        = optional(bool)
      drop_traffic_if_unhealthy = optional(bool)
      ratio                     = optional(number)
    }))
    idle_timeout_sec          = optional(number)
    persist_conn_on_unhealthy = optional(string)
    session_affinity          = optional(string)
    track_per_session         = optional(bool)
    trusted_static_ips        = optional(map(string), {})
    untrusted_static_ips      = optional(map(string), {})
  })
  default  = {}
  nullable = false
  validation {
    condition = (
      var.ngfw_ilb_config.persist_conn_on_unhealthy == null ||
      contains(
        ["DEFAULT_FOR_PROTOCOL", "NEVER_PERSIST", "ALWAYS_PERSIST"],
        var.ngfw_ilb_config.persist_conn_on_unhealthy
      )
    )
    error_message = "ngfw_ilb_config.persist_conn_on_unhealthy must be DEFAULT_FOR_PROTOCOL, NEVER_PERSIST, or ALWAYS_PERSIST."
  }
  validation {
    condition = alltrue(concat(
      [for _, ip in var.ngfw_ilb_config.trusted_static_ips : can(cidrhost("${ip}/32", 0))],
      [for _, ip in var.ngfw_ilb_config.untrusted_static_ips : can(cidrhost("${ip}/32", 0))]
    ))
    error_message = "ngfw_ilb_config trusted_static_ips and untrusted_static_ips must be valid IPv4 addresses."
  }
}

variable "ngfw_machine_type" {
  description = "Compute Engine machine type for Palo Alto NGFW instances."
  type        = string
  default     = "n2d-standard-4"
  nullable    = false
  validation {
    condition = can(regex("^[a-z][a-z0-9-]+$", var.ngfw_machine_type))
    error_message = (
      "ngfw_machine_type must be a valid Compute Engine machine type name."
    )
  }
}

variable "ngfw_mig_update_policy" {
  description = "Update policy for the NGFW managed instance groups."
  # Defaults keep the legacy PROACTIVE REPLACE rollout. Fixed surge and
  # unavailable counts apply to each regional MIG, and a null
  # max_surge_fixed resolves to the number of NGFW zones in the region.
  # When type is PROACTIVE and most_disruptive_action ranks below REPLACE,
  # terraform plan passes and writes the update_policy, then Compute Engine
  # rejects the MIG update asynchronously if a change requires REPLACE.
  type = object({
    type                   = optional(string, "PROACTIVE")
    minimal_action         = optional(string, "REPLACE")
    most_disruptive_action = optional(string)
    replacement_method     = optional(string)
    min_ready_sec          = optional(number, 300)
    max_surge_fixed        = optional(number)
    max_unavailable_fixed  = optional(number, 0)
  })
  default  = {}
  nullable = false
  validation {
    condition = contains(
      ["PROACTIVE", "OPPORTUNISTIC"], var.ngfw_mig_update_policy.type
    )
    error_message = "type must be PROACTIVE or OPPORTUNISTIC."
  }
  validation {
    condition = contains(
      ["NONE", "REFRESH", "RESTART", "REPLACE"],
      var.ngfw_mig_update_policy.minimal_action
    )
    error_message = (
      "minimal_action must be NONE, REFRESH, RESTART, or REPLACE."
    )
  }
  validation {
    condition = (
      var.ngfw_mig_update_policy.most_disruptive_action == null ||
      contains(
        ["NONE", "REFRESH", "RESTART", "REPLACE"],
        var.ngfw_mig_update_policy.most_disruptive_action
      )
    )
    error_message = (
      "most_disruptive_action must be NONE, REFRESH, RESTART, or REPLACE."
    )
  }
  validation {
    # Compute Engine orders actions NONE < REFRESH < RESTART < REPLACE.
    # Setting most_disruptive_action below REPLACE passes terraform plan and
    # fails asynchronously at apply time if a template change needs REPLACE.
    condition = (
      var.ngfw_mig_update_policy.most_disruptive_action == null
      ? true
      : try(
        index(
          ["NONE", "REFRESH", "RESTART", "REPLACE"],
          var.ngfw_mig_update_policy.most_disruptive_action
          ) >= index(
          ["NONE", "REFRESH", "RESTART", "REPLACE"],
          var.ngfw_mig_update_policy.minimal_action
        ),
        false
      )
    )
    error_message = (
      "most_disruptive_action cannot rank below minimal_action."
    )
  }
  validation {
    condition = (
      var.ngfw_mig_update_policy.replacement_method == null ||
      contains(
        ["SUBSTITUTE", "RECREATE"],
        var.ngfw_mig_update_policy.replacement_method
      )
    )
    error_message = "replacement_method must be SUBSTITUTE or RECREATE."
  }
  validation {
    condition = try(
      var.ngfw_mig_update_policy.min_ready_sec >= 0 &&
      var.ngfw_mig_update_policy.min_ready_sec <= 3600 &&
      floor(var.ngfw_mig_update_policy.min_ready_sec) ==
      var.ngfw_mig_update_policy.min_ready_sec,
      false
    )
    error_message = "min_ready_sec must be an integer between 0 and 3600."
  }
  validation {
    condition = alltrue([
      for v in [
        var.ngfw_mig_update_policy.max_surge_fixed,
        var.ngfw_mig_update_policy.max_unavailable_fixed,
      ] : v == null ? true : (v >= 0 && floor(v) == v)
    ])
    error_message = (
      "max_surge_fixed and max_unavailable_fixed must be integers >= 0."
    )
  }
  validation {
    # Regional MIGs split fixed counts across zones and reject values between
    # 0 and the zone count. ngfw.tf slices two zones per region, so validate
    # statically against 2 for immediate greenfield plan-time rejection.
    condition = alltrue([
      for v in [
        var.ngfw_mig_update_policy.max_surge_fixed,
        var.ngfw_mig_update_policy.max_unavailable_fixed,
      ] : v == null ? true : (v == 0 || v >= 2)
    ])
    error_message = (
      "Fixed surge and unavailable counts must be 0 or >= 2."
    )
  }
  validation {
    # The updater silently raises maxUnavailable to 1 when both resolve to
    # 0, so reject the combination instead of relying on that override.
    condition = !(
      var.ngfw_mig_update_policy.max_surge_fixed == 0 &&
      coalesce(var.ngfw_mig_update_policy.max_unavailable_fixed, 0) == 0
    )
    error_message = (
      "max_surge_fixed and max_unavailable_fixed cannot both be 0."
    )
  }
  validation {
    # RECREATE frees each instance name before creating its replacement.
    condition = (
      var.ngfw_mig_update_policy.replacement_method != "RECREATE" ||
      (
        var.ngfw_mig_update_policy.max_surge_fixed == 0 &&
        coalesce(var.ngfw_mig_update_policy.max_unavailable_fixed, 0) > 0
      )
    )
    error_message = (
      "RECREATE requires max_surge_fixed = 0 and max_unavailable_fixed > 0."
    )
  }
}

variable "ngfw_stig_config" {
  description = "Optional DISA STIG hardening settings for the Palo Alto NGFW bootstrap XML template. Leave null to keep legacy defaults. FIPS-CC mode requires post-boot CLI or MRT activation rather than bootstrap files."
  type = object({
    login_banner                  = optional(string)
    min_password_length           = optional(number, 16)
    timezone                      = optional(string, "UTC")
    admin_lockout_failed_attempts = optional(number, 3)
    admin_lockout_time_minutes    = optional(number, 15)
    log_default_security_rules    = optional(bool, true)
  })
  default = null
  validation {
    condition = (
      var.ngfw_stig_config == null ||
      var.ngfw_stig_config.min_password_length >= 16
    )
    error_message = "ngfw_stig_config.min_password_length must be at least 16."
  }
  validation {
    condition = (
      var.ngfw_stig_config == null ||
      trimspace(var.ngfw_stig_config.timezone) != ""
    )
    error_message = "ngfw_stig_config.timezone must be a non-empty timezone string."
  }
  validation {
    condition = (
      var.ngfw_stig_config == null
      ? true
      : (
        var.ngfw_stig_config.admin_lockout_failed_attempts >= 0 &&
        var.ngfw_stig_config.admin_lockout_failed_attempts <= 10 &&
        floor(var.ngfw_stig_config.admin_lockout_failed_attempts) ==
        var.ngfw_stig_config.admin_lockout_failed_attempts
      )
    )
    error_message = (
      "admin_lockout_failed_attempts must be an integer between 0 and 10."
    )
  }
  validation {
    condition = (
      var.ngfw_stig_config == null
      ? true
      : (
        var.ngfw_stig_config.admin_lockout_time_minutes >= 0 &&
        var.ngfw_stig_config.admin_lockout_time_minutes <= 60 &&
        floor(var.ngfw_stig_config.admin_lockout_time_minutes) ==
        var.ngfw_stig_config.admin_lockout_time_minutes
      )
    )
    error_message = (
      "admin_lockout_time_minutes must be an integer between 0 and 60."
    )
  }
}

variable "ngfw_syslog_config" {
  description = "Optional off-box TLS syslog forwarding settings for NGFW."
  # Configures a shared PAN-OS syslog server profile, system and config log
  # forwarding, a vsys1 traffic and threat log-forwarding profile, and an
  # optional CA certificate loaded from regional Secret Manager.
  type = object({
    server                = string
    port                  = optional(number, 6514)
    transport             = optional(string, "SSL")
    format                = optional(string, "IETF")
    facility              = optional(string, "LOG_USER")
    profile_name          = optional(string, "syslog-collector")
    ca_cert_algorithm     = optional(string, "RSA")
    forward_default_rules = optional(bool, true)
    ca_cert_secret = optional(object({
      project_id = optional(string)
      location   = optional(string)
      secret_id  = string
      version    = optional(string, "latest")
    }))
  })
  default = null
  validation {
    condition = (
      var.ngfw_syslog_config == null
      ? true
      : try(
        length(var.ngfw_syslog_config.server) > 0 &&
        length(var.ngfw_syslog_config.server) <= 253 &&
        !can(regex("[\\s<>&\"']", var.ngfw_syslog_config.server)) &&
        (
          can(cidrhost("${var.ngfw_syslog_config.server}/32", 0)) ||
          can(cidrhost("${var.ngfw_syslog_config.server}/128", 0)) ||
          (
            !can(regex("^[0-9.]+$", var.ngfw_syslog_config.server)) &&
            can(regex(
              join("", [
                "^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?",
                "(\\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$",
              ]),
              var.ngfw_syslog_config.server
            ))
          )
        ),
        false
      )
    )
    error_message = (
      "ngfw_syslog_config.server must be a valid IP address or FQDN."
    )
  }
  validation {
    condition = (
      var.ngfw_syslog_config == null
      ? true
      : (
        var.ngfw_syslog_config.port >= 1 &&
        var.ngfw_syslog_config.port <= 65535 &&
        floor(var.ngfw_syslog_config.port) == var.ngfw_syslog_config.port
      )
    )
    error_message = (
      "ngfw_syslog_config.port must be an integer between 1 and 65535."
    )
  }
  validation {
    condition = (
      var.ngfw_syslog_config == null
      ? true
      : contains(["SSL", "TCP"], var.ngfw_syslog_config.transport)
    )
    error_message = "ngfw_syslog_config.transport must be SSL or TCP."
  }
  validation {
    condition = (
      var.ngfw_syslog_config == null
      ? true
      : contains(["IETF", "BSD"], var.ngfw_syslog_config.format)
    )
    error_message = "ngfw_syslog_config.format must be IETF or BSD."
  }
  validation {
    condition = (
      var.ngfw_syslog_config == null
      ? true
      : can(regex("^LOG_[A-Z0-9]+$", var.ngfw_syslog_config.facility))
    )
    error_message = (
      "ngfw_syslog_config.facility must match ^LOG_[A-Z0-9]+$."
    )
  }
  validation {
    condition = (
      var.ngfw_syslog_config == null
      ? true
      : (
        can(regex(
          "^[A-Za-z0-9._-]+$",
          var.ngfw_syslog_config.profile_name
        )) &&
        length(var.ngfw_syslog_config.profile_name) <= 31
      )
    )
    error_message = (
      "ngfw_syslog_config.profile_name must be <= 31 valid PAN-OS chars."
    )
  }
  validation {
    condition = (
      var.ngfw_syslog_config == null
      ? true
      : contains(["RSA", "ECDSA"], var.ngfw_syslog_config.ca_cert_algorithm)
    )
    error_message = (
      "ngfw_syslog_config.ca_cert_algorithm must be RSA or ECDSA."
    )
  }
  validation {
    condition = (
      try(var.ngfw_syslog_config.ca_cert_secret, null) == null
      ? true
      : try(
        can(regex(
          "^[a-zA-Z0-9_-]{1,255}$",
          var.ngfw_syslog_config.ca_cert_secret.secret_id
        )) &&
        !strcontains(
          var.ngfw_syslog_config.ca_cert_secret.secret_id,
          "-----BEGIN"
        ),
        false
      )
    )
    error_message = (
      "ca_cert_secret.secret_id must be a Secret Manager ID, not inline PEM."
    )
  }
  validation {
    condition = (
      try(var.ngfw_syslog_config.ca_cert_secret.project_id, null) == null
      ? true
      : can(regex(
        "^[a-z][a-z0-9-]{4,28}[a-z0-9]$",
        var.ngfw_syslog_config.ca_cert_secret.project_id
      ))
    )
    error_message = (
      "ca_cert_secret.project_id must be null or a valid GCP project ID."
    )
  }
  validation {
    condition = (
      try(var.ngfw_syslog_config.ca_cert_secret.location, null) == null
      ? true
      : can(regex(
        "^[a-z]+-[a-z]+[0-9]+$",
        var.ngfw_syslog_config.ca_cert_secret.location
      ))
    )
    error_message = (
      "ca_cert_secret.location must be null or a valid GCP region."
    )
  }
  validation {
    condition = (
      try(var.ngfw_syslog_config.ca_cert_secret, null) == null
      ? true
      : can(regex(
        "^(latest|[1-9][0-9]*)$",
        var.ngfw_syslog_config.ca_cert_secret.version
      ))
    )
    error_message = (
      "ca_cert_secret.version must be latest or a positive integer string."
    )
  }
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
  description = "Path where providers and tfvars files for the following stages are written. Leave empty to disable."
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

variable "proxy_subnets" {
  description = "VPC proxy-only subnet CIDRs keyed by environment. Every key of envs_folders requires an entry matching either the lowercased or exact key so each environment spoke receives a proxy-only subnet in regions.primary."
  type        = map(string)
  default     = {}
  nullable    = false
  validation {
    condition = alltrue([
      for k in keys(var.envs_folders) : try(
        length(trimspace(coalesce(
          lookup(var.proxy_subnets, lower(k), null),
          lookup(var.proxy_subnets, k, null)
        ))) > 0,
        false
      )
    ])
    error_message = <<-EOT
      proxy_subnets needs a non-empty entry for every key of envs_folders
      matching either the lowercased or exact key.
    EOT
  }
}

variable "psa_ranges" {
  description = "IP ranges used for Private Service Access (e.g. CloudSQL) keyed by lowercase environment name (for example prod, int, test, or dev fallback)."
  type = map(list(object({
    deletion_policy  = optional(string)
    ranges           = map(string)
    labels           = optional(map(string), {})
    export_routes    = optional(bool, false)
    import_routes    = optional(bool, false)
    peered_domains   = optional(list(string), [])
    range_prefix     = optional(string)
    service_producer = optional(string, "servicenetworking.googleapis.com")
  })))
  nullable = false
  default  = {}
  validation {
    condition     = alltrue([for v in values(var.psa_ranges) : v != null])
    error_message = "Values in psa_ranges must be non-null lists."
  }
}

variable "psc_google_apis" {
  description = "Optional per-VPC Private Service Connect endpoints for Google APIs created in the landing hub VPC and environment spoke VPCs. Defaults Service Directory registration to regions.primary when service_directory_registration or its region is unset."
  type = object({
    enabled   = optional(bool, false)
    bundle    = optional(string, "vpc-sc")
    hub_ip    = optional(string, "10.255.255.1")
    spoke_ips = optional(map(string), {})
    service_directory_registration = optional(object({
      namespace = optional(string)
      region    = optional(string)
    }))
  })
  default  = {}
  nullable = false
  validation {
    condition     = contains(["all-apis", "vpc-sc"], var.psc_google_apis.bundle)
    error_message = "psc_google_apis.bundle must be all-apis or vpc-sc."
  }
  validation {
    condition = (
      can(cidrhost("${var.psc_google_apis.hub_ip}/32", 0)) &&
      alltrue([
        for _, ip in var.psc_google_apis.spoke_ips :
        can(cidrhost("${ip}/32", 0))
      ])
    )
    error_message = "psc_google_apis hub_ip and spoke_ips must be valid IPv4 addresses."
  }
  validation {
    condition = (
      !var.psc_google_apis.enabled ||
      length(distinct([
        for k in keys(var.envs_folders) :
        substr("psc${replace(lower(k), "/[^a-z0-9]/", "")}0", 0, 20)
      ])) == length(keys(var.envs_folders))
    )
    error_message = "psc_google_apis.enabled requires envs_folders keys to produce unique 20-character PSC forwarding rule names."
  }
}

variable "regime_mapping" {
  description = "Compliance regime shorthand mapping."
  type        = any
  default     = null
}

variable "regions" {
  description = "Region definitions. Inherited from 0-bootstrap outputs. Must be specified in bootstrap terraform.tfvars."
  type = object({
    primary = string
  })
  nullable = false
}

variable "service_accounts" {
  # tfdoc:variable:source 1-resman
  description = "Automation service accounts in name => email format."
  type = object({
    data-platform-dev    = string
    data-platform-prod   = string
    gke-dev              = string
    gke-prod             = string
    networking           = optional(string)
    networking-r         = optional(string)
    project-factory-dev  = string
    project-factory-prod = string
  })
  default = null
}

variable "spoke_project_iam" {
  description = "Additional authoritative IAM bindings for environment spoke host projects, keyed by environment name (for example dev or prod) and role."
  type        = map(map(list(string)))
  default     = {}
  nullable    = false
}

variable "subnets" {
  description = "VPC subnet configurations keyed by network name."
  type = map(list(object({
    name                             = string
    ip_cidr_range                    = string
    region                           = string
    description                      = optional(string)
    enable_private_access            = optional(bool, true)
    allow_subnet_cidr_routes_overlap = optional(bool)
    flow_logs_config = optional(object({
      aggregation_interval = optional(string)
      filter_expression    = optional(string)
      flow_sampling        = optional(number)
      metadata             = optional(string)
      metadata_fields      = optional(list(string))
    }))
    secondary_ip_ranges = optional(map(object({
      ip_cidr_range           = optional(string)
      reserved_internal_range = optional(string)
    })))
    iam    = optional(map(list(string)), {})
    tenant = optional(string)
  })))
  default  = {}
  nullable = false
  validation {
    condition = alltrue(flatten([
      for net in ["landing", "dmz", "mgmt"] : [
        for r in values(var.regions) :
        contains([
          for s in try(var.subnets[net], []) :
          s.region if s.name == "${net}-default"
        ], r)
      ]
    ]))
    error_message = "subnets.landing, dmz and mgmt need a <net>-default subnet in every region."
  }
  validation {
    condition = alltrue([
      for k in keys(var.envs_folders) :
      try([
        for s in var.subnets[lower(k)] : s if s.tenant != null
      ][0].region, null) == var.regions.primary
    ])
    error_message = "The first tenant subnet of each environment must be in regions.primary."
  }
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

variable "transit_mode" {
  description = "Spoke-to-landing transit mode: peering for classic VPC peering or ncc for Network Connectivity Center."
  type        = string
  default     = "peering"
  nullable    = false
  validation {
    condition     = contains(["peering", "ncc"], var.transit_mode)
    error_message = "transit_mode must be peering or ncc."
  }
}

# To get a list of available official image families, run:
# `gcloud compute images list --filter="family ~ vmseries" --project paloaltonetworksgcp-public --no-standard-images`

variable "vmseries_image" {
  description = "Optional VM-Series image family; set to null to filter by vmseries_image_name only. Overriding vmseries_image without also setting vmseries_image_name = null keeps vmseries-flex-byol-1120 in the image filter and produces an empty match for newer PAN-OS families."
  # GCP image family in paloaltonetworksgcp-public, such as vmseries-112 or a
  # license-specific family. Set to null to filter by vmseries_image_name only.
  default  = "vmseries-112"
  type     = string
  nullable = true
  validation {
    condition = (
      var.vmseries_image == null
      ? true
      : can(regex(
        "^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$",
        var.vmseries_image
      ))
    )
    error_message = (
      "vmseries_image must be null or a valid GCE image family name."
    )
  }
}

variable "vmseries_image_name" {
  description = "Optional exact VM-Series image name; null uses family only."
  # Exact GCP image name in paloaltonetworksgcp-public. Defaults to
  # vmseries-flex-byol-1120 to preserve BYOL licensing and avoid unexpected
  # NGFW replacement on existing deployments. Set to a newer BYOL image name
  # to upgrade PAN-OS, or set to null with a license-specific vmseries_image.
  default  = "vmseries-flex-byol-1120"
  type     = string
  nullable = true
  validation {
    condition = (
      var.vmseries_image_name == null
      ? true
      : can(regex(
        "^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$",
        var.vmseries_image_name
      ))
    )
    error_message = (
      "vmseries_image_name must be null or a valid GCE image name."
    )
  }
}
