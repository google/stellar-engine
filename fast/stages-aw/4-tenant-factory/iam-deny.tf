/**
 * Copyright 2026 Google LLC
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

# tfdoc:file:description Opt-in tenant folder IAM v2 Deny guardrails.

locals {
  # Verified against:
  # https://cloud.google.com/iam/docs/deny-permissions-support
  _tenant_gke_fleet_denied_permissions = [
    "gkehub.googleapis.com/features.create",
    "gkehub.googleapis.com/features.delete",
    "gkehub.googleapis.com/features.setIamPolicy",
    "gkehub.googleapis.com/features.update",
    "gkehub.googleapis.com/fleet.create",
    "gkehub.googleapis.com/fleet.delete",
    "gkehub.googleapis.com/fleet.update",
    "gkehub.googleapis.com/gateway.delete",
    "gkehub.googleapis.com/gateway.patch",
    "gkehub.googleapis.com/gateway.post",
    "gkehub.googleapis.com/gateway.put",
    "gkehub.googleapis.com/membershipbindings.create",
    "gkehub.googleapis.com/membershipbindings.delete",
    "gkehub.googleapis.com/membershipbindings.update",
    "gkehub.googleapis.com/membershipfeatures.create",
    "gkehub.googleapis.com/membershipfeatures.delete",
    "gkehub.googleapis.com/membershipfeatures.update",
    "gkehub.googleapis.com/memberships.create",
    "gkehub.googleapis.com/memberships.delete",
    "gkehub.googleapis.com/memberships.generateConnectManifest",
    "gkehub.googleapis.com/memberships.setIamPolicy",
    "gkehub.googleapis.com/memberships.update",
    "gkehub.googleapis.com/namespaces.create",
    "gkehub.googleapis.com/namespaces.delete",
    "gkehub.googleapis.com/namespaces.update",
    "gkehub.googleapis.com/rbacrolebindings.create",
    "gkehub.googleapis.com/rbacrolebindings.delete",
    "gkehub.googleapis.com/rbacrolebindings.update",
    "gkehub.googleapis.com/scopes.create",
    "gkehub.googleapis.com/scopes.delete",
    "gkehub.googleapis.com/scopes.setIamPolicy",
    "gkehub.googleapis.com/scopes.update",
  ]
  # Irreversible destructive and key-disable KMS operations.
  _tenant_kms_destruction_denied_permissions = [
    "cloudkms.googleapis.com/cryptoKeyVersions.delete",
    "cloudkms.googleapis.com/cryptoKeyVersions.destroy",
    "cloudkms.googleapis.com/cryptoKeyVersions.update",
    "cloudkms.googleapis.com/cryptoKeys.delete",
    "cloudkms.googleapis.com/keyRings.delete",
  ]
  # KMS IAM and metadata updates split into a companion rule so automation
  # service agents can wire CMEK without gaining key-destruction authority.
  _tenant_kms_iam_denied_permissions = [
    "cloudkms.googleapis.com/cryptoKeys.setIamPolicy",
    "cloudkms.googleapis.com/cryptoKeys.update",
    "cloudkms.googleapis.com/keyRings.setIamPolicy",
  ]
  _tenant_sa_impersonation_denied_permissions = [
    "iam.googleapis.com/serviceAccountKeys.create",
    "iam.googleapis.com/serviceAccounts.actAs",
    "iam.googleapis.com/serviceAccounts.getAccessToken",
    "iam.googleapis.com/serviceAccounts.getOpenIdToken",
    "iam.googleapis.com/serviceAccounts.implicitDelegation",
    "iam.googleapis.com/serviceAccounts.setIamPolicy",
    "iam.googleapis.com/serviceAccounts.signBlob",
    "iam.googleapis.com/serviceAccounts.signJwt",
  ]
  # Verified against:
  # https://cloud.google.com/iam/docs/deny-permissions-support
  # Cloud Billing API permissions (cloudbilling.googleapis.com/*) are not
  # supported by IAM Deny v2; project billing linkage is enforced via the
  # Resource Manager BillingAssignment permissions below. Project-level
  # setIamPolicy is intentionally omitted so tenants retain workload IAM.
  _tenant_platform_boundary_denied_permissions = [
    "cloudresourcemanager.googleapis.com/folders.create",
    "cloudresourcemanager.googleapis.com/folders.delete",
    "cloudresourcemanager.googleapis.com/folders.move",
    "cloudresourcemanager.googleapis.com/folders.setIamPolicy",
    "cloudresourcemanager.googleapis.com/folders.undelete",
    "cloudresourcemanager.googleapis.com/folders.update",
    "cloudresourcemanager.googleapis.com/projects.create",
    "cloudresourcemanager.googleapis.com/projects.createBillingAssignment",
    "cloudresourcemanager.googleapis.com/projects.delete",
    "cloudresourcemanager.googleapis.com/projects.deleteBillingAssignment",
    "cloudresourcemanager.googleapis.com/projects.move",
    "cloudresourcemanager.googleapis.com/projects.undelete",
    "cloudresourcemanager.googleapis.com/projects.update",
    "cloudresourcemanager.googleapis.com/projects.updateLiens",
    "iam.googleapis.com/workloadIdentityPoolProviderKeys.create",
    "iam.googleapis.com/workloadIdentityPoolProviderKeys.delete",
    "iam.googleapis.com/workloadIdentityPoolProviderKeys.undelete",
    "iam.googleapis.com/workloadIdentityPoolProviders.create",
    "iam.googleapis.com/workloadIdentityPoolProviders.delete",
    "iam.googleapis.com/workloadIdentityPoolProviders.undelete",
    "iam.googleapis.com/workloadIdentityPoolProviders.update",
    "iam.googleapis.com/workloadIdentityPools.create",
    "iam.googleapis.com/workloadIdentityPools.delete",
    "iam.googleapis.com/workloadIdentityPools.setIamPolicy",
    "iam.googleapis.com/workloadIdentityPools.undelete",
    "iam.googleapis.com/workloadIdentityPools.update",
    "networkconnectivity.googleapis.com/groups.acceptSpoke",
    "networkconnectivity.googleapis.com/groups.rejectSpoke",
    "networkconnectivity.googleapis.com/groups.setIamPolicy",
    "networkconnectivity.googleapis.com/hubs.create",
    "networkconnectivity.googleapis.com/hubs.delete",
    "networkconnectivity.googleapis.com/hubs.setIamPolicy",
    "networkconnectivity.googleapis.com/hubs.update",
    "networkconnectivity.googleapis.com/spokes.create",
    "networkconnectivity.googleapis.com/spokes.delete",
    "networkconnectivity.googleapis.com/spokes.setIamPolicy",
    "networkconnectivity.googleapis.com/spokes.update",
    "orgpolicy.googleapis.com/policies.create",
    "orgpolicy.googleapis.com/policies.delete",
    "orgpolicy.googleapis.com/policies.update",
    "orgpolicy.googleapis.com/policy.set",
    "serviceusage.googleapis.com/consumerpolicy.update",
    "serviceusage.googleapis.com/services.disable",
    "serviceusage.googleapis.com/services.enable",
  ]
  _tenant_null_denial_condition = (
    true
    ? null
    : {
      title       = ""
      description = ""
      expression  = ""
    }
  )
  _tenant_sa_impersonation_condition = (
    var.iam_deny_guardrails.sa_impersonation_tag == null
    ? local._tenant_null_denial_condition
    : {
      title = "tagged_sa_impersonation_scope"
      description = (
        "Restricts service account impersonation on tagged resources."
      )
      expression = format(
        "resource.matchTag('%s', '%s')",
        var.iam_deny_guardrails.sa_impersonation_tag.key,
        var.iam_deny_guardrails.sa_impersonation_tag.value
      )
    }
  )
  _tenant_deny_stage_sa_principals = [
    for sa in compact([
      try(trimspace(var.iam_deny_guardrails.stage_service_account), null),
    ]) : "principal://iam.googleapis.com/projects/-/serviceAccounts/${sa}"
  ]
  _tenant_deny_env_operator_exceptions = {
    for tk, tv in local.tenants : tk => distinct(concat(
      [
        for p in var.iam_deny_guardrails.exception_principals : trimspace(p)
      ],
      flatten([
        for ek, principals in(
          var.iam_deny_guardrails.env_exception_principals
          ) : [
          for p in principals : trimspace(p)
        ]
        if lower(ek) == lower(tv.environment)
      ])
    ))
  }
  # Exempt Stage 4 runner SA and configured operator exceptions. Tenant
  # automation rw and ro SAs are intentionally excluded from all default
  # exemptions so compromised tenant runners cannot bypass folder guardrails.
  _tenant_deny_base_exceptions = {
    for tk, _ in local.tenants : tk => distinct(concat(
      local._tenant_deny_stage_sa_principals,
      local._tenant_deny_env_operator_exceptions[tk]
    ))
  }
  _tenant_deny_folder_numbers = {
    for tk, _ in local.tenants : tk => trimprefix(
      module.project-factory.folder_ids[tk],
      "folders/"
    )
  }
  _tenant_deny_parents_encoded = {
    for tk, folder_num in local._tenant_deny_folder_numbers :
    tk => urlencode(
      "cloudresourcemanager.googleapis.com/folders/${folder_num}"
    )
  }
  _tenant_deny_service_agent_set = {
    for tk, folder_num in local._tenant_deny_folder_numbers : tk => join(
      "/",
      [
        "principalSet://cloudresourcemanager.googleapis.com/folders",
        "${folder_num}/type/ServiceAgent",
      ]
    )
  }
  _tenant_deny_automation_exceptions = {
    for tk, _ in local.tenants : tk => distinct(concat(
      local._tenant_deny_base_exceptions[tk],
      [local._tenant_deny_service_agent_set[tk]]
    ))
  }
  _tenant_deny_platform_boundary_static_exceptions = {
    for tk, _ in local.tenants : tk => distinct(concat(
      local._tenant_deny_base_exceptions[tk],
      [
        for p in(
          var.iam_deny_guardrails.platform_boundary_exception_principals
        ) : trimspace(p)
      ]
    ))
  }
  _tenant_deny_platform_boundary_exceptions = {
    for tk, _ in local.tenants : tk => distinct(concat(
      local._tenant_deny_platform_boundary_static_exceptions[tk],
      [local._tenant_deny_service_agent_set[tk]]
    ))
  }
  _tenant_has_any_deny_rule = (
    var.iam_deny_guardrails.kms_key_destruction ||
    var.iam_deny_guardrails.kms_iam_lockdown ||
    var.iam_deny_guardrails.tenant_gke_fleet_registration ||
    var.iam_deny_guardrails.sa_impersonation_lockdown ||
    var.iam_deny_guardrails.tenant_platform_boundary
  )
  _tenant_enabled_deny_rules = {
    for tk, _ in local.tenants : tk => concat(
      !var.iam_deny_guardrails.kms_key_destruction ? [] : [{
        description = join(" ", [
          "Blocks KMS key version destruction, disabling,",
          "and deletion.",
        ])
        denied_principals = tolist(["principalSet://goog/public:all"])
        denied_permissions = tolist(
          local._tenant_kms_destruction_denied_permissions
        )
        denial_condition     = local._tenant_null_denial_condition
        exception_principals = tolist(local._tenant_deny_base_exceptions[tk])
      }],
      !var.iam_deny_guardrails.kms_iam_lockdown ? [] : [{
        description = join(" ", [
          "Restricts KMS key and keyring IAM and metadata updates",
          "to authorized automation.",
        ])
        denied_principals = tolist(["principalSet://goog/public:all"])
        denied_permissions = tolist(
          local._tenant_kms_iam_denied_permissions
        )
        denial_condition = local._tenant_null_denial_condition
        exception_principals = tolist(
          local._tenant_deny_automation_exceptions[tk]
        )
      }],
      !var.iam_deny_guardrails.tenant_gke_fleet_registration ? [] : [{
        description = join(" ", [
          "Blocks GKE Hub fleet and membership mutations",
          "in tenant folders.",
        ])
        denied_principals = tolist(["principalSet://goog/public:all"])
        denied_permissions = tolist(
          local._tenant_gke_fleet_denied_permissions
        )
        denial_condition     = local._tenant_null_denial_condition
        exception_principals = tolist(local._tenant_deny_base_exceptions[tk])
      }],
      !var.iam_deny_guardrails.sa_impersonation_lockdown ? [] : [{
        description = join(" ", [
          "Blocks service account actAs, token minting,",
          "key creation, and IAM changes.",
        ])
        denied_principals = tolist(["principalSet://goog/public:all"])
        denied_permissions = tolist(
          local._tenant_sa_impersonation_denied_permissions
        )
        denial_condition = local._tenant_sa_impersonation_condition
        exception_principals = tolist(
          local._tenant_deny_automation_exceptions[tk]
        )
      }],
      !var.iam_deny_guardrails.tenant_platform_boundary ? [] : [{
        description = join(" ", [
          "Blocks platform-owned API, lifecycle, billing, NCC, org policy,",
          "and WIF pool mutations in tenant folders.",
        ])
        denied_principals = tolist(["principalSet://goog/public:all"])
        denied_permissions = tolist(
          local._tenant_platform_boundary_denied_permissions
        )
        denial_condition = local._tenant_null_denial_condition
        exception_principals = tolist(
          local._tenant_deny_platform_boundary_exceptions[tk]
        )
      }]
    )
  }
  _tenant_iam_deny_policies = (
    !var.iam_deny_guardrails.enabled || !local._tenant_has_any_deny_rule
    ? {}
    : {
      for tk, rules in local._tenant_enabled_deny_rules : tk => {
        display_name = "Tenant folder IAM Deny baseline guardrails"
        rules        = rules
      }
    }
  )
}

# Declare google_iam_deny_policy directly because modules/project-factory does
# not expose iam_deny_policies on var.folders and modules/folder does not
# output deny policy IDs.
resource "google_iam_deny_policy" "tenant_baseline_lockdown" {
  for_each     = local._tenant_iam_deny_policies
  parent       = local._tenant_deny_parents_encoded[each.key]
  name         = "tenant-baseline-lockdown"
  display_name = each.value.display_name
  dynamic "rules" {
    for_each = each.value.rules
    iterator = rule
    content {
      description = rule.value.description
      deny_rule {
        denied_principals    = rule.value.denied_principals
        denied_permissions   = rule.value.denied_permissions
        exception_principals = rule.value.exception_principals
        dynamic "denial_condition" {
          for_each = rule.value.denial_condition == null ? [] : [1]
          content {
            description = rule.value.denial_condition.description
            expression  = rule.value.denial_condition.expression
            title       = rule.value.denial_condition.title
          }
        }
      }
    }
  }
  depends_on = [
    module.project-factory,
    terraform_data.tenant_validation,
  ]
}
