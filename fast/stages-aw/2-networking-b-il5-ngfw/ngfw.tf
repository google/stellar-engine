/**
 * Copyright 2022 Google LLC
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

locals {
  # routing_config should be aligned to the NVA network interfaces - i.e.
  # local.routing_config[0] sets up the first interface, and so on.
  # tflint-ignore: terraform_unused_declarations
  nva_zones   = { for k, v in var.regions : k => slice(data.google_compute_zones.available[k].names, 0, 2) }
  cidr_ranges = var.cidrs
  _ngfw_min_password_length = (
    var.ngfw_stig_config == null
    ? 12
    : var.ngfw_stig_config.min_password_length
  )
  _ngfw_timezone = (
    var.ngfw_stig_config == null
    ? "US/Pacific"
    : var.ngfw_stig_config.timezone
  )
  _ngfw_login_banner_raw = try(var.ngfw_stig_config.login_banner, null)
  _ngfw_login_banner = (
    local._ngfw_login_banner_raw == null
    ? ""
    : replace(
      replace(
        replace(local._ngfw_login_banner_raw, "&", "&amp;"),
        "<",
        "&lt;"
      ),
      ">",
      "&gt;"
    )
  )
  _ngfw_lockout_attempts = try(
    var.ngfw_stig_config.admin_lockout_failed_attempts,
    0
  )
  _ngfw_lockout_minutes = try(
    var.ngfw_stig_config.admin_lockout_time_minutes,
    0
  )
  _ngfw_admin_lockout_enabled = (
    var.ngfw_stig_config != null &&
    local._ngfw_lockout_attempts > 0
  )
  _ngfw_syslog_enabled = var.ngfw_syslog_config != null
  _ngfw_syslog_ca_enabled = (
    try(var.ngfw_syslog_config.ca_cert_secret, null) != null
  )
  _ngfw_syslog_forward_default_rules = (
    local._ngfw_syslog_enabled &&
    try(var.ngfw_syslog_config.forward_default_rules, false)
  )
  _ngfw_log_default_security_rules = (
    try(var.ngfw_stig_config.log_default_security_rules, false) ||
    local._ngfw_syslog_forward_default_rules
  )
  _ngfw_syslog_ca_data = (
    data.google_secret_manager_regional_secret_version.ngfw_syslog_ca
  )
  _ngfw_syslog_ca_cert = (
    local._ngfw_syslog_ca_enabled
    ? nonsensitive(trimspace(local._ngfw_syslog_ca_data[0].secret_data))
    : ""
  )
  _ngfw_syslog_ca_cert_algorithm = try(
    var.ngfw_syslog_config.ca_cert_algorithm,
    "RSA"
  )
  _ngfw_syslog_profile_name = try(
    var.ngfw_syslog_config.profile_name,
    "syslog-collector"
  )
  _ngfw_syslog_transport = try(var.ngfw_syslog_config.transport, "SSL")
  _ngfw_syslog_port      = try(var.ngfw_syslog_config.port, 6514)
  _ngfw_syslog_format    = try(var.ngfw_syslog_config.format, "IETF")
  _ngfw_syslog_server    = try(var.ngfw_syslog_config.server, "")
  _ngfw_syslog_facility  = try(var.ngfw_syslog_config.facility, "LOG_USER")
  _ngfw_byol_enabled     = var.ngfw_byol_license != null
  _ngfw_auth_code_data = (
    data.google_secret_manager_regional_secret_version.ngfw_auth_code
  )
  _ngfw_auth_code = sensitive(
    local._ngfw_byol_enabled
    ? trimspace(local._ngfw_auth_code_data[0].secret_data)
    : ""
  )
  # Instance metadata is readable with compute.instances.get, and an MD5 of a
  # short auth code is brute-forceable offline. Derive the rollout marker from
  # the resolved secret version identity instead of the secret payload.
  _ngfw_auth_code_marker = (
    local._ngfw_byol_enabled
    ? sha256(join("\n", [
      local._ngfw_auth_code_data[0].name,
      local._ngfw_auth_code_data[0].create_time,
    ]))
    : ""
  )
  _ngfw_pano             = var.ngfw_panorama_config
  _ngfw_panorama_enabled = local._ngfw_pano != null
  _ngfw_panorama_key_data = (
    data.google_secret_manager_regional_secret_version.ngfw_panorama_key
  )
  _ngfw_panorama_vm_auth_key = (
    local._ngfw_panorama_enabled
    ? sensitive(trimspace(local._ngfw_panorama_key_data[0].secret_data))
    : ""
  )
  # Derive the Panorama rollout marker from the resolved secret version
  # identity, never from the VM auth key itself.
  _ngfw_panorama_key_marker = (
    local._ngfw_panorama_enabled
    ? sha256(join("\n", [
      local._ngfw_panorama_key_data[0].name,
      local._ngfw_panorama_key_data[0].create_time,
    ]))
    : ""
  )
  # Unset Panorama fields render as "" so init-cfg.txt omits those lines.
  _ngfw_panorama_init_cfg = {
    for k, v in {
      panorama_server   = try(local._ngfw_pano.panorama_server, null)
      panorama_server_2 = try(local._ngfw_pano.panorama_server_2, null)
      tplname           = try(local._ngfw_pano.template_stack, null)
      dgname            = try(local._ngfw_pano.device_group, null)
    } : k => v == null ? "" : v
  }
  _ngfw_init_cfg_tpl = "${path.module}/templates/init-cfg.txt.tpl"
  _ngfw_init_cfg_vars = merge(
    { op-command-modes = "mgmt-interface-swap" },
    local._ngfw_panorama_init_cfg,
    local._ngfw_redis_init_cfg
  )
  # Digest init-cfg.txt with blank vm-auth-key and redis-auth values so
  # init-cfg-md5 metadata never derives from the VM auth key or Redis AUTH.
  _ngfw_init_cfg_public_md5 = md5(templatefile(
    local._ngfw_init_cfg_tpl,
    merge(local._ngfw_init_cfg_vars, { vm_auth_key = "", redis_auth = "" })
  ))
  _ngfw_init_cfg_md5_enabled = (
    local._ngfw_byol_enabled ||
    local._ngfw_panorama_enabled ||
    local._ngfw_redis_enabled
  )
  _ngfw_init_cfg_has_secrets = (
    local._ngfw_panorama_enabled || local._ngfw_redis_enabled
  )
  _ngfw_ssh_pubkey   = tls_private_key.ngfw_ssh.public_key_openssh
  _ngfw_ssh_metadata = "admin:${local._ngfw_ssh_pubkey}"
  # ngfw_health_check.protocol is TCP or HTTPS (bootstrap.xml disables HTTP).
  _ngfw_hc_https = var.ngfw_health_check.protocol == "HTTPS"
  _ngfw_hc_port = coalesce(
    var.ngfw_health_check.port,
    local._ngfw_hc_https ? 443 : 22
  )
  _ngfw_mig_health_check_config = {
    check_interval_sec  = var.ngfw_health_check.check_interval_sec
    healthy_threshold   = var.ngfw_health_check.healthy_threshold
    timeout_sec         = var.ngfw_health_check.timeout_sec
    unhealthy_threshold = var.ngfw_health_check.unhealthy_threshold
    enable_logging      = coalesce(var.ngfw_health_check.enable_logging, false)
    https = (
      local._ngfw_hc_https
      ? {
        port         = local._ngfw_hc_port
        request_path = var.ngfw_health_check.request_path
      }
      : null
    )
    tcp = local._ngfw_hc_https ? null : { port = local._ngfw_hc_port }
  }
  _ngfw_ilb_health_check_config = {
    check_interval_sec  = var.ngfw_health_check.check_interval_sec
    enable_logging      = coalesce(var.ngfw_health_check.enable_logging, true)
    healthy_threshold   = var.ngfw_health_check.healthy_threshold
    is_regional         = var.ngfw_health_check.is_regional
    timeout_sec         = var.ngfw_health_check.timeout_sec
    unhealthy_threshold = var.ngfw_health_check.unhealthy_threshold
    https = (
      local._ngfw_hc_https
      ? {
        port         = local._ngfw_hc_port
        request_path = var.ngfw_health_check.request_path
      }
      : null
    )
    tcp = local._ngfw_hc_https ? null : { port = local._ngfw_hc_port }
  }
  _ngfw_ilb_connection_tracking = (
    var.ngfw_ilb_config.persist_conn_on_unhealthy == null &&
    var.ngfw_ilb_config.idle_timeout_sec == null &&
    var.ngfw_ilb_config.track_per_session == null
    ? null
    : {
      idle_timeout_sec          = var.ngfw_ilb_config.idle_timeout_sec
      persist_conn_on_unhealthy = var.ngfw_ilb_config.persist_conn_on_unhealthy
      track_per_session         = var.ngfw_ilb_config.track_per_session
    }
  )
  _ngfw_ilb_backend_service_config = {
    connection_draining_timeout_sec = (
      var.ngfw_ilb_config.connection_draining_timeout_sec
    )
    connection_tracking = local._ngfw_ilb_connection_tracking
    failover_config     = var.ngfw_ilb_config.failover_config
    session_affinity    = var.ngfw_ilb_config.session_affinity
  }
  _ngfw_trusted_static_ips = {
    for k, r in var.regions : k => lookup(
      var.ngfw_ilb_config.trusted_static_ips,
      r,
      lookup(var.ngfw_ilb_config.trusted_static_ips, k, null)
    )
  }
  _ngfw_untrusted_static_ips = {
    for k, r in var.regions : k => lookup(
      var.ngfw_ilb_config.untrusted_static_ips,
      r,
      lookup(var.ngfw_ilb_config.untrusted_static_ips, k, null)
    )
  }
  _ngfw_ilb_static_addresses = merge(
    {
      for k, ip in local._ngfw_trusted_static_ips :
      "nva-vdss-${k}" => {
        address = ip
        region  = var.regions[k]
        subnetwork = try(
          module.vdss-vpc.subnet_self_links["${var.regions[k]}/landing-default"],
          null
        )
      }
      if ip != null
    },
    {
      for k, ip in local._ngfw_untrusted_static_ips :
      "nva-dmz-${k}" => {
        address = ip
        region  = var.regions[k]
        subnetwork = try(
          module.dmz-vpc.subnet_self_links["${var.regions[k]}/dmz-default"],
          null
        )
      }
      if ip != null
    }
  )
}

data "google_storage_project_service_account" "gcs_account" {
  project    = module.vdss-host-project.project_id
  depends_on = [module.vdss-host-project]
}

data "google_compute_image" "vmseries" {
  filter      = "name=vmseries-flex-byol-1120 AND family=${var.vmseries_image}"
  most_recent = true
  project     = "paloaltonetworksgcp-public"
}

data "google_compute_zones" "available" {
  for_each = var.regions
  region   = each.value
  project  = module.vdss-host-project.project_id
  status   = "UP"

  depends_on = [module.vdss-host-project]
}

# Avoid referencing module.vdss-host-project.project_id here so pre-existing
# regional secrets are read and postcondition-checked at plan time.
data "google_secret_manager_regional_secret_version" "ngfw_syslog_ca" {
  count = local._ngfw_syslog_ca_enabled ? 1 : 0
  project = coalesce(
    try(var.ngfw_syslog_config.ca_cert_secret.project_id, null),
    "${var.prefix}-net-vdss-host"
  )
  location = coalesce(
    try(var.ngfw_syslog_config.ca_cert_secret.location, null),
    var.regions.primary
  )
  secret  = var.ngfw_syslog_config.ca_cert_secret.secret_id
  version = var.ngfw_syslog_config.ca_cert_secret.version

  lifecycle {
    postcondition {
      condition = (
        length(trimspace(self.secret_data)) > 0 &&
        strcontains(self.secret_data, "-----BEGIN CERTIFICATE-----") &&
        strcontains(self.secret_data, "-----END CERTIFICATE-----") &&
        !strcontains(self.secret_data, "PRIVATE KEY") &&
        !can(regex("[<>&\"']", self.secret_data))
      )
      error_message = (
        "Syslog CA secret must contain a PEM cert without private keys or XML."
      )
    }
  }
}

data "google_secret_manager_regional_secret_version" "ngfw_auth_code" {
  count = local._ngfw_byol_enabled ? 1 : 0
  project = coalesce(
    try(var.ngfw_byol_license.project_id, null),
    "${var.prefix}-net-vdss-host"
  )
  location = coalesce(
    try(var.ngfw_byol_license.location, null),
    var.regions.primary
  )
  secret  = var.ngfw_byol_license.secret_id
  version = var.ngfw_byol_license.version

  lifecycle {
    postcondition {
      condition = can(regex(
        "^[A-Za-z0-9_-]+$",
        trimspace(self.secret_data)
      ))
      error_message = (
        "BYOL auth code secret must be a single non-empty token."
      )
    }
  }
}

data "google_secret_manager_regional_secret_version" "ngfw_panorama_key" {
  count = local._ngfw_panorama_enabled ? 1 : 0
  project = coalesce(
    try(var.ngfw_panorama_config.vm_auth_key_secret.project_id, null),
    "${var.prefix}-net-vdss-host"
  )
  location = coalesce(
    try(var.ngfw_panorama_config.vm_auth_key_secret.location, null),
    var.regions.primary
  )
  secret  = var.ngfw_panorama_config.vm_auth_key_secret.secret_id
  version = var.ngfw_panorama_config.vm_auth_key_secret.version

  lifecycle {
    postcondition {
      # A single token keeps the key from injecting init-cfg.txt lines.
      condition = can(regex(
        "^[A-Za-z0-9:_+/=.-]+$",
        trimspace(self.secret_data)
      ))
      error_message = (
        "Panorama VM auth key secret must be a single non-empty token."
      )
    }
  }
}

moved {
  from = tls_private_key.ngfw-ssh
  to   = tls_private_key.ngfw_ssh
}

resource "tls_private_key" "ngfw_ssh" {
  algorithm = "RSA"
  rsa_bits  = "4096"
}

# Shell out to openssl to get the password hash
resource "random_password" "password" {
  length           = max(16, local._ngfw_min_password_length)
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

module "ngfw-admin-password-secret" {
  count      = var.ngfw_admin_password_secret.enabled ? 1 : 0
  source     = "../../../modules/secret-manager"
  project_id = module.vdss-host-project.project_id
  secrets = {
    (var.ngfw_admin_password_secret.secret_id) = {
      location = var.regions.primary
      kms_key  = module.kms.keys.default.id
      iam = (
        length(var.ngfw_admin_password_secret.accessor_members) > 0
        ? {
          "roles/secretmanager.secretAccessor" = (
            var.ngfw_admin_password_secret.accessor_members
          )
        }
        : {}
      )
      versions = {
        latest = {
          deletion_policy = var.ngfw_admin_password_secret.deletion_policy
          enabled         = true
          data = {
            value      = random_password.password.result
            wo_version = var.ngfw_admin_password_secret.wo_version
          }
        }
      }
    }
  }
  depends_on = [module.kms]
}

# Shell out to openssl to get the password hash
resource "random_password" "salt" {
  length  = 8
  special = false
}

moved {
  from = google_project_iam_custom_role.ngfw-custom-role
  to   = google_project_iam_custom_role.ngfw_custom_role
}

resource "google_project_iam_custom_role" "ngfw_custom_role" {
  role_id = "ngfw.appliance"
  title   = "NGFW Appliance"
  project = module.vdss-host-project.project_id

  description = "Many of the permissions required for the Palo Alto NGFW, not including compute.viewer"
  permissions = [
    "storage.buckets.get",
    "logging.logEntries.create",
    "opsconfigmonitoring.resourceMetadata.write",
    "autoscaling.sites.writeMetrics",
    "monitoring.metricDescriptors.create",
    "monitoring.metricDescriptors.get",
    "monitoring.metricDescriptors.list",
    "monitoring.monitoredResourceDescriptors.get",
    "monitoring.monitoredResourceDescriptors.list",
    "monitoring.timeSeries.create",
  ]
}

module "ngfw-service-account" {
  name       = "ngfw-compute"
  source     = "../../../modules/iam-service-account"
  project_id = module.vdss-host-project.project_id
  iam_project_roles = {
    (module.vdss-host-project.project_id) = [
      "projects/${module.vdss-host-project.project_id}/roles/ngfw.appliance",
      "roles/compute.viewer"
    ]
  }
  depends_on = [module.vdss-host-project, google_project_iam_custom_role.ngfw_custom_role]
}

data "external" "openssl" {
  program = ["bash", "${path.module}/openssl-helper.sh"]
  query = {
    # arbitrary map from strings to strings, passed
    # to the external program as the data query.
    algo      = "5"
    salt      = random_password.salt.result
    plaintext = random_password.password.result
  }
}

locals {
  # Evict GCS convenience bindings so project viewer/editor roles on vdss-host
  # cannot read or overwrite bootstrap.xml or license authcodes; objectViewer
  # stays managed by google_storage_bucket_iam_binding.binding below.
  _ngfw_bootstrap_bucket_iam = {
    "roles/storage.legacyObjectOwner"  = []
    "roles/storage.legacyObjectReader" = []
    "roles/storage.legacyBucketOwner" = compact([
      lookup(local.service_accounts, "networking", null)
    ])
    "roles/storage.legacyBucketReader" = compact([
      lookup(local.service_accounts, "networking-r", null)
    ])
    "roles/storage.objectAdmin" = compact([
      lookup(local.service_accounts, "networking", null)
    ])
  }
}

# Google Cloud Storage Module
module "ngfw-bootstrap-bucket" {
  source         = "../../../modules/gcs"
  for_each       = var.regions
  prefix         = var.prefix
  project_id     = module.vdss-host-project.project_id
  encryption_key = module.kms.keys.default.id
  storage_class  = "REGIONAL"
  versioning     = true
  force_destroy  = var.force_destroy
  name           = "ngfw-bootstrap-${each.value}"
  location       = upper(each.value)
  iam            = local._ngfw_bootstrap_bucket_iam
  depends_on     = [module.kms]
}

resource "google_storage_bucket_iam_binding" "binding" {
  bucket   = module.ngfw-bootstrap-bucket[each.key].name
  for_each = var.regions
  role     = "roles/storage.objectViewer"
  members = [
    "serviceAccount:service-${module.vdss-host-project.number}@compute-system.iam.gserviceaccount.com",
    module.ngfw-service-account.service_account.member
  ]
}

# I don't think we need this anymore, but who knows
# resource "time_sleep" "wait_180_seconds" {
#   depends_on = [module.vdss-host-project]
#   create_duration = "180s"
# }

resource "google_storage_bucket_object" "config_folders" {
  for_each = var.regions
  name     = "config/"
  bucket   = module.ngfw-bootstrap-bucket[each.key].name
  content  = " "
}

resource "google_storage_bucket_object" "content_folders" {
  for_each = var.regions
  name     = "content/"
  bucket   = module.ngfw-bootstrap-bucket[each.key].name
  content  = " "
}

resource "google_storage_bucket_object" "software_folders" {
  for_each = var.regions
  name     = "software/"
  bucket   = module.ngfw-bootstrap-bucket[each.key].name
  content  = " "
}

resource "google_storage_bucket_object" "license_folders" {
  for_each = var.regions
  name     = "license/"
  bucket   = module.ngfw-bootstrap-bucket[each.key].name
  content  = " "
}

resource "google_storage_bucket_object" "authcodes" {
  for_each = local._ngfw_byol_enabled ? var.regions : {}
  name     = "license/authcodes"
  bucket   = module.ngfw-bootstrap-bucket[each.key].name
  content  = "${local._ngfw_auth_code}\n"
}

moved {
  from = google_storage_bucket_object.bootstrap-xml
  to   = google_storage_bucket_object.bootstrap_xml
}

resource "google_storage_bucket_object" "bootstrap_xml" {
  name     = "config/bootstrap.xml"
  for_each = var.regions
  content = templatefile("${path.module}/templates/bootstrap.xml.tpl", {
    password_hash     = data.external.openssl.result.hash
    ssh_pubkey        = local._ngfw_ssh_pubkey
    healthcheck_cidrs = local.cidr_ranges["healthchecks"]
    iap_cidrs         = local.cidr_ranges["iap"]
    return_routes     = local.ngfw_return_routes
    lz_gateway_ip = (
      module.vdss-vpc.subnets["${each.value}/landing-default"].gateway_address
    )
    min_password_length           = local._ngfw_min_password_length
    timezone                      = local._ngfw_timezone
    login_banner                  = local._ngfw_login_banner
    enable_https_healthcheck      = local._ngfw_hc_https
    admin_lockout_enabled         = local._ngfw_admin_lockout_enabled
    admin_lockout_failed_attempts = local._ngfw_lockout_attempts
    admin_lockout_time_minutes    = local._ngfw_lockout_minutes
    log_default_security_rules    = local._ngfw_log_default_security_rules
    syslog_enabled                = local._ngfw_syslog_enabled
    syslog_forward_default_rules  = local._ngfw_syslog_forward_default_rules
    syslog_ca_cert                = local._ngfw_syslog_ca_cert
    syslog_ca_cert_algorithm      = local._ngfw_syslog_ca_cert_algorithm
    syslog_profile_name           = local._ngfw_syslog_profile_name
    syslog_transport              = local._ngfw_syslog_transport
    syslog_port                   = local._ngfw_syslog_port
    syslog_format                 = local._ngfw_syslog_format
    syslog_server                 = local._ngfw_syslog_server
    syslog_facility               = local._ngfw_syslog_facility
  })
  bucket = module.ngfw-bootstrap-bucket[each.key].name
}

moved {
  from = google_storage_bucket_object.init-cfg
  to   = google_storage_bucket_object.init_cfg
}

resource "google_storage_bucket_object" "init_cfg" {
  name     = "config/init-cfg.txt"
  for_each = var.regions

  # PAN-OS reads BYOL auth codes from license/authcodes. The Panorama VM auth
  # key and Redis AUTH string are rendered here, so init-cfg-md5 hashes a
  # copy without them.
  content = templatefile(
    local._ngfw_init_cfg_tpl,
    merge(local._ngfw_init_cfg_vars, {
      vm_auth_key = local._ngfw_panorama_vm_auth_key
      redis_auth  = local._ngfw_redis_auth
    })
  )
  bucket = module.ngfw-bootstrap-bucket[each.key].name
}

moved {
  from = google_compute_region_instance_template.ngfw-template
  to   = google_compute_region_instance_template.ngfw_template
}

resource "google_compute_region_instance_template" "ngfw_template" {
  for_each = var.regions
  project  = module.vdss-host-project.project_id

  name_prefix = "ngfw-template-${each.key}-"
  description = "This template is used to create and configure Palo Alto NGFW instances."

  tags           = ["nva"]
  region         = each.value
  machine_type   = var.ngfw_machine_type
  can_ip_forward = true

  scheduling {
    automatic_restart   = true
    on_host_maintenance = "MIGRATE"
  }

  // Create a new boot disk from an image
  disk {
    source_image = data.google_compute_image.vmseries.id
    disk_size_gb = 60
    type         = "PERSISTENT"
    disk_encryption_key {
      kms_key_self_link = module.kms.keys.default.id
    }
  }

  network_interface {
    network    = module.dmz-vpc.self_link
    subnetwork = try(module.dmz-vpc.subnet_self_links["${each.value}/dmz-default"], null)
  }

  network_interface {
    network = module.mgmt-vpc.self_link
    subnetwork = try(
      module.mgmt-vpc.subnet_self_links["${each.value}/mgmt-default"], null
    )
  }
  network_interface {
    network    = module.vdss-vpc.self_link
    subnetwork = try(module.vdss-vpc.subnet_self_links["${each.value}/landing-default"], null)
  }

  metadata = merge(
    {
      mgmt-interface-swap         = "enable"
      type                        = "dhcp-client"
      op-command-modes            = "mgmt-interface-swap"
      dhcp-accept-server-domain   = "yes"
      dhcp-accept-server-hostname = "yes"
      ssh-keys                    = local._ngfw_ssh_metadata
      # CIS Compliance Benchmark 4.3
      block-project-ssh-keys     = "true"
      serial-port-enable         = "false"
      serial-port-logging-enable = "true"
      vmseries-bootstrap-gce-storagebucket = (
        module.ngfw-bootstrap-bucket[each.key].name
      )
      # Roll out a new template when our bootstrap.xml file changes
      bootstrap-xml-md5 = (
        google_storage_bucket_object.bootstrap_xml[each.key].md5hash
      )
    },
    # Roll out on a new auth code secret version without publishing any
    # digest of the auth code itself.
    local._ngfw_byol_enabled ? {
      authcodes-version = local._ngfw_auth_code_marker
    } : {},
    # Roll out on a new Panorama VM auth key secret version without
    # publishing any digest of the key itself.
    local._ngfw_panorama_enabled ? {
      panorama-key-version = local._ngfw_panorama_key_marker
    } : {},
    # Roll out on a replaced Redis instance or a new server CA without
    # publishing any digest of the Redis AUTH string.
    local._ngfw_redis_enabled ? {
      redis-version = local._ngfw_redis_marker
    } : {},
    # With Panorama or Redis enabled, init-cfg-md5 hashes init-cfg.txt
    # rendered with blank secrets instead of the secret-bearing object.
    local._ngfw_init_cfg_md5_enabled ? {
      init-cfg-md5 = (
        local._ngfw_init_cfg_has_secrets
        ? local._ngfw_init_cfg_public_md5
        : google_storage_bucket_object.init_cfg[each.key].md5hash
      )
    } : {}
  )

  service_account {
    # Google recommends custom service accounts that have cloud-platform scope and permissions granted via IAM Roles.
    email  = module.ngfw-service-account.email
    scopes = ["cloud-platform"]
  }
  # CIS Compliance Benchmark 4.11
  # Palo Alto VM images aren't UEFI and can't secureboot
  # confidential_instance_config {
  #   enable_confidential_compute = true
  # }
  # shielded_instance_config {
  #   enable_secure_boot          = true
  #   enable_vtpm                 = true
  #   enable_integrity_monitoring = true
  # }
  lifecycle {
    create_before_destroy = true
  }
}

module "ngfw-mig" {
  for_each   = var.regions
  source     = "../../../modules/compute-mig"
  project_id = module.vdss-host-project.project_id
  location   = each.value
  name       = "nva-ngfw-${each.key}"
  distribution_policy = {
    target_shape = "EVEN"
    zones        = local.nva_zones[each.key]
  }

  instance_template = google_compute_region_instance_template.ngfw_template[each.key].self_link
  target_size       = 2
  auto_healing_policies = {
    initial_delay_sec = 900
  }
  health_check_config = local._ngfw_mig_health_check_config
  update_policy = {
    minimal_action = "REPLACE"
    type           = "PROACTIVE"
    min_ready_sec  = 300
    max_surge = {
      fixed = length(local.nva_zones[each.key])
    }
    max_unavailable = {
      fixed = 0
    }
  }

}

module "ngfw-ilb-addresses" {
  count              = length(local._ngfw_ilb_static_addresses) > 0 ? 1 : 0
  source             = "../../../modules/net-address"
  project_id         = module.vdss-host-project.project_id
  internal_addresses = local._ngfw_ilb_static_addresses
}

module "ilb-nva-dmz" {
  for_each               = var.regions
  source                 = "../../../modules/net-lb-int"
  project_id             = module.vdss-host-project.project_id
  region                 = each.value
  name                   = "nva-dmz-${each.key}"
  service_label          = var.prefix
  backend_service_config = local._ngfw_ilb_backend_service_config
  forwarding_rules_config = {
    "" = {
      address = try(
        module.ngfw-ilb-addresses[0].internal_addresses[
          "nva-dmz-${each.key}"
        ].address,
        null
      )
      global_access = true
    }
  }
  vpc_config = {
    network    = module.dmz-vpc.self_link
    subnetwork = try(module.dmz-vpc.subnet_self_links["${each.value}/dmz-default"], null)
  }
  backends = [
    for k, v in module.ngfw-mig :
    { group = v.group_manager.instance_group }
    if startswith(k, each.key)
  ]
  health_check_config = local._ngfw_ilb_health_check_config
}

module "ilb-nva-vdss" {
  for_each               = var.regions
  source                 = "../../../modules/net-lb-int"
  project_id             = module.vdss-host-project.project_id
  region                 = each.value
  name                   = "nva-vdss-${each.key}"
  service_label          = var.prefix
  backend_service_config = local._ngfw_ilb_backend_service_config
  forwarding_rules_config = {
    "" = {
      address = try(
        module.ngfw-ilb-addresses[0].internal_addresses[
          "nva-vdss-${each.key}"
        ].address,
        null
      )
      global_access = true
    }
  }
  vpc_config = {
    network    = module.vdss-vpc.self_link
    subnetwork = try(module.vdss-vpc.subnet_self_links["${each.value}/landing-default"], null)
  }
  backends = [
    for k, v in module.ngfw-mig :
    { group = v.group_manager.instance_group }
    if startswith(k, each.key)
  ]
  health_check_config = local._ngfw_ilb_health_check_config
}

resource "google_compute_route" "default" {
  name         = "default-route-nva"
  project      = module.vdss-host-project.project_id
  dest_range   = "0.0.0.0/0"
  network      = module.vdss-vpc.name
  next_hop_ilb = module.ilb-nva-vdss["primary"].forwarding_rules[""].id
  priority     = 100
}

# NCC VPC spokes exchange subnet routes only, so custom static 0.0.0.0/0
# routes on vdss-vpc do not propagate to spoke VPCs. Cross-VPC static routes
# over NCC require the ILB IPv4 VIP rather than a forwarding rule URI.
resource "google_compute_route" "ncc_spoke_default" {
  for_each     = var.transit_mode == "ncc" ? var.envs_folders : {}
  name         = lower("${each.key}-default-route-nva")
  project      = module.env-spoke-projects[each.key].project_id
  dest_range   = "0.0.0.0/0"
  network      = module.env-spoke-vpc[each.key].name
  next_hop_ilb = module.ilb-nva-vdss["primary"].forwarding_rule_addresses[""]
  priority     = 100
  depends_on   = [google_network_connectivity_spoke.vpcs]
}

# Google KMS Module
module "kms" {
  source     = "../../../modules/kms"
  project_id = module.vdss-host-project.project_id
  keys = {
    "default" = {
      rotation_period = "7776000s" # CIS Compliance Benchmark 1.10
      purpose         = "ENCRYPT_DECRYPT"
      version_template = {
        algorithm        = "GOOGLE_SYMMETRIC_ENCRYPTION"
        protection_level = coalesce(var.kms_protection_level, "HSM")
      }
    }
  }

  iam = {
    "roles/cloudkms.cryptoKeyEncrypterDecrypter" = concat([
      module.vdss-host-project.service_agents.compute.iam_email,
      module.vdss-host-project.service_agents.secretmanager.iam_email,
      "serviceAccount:${data.google_storage_project_service_account.gcs_account.email_address}"
    ], local._ngfw_redis_kms_members)
  }
  keyring = {
    location = var.regions.primary
    name     = "vdss-keyring"
  }
}
