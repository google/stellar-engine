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

# tfdoc:file:description Opt-in Memorystore for Redis NGFW session resiliency.

locals {
  _ngfw_redis         = var.ngfw_redis_config
  _ngfw_redis_enabled = local._ngfw_redis != null
  # Memorystore serves in-transit encryption clients on port 6378.
  _ngfw_redis_tls_port = 6378
  _ngfw_redis_psa_name = "ngfw-redis"
  _ngfw_redis_use_stage_kms = (
    local._ngfw_redis_enabled &&
    try(local._ngfw_redis.kms_key_id, null) == null
  )
  _ngfw_redis_kms_key = (
    local._ngfw_redis_enabled
    ? coalesce(local._ngfw_redis.kms_key_id, module.kms.keys.default.id)
    : null
  )
  # Grant the Memorystore service agent on the stage keyring only when the
  # instance uses the stage key; callers grant access on custom keys.
  _ngfw_redis_kms_members = (
    local._ngfw_redis_use_stage_kms
    ? [module.vdss-host-project.service_agents["cloud-redis"].iam_email]
    : []
  )
  _ngfw_redis_services = (
    local._ngfw_redis_enabled
    ? ["redis.googleapis.com", "servicenetworking.googleapis.com"]
    : []
  )
  _ngfw_redis_psa_configs = local._ngfw_redis_enabled ? [{
    range_prefix = ""
    ranges = {
      (local._ngfw_redis_psa_name) = local._ngfw_redis.psa_range
    }
  }] : []
  # Scope TLS egress to the NGFW service account and the Redis PSA range.
  _ngfw_redis_egress_rules = local._ngfw_redis_enabled ? {
    allow-ngfw-redis-tls-mgmt = {
      description = (
        "Allow NGFW management interfaces to reach Memorystore over TLS."
      )
      deny                 = false
      destination_ranges   = [local._ngfw_redis.psa_range]
      targets              = [module.ngfw-service-account.email]
      use_service_accounts = true
      rules = [{
        protocol = "tcp"
        ports    = [tostring(local._ngfw_redis_tls_port)]
      }]
    }
  } : {}
  _ngfw_redis_instance = google_redis_instance.ngfw_sessions
  _ngfw_redis_ca_certs = (
    local._ngfw_redis_enabled
    ? local._ngfw_redis_instance[0].server_ca_certs
    : []
  )
  # PAN-OS expects the CA string as base64 of UTF-8 PEM. Memorystore lists
  # every valid server CA during rotation, so include all of them.
  _ngfw_redis_init_cfg = (
    local._ngfw_redis_enabled
    ? {
      redis_endpoint = join(":", [
        local._ngfw_redis_instance[0].host,
        local._ngfw_redis_instance[0].port,
      ])
      redis_certificate = base64encode(join("", [
        for c in local._ngfw_redis_ca_certs : "${trimspace(c.cert)}\n"
      ]))
    }
    : { redis_endpoint = "", redis_certificate = "" }
  )
  _ngfw_redis_auth = (
    local._ngfw_redis_enabled
    ? sensitive(local._ngfw_redis_instance[0].auth_string)
    : ""
  )
  # Derive the Redis rollout marker from the instance identity and server CA
  # serials, never from the AUTH string.
  _ngfw_redis_marker = (
    local._ngfw_redis_enabled
    ? sha256(join("\n", concat(
      [
        local._ngfw_redis_instance[0].id,
        local._ngfw_redis_instance[0].create_time,
      ],
      [for c in local._ngfw_redis_ca_certs : c.serial_number]
    )))
    : ""
  )
}

# No modules/ wrapper exists for Memorystore for Redis, so the stage declares
# the instance directly.
resource "google_redis_instance" "ngfw_sessions" {
  count                   = local._ngfw_redis_enabled ? 1 : 0
  project                 = module.vdss-host-project.project_id
  name                    = "ngfw-session-resiliency"
  display_name            = "NGFW session resiliency"
  region                  = var.regions.primary
  location_id             = local.nva_zones["primary"][0]
  alternative_location_id = local.nva_zones["primary"][1]
  tier                    = local._ngfw_redis.tier
  memory_size_gb          = local._ngfw_redis.memory_size_gb
  redis_version           = local._ngfw_redis.redis_version
  authorized_network      = module.mgmt-vpc.id
  connect_mode            = "PRIVATE_SERVICE_ACCESS"
  reserved_ip_range       = local._ngfw_redis_psa_name
  auth_enabled            = true
  transit_encryption_mode = "SERVER_AUTHENTICATION"
  customer_managed_key    = local._ngfw_redis_kms_key
  deletion_protection     = local._ngfw_redis.deletion_protection

  dynamic "maintenance_policy" {
    for_each = (
      local._ngfw_redis.maintenance_window == null
      ? []
      : [local._ngfw_redis.maintenance_window]
    )
    content {
      weekly_maintenance_window {
        day = maintenance_policy.value.day
        start_time {
          hours   = maintenance_policy.value.start_hour
          minutes = 0
          seconds = 0
          nanos   = 0
        }
      }
    }
  }

  lifecycle {
    precondition {
      condition     = trimspace(coalesce(local._ngfw_redis_kms_key, "")) != ""
      error_message = "NGFW Redis requires a customer-managed encryption key."
    }
    precondition {
      condition = (
        length(distinct(local.nva_zones["primary"])) >= 2
      )
      error_message = "NGFW Redis STANDARD_HA needs two zones in nva_zones."
    }
    postcondition {
      condition = (
        self.port == local._ngfw_redis_tls_port &&
        can(cidrhost("${self.host}/32", 0)) &&
        can(regex("^[A-Za-z0-9-]+$", self.auth_string)) &&
        length(self.server_ca_certs) > 0 &&
        alltrue([
          for c in self.server_ca_certs :
          strcontains(c.cert, "-----BEGIN CERTIFICATE-----") &&
          !strcontains(c.cert, "PRIVATE KEY")
        ])
      )
      error_message = (
        "NGFW Redis must expose TLS port 6378, an AUTH token, and a server CA."
      )
    }
  }

  depends_on = [module.kms]
}

resource "google_service_networking_vpc_service_controls" "ngfw_redis" {
  count   = local._ngfw_redis_enabled && var.enable_psa_vpc_sc ? 1 : 0
  project = module.vdss-host-project.project_id
  network = module.mgmt-vpc.name
  service = "servicenetworking.googleapis.com"
  enabled = true
  depends_on = [
    module.mgmt-vpc,
  ]
}
