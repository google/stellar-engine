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

# tfdoc:file:description Organization-level IAM.

locals {
  essential_contacts = (
    var.essential_contacts == null
    ? {}
    : try(
      { for k, v in tomap(var.essential_contacts) : k => tolist(v) },
      tostring(var.essential_contacts) == "" ? {} : { (tostring(var.essential_contacts)) = ["ALL"] }
    )
  )
  # reassemble logical bindings into the formats expected by the module
  _iam_bindings = merge(
    local.iam_domain_bindings,
    local.iam_sa_bindings,
    local.iam_user_bootstrap_bindings,
    {
      for k, v in local.iam_principal_bindings : k => {
        authoritative = []
        additive      = v.additive
      }
    }
  )
  _iam_bindings_auth = flatten([
    for member, data in local._iam_bindings : [
      for role in data.authoritative : {
        member = member
        role   = role
      }
    ]
  ])
  _iam_bindings_add = flatten([
    for member, data in local._iam_bindings : [
      for role in data.additive : {
        member = member
        role   = role
      }
    ]
  ])
  # tflint-ignore: terraform_unused_declarations
  drs_domains = concat(var.organization.customer_id == null ? [] : [var.organization.customer_id],
    var.org_policies_config.constraints.allowed_policy_member_domains
  )
  drs_tag_name = "${var.organization.id}/${var.org_policies_config.tag_name}"

  # intermediate values before we merge in what comes from the checklist
  _iam_principals = {
    for k, v in local.iam_principal_bindings : k => v.authoritative
  }
  _iam = merge(
    {
      for r in local.iam_delete_roles : r => []
    },
    {
      for b in local._iam_bindings_auth : b.role => b.member...
    }
  )
  _iam_bindings_additive = {
    for b in local._iam_bindings_add : "${b.role}-${b.member}" => {
      member = b.member
      role   = b.role
    }
  }
  # final values combining all sources
  iam_principals = {
    for k, v in local._iam_principals : k => distinct(concat(
      v,
      try(local.checklist.iam_principals[k], [])
    ))
  }
  iam = {
    for k, v in local._iam : k => distinct(concat(
      v,
      try(local.checklist.iam[k].authoritative, [])
    ))
  }
  iam_bindings_additive = merge(
    local._iam_bindings_additive,
    {
      for k, v in try(local.checklist.iam_bindings, {}) :
      v.key => v if lookup(local._iam_bindings_additive, v.key, null) == null
    }
  )
  # compute authoritative and additive roles for use by add-ons (checklist, etc.)
  iam_roles_authoritative = distinct(concat(
    flatten(values(local._iam_principals)),
    keys(local._iam)
  ))

  _sod_custom_roles_path = "${path.module}/data/custom-roles-sod"
  _sod_custom_roles_raw = (
    var.deploy_org_resources.custom_roles && var.enable_tenant_sod_roles
    ? {
      for f in try(fileset(local._sod_custom_roles_path, "*.yaml"), []) :
      replace(f, ".yaml", "") => yamldecode(
        file("${local._sod_custom_roles_path}/${f}")
      )
    }
    : {}
  )
  _sod_custom_roles = {
    for k, v in local._sod_custom_roles_raw :
    k => {
      name        = lookup(v, "name", k)
      title       = try(v.title, null)
      description = try(v.description, null)
      stage       = try(v.stage, null)
      permissions = v["includedPermissions"]
    }
  }
  _org_policy_factory_path = pathexpand(coalesce(var.factories_config.org_policy, "-"))
  # Some of the org policies require templating to construct, they have been moved to data/custom-org-policies
  # load org policy yaml files from a subdirectory
  _org_policies_raw = merge(concat(
    [
      for f in try(fileset(local._org_policy_factory_path, "*.yaml"), []) :
      yamldecode(file("${local._org_policy_factory_path}/${f}"))
    ],
    [
      for f in try(fileset("./data/org-policies/", "*_policy.yaml"), []) :
      yamldecode(file("./data/org-policies/${f}"))
    ],
    [
      for f in try(fileset("./data/custom-org-policies/", "*_policy.yaml"), []) :
      yamldecode(templatefile("./data/custom-org-policies/${f}", {
        # NOTE:
        # If there are more variables need to be substituted, put them
        # into a separate yaml file or map, use the following line to
        # loop throught them. For list values use yamlencode() function.
        # for k, v in local.common_settings : k => v
        organization_id : var.organization.id
        domain_name : var.organization.domain
        customer_id : var.organization.customer_id
        drs_tag_name : local.drs_tag_name
        allowed_domains : var.org_policies_config.constraints.allowed_policy_member_domains
        allowed_vpc_peering_producers : var.org_policies_config.constraints.allowed_vpc_peering_producers
        regime : var.assured_workloads.regime
      }))
    ]
  )...)
  # formalize the policies
  org_policies = {
    for k, v in local._org_policies_raw :
    k => {
      inherit_from_parent = try(v.inherit_from_parent, null)
      reset               = try(v.reset, null)
      rules = [
        for r in try(v.rules, []) : {
          allow = can(r.allow) ? {
            all    = try(r.allow.all, null)
            values = try(r.allow.values, null)
          } : null
          deny = can(r.deny) ? {
            all    = try(r.deny.all, null)
            values = try(r.deny.values, null)
          } : null
          enforce = try(r.enforce, null)
          parameters = (
            try(r.parameters, null) != null
            ? try(tostring(r.parameters), jsonencode(r.parameters))
            : null
          )
          condition = can(r.condition) ? {
            description = try(r.condition.description, null)
            expression  = try(r.condition.expression, null)
            location    = try(r.condition.location, null)
            title       = try(r.condition.title, null)
          } : null
        }
      ]
    }
  }
  # Policy files load through yamldecode() without templating, so a pack
  # placeholder such as <ORGANIZATION_ID> would reach the API verbatim.
  _org_policy_placeholder_keys = sort([
    for k, v in local.org_policies : k
    if anytrue([
      for s in flatten([
        for r in try(v.rules, []) : concat(
          try(r.allow.values[*], []),
          try(r.deny.values[*], []),
          try([r.condition.expression], []),
        )
      ]) : can(regex("<[A-Z][A-Z0-9_]*>", s))
    ])
  ])
}

# Fail the plan when a loaded org policy still carries a template placeholder.
resource "terraform_data" "org_policy_placeholder_validation" {
  lifecycle {
    precondition {
      condition = length(local._org_policy_placeholder_keys) == 0
      error_message = join(" ", [
        "Org policy rule values or condition expressions contain an",
        "unreplaced <PLACEHOLDER>; copy the pack and replace it first:",
        "${join(", ", local._org_policy_placeholder_keys)}.",
      ])
    }
  }
}

# TODO: add a check block to ensure our custom roles exist in the factory files

# import org policy constraints enabled by default in new orgs since February 2024
import {
  for_each = (
    var.deploy_org_resources.org_policies && var.org_policies_config.import_defaults && var.bootstrap_user == null
    ? toset([
      # source: https://cloud.google.com/resource-manager/docs/secure-by-default-organizations#organization_policies_enforced_on_organization_resources
      # listed in the order as on page
      "iam.managed.disableServiceAccountKeyCreation",
      "iam.managed.disableServiceAccountKeyUpload",
      "iam.managed.preventPrivilegedBasicRolesForDefaultServiceAccounts",
      # "iam.automaticIamGrantsForDefaultServiceAccounts",
      "iam.allowedPolicyMemberDomains",
      "essentialcontacts.managed.allowedContactDomains",
      "storage.uniformBucketLevelAccess",
      # "compute.setNewProjectDefaultToZonalDNSOnly",
      "compute.managed.restrictProtocolForwardingCreationForTypes", # not confirmed that this is live, but listed on webpage
    ]) : toset([])
  )
  id = "organizations/${var.organization.id}/policies/${each.key}"
  to = module.organization.google_org_policy_policy.default[each.key]
}

moved {
  from = module.organization-logging
  to   = module.organization-logging[0]
}

module "organization-logging" {
  count = var.deploy_org_resources.logging_settings ? 1 : 0
  # Preconfigure organization-wide logging settings to ensure project
  # log buckets (_Default, _Required) are created in the location
  # specified by local.locations.logging. This separate
  # organization-block prevents circular dependencies with later
  # project creation. The Stage 0 folders inherit these settings, so they
  # set none of their own: under Assured Workloads regimes that enforce
  # CMEK for Logging, folder settings without a KMS key fail.
  source          = "../../../modules/organization"
  organization_id = "organizations/${var.organization.id}"
  logging_settings = {
    storage_location = local.locations.logging
  }
}

resource "google_assured_workloads_workload" "primary" {
  count = (
    var.assured_workloads.existing_folder_id == null &&
    var.assured_workloads.regime != "COMPLIANCE_REGIME_UNSPECIFIED"
    ? 1 : 0
  )
  compliance_regime            = var.assured_workloads.regime
  display_name                 = local.enclave_display_name
  location                     = lower(var.assured_workloads.location)
  organization                 = var.organization.id
  provisioned_resources_parent = local._aw_parent
  billing_account = (
    var.billing_account.id != null && var.billing_account.id != ""
    ? "billingAccounts/${var.billing_account.id}"
    : null
  )
  resource_settings {
    display_name  = local.enclave_display_name
    resource_type = "CONSUMER_FOLDER"
  }

  violation_notifications_enabled = true
  depends_on                      = [module.organization-logging]
  lifecycle {
    create_before_destroy = true
    # The API never returns these input-only fields, so an imported workload
    # would otherwise plan a replacement.
    ignore_changes = [
      billing_account,
      provisioned_resources_parent,
      resource_settings
    ]
  }
}

module "no-compliance-folder" {
  count = (
    var.assured_workloads.existing_folder_id == null &&
    var.assured_workloads.regime == "COMPLIANCE_REGIME_UNSPECIFIED"
    ? 1 : 0
  )
  source     = "../../../modules/folder"
  parent     = local._no_compliance_folder_parent
  name       = local.enclave_display_name
  depends_on = [module.organization-logging]
}

locals {
  _aw_parent = var.assured_workloads.provisioned_resources_parent
  _no_compliance_folder_parent = coalesce(
    local._aw_parent != "" ? local._aw_parent : null,
    "organizations/${var.organization.id}"
  )
  enclave_display_name = (
    var.env == "prod"
    ? "StellarEngine-${var.prefix}"
    : "StellarEngine-${local.prefix}"
  )
  _aw_workload_resources = (
    length(google_assured_workloads_workload.primary) > 0
    ? google_assured_workloads_workload.primary[0].resources
    : []
  )
  assured_workload_folder = (
    var.assured_workloads.existing_folder_id != null
    ? var.assured_workloads.existing_folder_id
    : (
      var.assured_workloads.regime != "COMPLIANCE_REGIME_UNSPECIFIED"
      ? try(
        format("folders/%s", one([
          for r in local._aw_workload_resources :
          r.resource_id if r.resource_type == "CONSUMER_FOLDER"
        ])),
        "folders/${local._aw_workload_resources[0].resource_id}"
      )
      : try(module.no-compliance-folder[0].folder.id, null)
    )
  )
  # Assured Workloads creates and monitors regime-specific baseline list and
  # boolean policies on enclave folders. Load the selected regime's file under
  # data/assured-workloads/<regime>.yaml (falling back to _default.yaml) so
  # folder-mode applies do not collide with or overwrite them.
  _aw_regime_key = trimprefix(
    lower(var.assured_workloads.regime),
    "data_boundary_for_"
  )
  _aw_regime_file = format(
    "%s/data/assured-workloads/%s.yaml",
    path.module,
    local._aw_regime_key
  )
  aw_managed_policies = (
    var.assured_workloads.regime == "COMPLIANCE_REGIME_UNSPECIFIED"
    ? []
    : coalesce(
      try(
        yamldecode(file(
          can(regex("^[a-z0-9][a-z0-9_]*$", local._aw_regime_key)) &&
          fileexists(local._aw_regime_file)
          ? local._aw_regime_file
          : "${path.module}/data/assured-workloads/_default.yaml"
        )).managed_policies,
        []
      ),
      []
    )
  )
  deploy_org_policy_custom_constraints = coalesce(
    var.deploy_org_resources.org_policy_custom_constraints,
    var.deploy_org_resources.org_policies
  )
  enforce_folder_custom_constraints = (
    local.deploy_org_policy_custom_constraints ||
    var.org_policies_config.enforce_custom_constraints_on_folder
  )
  _root_folder_org_policies = {
    for k, v in local.org_policies : k => v
    if(
      local.enforce_folder_custom_constraints ||
      !startswith(trimprefix(k, "dry_run:"), "custom.")
    ) &&
    !contains(local.org_only_policies, trimprefix(k, "dry_run:")) &&
    !contains(local.aw_managed_policies, trimprefix(k, "dry_run:"))
  }
  _delegated_tenant_network_admin_roles = (
    contains(keys(local.custom_roles), "tenant_network_admin")
    ? [local.custom_roles["tenant_network_admin"]]
    : []
  )
  _org_iam_admin_role = (
    contains(keys(local.custom_roles), "organization_iam_admin")
    ? local.custom_roles["organization_iam_admin"]
    : "roles/resourcemanager.organizationAdmin"
  )
  _root_folder_custom_role_bindings = merge(
    contains(keys(local.custom_roles), "organization_admin_viewer") ? {
      sa_bootstrap_r_org_admin_viewer = {
        member = module.automation-tf-bootstrap-r-sa.iam_email
        role   = local.custom_roles["organization_admin_viewer"]
      }
      sa_resman_r_org_admin_viewer = {
        member = module.automation-tf-resman-r-sa.iam_email
        role   = local.custom_roles["organization_admin_viewer"]
      }
    } : {},
    contains(keys(local.custom_roles), "tag_viewer") ? {
      sa_bootstrap_r_tag_viewer = {
        member = module.automation-tf-bootstrap-r-sa.iam_email
        role   = local.custom_roles["tag_viewer"]
      }
      sa_resman_r_tag_viewer = {
        member = module.automation-tf-resman-r-sa.iam_email
        role   = local.custom_roles["tag_viewer"]
      }
    } : {}
  )
  custom_roles = (
    var.deploy_org_resources.custom_roles
    ? merge(
      module.organization.custom_role_id,
      {
        for k, v in google_organization_iam_custom_role.sod :
        k => format(
          "organizations/%s/roles/%s",
          var.organization.id,
          local._sod_custom_roles[k].name
        )
      }
    )
    : var.existing_custom_roles
  )
  deploy_root_folder_config = (
    !var.deploy_org_resources.iam ||
    !var.deploy_org_resources.logging_sinks ||
    !var.deploy_org_resources.org_policies
  )
  _folder_iam_delegated_roles = concat(
    [
      "roles/cloudasset.viewer",
      "roles/compute.orgFirewallPolicyAdmin",
      "roles/compute.xpnAdmin",
      "roles/resourcemanager.folderViewer",
    ],
    local._delegated_tenant_network_admin_roles
  )
  org_only_policies = [
    "resourcemanager.accessBoundaries",
  ]
  org_only_roles = [
    "roles/accesscontextmanager.policyAdmin",
    "roles/assuredworkloads.admin",
    "roles/axt.admin",
    "roles/billing.admin",
    "roles/billing.costsManager",
    "roles/billing.creator",
    "roles/billing.user",
    "roles/billing.viewer",
    "roles/cloudsupport.admin",
    "roles/compute.osLoginExternalUser",
    "roles/iam.denyAdmin",
    "roles/iam.denyReviewer",
    "roles/iam.organizationRoleAdmin",
    "roles/iam.organizationRoleViewer",
    "roles/iam.workforcePoolAdmin",
    "roles/orgpolicy.policyAdmin",
    "roles/orgpolicy.policyViewer",
    "roles/resourcemanager.organizationAdmin",
  ]
  _root_folder_iam_bindings_additive = (
    var.deploy_org_resources.iam
    ? {}
    : merge(
      {
        for k, v in merge(
          local.iam_bindings_additive,
          var.iam_bindings_additive
        ) : k => v if !contains(local.org_only_roles, v.role)
      },
      local._root_folder_custom_role_bindings
    )
  )
}

module "branch-common-services-folder" {
  source     = "../../../modules/folder"
  parent     = local.assured_workload_folder
  name       = "${lookup(var.regime_mapping, var.assured_workloads.regime, var.assured_workloads.regime)} Common Services"
  depends_on = [module.organization-logging]
}


resource "google_organization_iam_custom_role" "sod" {
  for_each    = local._sod_custom_roles
  org_id      = tostring(var.organization.id)
  role_id     = each.value.name
  title       = coalesce(each.value.title, "Custom role ${each.value.name}")
  description = coalesce(each.value.description, "Terraform-managed.")
  stage       = each.value.stage
  permissions = each.value.permissions
  lifecycle {
    # Fail the plan when var.custom_roles or factories_config.custom_roles
    # reuses an SoD map key or role_id, instead of silently overwriting the
    # exported custom_roles entry or failing the apply with AlreadyExists.
    precondition {
      condition = !contains(
        keys(module.organization.custom_role_id), each.key
      )
      error_message = join(" ", [
        "SoD custom role key ${each.key} is already defined by custom_roles",
        "or factories_config.custom_roles; rename or remove that role.",
      ])
    }
    precondition {
      condition = !contains(
        values(module.organization.custom_role_id),
        "organizations/${var.organization.id}/roles/${each.value.name}"
      )
      error_message = join(" ", [
        "SoD custom role_id ${each.value.name} is already defined by",
        "custom_roles or factories_config.custom_roles; rename or remove",
        "that role.",
      ])
    }
  }
}

module "organization" {
  source          = "../../../modules/organization-se"
  organization_id = "organizations/${var.organization.id}"
  prefix          = var.prefix
  iam_by_principals = !var.deploy_org_resources.iam ? {} : {
    for k in distinct(concat(keys(local.iam_principals), keys(var.iam_by_principals))) :
    k => distinct(concat(
      try(local.iam_principals[k], []),
      try(var.iam_by_principals[k], [])
    ))
  }
  # machine (service accounts) IAM bindings
  iam = !var.deploy_org_resources.iam ? {} : {
    for k in distinct(concat(
      keys(local.iam),
      keys(var.iam),
      keys(local._enclave_org_iam_authoritative)
      )) : k => distinct(concat(
      lookup(local.iam, k, []),
      lookup(var.iam, k, []),
      lookup(local._enclave_org_iam_authoritative, k, [])
    ))
  }
  # additive bindings, used for roles co-managed by different stages
  iam_bindings_additive = !var.deploy_org_resources.iam ? {} : merge(
    local.iam_bindings_additive,
    local._enclave_acm_bootstrap_sa_bindings,
    local._enclave_org_iam_bindings_additive,
    var.iam_bindings_additive
  )
  # delegated role grant for resource manager service account
  iam_bindings = !var.deploy_org_resources.iam ? {} : merge(
    {
      organization_iam_admin_conditional = {
        members = [module.automation-tf-resman-sa.iam_email]
        role    = local._org_iam_admin_role
        condition = {
          expression = format(
            "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly([%s])",
            join(",", formatlist("'%s'", concat(
              [
                "roles/accesscontextmanager.policyAdmin",
                "roles/cloudasset.viewer",
                "roles/compute.orgFirewallPolicyAdmin",
                "roles/compute.xpnAdmin",
                "roles/orgpolicy.policyAdmin",
                "roles/orgpolicy.policyViewer",
                "roles/resourcemanager.organizationViewer",
              ],
              local._delegated_tenant_network_admin_roles
            )))
          )
          title       = "automation_sa_delegated_grants"
          description = "Automation service account delegated grants."
        }
      }
    },
    local.billing_mode != "org" ? {} : {
      organization_billing_conditional = {
        members = [module.automation-tf-resman-sa.iam_email]
        role    = local._org_iam_admin_role
        condition = {
          expression = format(
            "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly([%s])",
            join(",", formatlist("'%s'", [
              "roles/billing.admin",
              "roles/billing.costsManager",
              "roles/billing.user",
            ]))
          )
          title       = "automation_sa_delegated_grants"
          description = "Automation service account delegated grants."
        }
      }
    }
  )
  contacts = (
    !var.deploy_org_resources.iam || var.bootstrap_user != null
    ? {}
    : local.essential_contacts
  )
  context = {
    condition_vars = {
      root_node = var.organization.id
    }
  }
  custom_roles = (
    var.deploy_org_resources.custom_roles
    ? { for k, v in var.custom_roles : k => { permissions = v } }
    : {}
  )
  factories_config = {
    custom_roles = var.deploy_org_resources.custom_roles ? var.factories_config.custom_roles : null
    org_policies = (
      !var.deploy_org_resources.org_policies || var.bootstrap_user != null
      ? null
      : var.factories_config.org_policy
    )
    org_policy_custom_constraints = (
      local.deploy_org_policy_custom_constraints
      ? "./data/custom-constraint-policies/"
      : null
    )
  }
  logging_sinks = (
    var.deploy_org_resources.logging_sinks ? local.all_logging_sinks : {}
  )
  org_policies = (
    !var.deploy_org_resources.org_policies || var.bootstrap_user != null
    ? null
    : local.org_policies
  )

}

module "root-folder-config" {
  count         = local.deploy_root_folder_config ? 1 : 0
  source        = "../../../modules/folder"
  folder_create = false
  id            = local.assured_workload_folder
  contacts      = var.deploy_org_resources.iam || var.bootstrap_user != null ? {} : local.essential_contacts
  iam_by_principals = var.deploy_org_resources.iam ? {} : {
    for k in distinct(concat(keys(local.iam_principals), keys(var.iam_by_principals))) :
    k => [
      for role in distinct(concat(
        try(local.iam_principals[k], []),
        try(var.iam_by_principals[k], [])
      )) : role if !contains(local.org_only_roles, role)
    ]
  }
  iam = var.deploy_org_resources.iam ? {} : {
    for k, v in merge(
      {
        for k, v in local.iam : k => distinct(concat(v, lookup(var.iam, k, [])))
      },
      {
        for k, v in var.iam : k => v if lookup(local.iam, k, null) == null
      }
    ) : k => v if !contains(local.org_only_roles, k)
  }
  iam_bindings_additive = local._root_folder_iam_bindings_additive
  iam_bindings = var.deploy_org_resources.iam ? {} : {
    folder_iam_admin_conditional = {
      members = [module.automation-tf-resman-sa.iam_email]
      role    = "roles/resourcemanager.folderIamAdmin"
      condition = {
        expression = format(
          "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly([%s])",
          join(",", formatlist("'%s'", local._folder_iam_delegated_roles))
        )
        title       = "automation_sa_delegated_grants"
        description = "Automation service account delegated grants."
      }
    }
  }
  logging_sinks = (
    var.deploy_org_resources.logging_sinks ? {} : local.all_logging_sinks
  )
  org_policies = (
    var.deploy_org_resources.org_policies || var.bootstrap_user != null
    ? null
    : local._root_folder_org_policies
  )
  depends_on = [module.organization]
}
