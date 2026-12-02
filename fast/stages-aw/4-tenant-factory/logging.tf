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

# tfdoc:file:description Opt-in per-tenant folder log sinks and CMEK targets.

locals {
  _default_tier1_siem_filter = join(" OR ", [
    "(logName:\"cloudaudit.googleapis.com\")",
    join("", [
      "(resource.type=\"gce_subnetwork\" AND ",
      "logName:\"logs/compute.googleapis.com%2Fvpc_flows\")",
    ]),
  ])
  _log_bucket_name_regex   = "^[a-z0-9][a-z0-9_-]{0,99}$"
  _pubsub_duration_regex   = "^[0-9]+s$"
  _pubsub_region_regex     = "^[a-z]+-[a-z]+[0-9]+$"
  _pubsub_topic_name_regex = "^[a-z][a-z0-9-]{2,60}[a-z0-9]$"
  _logging_location_regex  = "^[a-z0-9-]+$"
  _tenant_logging_raw = {
    for tk, tv in local.tenants : tk => tv
    if try(tv.logging.enabled, false)
  }
  _tenant_logging_resolved = {
    for tk, tv in local._tenant_logging_raw : tk => {
      bucket_kms_ref = try(coalesce(
        tv.logging.bucket_kms_key,
        var.logging.kms_key,
        try(var.automation.kms_keys.logging, null),
        try(var.automation.kms_keys.gcs, null)
      ), null)
      bucket_name = coalesce(
        tv.logging.bucket_name,
        "${var.prefix}-${tv.environment}-${tv.tenant_slug}-logs"
      )
      environment = tv.environment
      filter      = tv.logging.filter
      location = coalesce(
        tv.logging.location,
        var.logging.location,
        local.default_storage_location
      )
      project_id = try(coalesce(
        tv.logging.project_id,
        var.logging.project_id
      ), null)
      retention_days = tv.logging.retention_days
      siem_ack_deadline_seconds = try(
        tv.logging.siem_pubsub.ack_deadline_seconds,
        60
      )
      siem_expiration_policy_ttl = try(
        tv.logging.siem_pubsub.expiration_policy_ttl,
        ""
      )
      siem_filter = (
        try(tv.logging.siem_pubsub.filter, null) == null
        ? local._default_tier1_siem_filter
        : tv.logging.siem_pubsub.filter
      )
      siem_kms_ref = try(coalesce(
        try(tv.logging.siem_pubsub.kms_key, null),
        var.logging.pubsub_kms_key,
        tv.logging.bucket_kms_key,
        var.logging.kms_key,
        try(var.automation.kms_keys.pubsub, null),
        try(var.automation.kms_keys.logging, null),
        try(var.automation.kms_keys.gcs, null)
      ), null)
      siem_location = coalesce(
        try(tv.logging.siem_pubsub.location, null),
        tv.logging.location,
        var.logging.location,
        local.default_storage_location
      )
      siem_message_retention_duration = try(
        tv.logging.siem_pubsub.message_retention_duration,
        "604800s"
      )
      siem_pubsub_enabled = try(tv.logging.siem_pubsub.enabled, false)
      siem_subscribers    = try(tv.logging.siem_pubsub.subscribers, [])
      siem_topic_name = coalesce(
        try(tv.logging.siem_pubsub.topic_name, null),
        "${var.prefix}-${tv.environment}-${tv.tenant_slug}-siem-tier1"
      )
      tenant_slug = tv.tenant_slug
    }
  }
  tenant_logging = {
    for tk, v in local._tenant_logging_resolved : tk => merge(v, {
      bucket_cmek_grant_key = format(
        "%s|%s",
        v.project_id == null ? "" : v.project_id,
        (
          v.bucket_kms_ref == null
          ? ""
          : lookup(var.kms_keys, v.bucket_kms_ref, v.bucket_kms_ref)
        )
      )
      bucket_description = format(
        "Tenant %s (%s) CMEK Log Analytics bucket.",
        v.tenant_slug,
        v.environment
      )
      bucket_destination = format(
        "projects/%s/locations/%s/buckets/%s",
        v.project_id == null ? "" : v.project_id,
        v.location,
        v.bucket_name
      )
      bucket_kms_key = (
        v.bucket_kms_ref == null
        ? null
        : lookup(var.kms_keys, v.bucket_kms_ref, v.bucket_kms_ref)
      )
      bucket_sink_description = format(
        "Tenant %s (%s) folder sink to Log Analytics bucket.",
        v.tenant_slug,
        v.environment
      )
      bucket_sink_name = format(
        "%s-%s-%s-log-bucket",
        var.prefix,
        v.environment,
        v.tenant_slug
      )
      siem_cmek_grant_key = format(
        "%s|%s",
        v.project_id == null ? "" : v.project_id,
        (
          v.siem_kms_ref == null
          ? ""
          : lookup(var.kms_keys, v.siem_kms_ref, v.siem_kms_ref)
        )
      )
      siem_kms_key = (
        v.siem_kms_ref == null
        ? null
        : lookup(var.kms_keys, v.siem_kms_ref, v.siem_kms_ref)
      )
      siem_sink_description = format(
        "Tenant %s (%s) folder sink to Tier-1 SIEM Pub/Sub topic.",
        v.tenant_slug,
        v.environment
      )
      siem_sink_name = format(
        "%s-%s-%s-siem-tier1",
        var.prefix,
        v.environment,
        v.tenant_slug
      )
    })
  }
  tenant_logging_siem = {
    for tk, v in local.tenant_logging : tk => v if v.siem_pubsub_enabled
  }
  _tenant_logging_project_ids = toset([
    for tk, v in local.tenant_logging : v.project_id
    if v.project_id != null
  ])
  _tenant_logging_siem_lookup_projects = toset([
    for tk, v in local.tenant_logging_siem : v.project_id
    if v.project_id != null && (
      v.project_id != try(var.logging.project_id, null) ||
      try(var.logging.project_number, null) == null
    )
  ])
  tenant_log_bucket_cmek_grants = {
    for item in distinct([
      for tk, v in local.tenant_logging : {
        key        = v.bucket_cmek_grant_key
        kms_key    = v.bucket_kms_key
        project_id = v.project_id
      }
      if v.project_id != null && v.bucket_kms_key != null
    ]) : item.key => item
  }
  tenant_siem_pubsub_cmek_grants = {
    for item in distinct([
      for tk, v in local.tenant_logging_siem : {
        key        = v.siem_cmek_grant_key
        kms_key    = v.siem_kms_key
        project_id = v.project_id
      }
      if v.project_id != null && v.siem_kms_key != null
    ]) : item.key => item
  }
}

data "google_logging_project_settings" "tenant_logging" {
  for_each   = local._tenant_logging_project_ids
  project    = each.key
  depends_on = [module.tenant-projects]
}

data "google_project" "tenant_logging" {
  for_each   = local._tenant_logging_siem_lookup_projects
  project_id = each.key
  depends_on = [module.tenant-projects]
}

resource "google_kms_crypto_key_iam_member" "tenant_log_bucket_cmek" {
  for_each      = local.tenant_log_bucket_cmek_grants
  crypto_key_id = each.value.kms_key
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member = format(
    "serviceAccount:%s",
    data.google_logging_project_settings.tenant_logging[
      each.value.project_id
    ].kms_service_account_id
  )
  depends_on = [terraform_data.tenant_validation]
}

resource "google_kms_crypto_key_iam_member" "tenant_siem_pubsub_cmek" {
  for_each      = local.tenant_siem_pubsub_cmek_grants
  crypto_key_id = each.value.kms_key
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member = format(
    "serviceAccount:service-%s@gcp-sa-pubsub.iam.gserviceaccount.com",
    (
      each.value.project_id == try(var.logging.project_id, null) &&
      try(var.logging.project_number, null) != null
      ? var.logging.project_number
      : data.google_project.tenant_logging[each.value.project_id].number
    )
  )
  depends_on = [terraform_data.tenant_validation]
}

resource "time_sleep" "tenant_log_bucket_cmek_propagation" {
  for_each        = local.tenant_log_bucket_cmek_grants
  create_duration = "60s"
  triggers = {
    crypto_key_id = (
      google_kms_crypto_key_iam_member.tenant_log_bucket_cmek[
        each.key
      ].crypto_key_id
    )
  }
}

resource "time_sleep" "tenant_siem_pubsub_cmek_propagation" {
  for_each        = local.tenant_siem_pubsub_cmek_grants
  create_duration = "60s"
  triggers = {
    crypto_key_id = (
      google_kms_crypto_key_iam_member.tenant_siem_pubsub_cmek[
        each.key
      ].crypto_key_id
    )
  }
}

module "tenant-log-buckets" {
  source      = "../../../modules/logging-bucket"
  for_each    = local.tenant_logging
  parent_type = "project"
  parent      = each.value.project_id
  name        = each.value.bucket_name
  location    = each.value.location
  retention   = each.value.retention_days
  description = each.value.bucket_description
  log_analytics = {
    enable = true
  }
  kms_key_name = (
    time_sleep.tenant_log_bucket_cmek_propagation[
      each.value.bucket_cmek_grant_key
    ].triggers["crypto_key_id"]
  )
}

module "tenant-siem-pubsub" {
  source     = "../../../modules/pubsub"
  for_each   = local.tenant_logging_siem
  project_id = each.value.project_id
  name       = each.value.siem_topic_name
  regions    = [each.value.siem_location]
  kms_key = (
    time_sleep.tenant_siem_pubsub_cmek_propagation[
      each.value.siem_cmek_grant_key
    ].triggers["crypto_key_id"]
  )
  subscriptions = {
    "${each.value.siem_topic_name}-sub" = {
      ack_deadline_seconds  = each.value.siem_ack_deadline_seconds
      expiration_policy_ttl = each.value.siem_expiration_policy_ttl
      iam = (
        length(each.value.siem_subscribers) > 0
        ? { "roles/pubsub.subscriber" = each.value.siem_subscribers }
        : {}
      )
      message_retention_duration = (
        each.value.siem_message_retention_duration
      )
    }
  }
}

module "tenant-logging-folder-sinks" {
  source        = "../../../modules/folder"
  for_each      = local.tenant_logging
  folder_create = false
  id            = module.project-factory.folder_ids[each.key]
  logging_sinks = merge(
    {
      (each.value.bucket_sink_name) = {
        description      = each.value.bucket_sink_description
        destination      = each.value.bucket_destination
        filter           = each.value.filter
        iam              = true
        include_children = true
        type             = "logging"
      }
    },
    !each.value.siem_pubsub_enabled ? {} : {
      (each.value.siem_sink_name) = {
        description      = each.value.siem_sink_description
        destination      = module.tenant-siem-pubsub[each.key].id
        filter           = each.value.siem_filter
        iam              = true
        include_children = true
        type             = "pubsub"
      }
    }
  )
  depends_on = [
    module.tenant-log-buckets,
    module.tenant-siem-pubsub,
  ]
}
