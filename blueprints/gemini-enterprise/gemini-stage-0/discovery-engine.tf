# Copyright 2025 Google LLC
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
  bq_connector_refresh_interval  = "86400s" # Daily
  wait_for_bq_datastore_duration = "120s"

  # Discovery Engine Data Store Configuration
  discovery_engine_industry_vertical = "GENERIC"
  discovery_engine_solution_types    = ["SOLUTION_TYPE_SEARCH"]
  discovery_engine_content_config    = "CONTENT_REQUIRED"

  # Document Processing (digital_parsing_config or ocr_parsing_config)
  discovery_engine_parsing_mode = "digital_parsing_config"
}

# ---------------------------------------------------------------------------- #
#  Gemini Enterprise - Identity Config                                         #
# ---------------------------------------------------------------------------- #

# Discovery Engine ACL Config (Google Identity / Workforce Identity Federation)
resource "google_discovery_engine_acl_config" "gemini_enterprise_acl_config" {
  project  = var.main_project_id
  location = var.geolocation # Must match the connector location
  idp_config {
    idp_type = var.acl_idp_type == "GOOGLE_CLOUD_IDENTITY" ? "GSUITE" : var.acl_idp_type
    dynamic "external_idp_config" {
      for_each = var.acl_idp_type == "THIRD_PARTY" ? [1] : []
      content {
        workforce_pool_name = var.acl_workforce_pool_name
      }
    }
  }
  provider = google-beta

  depends_on = [
    time_sleep.wait_for_services
  ]
}

# ---------------------------------------------------------------------------- #
#  Gemini Enterprise - Google Cloud Storage Data Stores                        #
# ---------------------------------------------------------------------------- #

# GCS Buckets for Discovery Engine Data Sources
resource "google_storage_bucket" "gemini_enterprise_gcs_bucket" {
  for_each = var.create_data_stores ? { for k, v in var.gcs_data_store_configs : k => v if v.create_bucket } : {}

  project                     = var.main_project_id
  name                        = each.value.name
  location                    = var.geolocation
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  dynamic "encryption" {
    for_each = local.cmek_key_id != null ? [1] : []
    content {
      default_kms_key_name = local.cmek_key_id
    }
  }

  dynamic "lifecycle_rule" {
    for_each = var.gcs_lifecycle_delete_age_days != null ? [var.gcs_lifecycle_delete_age_days] : []
    content {
      condition {
        age = lifecycle_rule.value
      }
      action {
        type = "Delete"
      }
    }
  }

  labels = {
    environment = var.environment
    service     = "g4g-gcs-data-store"
    data_store  = each.key
  }

  depends_on = [
    google_kms_crypto_key_iam_member.gcs_sa_kms_access
  ]
}

# Grant Discovery Engine service agent read access to GCS corpus buckets
resource "google_storage_bucket_iam_member" "corpus_bucket_discovery_engine" {
  for_each = var.create_data_stores ? var.gcs_data_store_configs : {}

  bucket = each.value.create_bucket ? google_storage_bucket.gemini_enterprise_gcs_bucket[each.key].name : each.value.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:service-${data.google_project.project.number}@gcp-sa-discoveryengine.iam.gserviceaccount.com"

  depends_on = [
    google_storage_bucket.gemini_enterprise_gcs_bucket,
    google_project_service_identity.discoveryengine,
    time_sleep.wait_for_services,
  ]
}

# Random suffix for GCS Data Store IDs
resource "random_string" "gcs_suffix" {
  for_each = var.create_data_stores ? var.gcs_data_store_configs : {}

  length  = 6
  special = false
  upper   = false
  keepers = {
    industry_vertical = local.discovery_engine_industry_vertical
    solution_types    = join(",", local.discovery_engine_solution_types)
    content_config    = local.discovery_engine_content_config
    kms_key_name      = local.cmek_key_id
    parsing_mode      = local.discovery_engine_parsing_mode
  }
}

# Empty GCS Data Store
resource "google_discovery_engine_data_store" "gemini_enterprise_gcs_data_store" {
  for_each = var.create_data_stores ? var.gcs_data_store_configs : {}

  project           = var.main_project_id
  location          = var.geolocation # Must match the Data Store and Engine location
  data_store_id     = "g4g-gcs-data-store-${random_string.gcs_suffix[each.key].result}"
  display_name      = each.value.display_name != null ? each.value.display_name : each.key
  industry_vertical = local.discovery_engine_industry_vertical
  content_config    = local.discovery_engine_content_config
  solution_types    = local.discovery_engine_solution_types
  kms_key_name      = var.enable_data_store_cmek ? local.cmek_key_id : null
  provider          = google-beta

  document_processing_config {
    default_parsing_config {
      dynamic "digital_parsing_config" {
        for_each = local.discovery_engine_parsing_mode == "digital_parsing_config" ? [1] : []
        content {}
      }
    }
  }

  depends_on = [
    google_kms_crypto_key_iam_member.discoveryengine_sa_kms_access,
    google_kms_crypto_key_iam_member.gcs_sa_kms_access,
    google_project_service.services,
    time_sleep.wait_for_services,
  ]
}

# ---------------------------------------------------------------------------- #
#  Gemini Enterprise - BigQuery Data Stores                                    #
# ---------------------------------------------------------------------------- #

# BQ Dataset for Discovery Engine Data Sources
resource "google_bigquery_dataset" "gemini_enterprise_bq_dataset" {
  for_each = var.create_data_stores ? { for k, v in var.bq_data_store_configs : k => v if v.create_dataset } : {}

  project       = var.main_project_id
  dataset_id    = each.value.dataset_id
  friendly_name = "Gemini Enterprise Data Store - ${each.value.display_name}"
  description   = "Dataset for Gemini Enterprise Data Store - ${each.value.display_name}"
  location      = var.geolocation # Or a more specific region specific location if desired

  dynamic "default_encryption_configuration" {
    for_each = local.cmek_key_id != null ? [1] : []
    content {
      kms_key_name = local.cmek_key_id
    }
  }

  depends_on = [
    google_project_service.services,
    time_sleep.wait_for_services,
    google_kms_crypto_key_iam_member.bq_sa_kms_access
  ]
}

# Random suffix for BQ Data Store IDs
resource "random_string" "bq_suffix" {
  for_each = var.create_data_stores ? var.bq_data_store_configs : {}

  length  = 6
  special = false
  upper   = false
  keepers = {
    industry_vertical = local.discovery_engine_industry_vertical
    solution_types    = join(",", local.discovery_engine_solution_types)
    content_config    = local.discovery_engine_content_config
    kms_key_name      = local.cmek_key_id
    parsing_mode      = local.discovery_engine_parsing_mode
  }
}

# Empty BQ Data Store
resource "google_discovery_engine_data_store" "gemini_enterprise_bq_data_store" {
  for_each = var.create_data_stores ? var.bq_data_store_configs : {}

  project           = var.main_project_id
  location          = var.geolocation # Must match the Data Store and Engine location
  data_store_id     = "g4g-bq-data-store-${random_string.bq_suffix[each.key].result}"
  display_name      = each.value.display_name != null ? each.value.display_name : each.key
  industry_vertical = local.discovery_engine_industry_vertical
  content_config    = "NO_CONTENT"
  solution_types    = local.discovery_engine_solution_types
  kms_key_name      = var.enable_data_store_cmek ? local.cmek_key_id : null
  provider          = google-beta

  document_processing_config {
    default_parsing_config {
      dynamic "digital_parsing_config" {
        for_each = local.discovery_engine_parsing_mode == "digital_parsing_config" ? [1] : []
        content {}
      }
    }
  }

  depends_on = [
    google_kms_crypto_key_iam_member.discoveryengine_sa_kms_access,
    google_kms_crypto_key_iam_member.gcs_sa_kms_access,
    google_kms_crypto_key_iam_member.bq_sa_kms_access,
    google_project_service.services,
    time_sleep.wait_for_services,
  ]
}

# Add a delay to allow the DataStore to be created by the connector
resource "time_sleep" "wait_for_bq_datastore" {
  for_each        = var.create_data_stores ? var.bq_data_store_configs : {}
  create_duration = "30s"
  depends_on      = [google_discovery_engine_data_store.gemini_enterprise_bq_data_store]
}

# ---------------------------------------------------------------------------- #
#  Gemini Enterprise - Engine & Application Configuration                      #
# ---------------------------------------------------------------------------- #

# Search Engine Application
resource "google_discovery_engine_search_engine" "gemini_enterprise_search_engine" {
  for_each          = var.gemini_apps
  engine_id         = each.key
  collection_id     = "default_collection"
  location          = var.geolocation
  display_name      = each.value.display_name
  industry_vertical = "GENERIC"
  app_type          = "APP_TYPE_INTRANET"
  disable_analytics = var.compliance_regime != "NONE" ? true : false

  # Link GCS and BQ data stores
  data_store_ids = concat(
    [for key in each.value.gcs_data_store_keys : google_discovery_engine_data_store.gemini_enterprise_gcs_data_store[key].data_store_id],
    [for key in each.value.bq_data_store_keys : google_discovery_engine_data_store.gemini_enterprise_bq_data_store[key].data_store_id],
    each.value.external_data_store_ids
  )

  common_config {
    company_name = each.value.company_name
  }

  search_engine_config {
    search_tier                = "SEARCH_TIER_ENTERPRISE"
    required_subscription_tier = "SUBSCRIPTION_TIER_SEARCH_AND_ASSISTANT"
    search_add_ons             = ["SEARCH_ADD_ON_LLM"]
  }

  # Note: hashicorp/google-beta (< 9.0.0) omits false booleans inside
  # knowledge_graph_config via IsEmptyValue on create, causing post-create
  # drift errors. Regulated regimes disable Knowledge Graph post-deploy via
  # deploy.sh / gem4gov app update-compliance (#402).

  # Merge base features with app-specific overrides and compliance restrictions
  features = merge(
    {
      "agent-gallery"                        = "FEATURE_STATE_ON"
      "agent-sharing-without-admin-approval" = each.value.enable_agent_sharing_without_approval ? "FEATURE_STATE_ON" : "FEATURE_STATE_OFF"
      "disable-agent-sharing"                = each.value.enable_agent_sharing ? "FEATURE_STATE_OFF" : "FEATURE_STATE_ON"
      "model-selector"                       = "FEATURE_STATE_ON"
      "no-code-agent-builder"                = "FEATURE_STATE_ON"
    },
    var.compliance_regime != "NONE" ? {
      "bi-directional-audio"                 = "FEATURE_STATE_OFF"
      "disable-image-generation"             = "FEATURE_STATE_ON"
      "disable-video-generation"             = "FEATURE_STATE_ON"
      "disable-onedrive-upload"              = "FEATURE_STATE_ON"
      "disable-talk-to-content"              = "FEATURE_STATE_OFF"
      "disable-google-drive-upload"          = "FEATURE_STATE_ON"
      "disable-welcome-emails"               = "FEATURE_STATE_OFF"
      "enable-end-user-sharing-with-groups"  = "FEATURE_STATE_OFF"
      "feedback"                             = "FEATURE_STATE_OFF"
      "notebook-lm"                          = "FEATURE_STATE_OFF"
      "people-search"                        = "FEATURE_STATE_OFF"
      "people-search-org-chart"              = "FEATURE_STATE_OFF"
      "personalization-memory"               = "FEATURE_STATE_OFF"
      "personalization-suggested-highlights" = "FEATURE_STATE_OFF"
      "prompt-gallery"                       = "FEATURE_STATE_OFF"
      "session-sharing"                      = "FEATURE_STATE_OFF"
    } : {}
  )
  provider = google-beta

  depends_on = [
    time_sleep.wait_for_bq_datastore
  ]
}

# Default Search Widget Configuration
resource "google_discovery_engine_widget_config" "gemini_widget_config" {
  for_each         = var.gemini_apps
  location         = var.geolocation
  engine_id        = google_discovery_engine_search_engine.gemini_enterprise_search_engine[each.key].engine_id
  widget_config_id = "default_search_widget_config"
  provider         = google-beta

  access_settings {
    enable_web_app = true
    # Configure workforce pool if using third party IDP
    workforce_identity_pool_provider = var.acl_idp_type == "THIRD_PARTY" ? "${var.acl_workforce_pool_name}/providers/${var.acl_workforce_provider_id}" : null
  }

  # If compliance requires disabling user events collection, configure it post-deployment or via API script.
}
