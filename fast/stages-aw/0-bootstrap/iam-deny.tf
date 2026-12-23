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

# tfdoc:file:description Opt-in platform IAM v2 Deny guardrails and org-level IAM Deny roles.

locals {
  # Verified against https://cloud.google.com/iam/docs/deny-permissions-support.
  # Blocks Cloud Logging sink, bucket, exclusion, link, view, and log deletion
  # or tampering on scope=platform resources while preserving log ingestion and
  # read-only auditing (NIST SP 800-53 AU-9).
  _platform_logging_denied_permissions = [
    "logging.googleapis.com/buckets.createTagBinding",
    "logging.googleapis.com/buckets.delete",
    "logging.googleapis.com/buckets.deleteTagBinding",
    "logging.googleapis.com/buckets.update",
    "logging.googleapis.com/exclusions.create",
    "logging.googleapis.com/exclusions.delete",
    "logging.googleapis.com/exclusions.update",
    "logging.googleapis.com/links.delete",
    "logging.googleapis.com/logs.delete",
    "logging.googleapis.com/sinks.create",
    "logging.googleapis.com/sinks.delete",
    "logging.googleapis.com/sinks.update",
    "logging.googleapis.com/views.delete",
    "logging.googleapis.com/views.setIamPolicy",
    "logging.googleapis.com/views.update",
  ]
  # Verified against https://cloud.google.com/iam/docs/deny-permissions-support.
  # Blocks Pub/Sub SIEM topic and subscription mutations, IAM changes, tag
  # tampering, and rogue subscription attachment while allowing log publishing
  # and authorized subscription consumption.
  _platform_siem_pubsub_denied_permissions = [
    "pubsub.googleapis.com/subscriptions.createTagBinding",
    "pubsub.googleapis.com/subscriptions.delete",
    "pubsub.googleapis.com/subscriptions.deleteTagBinding",
    "pubsub.googleapis.com/subscriptions.setIamPolicy",
    "pubsub.googleapis.com/subscriptions.update",
    "pubsub.googleapis.com/topics.attachSubscription",
    "pubsub.googleapis.com/topics.createTagBinding",
    "pubsub.googleapis.com/topics.delete",
    "pubsub.googleapis.com/topics.deleteTagBinding",
    "pubsub.googleapis.com/topics.detachSubscription",
    "pubsub.googleapis.com/topics.setIamPolicy",
    "pubsub.googleapis.com/topics.update",
  ]
  # Verified against https://cloud.google.com/iam/docs/deny-permissions-support.
  # Blocks Secret Manager secret and version deletion, mutation, IAM edits, tag
  # tampering, and payload access on scope=platform resources.
  _platform_secret_denied_permissions = [
    "secretmanager.googleapis.com/secrets.createTagBinding",
    "secretmanager.googleapis.com/secrets.delete",
    "secretmanager.googleapis.com/secrets.deleteTagBinding",
    "secretmanager.googleapis.com/secrets.setIamPolicy",
    "secretmanager.googleapis.com/secrets.update",
    "secretmanager.googleapis.com/versions.access",
    "secretmanager.googleapis.com/versions.add",
    "secretmanager.googleapis.com/versions.destroy",
    "secretmanager.googleapis.com/versions.disable",
    "secretmanager.googleapis.com/versions.enable",
  ]
  # Verified against https://cloud.google.com/iam/docs/deny-permissions-support.
  # Covers read, list, write, multipart upload, move, restore, retention,
  # folders, object contexts, delete, IAM, IP filter, managed folder, and
  # tag-binding mutation verbs on protected state and output buckets.
  _tfstate_bucket_denied_permissions = [
    "storage.googleapis.com/buckets.createTagBinding",
    "storage.googleapis.com/buckets.delete",
    "storage.googleapis.com/buckets.deleteTagBinding",
    "storage.googleapis.com/buckets.enableObjectRetention",
    "storage.googleapis.com/buckets.get",
    "storage.googleapis.com/buckets.getIamPolicy",
    "storage.googleapis.com/buckets.relocate",
    "storage.googleapis.com/buckets.restore",
    "storage.googleapis.com/buckets.setIamPolicy",
    "storage.googleapis.com/buckets.setIpFilter",
    "storage.googleapis.com/buckets.update",
    "storage.googleapis.com/folders.create",
    "storage.googleapis.com/folders.delete",
    "storage.googleapis.com/folders.rename",
    "storage.googleapis.com/managedFolders.create",
    "storage.googleapis.com/managedFolders.delete",
    "storage.googleapis.com/managedFolders.setIamPolicy",
    "storage.googleapis.com/managedFolders.update",
    "storage.googleapis.com/multipartUploads.abort",
    "storage.googleapis.com/multipartUploads.create",
    "storage.googleapis.com/objects.create",
    "storage.googleapis.com/objects.createContext",
    "storage.googleapis.com/objects.delete",
    "storage.googleapis.com/objects.deleteContext",
    "storage.googleapis.com/objects.get",
    "storage.googleapis.com/objects.getIamPolicy",
    "storage.googleapis.com/objects.list",
    "storage.googleapis.com/objects.move",
    "storage.googleapis.com/objects.overrideUnlockedRetention",
    "storage.googleapis.com/objects.restore",
    "storage.googleapis.com/objects.setIamPolicy",
    "storage.googleapis.com/objects.setRetention",
    "storage.googleapis.com/objects.update",
    "storage.googleapis.com/objects.updateContext",
  ]
  # Verified against https://cloud.google.com/iam/docs/deny-permissions-support.
  # Blocks service account actAs, token minting, signing, key creation, and IAM
  # changes on scope=platform resources.
  _platform_sa_impersonation_denied_permissions = [
    "iam.googleapis.com/serviceAccountKeys.create",
    "iam.googleapis.com/serviceAccounts.actAs",
    "iam.googleapis.com/serviceAccounts.getAccessToken",
    "iam.googleapis.com/serviceAccounts.getOpenIdToken",
    "iam.googleapis.com/serviceAccounts.implicitDelegation",
    "iam.googleapis.com/serviceAccounts.setIamPolicy",
    "iam.googleapis.com/serviceAccounts.signBlob",
    "iam.googleapis.com/serviceAccounts.signJwt",
  ]
  _platform_deny_parent = (
    var.iam_deny_guardrails.attachment_scope == "organization"
    ? "organizations/${var.organization.id}"
    : local.assured_workload_folder
  )
  _platform_deny_parent_encoded = urlencode(
    "cloudresourcemanager.googleapis.com/${local._platform_deny_parent}"
  )
  _platform_deny_bootstrap_user_principal = (
    try(length(trimspace(var.bootstrap_user)) > 0, false)
    ? [
      format(
        "principal://goog/subject/%s",
        trimspace(var.bootstrap_user)
      )
    ]
    : []
  )
  _platform_operator_exceptions = distinct(concat(
    local._platform_deny_bootstrap_user_principal,
    var.iam_deny_guardrails.exception_principals
  ))
  _platform_cicd_sa_principals = [
    for sa in concat(
      [
        for k in sort(keys(module.automation-tf-cicd-sa)) :
        module.automation-tf-cicd-sa[k].email
      ],
      [
        for k in sort(keys(module.automation-tf-cicd-r-sa)) :
        module.automation-tf-cicd-r-sa[k].email
      ]
      ) : format(
      "principal://iam.googleapis.com/projects/-/serviceAccounts/%s",
      sa
    )
  ]
  _platform_apply_sa_principals = [
    for sa in [
      module.automation-tf-bootstrap-sa.email,
      module.automation-tf-resman-sa.email,
      ] : format(
      "principal://iam.googleapis.com/projects/-/serviceAccounts/%s",
      sa
    )
  ]
  _platform_readonly_sa_principals = [
    for sa in [
      module.automation-tf-bootstrap-r-sa.email,
      module.automation-tf-resman-r-sa.email,
      ] : format(
      "principal://iam.googleapis.com/projects/-/serviceAccounts/%s",
      sa
    )
  ]
  _platform_deny_service_agent_set = join("/", [
    "principalSet://cloudresourcemanager.googleapis.com",
    "${local._platform_deny_parent}/type/ServiceAgent",
  ])
  _automation_service_agent_set = join("/", [
    "principalSet://cloudresourcemanager.googleapis.com/projects",
    "${module.automation-project.number}/type/ServiceAgent",
  ])
  # Deduplicate ServiceAgent sets against explicit operator exceptions.
  _platform_admin_exceptions = distinct(concat(
    local._platform_apply_sa_principals,
    local._platform_operator_exceptions,
    [local._platform_deny_service_agent_set]
  ))
  _tfstate_bucket_exceptions = distinct(concat(
    local._platform_apply_sa_principals,
    local._platform_readonly_sa_principals,
    local._platform_cicd_sa_principals,
    local._platform_operator_exceptions,
    var.iam_deny_guardrails.state_bucket_exception_principals,
    [local._automation_service_agent_set]
  ))
  _platform_sa_impersonation_exceptions = distinct(concat(
    local._platform_apply_sa_principals,
    local._platform_readonly_sa_principals,
    local._platform_cicd_sa_principals,
    local._platform_operator_exceptions,
    var.iam_deny_guardrails.sa_impersonation_exception_principals,
    [local._platform_deny_service_agent_set]
  ))
  # IAM Deny denialCondition supports only resource tag CEL functions.
  _platform_scope_condition = {
    title       = "tagged_scope_platform"
    description = "Applies only to resources tagged scope=platform."
    expression = format(
      "resource.matchTag('%s', '%s')",
      local._scope_tag_key_namespaced,
      var.iam_deny_guardrails.tags.scope_platform_value
    )
  }
  _tfstate_bucket_condition = {
    title       = "tagged_iac_bucket_lockdown"
    description = "Applies only to buckets tagged for state lockdown."
    expression = format(
      "resource.matchTag('%s', '%s')",
      local._bucket_lockdown_tag_key_namespaced,
      var.iam_deny_guardrails.tags.bucket_lockdown_value
    )
  }
  _platform_scope_rules_enabled = (
    var.iam_deny_guardrails.platform_logging_protection ||
    var.iam_deny_guardrails.platform_siem_pubsub_protection ||
    var.iam_deny_guardrails.platform_secret_protection ||
    var.iam_deny_guardrails.platform_sa_impersonation_lockdown
  )
  _platform_enabled_deny_rules = concat(
    !var.iam_deny_guardrails.platform_logging_protection ? [] : [{
      description = join(" ", [
        "Blocks unauthorized Cloud Logging changes",
        "on platform resources.",
      ])
      denied_principals    = ["principalSet://goog/public:all"]
      denied_permissions   = local._platform_logging_denied_permissions
      denial_condition     = local._platform_scope_condition
      exception_principals = local._platform_admin_exceptions
    }],
    !var.iam_deny_guardrails.platform_siem_pubsub_protection ? [] : [{
      description = join(" ", [
        "Blocks unauthorized SIEM Pub/Sub changes",
        "on platform resources.",
      ])
      denied_principals    = ["principalSet://goog/public:all"]
      denied_permissions   = local._platform_siem_pubsub_denied_permissions
      denial_condition     = local._platform_scope_condition
      exception_principals = local._platform_admin_exceptions
    }],
    !var.iam_deny_guardrails.platform_secret_protection ? [] : [{
      description = join(" ", [
        "Blocks unauthorized Secret Manager access and changes",
        "on platform resources.",
      ])
      denied_principals    = ["principalSet://goog/public:all"]
      denied_permissions   = local._platform_secret_denied_permissions
      denial_condition     = local._platform_scope_condition
      exception_principals = local._platform_admin_exceptions
    }],
    !var.iam_deny_guardrails.tfstate_bucket_lockdown ? [] : [{
      description = join(" ", [
        "Blocks unauthorized access, mutation, IAM, and tag edits",
        "on state buckets.",
      ])
      denied_principals    = ["principalSet://goog/public:all"]
      denied_permissions   = local._tfstate_bucket_denied_permissions
      denial_condition     = local._tfstate_bucket_condition
      exception_principals = local._tfstate_bucket_exceptions
    }],
    !var.iam_deny_guardrails.platform_sa_impersonation_lockdown ? [] : [{
      description = join(" ", [
        "Blocks unauthorized service account impersonation and key",
        "creation on platform resources.",
      ])
      denied_principals = ["principalSet://goog/public:all"]
      denied_permissions = (
        local._platform_sa_impersonation_denied_permissions
      )
      denial_condition     = local._platform_scope_condition
      exception_principals = local._platform_sa_impersonation_exceptions
    }]
  )
  # roles/iam.denyAdmin and roles/iam.denyReviewer are organization-scoped only
  # in GCP; never bind them on folders or projects.
  _provision_org_deny_roles = (
    var.deploy_org_resources.iam &&
    var.iam_deny_guardrails.enabled &&
    var.iam_deny_guardrails.provision_org_iam_roles
  )
  _org_deny_admin_members = toset(distinct(concat(
    !local._provision_org_deny_roles
    ? []
    : concat(
      compact([
        module.automation-tf-bootstrap-sa.iam_email,
        module.automation-tf-resman-sa.iam_email,
        (
          try(length(trimspace(var.bootstrap_user)) > 0, false)
          ? "user:${trimspace(var.bootstrap_user)}"
          : null
        ),
      ]),
      var.iam_deny_guardrails.additional_deny_admin_members
    ),
    local._enclave_org_deny_admin_members
  )))
  _org_deny_reviewer_members = toset(distinct(concat(
    !local._provision_org_deny_roles
    ? []
    : concat(
      [
        module.automation-tf-bootstrap-r-sa.iam_email,
        module.automation-tf-resman-r-sa.iam_email,
      ],
      var.iam_deny_guardrails.additional_deny_reviewer_members
    ),
    local._enclave_org_deny_reviewer_members
  )))
}

resource "google_organization_iam_member" "deny_admin" {
  for_each = local._org_deny_admin_members
  org_id   = tostring(var.organization.id)
  role     = "roles/iam.denyAdmin"
  member   = each.key
}

resource "google_organization_iam_member" "deny_reviewer" {
  for_each = local._org_deny_reviewer_members
  org_id   = tostring(var.organization.id)
  role     = "roles/iam.denyReviewer"
  member   = each.key
}

resource "google_iam_deny_policy" "platform_baseline_lockdown" {
  count = (
    var.iam_deny_guardrails.enabled &&
    length(local._platform_enabled_deny_rules) > 0
    ? 1
    : 0
  )
  parent       = local._platform_deny_parent_encoded
  name         = "platform-baseline-lockdown"
  display_name = "Platform resource and state bucket IAM Deny guardrails"
  dynamic "rules" {
    for_each = local._platform_enabled_deny_rules
    iterator = rule
    content {
      description = rule.value.description
      deny_rule {
        denied_principals    = rule.value.denied_principals
        denied_permissions   = rule.value.denied_permissions
        exception_principals = rule.value.exception_principals
        denial_condition {
          title       = rule.value.denial_condition.title
          description = rule.value.denial_condition.description
          expression  = rule.value.denial_condition.expression
        }
      }
    }
  }
  depends_on = [
    google_organization_iam_member.deny_admin,
    google_organization_iam_member.deny_reviewer,
    google_storage_bucket_object.checklist_data,
    google_storage_bucket_object.checklist_org_iam,
    google_storage_bucket_object.providers,
    google_storage_bucket_object.tfvars,
    google_storage_bucket_object.tfvars_globals,
    google_storage_bucket_object.workflows,
    google_tags_location_tag_binding.iac_bucket_lockdown,
    google_tags_tag_binding.platform_scope,
    module.log-export-logbucket,
    module.log-export-pubsub,
    module.organization,
    module.root-folder-config,
    module.siem-export-pubsub,
  ]
  lifecycle {
    precondition {
      condition = (
        !local._platform_scope_rules_enabled ||
        local._bind_scope_platform_tags
      )
      error_message = join(" ", [
        "Platform scope IAM Deny rules require tag creation",
        "(deploy_org_resources.iam = true and",
        "iam_deny_guardrails.create_tags = true) or",
        "iam_deny_guardrails.tags.existing_scope_platform_value_id.",
      ])
    }
    precondition {
      condition = (
        !var.iam_deny_guardrails.tfstate_bucket_lockdown ||
        local._bind_bucket_lockdown_tags
      )
      error_message = join(" ", [
        "State bucket IAM Deny lockdown requires tag creation",
        "(deploy_org_resources.iam = true and",
        "iam_deny_guardrails.create_tags = true) or",
        "iam_deny_guardrails.tags.existing_bucket_lockdown_value_id.",
      ])
    }
  }
}
