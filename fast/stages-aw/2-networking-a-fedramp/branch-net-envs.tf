/**
 * Copyright 2023 Google LLC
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

# tfdoc:file:description Workload spoke Shared VPCs, policies, NAT, and DNS.

locals {
  _fw_policy_dir = "${var.factories_config.data_dir}/firewall-policies"
  _env_keys_by_lower = {
    for k in keys(var.envs_folders) : lower(k) => k
  }
  _spoke_sa_env = {
    for k in keys(var.envs_folders) :
    k => (lower(k) == "prod" ? "prod" : "dev")
  }
  _spoke_dns_admins = {
    for k in keys(var.envs_folders) : k => compact([
      try(
        local.service_accounts["gke-${lower(k)}"],
        local.service_accounts["gke-${local._spoke_sa_env[k]}"],
        null
      ),
      try(
        local.service_accounts["project-factory-${lower(k)}"],
        local.service_accounts[
          "project-factory-${local._spoke_sa_env[k]}"
        ],
        null
      ),
    ])
  }
  _spoke_svc_projects = {
    for k in keys(var.envs_folders) : k => [
      for _, v in var.tenant_accounts :
      v.main_project if lower(v.env) == lower(k)
    ]
  }
  _spoke_fw_egress_files = {
    for k in keys(var.envs_folders) :
    k => "${local._fw_policy_dir}/${lower(k)}-egress.yaml"
  }
  _spoke_fw_egress_mirroring_files = {
    for k in keys(var.envs_folders) :
    k => "${local._fw_policy_dir}/${lower(k)}-egress-mirroring.yaml"
  }
  _spoke_fw_ingress_files = {
    for k in keys(var.envs_folders) :
    k => "${local._fw_policy_dir}/${lower(k)}-ingress.yaml"
  }
  _spoke_fw_ingress_mirroring_files = {
    for k in keys(var.envs_folders) :
    k => "${local._fw_policy_dir}/${lower(k)}-ingress-mirroring.yaml"
  }
  _tenant_subnet_pairs = flatten([
    for ta in values(var.tenant_accounts) : [
      for region, subnets in {
        for s in try(var.subnets[lower(ta.env)], []) :
        s.region => s... if s.tenant != null && s.tenant == ta.tenant
        } : [
        for idx, s in subnets : {
          # Preserve the legacy "<main_project>-<region>" key for the first
          # matching subnet in each region so existing single-subnet states
          # do not migrate, and disambiguate additional subnets by name.
          key = (
            idx == 0
            ? "${ta.main_project}-${region}"
            : "${ta.main_project}-${region}-${s.name}"
          )
          project         = ta.main_project
          tenant          = ta.tenant
          admin_principal = ta.admin_principal
          region          = region
          env = lookup(
            local._env_keys_by_lower, lower(ta.env), ta.env
          )
          subnet_name = s.name
        }
      ]
    ]
  ])
  _unmapped_tenant_accounts = [
    for k, ta in var.tenant_accounts : "${ta.env}/${ta.tenant}"
    if length([
      for s in try(var.subnets[lower(ta.env)], []) :
      s.name if s.tenant != null && s.tenant == ta.tenant
    ]) == 0
  ]
  tenant_subnets_map_of_maps = {
    for item in local._tenant_subnet_pairs : item.key => item
  }
}

module "env-spoke-projects" {
  source = "../../../modules/project"
  providers = {
    google      = google.billing
    google-beta = google-beta.billing
  }
  for_each                = var.envs_folders
  billing_account         = var.billing_account.id
  name                    = lower("${each.key}-net-host")
  default_service_account = "deprivilege"
  lien_reason             = "Protected by default as a core project."
  parent                  = module.folder.id
  prefix                  = var.prefix
  services = concat([
    "container.googleapis.com",
    "compute.googleapis.com",
    "dns.googleapis.com",
    "iap.googleapis.com",
    "networkmanagement.googleapis.com",
    "networksecurity.googleapis.com",
    "servicedirectory.googleapis.com",
    "servicenetworking.googleapis.com",
    "stackdriver.googleapis.com",
    "vpcaccess.googleapis.com"
  ], local._ncc_enabled ? ["networkconnectivity.googleapis.com"] : [])
  # enable-oslogin is not set here: see oslogin.tf.
  compute_metadata = {
    block-project-ssh-keys = "true" # CIS Compliance Benchmark 4.3
  }
  metric_scopes = [module.hub-project.project_id]
  iam = merge(
    lookup(var.spoke_project_iam, lower(each.key), lookup(var.spoke_project_iam, each.key, {})),
    {
      "roles/dns.admin" = distinct(concat(
        local._spoke_dns_admins[each.key],
        lookup(
          lookup(var.spoke_project_iam, lower(each.key), lookup(var.spoke_project_iam, each.key, {})),
          "roles/dns.admin",
          []
        )
      ))
    }
  )
}

module "env-spoke-vpc" {
  source   = "../../../modules/net-vpc"
  for_each = var.envs_folders

  project_id                        = module.env-spoke-projects[each.key].project_id
  name                              = lower("${each.key}-spoke-0")
  mtu                               = 1500
  delete_default_routes_on_create   = true
  firewall_policy_enforcement_order = "BEFORE_CLASSIC_FIREWALL"
  dns_policy = {
    logging = var.dns.enable_logging
  }
  psa_configs = lookup(
    var.psa_ranges,
    lower(each.key),
    lookup(var.psa_ranges, each.key, [])
  )
  create_googleapis_routes = (
    var.psc_google_apis.enabled
    ? null
    : {
      directpath = false
      private    = true
      restricted = true
    }
  )
  routes  = local._default_egress_routes
  subnets = try(var.subnets[lower(each.key)], [])
  subnets_proxy_only = [{
    region = var.regions.primary
    active = true
    name   = lower("proxy-${var.regions.primary}")
    ip_cidr_range = coalesce(
      lookup(var.proxy_subnets, lower(each.key), null),
      lookup(var.proxy_subnets, each.key, null)
    )
  }]

  shared_vpc_host             = true
  shared_vpc_service_projects = local._spoke_svc_projects[each.key]
}

module "env-spoke-firewall-policy" {
  source    = "../../../modules/net-firewall-policy"
  for_each  = var.envs_folders
  name      = lower("${var.prefix}-${each.key}-fw-policy-0")
  parent_id = module.env-spoke-projects[each.key].project_id
  region    = "global"
  context   = local._fw_policy_context
  attachments = {
    (lower("${each.key}-spoke-0")) = module.env-spoke-vpc[each.key].id
  }
  security_profile_group_ids = var.security_profile_group_ids
  factories_config = {
    cidr_file_path          = "${var.factories_config.data_dir}/cidrs.yaml"
    egress_rules_file_path  = local._spoke_fw_egress_files[each.key]
    ingress_rules_file_path = local._spoke_fw_ingress_files[each.key]
    egress_mirroring_rules_file_path = (
      local._spoke_fw_egress_mirroring_files[each.key]
    )
    ingress_mirroring_rules_file_path = (
      local._spoke_fw_ingress_mirroring_files[each.key]
    )
  }
  ingress_rules = lookup(local._expanded_fw_ingress, lower(each.key), {})
  egress_rules  = lookup(local._expanded_fw_egress, lower(each.key), {})
  ingress_mirroring_rules = lookup(
    local._expanded_fw_ingress_mirroring, lower(each.key), {}
  )
  egress_mirroring_rules = lookup(
    local._expanded_fw_egress_mirroring, lower(each.key), {}
  )
}

module "env-spoke-nat" {
  source = "../../../modules/net-cloudnat"
  for_each = (
    var.enable_cloud_nat && !var.centralized_egress.enabled
    ? var.envs_folders
    : {}
  )

  project_id     = module.env-spoke-projects[each.key].project_id
  region         = var.regions.primary
  name           = lower("${each.key}-nat-${var.regions.primary}")
  logging_filter = "ALL"
  router_create  = true
  router_name    = lower("${each.key}-nat-${var.regions.primary}")
  router_network = module.env-spoke-vpc[each.key].name
}

# Environment private DNS zone and org-domain DNS peering to hub-0.

module "env-dns-priv-example" {
  source   = "../../../modules/dns"
  for_each = var.envs_folders

  project_id = module.env-spoke-projects[each.key].project_id
  name       = lower("${each.key}-org-domain")
  zone_config = {
    domain = lower("${each.key}.${var.organization.domain}.")
    private = {
      client_networks = [module.hub-vpc.self_link]
    }
  }
  recordsets = {
    "A localhost" = { records = ["127.0.0.1"] }
  }
}

module "env-dns-peer-hub-root" {
  source     = "../../../modules/dns"
  for_each   = var.envs_folders
  project_id = module.env-spoke-projects[each.key].project_id
  name       = lower("${each.key}-root-dns-peering")
  zone_config = {
    domain = (
      var.psc_google_apis.enabled
      ? lower("${var.organization.domain}.")
      : "."
    )
    peering = {
      client_networks = [module.env-spoke-vpc[each.key].self_link]
      peer_network    = module.hub-vpc.self_link
    }
  }
}

check "tenant_subnet_mapping" {
  assert {
    condition     = length(local._unmapped_tenant_accounts) == 0
    error_message = "No subnet in subnets.<env> matches tenant_accounts entries (${join(", ", local._unmapped_tenant_accounts)}); skipping allow_admin_principals IAM for unmapped tenants."
  }
}

resource "google_compute_subnetwork_iam_member" "allow_admin_principals" {
  for_each = local.tenant_subnets_map_of_maps
  project  = module.env-spoke-projects[each.value.env].project_id
  region   = each.value.region
  subnetwork = module.env-spoke-vpc[each.value.env].subnet_ids[
    "${each.value.region}/${each.value.subnet_name}"
  ]
  role   = "roles/compute.networkUser"
  member = each.value.admin_principal
}
