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

# tfdoc:file:description Opt-in organization Secure Tag taxonomy and Stage 0 platform bindings.

locals {
  _platform_tags_create = (
    var.iam_deny_guardrails.enabled &&
    var.deploy_org_resources.iam &&
    var.iam_deny_guardrails.create_tags
  )
  _scope_tag_key_namespaced = format(
    "%s/%s",
    var.organization.id,
    var.iam_deny_guardrails.tags.scope_key
  )
  _bucket_lockdown_tag_key_namespaced = format(
    "%s/%s",
    var.organization.id,
    var.iam_deny_guardrails.tags.bucket_lockdown_key
  )
  _bind_scope_platform_tags = (
    var.iam_deny_guardrails.enabled && (
      local._platform_tags_create ||
      try(
        length(
          trimspace(
            var.iam_deny_guardrails.tags.existing_scope_platform_value_id
          )
        ) > 0,
        false
      )
    )
  )
  _bind_bucket_lockdown_tags = (
    var.iam_deny_guardrails.enabled && (
      local._platform_tags_create ||
      try(
        length(
          trimspace(
            var.iam_deny_guardrails.tags.existing_bucket_lockdown_value_id
          )
        ) > 0,
        false
      )
    )
  )
  _scope_platform_tag_value_id = (
    !var.iam_deny_guardrails.enabled
    ? null
    : local._platform_tags_create
    ? google_tags_tag_value.platform_scope_platform[0].id
    : var.iam_deny_guardrails.tags.existing_scope_platform_value_id
  )
  _bucket_lockdown_tag_value_id = (
    !var.iam_deny_guardrails.enabled
    ? null
    : local._platform_tags_create
    ? google_tags_tag_value.iac_bucket_lockdown_protected[0].id
    : var.iam_deny_guardrails.tags.existing_bucket_lockdown_value_id
  )
  _platform_scope_projects = !local._bind_scope_platform_tags ? {} : merge(
    {
      automation = module.automation-project.number
      log_export = module.log-export-project.number
    },
    var.monitoring_project == null ? {} : {
      monitoring = module.monitoring-project[0].number
    },
    local.billing_mode != "org" ? {} : {
      billing_export = module.billing-export-project[0].number
    }
  )
  _lockdown_gcs_buckets = !local._bind_bucket_lockdown_tags ? {} : merge(
    {
      bootstrap = {
        id   = module.automation-tf-bootstrap-gcs.bucket.id
        name = module.automation-tf-bootstrap-gcs.name
      }
      output = {
        id   = module.automation-tf-output-gcs.bucket.id
        name = module.automation-tf-output-gcs.name
      }
      resman = {
        id   = module.automation-tf-resman-gcs.bucket.id
        name = module.automation-tf-resman-gcs.name
      }
    },
    # Only Stage 0 principals read or write the checklist bucket, and all of
    # them are already exempt through local._tfstate_bucket_exceptions.
    !local.uses_checklist ? {} : {
      checklist = {
        id   = module.automation-tf-checklist-gcs[0].bucket.id
        name = module.automation-tf-checklist-gcs[0].name
      }
    }
  )
}

resource "google_tags_tag_key" "platform_scope" {
  count       = local._platform_tags_create ? 1 : 0
  parent      = "organizations/${var.organization.id}"
  short_name  = var.iam_deny_guardrails.tags.scope_key
  description = "Classifies platform resources for IAM Deny guardrails."
  depends_on  = [module.organization]
}

resource "google_tags_tag_value" "platform_scope_platform" {
  count       = local._platform_tags_create ? 1 : 0
  parent      = google_tags_tag_key.platform_scope[0].id
  short_name  = var.iam_deny_guardrails.tags.scope_platform_value
  description = "Platform-owned resources protected by IAM Deny."
}

resource "google_tags_tag_key" "iac_bucket_lockdown" {
  count       = local._platform_tags_create ? 1 : 0
  parent      = "organizations/${var.organization.id}"
  short_name  = var.iam_deny_guardrails.tags.bucket_lockdown_key
  description = "Marks protected Terraform state and output buckets."
  depends_on  = [module.organization]
}

resource "google_tags_tag_value" "iac_bucket_lockdown_protected" {
  count       = local._platform_tags_create ? 1 : 0
  parent      = google_tags_tag_key.iac_bucket_lockdown[0].id
  short_name  = var.iam_deny_guardrails.tags.bucket_lockdown_value
  description = "Terraform state or output bucket protected by IAM Deny."
}

resource "google_tags_tag_binding" "platform_scope" {
  for_each = local._platform_scope_projects
  parent = format(
    "//cloudresourcemanager.googleapis.com/projects/%s",
    each.value
  )
  tag_value = local._scope_platform_tag_value_id
  depends_on = [
    module.organization,
    module.root-folder-config,
  ]
}

resource "terraform_data" "lockdown_gcs_bucket_ids" {
  for_each = local._lockdown_gcs_buckets
  input    = each.value.id
}

resource "google_tags_location_tag_binding" "iac_bucket_lockdown" {
  for_each = local._lockdown_gcs_buckets
  location = lower(local.locations.gcs)
  parent = format(
    "//storage.googleapis.com/projects/_/buckets/%s",
    each.value.name
  )
  tag_value = local._bucket_lockdown_tag_value_id
  depends_on = [
    module.automation-tf-bootstrap-gcs,
    module.automation-tf-checklist-gcs,
    module.automation-tf-output-gcs,
    module.automation-tf-resman-gcs,
    module.organization,
    module.root-folder-config,
  ]
  lifecycle {
    replace_triggered_by = [
      terraform_data.lockdown_gcs_bucket_ids[each.key],
    ]
  }
}
