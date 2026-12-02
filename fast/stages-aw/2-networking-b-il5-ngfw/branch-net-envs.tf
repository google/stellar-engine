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

# tfdoc:file:description Dev spoke VPC and related resources.

locals {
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
  for_each        = var.envs_folders
  billing_account = var.billing_account.id
  name            = lower("${each.key}-net-host")
  lien_reason     = "Protected by default as a core project."
  parent          = var.folder_ids.networking
  prefix          = var.prefix
  services = concat([
    "container.googleapis.com",
    "compute.googleapis.com",
    "dns.googleapis.com",
    "iap.googleapis.com",
    "networkmanagement.googleapis.com",
    "servicenetworking.googleapis.com",
    "stackdriver.googleapis.com",
    "vpcaccess.googleapis.com"
    ],
    local._ncc_enabled ? ["networkconnectivity.googleapis.com"] : [],
    var.psc_google_apis.enabled ? ["servicedirectory.googleapis.com"] : []
  )
  shared_vpc_host_config = {
    enabled = true
  }
  metric_scopes = [module.vdss-host-project.project_id]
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
  #   # allow specific service accounts to assign a set of roles
  #   iam_bindings = {
  #     sa_delegated_grants = {
  #       role = "roles/resourcemanager.projectIamAdmin"
  #       members = compact([
  #         try(local.service_accounts.data-platform-dev, null),
  #         try(local.service_accounts.project-factory-dev, null),
  #         try(local.service_accounts.project-factory-prod, null),
  #         try(local.service_accounts.gke-dev, null),
  #       ])
  #       condition = {
  #         title       = "dev_stage3_sa_delegated_grants"
  #         description = "Development host project delegated grants."
  #         expression = format(
  #           "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly([%s])",
  #           join(",", formatlist("'%s'", local.stage3_sas_delegated_grants))
  #         )
  #       }
  #     }
  #   }
}


module "env-spoke-vpc" {
  source   = "../../../modules/net-vpc"
  for_each = var.envs_folders

  project_id = module.env-spoke-projects[each.key].project_id

  name = lower("${each.key}-spoke-0")
  mtu  = 1500
  dns_policy = {
    logging = var.dns.enable_logging
  }
  delete_default_routes_on_create = true
  psa_configs = try(
    var.psa_ranges[lower(each.key)],
    var.psa_ranges[each.key],
    var.psa_ranges["dev"],
    []
  )
  # Set explicit routes for googleapis; send everything else to NVAs
  create_googleapis_routes = (
    var.psc_google_apis.enabled
    ? null
    : {
      # Fabric v59 adds a DirectPath route by default; keep the previous routes.
      directpath = false
      private    = true
      restricted = true
    }
  )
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

# resource "google_network_connectivity_internal_range" "reserved_ranges" {
#   for_each          = var.envs_folders
#   name              = lower("${each.key}-range")
#   project           = module.env-spoke-projects[each.key].project_id
#   description       = "Automatically reserved range for ${each.key}"
#   network           = module.env-spoke-vpc[each.key].id
#   usage             = "FOR_VPC"
#   peering           = "FOR_SELF"
#   prefix_length     = 22
#   target_cidr_range = ["10.200.0.0/16", ]
# }

# resource "google_compute_subnetwork" "defaults" {
#   for_each      = var.envs_folders
#   name          = lower("${each.key}-default-0")
#   project       = module.env-spoke-projects[each.key].project_id
#   ip_cidr_range = google_network_connectivity_internal_range.reserved_ranges[each.key].ip_cidr_range
#   region        = var.regions.primary
#   network       = module.env-spoke-vpc[each.key].id
# }

module "env-spoke-firewall" {
  source   = "../../../modules/net-vpc-firewall"
  for_each = var.envs_folders

  project_id = module.env-spoke-projects[each.key].project_id
  network    = module.env-spoke-vpc[each.key].name
  default_rules_config = {
    disabled = true
  }
  named_ranges  = var.cidrs
  ingress_rules = try(var.firewall_rules[lower(each.key)].ingress, {})
  egress_rules  = try(var.firewall_rules[lower(each.key)].egress, {})
}

resource "time_sleep" "peering_delay" {
  for_each = var.transit_mode == "peering" ? var.envs_folders : {}

  create_duration = "${index(keys(var.envs_folders), each.key) * 30}s"

  triggers = {
    local_network = module.env-spoke-vpc[each.key].self_link
  }

  depends_on = [module.env-spoke-vpc]
}

module "peering-envs" {
  source   = "../../../modules/net-vpc-peering"
  for_each = var.transit_mode == "peering" ? var.envs_folders : {}

  prefix        = lower("${each.key}-peering-0")
  local_network = time_sleep.peering_delay[each.key].triggers["local_network"]
  peer_network  = module.vdss-vpc.self_link
  routes_config = {
    local = {
      public_import = false
    }
    peer = {
      public_export = false
    }
  }
}

# DNS
# GCP-specific environment zone

module "env-dns-priv-example" {
  source   = "../../../modules/dns"
  for_each = var.envs_folders

  project_id = module.env-spoke-projects[each.key].project_id
  name       = lower("${each.key}-org-domain")
  zone_config = {
    domain = lower("${each.key}.${var.organization.domain}.")
    private = {
      client_networks = [module.vdss-vpc.self_link]
    }
  }
  recordsets = {
    "A localhost" = { records = ["127.0.0.1"] }
  }
}

# root zone peering to landing to centralize configuration; remove if unneeded

module "env-dns-peer-landing-root" {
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
      peer_network    = module.vdss-vpc.self_link
    }
  }
}

check "tenant_subnet_mapping" {
  assert {
    condition     = length(local._unmapped_tenant_accounts) == 0
    error_message = "No subnet in subnets.<env> matches tenant_accounts entries (${join(", ", local._unmapped_tenant_accounts)}); skipping allow_admin_principals IAM for unmapped tenants."
  }
}

moved {
  from = google_compute_subnetwork_iam_member.allow-admin-principals
  to   = google_compute_subnetwork_iam_member.allow_admin_principals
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