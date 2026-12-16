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

# tfdoc:file:description Lightweight tenant resources.


locals {
  _tenant_base_folder_iam = {
    for k, _ in local.tenant_envs : k => {
      "roles/cloudasset.owner"               = [module.tenant-core-sa[k].iam_email]
      "roles/compute.xpnAdmin"               = [module.tenant-core-sa[k].iam_email]
      "roles/logging.admin"                  = [module.tenant-core-sa[k].iam_email]
      "roles/owner"                          = [module.tenant-core-sa[k].iam_email]
      "roles/resourcemanager.folderAdmin"    = [module.tenant-core-sa[k].iam_email]
      "roles/resourcemanager.projectCreator" = [module.tenant-core-sa[k].iam_email]
      "roles/resourcemanager.tagUser"        = [module.tenant-core-sa[k].iam_email]
      "roles/viewer"                         = local.tenant_iam[k]
    }
  }
  _tenant_custom_folder_roles = distinct(concat(
    var.tenants_config.top_folder_roles,
    var.tenants_config.core_folder_roles,
    var.tenants_config.tenant_folder_roles
  ))
  _tenant_folder_iam = {
    for k, base in local._tenant_base_folder_iam : k => merge(
      {
        for role in local._tenant_custom_folder_roles :
        role => local.tenant_iam[k]
      },
      {
        for role, principals in base : role => distinct(concat(
          principals,
          contains(local._tenant_custom_folder_roles, role) ? local.tenant_iam[k] : []
        ))
      }
    )
  }
  tenant_iam = {
    for k, v in local.tenant_envs : k => [
      v.tenant_info.admin_principal,
      module.tenant-self-iac-sa[k].iam_email
    ]
  }
  gcs_locations = {
    for k, v in var.tenants :
    k => coalesce(try(v.locations.gcs, null), var.regions.primary)
  }
  # Built from inputs, not module outputs, to avoid a dependency cycle with the
  # buckets, which depend on the teardown grant below.
  _tenant_self_iac_bucket_names = {
    for k, _ in local.tenant_envs : k => [
      "${var.prefix}-${lower("${k}-iac-outputs-0")}",
      "${var.prefix}-${lower("${k}-iac-0")}",
    ]
  }
  tenant_envs = merge([for e, _ in var.envs_folders : {
    for t, v in var.tenants : "${e}-${t}" => {
      env         = e
      tenant      = t
      tenant_info = v
    }
    }
  ]...)
  # Verified against https://cloud.google.com/iam/docs/deny-permissions-support.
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
  # KMS IAM and metadata updates split into a companion rule so environment
  # automation SAs can wire CMEK without gaining key-destruction authority.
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
      title       = "tagged_sa_impersonation_scope"
      description = "Restricts service account impersonation on tagged resources."
      expression = format(
        "resource.matchTag('%s', '%s')",
        var.iam_deny_guardrails.sa_impersonation_tag.key,
        var.iam_deny_guardrails.sa_impersonation_tag.value
      )
    }
  )
  _tenant_deny_env_operator_exceptions = {
    for k, v in local.tenant_envs : k => distinct(concat(
      var.iam_deny_guardrails.exception_principals,
      lookup(var.iam_deny_guardrails.env_exception_principals, v.env, []),
      lookup(
        var.iam_deny_guardrails.env_exception_principals,
        lower(v.env),
        []
      )
    ))
  }
  _tenant_deny_base_exceptions = {
    for k, v in local.tenant_envs : k => distinct(concat(
      [
        for sa in compact([
          var.automation.service_accounts.resman,
          module.tenant-core-sa[k].email,
        ]) : "principal://iam.googleapis.com/projects/-/serviceAccounts/${sa}"
      ],
      local._tenant_deny_env_operator_exceptions[k]
    ))
  }
  # Map all non-prod environments (Dev, Int, Test, etc.) to *-dev-sa and Prod
  # strictly to *-prod-sa, matching Stage 1 automation SA conventions.
  _tenant_deny_gke_exceptions = {
    for k, v in local.tenant_envs : k => distinct(concat(
      local._tenant_deny_base_exceptions[k],
      [
        for sa in compact([
          (
            lower(v.env) != "prod"
            ? try(module.branch-gke-dev-sa[0].email, null)
            : null
          ),
          (
            lower(v.env) == "prod"
            ? try(module.branch-gke-prod-sa[0].email, null)
            : null
          ),
        ]) : "principal://iam.googleapis.com/projects/-/serviceAccounts/${sa}"
      ]
    ))
  }
  _tenant_deny_automation_static_exceptions = {
    for k, v in local.tenant_envs : k => distinct(concat(
      local._tenant_deny_base_exceptions[k],
      [
        for sa in compact([
          module.tenant-self-iac-sa[k].email,
          (
            lower(v.env) != "prod"
            ? try(module.branch-dp-dev-sa[0].email, null)
            : null
          ),
          (
            lower(v.env) == "prod"
            ? try(module.branch-dp-prod-sa[0].email, null)
            : null
          ),
          (
            lower(v.env) != "prod"
            ? try(module.branch-gcve-dev-sa[0].email, null)
            : null
          ),
          (
            lower(v.env) == "prod"
            ? try(module.branch-gcve-prod-sa[0].email, null)
            : null
          ),
          (
            lower(v.env) != "prod"
            ? try(module.branch-gke-dev-sa[0].email, null)
            : null
          ),
          (
            lower(v.env) == "prod"
            ? try(module.branch-gke-prod-sa[0].email, null)
            : null
          ),
          (
            lower(v.env) != "prod"
            ? try(module.branch-pf-dev-sa[0].email, null)
            : null
          ),
          (
            lower(v.env) == "prod"
            ? try(module.branch-pf-prod-sa[0].email, null)
            : null
          ),
        ]) : "principal://iam.googleapis.com/projects/-/serviceAccounts/${sa}"
      ]
    ))
  }
  _tenant_deny_service_agent_set = {
    for k, _ in local.tenant_envs : k => join("/", [
      "principalSet://cloudresourcemanager.googleapis.com",
      "${module.tenant-top-folders[k].id}/type/ServiceAgent",
    ])
  }
  _tenant_deny_automation_exceptions = {
    for k, _ in local.tenant_envs : k => distinct(concat(
      local._tenant_deny_automation_static_exceptions[k],
      [local._tenant_deny_service_agent_set[k]]
    ))
  }
  # Exempt platform-owned automation SAs (resman, networking, security,
  # env-matched project-factory, tenant-core-sa), folder service agents, and
  # explicit platform-boundary or operator exceptions. Intentionally excludes
  # tenant-self-iac-sa and read-only plan SAs.
  _tenant_deny_platform_boundary_static_exceptions = {
    for k, v in local.tenant_envs : k => distinct(concat(
      local._tenant_deny_base_exceptions[k],
      var.iam_deny_guardrails.platform_boundary_exception_principals,
      [
        for sa in compact([
          module.branch-network-sa.email,
          module.branch-security-sa.email,
          (
            lower(v.env) != "prod"
            ? try(module.branch-pf-dev-sa[0].email, null)
            : null
          ),
          (
            lower(v.env) == "prod"
            ? try(module.branch-pf-prod-sa[0].email, null)
            : null
          ),
        ]) : "principal://iam.googleapis.com/projects/-/serviceAccounts/${sa}"
      ]
    ))
  }
  _tenant_deny_platform_boundary_exceptions = {
    for k, _ in local.tenant_envs : k => distinct(concat(
      local._tenant_deny_platform_boundary_static_exceptions[k],
      [local._tenant_deny_service_agent_set[k]]
    ))
  }
  _tenant_enabled_deny_rules = {
    for k, _ in local.tenant_envs : k => concat(
      !var.iam_deny_guardrails.kms_key_destruction ? [] : [{
        description       = "Blocks KMS key version destruction, disabling, and deletion."
        denied_principals = tolist(["principalSet://goog/public:all"])
        denied_permissions = tolist(
          local._tenant_kms_destruction_denied_permissions
        )
        denial_condition     = local._tenant_null_denial_condition
        exception_principals = tolist(local._tenant_deny_base_exceptions[k])
      }],
      !var.iam_deny_guardrails.kms_iam_lockdown ? [] : [{
        description        = "Restricts KMS key and keyring IAM and metadata updates to authorized automation."
        denied_principals  = tolist(["principalSet://goog/public:all"])
        denied_permissions = tolist(local._tenant_kms_iam_denied_permissions)
        denial_condition   = local._tenant_null_denial_condition
        exception_principals = tolist(
          local._tenant_deny_automation_exceptions[k]
        )
      }],
      !var.iam_deny_guardrails.tenant_gke_fleet_registration ? [] : [{
        description       = "Blocks GKE Hub fleet and membership mutations in tenant folders."
        denied_principals = tolist(["principalSet://goog/public:all"])
        denied_permissions = tolist(
          local._tenant_gke_fleet_denied_permissions
        )
        denial_condition     = local._tenant_null_denial_condition
        exception_principals = tolist(local._tenant_deny_gke_exceptions[k])
      }],
      !var.iam_deny_guardrails.sa_impersonation_lockdown ? [] : [{
        description       = "Blocks service account actAs, token minting, key creation, and IAM changes."
        denied_principals = tolist(["principalSet://goog/public:all"])
        denied_permissions = tolist(
          local._tenant_sa_impersonation_denied_permissions
        )
        denial_condition = local._tenant_sa_impersonation_condition
        exception_principals = tolist(
          local._tenant_deny_automation_exceptions[k]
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
          local._tenant_deny_platform_boundary_exceptions[k]
        )
      }]
    )
  }
  _tenant_iam_deny_policies = {
    for k, rules in local._tenant_enabled_deny_rules : k => (
      !var.iam_deny_guardrails.enabled || length(rules) == 0
      ? {}
      : {
        tenant-baseline-lockdown = {
          display_name = "Tenant folder IAM Deny baseline guardrails"
          rules        = rules
        }
      }
    )
  }
}

# Tenant folders (top, core, self)
module "tenant-top-folders" {
  source   = "../../../modules/folder"
  for_each = local.tenant_envs
  parent   = module.branch-envs-folders[each.value.env].id
  name     = "Project ${each.value.tenant} ${each.value.env}"
  iam_by_principals = contains(local._tenant_custom_folder_roles, "roles/browser") ? {} : {
    (each.value.tenant_info.admin_principal) = ["roles/browser"]
  }
  factories_config = {
    org_policies = local.folder_org_policy_paths.tenants[each.key]
  }
  org_policies = local.folder_tenant_org_policies[each.value.tenant]
}

module "tenant-top-folders-iam" {
  source            = "../../../modules/folder"
  for_each          = local.tenant_envs
  id                = module.tenant-top-folders[each.key].id
  folder_create     = false
  tag_bindings      = null
  iam               = local._tenant_folder_iam[each.key]
  iam_deny_policies = local._tenant_iam_deny_policies[each.key]
}

removed {
  from = module.tenant-core-folders-iam
  lifecycle {
    destroy = false
  }
}

removed {
  from = module.tenant-self-folders-iam
  lifecycle {
    destroy = false
  }
}

# Tenant IaC resources (core)

module "tenant-core-sa" {
  source      = "../../../modules/iam-service-account"
  for_each    = local.tenant_envs
  project_id  = var.automation.project_id
  name        = lower("tn-${each.key}-prod-0")
  description = "Terraform service account for tenant ${each.key}."
  prefix      = var.prefix
  iam_project_roles = {
    (var.automation.project_id) = ["roles/serviceusage.serviceUsageConsumer"]
  }
}

module "tenant-core-gcs" {
  source        = "../../../modules/gcs"
  for_each      = local.tenant_envs
  project_id    = var.automation.project_id
  name          = lower("tn-${each.key}-0")
  prefix        = var.prefix
  versioning    = true
  force_destroy = var.force_destroy
  location      = local.gcs_locations[each.value.tenant]
  storage_class = (
    length(split("-", local.gcs_locations[each.value.tenant])) < 2
    ? "MULTI_REGIONAL"
    : "REGIONAL"
  )
  encryption_key = module.tenant-project-keys[each.key].key_ids["gcs"]
  depends_on     = [module.tenant-project-keys, google_kms_crypto_key_iam_member.tenant_kms]
  iam = merge(
    local.state_bucket_legacy_object_roles,
    local.state_bucket_managers,
    {
      "roles/storage.objectAdmin" = [
        module.tenant-core-sa[each.key].iam_email,
      ]
    }
  )
}

# Tenant IaC project and resources (self)
module "tenant-self-iac-projects" {
  source   = "../../../modules/project"
  for_each = local.tenant_envs
  providers = {
    google      = google.billing
    google-beta = google-beta.billing
  }
  billing_account = (
    each.value.tenant_info.billing_account != null
    ? each.value.tenant_info.billing_account
    : var.billing_account.id
  )
  name   = lower("${each.key}-iac-core-0")
  parent = module.tenant-top-folders[each.key].id
  prefix = var.prefix
  factories_config = {
    org_policies = "${var.factories_config.org_policies}/${lower("${each.key}-iac-core-0")}"
  }
  iam_by_principals = {
    (each.value.tenant_info.admin_principal) = [
      "roles/iam.serviceAccountAdmin",
      "roles/iam.serviceAccountTokenCreator",
      "roles/iam.workloadIdentityPoolAdmin"
    ]
  }
  iam = {
    # Expected that the service account will have owner permissions on the project it
    # creates this role will be removed during stage 3 when sa-lockdown-runs.
    # This iam simply reaffirms the permissions resman should already have.
    "roles/owner" = [
      "serviceAccount:${var.automation.service_accounts.resman}"
    ]
    # Grant getIamPolicy without project-wide object read so resman-r cannot
    # read tenant tfstate buckets in this project.
    "roles/iam.securityReviewer" = [
      "serviceAccount:${var.automation.service_accounts.resman-r}"
    ]
    "roles/viewer" = [
      "serviceAccount:${var.automation.service_accounts.resman-r}"
    ]
  }
  services = [
    "accesscontextmanager.googleapis.com",
    "bigquery.googleapis.com",
    "bigqueryreservation.googleapis.com",
    "bigquerystorage.googleapis.com",
    "billingbudgets.googleapis.com",
    "cloudbilling.googleapis.com",
    "cloudbuild.googleapis.com",
    "cloudkms.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "container.googleapis.com",
    "compute.googleapis.com",
    "container.googleapis.com",
    "essentialcontacts.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "orgpolicy.googleapis.com",
    "pubsub.googleapis.com",
    "servicenetworking.googleapis.com",
    "serviceusage.googleapis.com",
    "stackdriver.googleapis.com",
    "storage-component.googleapis.com",
    "storage.googleapis.com",
    "sts.googleapis.com"
  ]
}

module "tenant-self-iac-gcs-outputs" {
  source     = "../../../modules/gcs"
  for_each   = local.tenant_envs
  project_id = module.tenant-self-iac-projects[each.key].project_id
  location   = local.gcs_locations[each.value.tenant]
  storage_class = (
    length(split("-", local.gcs_locations[each.value.tenant])) < 2
    ? "MULTI_REGIONAL"
    : "REGIONAL"
  )
  name          = "${each.key}-iac-outputs-0"
  prefix        = var.prefix
  versioning    = true
  force_destroy = var.force_destroy
  iam = merge(
    local.state_bucket_legacy_object_roles,
    local.state_bucket_managers,
    {
      "roles/storage.objectAdmin" = [
        module.tenant-core-sa[each.key].iam_email,
        "serviceAccount:${var.automation.service_accounts.resman}",
      ]
      "roles/storage.objectViewer" = [
        "serviceAccount:${var.automation.service_accounts.resman-r}",
      ]
    }
  )
  encryption_key = module.tenant-project-keys[each.key].key_ids["gcs"]
  depends_on = [
    module.tenant-project-keys,
    google_kms_crypto_key_iam_member.tenant_kms,
    google_project_iam_member.tenant_self_iac_bucket_teardown,
  ]

}

module "tenant-self-iac-gcs-states" {
  source     = "../../../modules/gcs"
  for_each   = local.tenant_envs
  project_id = module.tenant-self-iac-projects[each.key].project_id
  location   = local.gcs_locations[each.value.tenant]
  storage_class = (
    length(split("-", local.gcs_locations[each.value.tenant])) < 2
    ? "MULTI_REGIONAL"
    : "REGIONAL"
  )
  name          = "${each.key}-iac-0"
  prefix        = var.prefix
  versioning    = true
  force_destroy = var.force_destroy
  # Close legacy convenience roles while preserving additive roles/storage.admin
  # granted to tenant-self-iac-sa via iam_storage_roles.
  iam = merge(
    local.state_bucket_legacy_object_roles,
    local.state_bucket_managers
  )
  encryption_key = module.tenant-project-keys[each.key].key_ids["gcs"]
  depends_on = [
    module.tenant-project-keys,
    google_kms_crypto_key_iam_member.tenant_kms,
    google_project_iam_member.tenant_self_iac_bucket_teardown,
  ]
}

# Resman reaches the two buckets above only through their own bucket IAM
# (legacyBucketOwner, objectAdmin), which destroy removes before the bucket.
# The basic owner role grants no storage.buckets.get, IAM policy or object
# permissions, so destroy then fails with 403. This project-level grant holds
# the teardown subset of legacyBucketOwner (no storage.objects.get), is scoped
# to these buckets, and is destroyed after them through depends_on above.
resource "google_project_iam_custom_role" "tenant_self_iac_bucket_teardown" {
  for_each    = local.tenant_envs
  project     = module.tenant-self-iac-projects[each.key].project_id
  role_id     = "tenantIacBucketTeardown"
  title       = "Tenant IaC bucket teardown"
  description = "Lets Stage 1 destroy the tenant IaC buckets after their bucket IAM is removed."
  permissions = [
    "storage.buckets.delete",
    "storage.buckets.get",
    "storage.buckets.getIamPolicy",
    "storage.buckets.setIamPolicy",
    "storage.objects.delete",
    "storage.objects.list",
  ]
}

resource "google_project_iam_member" "tenant_self_iac_bucket_teardown" {
  for_each = local.tenant_envs
  project  = module.tenant-self-iac-projects[each.key].project_id
  role     = google_project_iam_custom_role.tenant_self_iac_bucket_teardown[each.key].id
  member   = "serviceAccount:${var.automation.service_accounts.resman}"
  condition {
    title       = "tenant_iac_buckets"
    description = "Tenant IaC outputs and state buckets and their objects."
    expression = join(" || ", flatten([
      for b in local._tenant_self_iac_bucket_names[each.key] : [
        "resource.name == 'projects/_/buckets/${b}'",
        "resource.name.startsWith('projects/_/buckets/${b}/')",
      ]
    ]))
  }
}

module "tenant-self-iac-sa" {
  source      = "../../../modules/iam-service-account"
  for_each    = local.tenant_envs
  project_id  = module.tenant-self-iac-projects[each.key].project_id
  name        = lower("${each.key}-iac-0")
  description = "Terraform automation service account."
  prefix      = var.prefix
  iam_storage_roles = {
    (module.tenant-self-iac-gcs-outputs[each.key].name) = [
      "roles/storage.admin"
    ]
    (module.tenant-self-iac-gcs-states[each.key].name) = [
      "roles/storage.admin"
    ]
  }
}

# Tenant main project and resources (self)
module "tenant-self-main-projects" {
  source   = "../../../modules/project"
  for_each = local.tenant_envs
  providers = {
    google      = google.billing
    google-beta = google-beta.billing
  }
  billing_account = (
    each.value.tenant_info.billing_account != null
    ? each.value.tenant_info.billing_account
    : var.billing_account.id
  )
  name   = lower("${each.key}-main-0")
  parent = module.tenant-top-folders[each.key].id
  prefix = var.prefix
  factories_config = {
    org_policies = "${var.factories_config.org_policies}/${lower("${each.key}-main-0")}"
  }
  iam_by_principals = {
    (each.value.tenant_info.admin_principal) = [
      "roles/iam.serviceAccountAdmin",
      "roles/iam.serviceAccountTokenCreator",
      "roles/iam.workloadIdentityPoolAdmin"
    ]
  }
  iam = {
    # Expected that the service account will have owner permissions on the project it
    # creates this role will be removed during stage 3 when sa-lockdown-runs.
    # This iam simply reaffirms the permissions resman should already have.
    "roles/owner" = [
      "serviceAccount:${var.automation.service_accounts.resman}"
    ]
    # Grant getIamPolicy without project-wide object read so resman-r cannot
    # read tenant storage buckets in this project.
    "roles/iam.securityReviewer" = [
      "serviceAccount:${var.automation.service_accounts.resman-r}"
    ]
    "roles/viewer" = [
      "serviceAccount:${var.automation.service_accounts.resman-r}"
    ]
  }
  compute_metadata = {
    google-compute-default-region = var.regions.primary
    google-compute-default-zone   = "${var.regions.primary}-b" # There always seems to be a -b zone
  }
  services = [
    "accesscontextmanager.googleapis.com",
    "bigquery.googleapis.com",
    "bigqueryreservation.googleapis.com",
    "bigquerystorage.googleapis.com",
    "billingbudgets.googleapis.com",
    "cloudbilling.googleapis.com",
    "cloudbuild.googleapis.com",
    "cloudkms.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "container.googleapis.com",
    "compute.googleapis.com",
    "container.googleapis.com",
    "essentialcontacts.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "orgpolicy.googleapis.com",
    "pubsub.googleapis.com",
    "servicenetworking.googleapis.com",
    "serviceusage.googleapis.com",
    "stackdriver.googleapis.com",
    "storage-component.googleapis.com",
    "storage.googleapis.com",
    "sts.googleapis.com"
  ]
}

#added for key and bucket provisioning
resource "time_sleep" "tenant_project_iam_propagation_delay" {
  create_duration = "30s"

  depends_on = [
    module.tenant-self-iac-projects,
    module.tenant-self-main-projects
  ]
}

