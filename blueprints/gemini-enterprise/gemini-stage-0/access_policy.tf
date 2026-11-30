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
  raw_acm_prefix = replace(var.prefix, "-", "_")
  acm_prefix     = can(regex("^[a-zA-Z]", local.raw_acm_prefix)) ? local.raw_acm_prefix : "p_${local.raw_acm_prefix}"
  acm_level_base = "accessPolicies/${var.access_policy_number}/accessLevels"
  legacy_acm_leaf_map = merge(
    length(google_access_context_manager_access_level.us) > 0 ? {
      "${local.acm_level_base}/us" = google_access_context_manager_access_level.us[0].name
    } : {},
    length(google_access_context_manager_access_level.ip_based_access) > 0 ? {
      "${local.acm_level_base}/ip_based_access" = google_access_context_manager_access_level.ip_based_access[0].name
    } : {},
    length(google_access_context_manager_access_level.time) > 0 ? {
      "${local.acm_level_base}/time" = google_access_context_manager_access_level.time[0].name
    } : {},
    length(google_access_context_manager_access_level.expire) > 0 ? {
      "${local.acm_level_base}/expire" = google_access_context_manager_access_level.expire[0].name
    } : {},
  )
  lenient_device_levels = (
    length(var.lenient_device_access_levels) > 0
    ? [for lvl in var.lenient_device_access_levels : lookup(local.legacy_acm_leaf_map, lvl, lvl)]
    : concat(
      google_access_context_manager_access_level.us[*].name,
      google_access_context_manager_access_level.ip_based_access[*].name,
    )
  )
  moderate_device_levels = (
    length(var.moderate_device_access_levels) > 0
    ? [for lvl in var.moderate_device_access_levels : lookup(local.legacy_acm_leaf_map, lvl, lvl)]
    : concat(
      google_access_context_manager_access_level.us[*].name,
      google_access_context_manager_access_level.ip_based_access[*].name,
      google_access_context_manager_access_level.time[*].name,
      google_access_context_manager_access_level.expire[*].name,
    )
  )
  strict_device_levels = (
    length(var.strict_device_access_levels) > 0
    ? [for lvl in var.strict_device_access_levels : lookup(local.legacy_acm_leaf_map, lvl, lvl)]
    : concat(
      google_access_context_manager_access_level.us[*].name,
      google_access_context_manager_access_level.ip_based_access[*].name,
      google_access_context_manager_access_level.time[*].name,
      google_access_context_manager_access_level.expire[*].name,
    )
  )
}

# Access level for allowlisted source IP ranges
resource "google_access_context_manager_access_level" "ip_based_access" {
  count  = var.access_policy_number != "" && length(var.allowed_ip_ranges) > 0 && var.create_ip_based_access ? 1 : 0
  parent = "accessPolicies/${var.access_policy_number}"
  name   = "accessPolicies/${var.access_policy_number}/accessLevels/${local.acm_prefix}_ip_based_access"
  title  = "IP-Based Access Control"
  basic {
    conditions {
      ip_subnetworks = var.allowed_ip_ranges
    }
  }
}

# Access level for US Region
resource "google_access_context_manager_access_level" "us" {
  count  = var.access_policy_number != "" && var.create_us_access ? 1 : 0
  parent = "accessPolicies/${var.access_policy_number}"
  name   = "accessPolicies/${var.access_policy_number}/accessLevels/${local.acm_prefix}_us"
  title  = "US Traffic Source IP"
  basic {
    conditions {
      regions = [
        "US",
      ]
    }
  }
}

# Access level for Time (Business Hours)
resource "google_access_context_manager_access_level" "time" {
  count  = var.access_policy_number != "" && var.create_time_access ? 1 : 0
  parent = "accessPolicies/${var.access_policy_number}"
  name   = "accessPolicies/${var.access_policy_number}/accessLevels/${local.acm_prefix}_time"
  title  = "Business Hours (${var.access_time_zone})"
  custom {
    expr {
      expression = ("request.time.getHours(\"${var.access_time_zone}\") >= ${var.access_start_hour} && request.time.getHours(\"${var.access_time_zone}\") <= ${var.access_end_hour} && request.time.getDayOfWeek(\"${var.access_time_zone}\") >= ${var.access_start_day} && request.time.getDayOfWeek(\"${var.access_time_zone}\") <= ${var.access_end_day}")
      title      = "TimeBasedControls"
    }
  }
}

# Access level for expiring access at midnight of 2026-12-31.
resource "google_access_context_manager_access_level" "expire" {
  count  = var.access_policy_number != "" && var.create_expire_access ? 1 : 0
  parent = "accessPolicies/${var.access_policy_number}"
  name   = "accessPolicies/${var.access_policy_number}/accessLevels/${local.acm_prefix}_expire"
  title  = "Expire Access 2026"
  custom {
    expr {
      expression = ("request.time < timestamp(\"${var.access_expiration_timestamp}\")")
    }
  }
}

# Access level for "Lenient" policies, limiting access to configured conditions.
resource "google_access_context_manager_access_level" "lenient_device" {
  count  = var.access_policy_number != "" && var.create_lenient_device_access && length(local.lenient_device_levels) > 0 ? 1 : 0
  parent = "accessPolicies/${var.access_policy_number}"
  name   = "accessPolicies/${var.access_policy_number}/accessLevels/${local.acm_prefix}_lenient_device"
  title  = "Lenient Device Policy"
  basic {
    conditions {
      required_access_levels = local.lenient_device_levels
    }
  }
  depends_on = [
    google_access_context_manager_access_level.us,
    google_access_context_manager_access_level.ip_based_access,
  ]
}

# Access level for "Moderate" policies, combining configured location/time conditions.
resource "google_access_context_manager_access_level" "moderate_device" {
  count  = var.access_policy_number != "" && var.create_moderate_device_access && length(local.moderate_device_levels) > 0 ? 1 : 0
  parent = "accessPolicies/${var.access_policy_number}"
  name   = "accessPolicies/${var.access_policy_number}/accessLevels/${local.acm_prefix}_moderate_device"
  title  = "Moderate Device Policy"
  basic {
    conditions {
      required_access_levels = local.moderate_device_levels
    }
  }
  depends_on = [
    google_access_context_manager_access_level.us,
    google_access_context_manager_access_level.ip_based_access,
    google_access_context_manager_access_level.time,
    google_access_context_manager_access_level.expire
  ]
}

# Access level for "strict" device policies with optional location/time/expiry conditions.
resource "google_access_context_manager_access_level" "strict_device" {
  count  = var.access_policy_number != "" && var.enable_chrome_enterprise_premium && var.create_strict_device_access ? 1 : 0
  parent = "accessPolicies/${var.access_policy_number}"
  name   = "accessPolicies/${var.access_policy_number}/accessLevels/${local.acm_prefix}_strict_device"
  title  = "Strict Device Policy"
  basic {
    conditions {
      required_access_levels = length(local.strict_device_levels) > 0 ? local.strict_device_levels : null
      device_policy {
        require_screen_lock = true
        os_constraints {
          os_type = "DESKTOP_MAC"
        }
        os_constraints {
          os_type = "DESKTOP_WINDOWS"
        }

        allowed_encryption_statuses = [
          "ENCRYPTED",
        ]
        require_corp_owned = true
      }
    }
  }
  depends_on = [
    google_access_context_manager_access_level.us,
    google_access_context_manager_access_level.ip_based_access,
    google_access_context_manager_access_level.time,
    google_access_context_manager_access_level.expire
  ]
}
