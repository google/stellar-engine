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

# tfdoc:file:description Layer 0a multi-enclave folder, scoped VPC-SC policy, and handoff IAM delegation.

locals {
  _enclave_organization_resource = "organizations/${var.organization.id}"

  _enclave_scoped_access_policies = {
    for k, v in var.enclaves : k => v
    if v.scoped_access_policy != null
  }

  # Layer 0a bootstrap SAs do not hold Access Context Manager roles by default.
  # Grant additive policyAdmin/policyReader strictly when at least one enclave
  # configures a folder-scoped Access Policy so Layer 0a Pass 2 and CI/CD runs
  # can manage scoped policies without expanding single-enclave privileges.
  _enclave_acm_bootstrap_sa_bindings = (
    length(local._enclave_scoped_access_policies) == 0
    ? {}
    : {
      enclave_bootstrap_acm_policy_admin = {
        member = module.automation-tf-bootstrap-sa.iam_email
        role   = "roles/accesscontextmanager.policyAdmin"
      }
      enclave_bootstrap_r_acm_policy_reader = {
        member = module.automation-tf-bootstrap-r-sa.iam_email
        role   = "roles/accesscontextmanager.policyReader"
      }
    }
  )

  # Folder-scoped additive grants that do not conflict with Stage 0
  # module.root-folder-config[0] authoritative role management.
  _enclave_folder_iam_bindings_additive = {
    for k, v in var.enclaves : k => merge(
      v.org_handoff_grants.grant_folder_security_reviewer && v.enclave_service_accounts.bootstrap_ro != null ? {
        bootstrap_ro_security_reviewer = {
          member = v.enclave_service_accounts.bootstrap_ro
          role   = "roles/iam.securityReviewer"
        }
      } : {},
      v.org_handoff_grants.grant_folder_security_reviewer && v.enclave_service_accounts.resman_ro != null ? {
        resman_ro_security_reviewer = {
          member = v.enclave_service_accounts.resman_ro
          role   = "roles/iam.securityReviewer"
        }
      } : {},
      v.folder_iam_bindings_additive
    )
  }

  # Scoped AccessPolicy IAM bindings delegated strictly on each enclave policy
  # rather than at the organization root.
  _enclave_scoped_access_policy_iam_bindings = {
    for k, v in var.enclaves : k => (
      v.scoped_access_policy == null
      ? {}
      : merge(
        {
          for member in distinct(compact(concat(
            [v.enclave_service_accounts.security],
            v.scoped_access_policy.extra_admins
          ))) :
          "admin_${replace(member, "/[^a-zA-Z0-9_-]/", "_")}" => {
            member = member
            role   = v.scoped_access_policy.admin_role
          }
        },
        {
          for member in distinct(compact(concat(
            [v.enclave_service_accounts.security_ro],
            v.scoped_access_policy.extra_readers
          ))) :
          "reader_${replace(member, "/[^a-zA-Z0-9_-]/", "_")}" => {
            member = member
            role   = "roles/accesscontextmanager.policyReader"
          }
        }
      )
    )
  }

  # Roles managed authoritatively by Layer 0a's module.organization.iam
  # (roles/assuredworkloads.admin and roles/assuredworkloads.reader) must merge
  # into module.organization.iam rather than iam_bindings_additive so Terraform
  # never fights authoritative google_organization_iam_binding resources.
  _enclave_org_iam_authoritative_by_enclave = {
    for k, v in var.enclaves : k => merge(
      v.org_handoff_grants.grant_assured_workloads_admin && v.enclave_service_accounts.bootstrap != null ? {
        "roles/assuredworkloads.admin" = [v.enclave_service_accounts.bootstrap]
      } : {},
      length(compact([
        v.org_handoff_grants.grant_assured_workloads_reader ? v.enclave_service_accounts.bootstrap : null,
        v.org_handoff_grants.grant_assured_workloads_reader ? v.enclave_service_accounts.bootstrap_ro : null,
        ])) > 0 ? {
        "roles/assuredworkloads.reader" = distinct(compact([
          v.org_handoff_grants.grant_assured_workloads_reader ? v.enclave_service_accounts.bootstrap : null,
          v.org_handoff_grants.grant_assured_workloads_reader ? v.enclave_service_accounts.bootstrap_ro : null,
        ]))
      } : {}
    )
  }

  _enclave_org_iam_authoritative_entries = flatten([
    for _, roles in local._enclave_org_iam_authoritative_by_enclave : [
      for role, members in roles : [
        for member in members : {
          member = member
          role   = role
        }
      ]
    ]
  ])

  _enclave_org_iam_authoritative = {
    for role, members in {
      for entry in local._enclave_org_iam_authoritative_entries :
      entry.role => entry.member...
    } : role => distinct(members)
  }

  # Minimal additive organization-level handoff bindings required by GCP APIs
  # that only evaluate IAM at the organization resource.
  _enclave_org_iam_bindings_additive_by_enclave = {
    for k, v in var.enclaves : k => merge(
      v.org_handoff_grants.grant_org_policy_roles && v.enclave_service_accounts.bootstrap != null ? {
        bootstrap_orgpolicy_admin = {
          member = v.enclave_service_accounts.bootstrap
          role   = "roles/orgpolicy.policyAdmin"
        }
      } : {},
      v.org_handoff_grants.grant_org_policy_roles && v.enclave_service_accounts.resman != null ? {
        resman_orgpolicy_admin = {
          member = v.enclave_service_accounts.resman
          role   = "roles/orgpolicy.policyAdmin"
        }
      } : {},
      v.org_handoff_grants.grant_org_policy_roles && v.enclave_service_accounts.bootstrap_ro != null ? {
        bootstrap_ro_orgpolicy_viewer = {
          member = v.enclave_service_accounts.bootstrap_ro
          role   = "roles/orgpolicy.policyViewer"
        }
      } : {},
      v.org_handoff_grants.grant_org_policy_roles && v.enclave_service_accounts.resman_ro != null ? {
        resman_ro_orgpolicy_viewer = {
          member = v.enclave_service_accounts.resman_ro
          role   = "roles/orgpolicy.policyViewer"
        }
      } : {},
      v.org_handoff_grants.networking_lro_role != null && v.enclave_service_accounts.networking != null ? {
        networking_org_firewall_lro = {
          member = v.enclave_service_accounts.networking
          role   = v.org_handoff_grants.networking_lro_role
        }
      } : {},
      v.org_handoff_grants.grant_security_cloudasset_viewer && v.enclave_service_accounts.security != null ? {
        security_cloudasset_viewer = {
          member = v.enclave_service_accounts.security
          role   = "roles/cloudasset.viewer"
        }
      } : {}
    )
  }

  # Enclave IAM Deny role members are bound centrally in iam-deny.tf so all
  # org-scoped IAM Deny bindings stay in one place and deduplicate with
  # iam_deny_guardrails.additional_deny_*_members.
  _enclave_org_deny_admin_members = !var.deploy_org_resources.iam ? [] : distinct(compact([
    for _, v in var.enclaves :
    v.org_handoff_grants.grant_iam_deny_roles ? v.enclave_service_accounts.bootstrap : null
  ]))

  _enclave_org_deny_reviewer_members = !var.deploy_org_resources.iam ? [] : distinct(compact([
    for _, v in var.enclaves :
    v.org_handoff_grants.grant_iam_deny_roles ? v.enclave_service_accounts.bootstrap_ro : null
  ]))

  _enclave_org_iam_bindings_additive_grouped = {
    for binding in flatten([
      for _, bindings in local._enclave_org_iam_bindings_additive_by_enclave :
      values(bindings)
    ]) :
    "enclave:${binding.role}-${binding.member}" => binding...
  }

  _enclave_org_iam_bindings_additive = {
    for k, v in local._enclave_org_iam_bindings_additive_grouped : k => v[0]
  }

  # Additive roles/billing.user bindings for project-creating enclave SAs.
  # Defaults to Layer 0a's var.billing_account.id unless billing_account.no_iam
  # is true, or uses the enclave's explicit billing_account_id override.
  _enclave_effective_billing_account_ids = {
    for k, v in var.enclaves : k => (
      !v.org_handoff_grants.grant_billing_user
      ? null
      : (
        v.billing_account_id != null
        ? v.billing_account_id
        : (
          !var.billing_account.no_iam && var.billing_account.id != ""
          ? var.billing_account.id
          : null
        )
      )
    )
  }

  _enclave_billing_iam_bindings_by_enclave = {
    for k, v in var.enclaves : k => (
      local._enclave_effective_billing_account_ids[k] == null
      ? {}
      : {
        for member in distinct(compact(concat(
          [
            v.enclave_service_accounts.bootstrap,
            v.enclave_service_accounts.resman,
            v.enclave_service_accounts.networking,
            v.enclave_service_accounts.security,
          ],
          v.enclave_service_accounts.extra_billing_users
        ))) :
        "billing_user_${replace(member, "/[^a-zA-Z0-9_-]/", "_")}" => {
          billing_account_id = local._enclave_effective_billing_account_ids[k]
          member             = member
          role               = "roles/billing.user"
        }
      }
    )
  }

  _enclave_billing_iam_bindings_grouped = {
    for binding in flatten([
      for _, bindings in local._enclave_billing_iam_bindings_by_enclave :
      values(bindings)
    ]) :
    "${binding.billing_account_id}:${binding.member}" => binding...
  }

  _enclave_billing_iam_bindings = {
    for k, v in local._enclave_billing_iam_bindings_grouped : k => v[0]
  }
}

module "enclave-folders" {
  for_each      = var.enclaves
  source        = "../../../modules/folder"
  folder_create = each.value.enclave_folder.existing_folder_id == null
  id            = each.value.enclave_folder.existing_folder_id
  parent = (
    each.value.enclave_folder.existing_folder_id == null
    ? coalesce(each.value.enclave_folder.parent, local._enclave_organization_resource)
    : null
  )
  name = (
    each.value.enclave_folder.existing_folder_id == null
    ? each.value.enclave_folder.display_name
    : null
  )
  assured_workload_config = (
    each.value.enclave_folder.existing_folder_id == null &&
    each.value.enclave_folder.compliance_regime != "COMPLIANCE_REGIME_UNSPECIFIED"
    ? {
      compliance_regime               = each.value.enclave_folder.compliance_regime
      display_name                    = each.value.enclave_folder.display_name
      enable_sovereign_controls       = each.value.enclave_folder.enable_sovereign_controls
      labels                          = each.value.enclave_folder.labels
      location                        = lower(each.value.enclave_folder.location)
      organization                    = tostring(var.organization.id)
      violation_notifications_enabled = each.value.enclave_folder.violation_notifications_enabled
    }
    : null
  )
  iam_bindings_additive = local._enclave_folder_iam_bindings_additive[each.key]
  depends_on = [
    module.organization,
    module.organization-logging,
  ]
}

module "enclave-access-policies" {
  for_each      = local._enclave_scoped_access_policies
  source        = "../../../modules/vpc-sc"
  access_policy = each.value.scoped_access_policy.existing_policy_id
  access_policy_create = (
    each.value.scoped_access_policy.existing_policy_id != null
    ? null
    : {
      parent = local._enclave_organization_resource
      title  = each.value.scoped_access_policy.title
      scopes = [module.enclave-folders[each.key].id]
    }
  )
  iam_bindings_additive = local._enclave_scoped_access_policy_iam_bindings[each.key]
  depends_on            = [module.organization]
}
