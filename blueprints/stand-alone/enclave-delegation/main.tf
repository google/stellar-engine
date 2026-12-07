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

locals {
  _create_folder = var.enclave_folder.existing_folder_id == null
  _create_aw_folder = (
    local._create_folder &&
    var.enclave_folder.compliance_regime != "COMPLIANCE_REGIME_UNSPECIFIED"
  )
  _organization_resource = "organizations/${var.organization_id}"
  _folder_parent = coalesce(
    var.enclave_folder.parent,
    local._organization_resource
  )

  # Folder-scoped additive grants that do not conflict with Stage 0
  # module.root-folder-config[0] authoritative role management.
  _folder_iam_bindings_additive = merge(
    var.org_handoff_grants.grant_folder_security_reviewer && var.enclave_service_accounts.bootstrap_ro != null ? {
      bootstrap_ro_security_reviewer = {
        member = var.enclave_service_accounts.bootstrap_ro
        role   = "roles/iam.securityReviewer"
      }
    } : {},
    var.org_handoff_grants.grant_folder_security_reviewer && var.enclave_service_accounts.resman_ro != null ? {
      resman_ro_security_reviewer = {
        member = var.enclave_service_accounts.resman_ro
        role   = "roles/iam.securityReviewer"
      }
    } : {},
    var.folder_iam_bindings_additive
  )

  # Scoped AccessPolicy IAM bindings delegated strictly on the enclave policy
  # rather than at the organization root.
  _scoped_policy_admins = var.scoped_access_policy == null ? [] : distinct(compact(concat(
    [var.enclave_service_accounts.security],
    var.scoped_access_policy.extra_admins
  )))
  _scoped_policy_readers = var.scoped_access_policy == null ? [] : distinct(compact(concat(
    [var.enclave_service_accounts.security_ro],
    var.scoped_access_policy.extra_readers
  )))
  _scoped_access_policy_iam_bindings_additive = var.scoped_access_policy == null ? {} : merge(
    {
      for member in local._scoped_policy_admins :
      "admin_${replace(member, "/[^a-zA-Z0-9_-]/", "_")}" => {
        member = member
        role   = var.scoped_access_policy.admin_role
      }
    },
    {
      for member in local._scoped_policy_readers :
      "reader_${replace(member, "/[^a-zA-Z0-9_-]/", "_")}" => {
        member = member
        role   = "roles/accesscontextmanager.policyReader"
      }
    }
  )

  # Minimal additive organization-level handoff bindings required by GCP APIs
  # that only evaluate IAM at the organization resource.
  _org_iam_bindings_additive = merge(
    var.org_handoff_grants.grant_org_policy_roles && var.enclave_service_accounts.bootstrap != null ? {
      bootstrap_orgpolicy_admin = {
        member = var.enclave_service_accounts.bootstrap
        role   = "roles/orgpolicy.policyAdmin"
      }
    } : {},
    var.org_handoff_grants.grant_org_policy_roles && var.enclave_service_accounts.resman != null ? {
      resman_orgpolicy_admin = {
        member = var.enclave_service_accounts.resman
        role   = "roles/orgpolicy.policyAdmin"
      }
    } : {},
    var.org_handoff_grants.grant_org_policy_roles && var.enclave_service_accounts.bootstrap_ro != null ? {
      bootstrap_ro_orgpolicy_viewer = {
        member = var.enclave_service_accounts.bootstrap_ro
        role   = "roles/orgpolicy.policyViewer"
      }
    } : {},
    var.org_handoff_grants.grant_org_policy_roles && var.enclave_service_accounts.resman_ro != null ? {
      resman_ro_orgpolicy_viewer = {
        member = var.enclave_service_accounts.resman_ro
        role   = "roles/orgpolicy.policyViewer"
      }
    } : {},
    var.org_handoff_grants.grant_assured_workloads_admin && var.enclave_service_accounts.bootstrap != null ? {
      bootstrap_aw_admin = {
        member = var.enclave_service_accounts.bootstrap
        role   = "roles/assuredworkloads.admin"
      }
    } : {},
    var.org_handoff_grants.grant_assured_workloads_reader && var.enclave_service_accounts.bootstrap != null ? {
      bootstrap_aw_reader = {
        member = var.enclave_service_accounts.bootstrap
        role   = "roles/assuredworkloads.reader"
      }
    } : {},
    var.org_handoff_grants.grant_assured_workloads_reader && var.enclave_service_accounts.bootstrap_ro != null ? {
      bootstrap_ro_aw_reader = {
        member = var.enclave_service_accounts.bootstrap_ro
        role   = "roles/assuredworkloads.reader"
      }
    } : {},
    var.org_handoff_grants.networking_lro_role != null && var.enclave_service_accounts.networking != null ? {
      networking_org_firewall_lro = {
        member = var.enclave_service_accounts.networking
        role   = var.org_handoff_grants.networking_lro_role
      }
    } : {},
    var.org_handoff_grants.grant_security_cloudasset_viewer && var.enclave_service_accounts.security != null ? {
      security_cloudasset_viewer = {
        member = var.enclave_service_accounts.security
        role   = "roles/cloudasset.viewer"
      }
    } : {},
    var.org_handoff_grants.grant_iam_deny_roles && var.enclave_service_accounts.bootstrap != null ? {
      bootstrap_iam_deny_admin = {
        member = var.enclave_service_accounts.bootstrap
        role   = "roles/iam.denyAdmin"
      }
    } : {},
    var.org_handoff_grants.grant_iam_deny_roles && var.enclave_service_accounts.bootstrap_ro != null ? {
      bootstrap_ro_iam_deny_reviewer = {
        member = var.enclave_service_accounts.bootstrap_ro
        role   = "roles/iam.denyReviewer"
      }
    } : {}
  )

  # Additive roles/billing.user bindings for project-creating enclave SAs.
  _billing_user_members = distinct(compact(concat(
    [
      var.enclave_service_accounts.bootstrap,
      var.enclave_service_accounts.resman,
      var.enclave_service_accounts.networking,
      var.enclave_service_accounts.security,
    ],
    var.enclave_service_accounts.extra_billing_users
  )))
  _billing_iam_bindings_additive = var.billing_account_id == null ? {} : {
    for member in local._billing_user_members :
    "billing_user_${replace(member, "/[^a-zA-Z0-9_-]/", "_")}" => {
      member = member
      role   = "roles/billing.user"
    }
  }
}

module "enclave-folder" {
  source        = "../../../modules/folder"
  folder_create = local._create_folder
  id            = var.enclave_folder.existing_folder_id
  parent        = local._create_folder ? local._folder_parent : null
  name          = local._create_folder ? var.enclave_folder.display_name : null
  assured_workload_config = local._create_aw_folder ? {
    compliance_regime               = var.enclave_folder.compliance_regime
    display_name                    = var.enclave_folder.display_name
    enable_sovereign_controls       = var.enclave_folder.enable_sovereign_controls
    labels                          = var.enclave_folder.labels
    location                        = lower(var.enclave_folder.location)
    organization                    = var.organization_id
    violation_notifications_enabled = var.enclave_folder.violation_notifications_enabled
  } : null
  iam_bindings_additive = local._folder_iam_bindings_additive
}

module "scoped-access-policy" {
  count         = var.scoped_access_policy != null ? 1 : 0
  source        = "../../../modules/vpc-sc"
  access_policy = var.scoped_access_policy.existing_policy_id
  access_policy_create = (
    var.scoped_access_policy.existing_policy_id != null
    ? null
    : {
      parent = local._organization_resource
      title  = var.scoped_access_policy.title
      scopes = [module.enclave-folder.id]
    }
  )
  iam_bindings_additive = local._scoped_access_policy_iam_bindings_additive
}

module "org-handoff-iam" {
  count                 = length(local._org_iam_bindings_additive) > 0 ? 1 : 0
  source                = "../../../modules/organization-se"
  organization_id       = local._organization_resource
  iam_bindings_additive = local._org_iam_bindings_additive
}

module "billing-handoff-iam" {
  count                 = var.billing_account_id != null && length(local._billing_iam_bindings_additive) > 0 ? 1 : 0
  source                = "../../../modules/billing-account"
  id                    = var.billing_account_id
  iam_bindings_additive = local._billing_iam_bindings_additive
}
