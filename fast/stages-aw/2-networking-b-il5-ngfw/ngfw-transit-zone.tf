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

# tfdoc:file:description Optional NGFW transit zone VPC, ILB, and routes.

locals {
  _ngfw_xt         = var.ngfw_extra_transit_zone
  _ngfw_xt_enabled = local._ngfw_xt != null
  _ngfw_xt_name    = try(local._ngfw_xt.name, "transit")
  _ngfw_xt_subnet  = "${local._ngfw_xt_name}-default"
  # With mgmt-interface-swap, nic0 is ethernet1/1, nic1 is management, nic2
  # is ethernet1/2, and the appended nic3 is ethernet1/3.
  _ngfw_xt_interface = "ethernet1/3"
  _ngfw_xt_flow_logs = {
    aggregation_interval = "INTERVAL_5_SEC"
    filter_expression    = null
    flow_sampling        = 1
    metadata             = "INCLUDE_ALL_METADATA"
    metadata_fields      = null
  }
  _ngfw_xt_subnets = (
    local._ngfw_xt_enabled
    ? [
      for k, s in local._ngfw_xt.subnets : {
        name                  = local._ngfw_xt_subnet
        region                = var.regions[k]
        ip_cidr_range         = s.ip_cidr_range
        description           = s.description
        enable_private_access = s.enable_private_access
        flow_logs_config = (
          s.flow_logs_config == null
          ? local._ngfw_xt_flow_logs
          : s.flow_logs_config
        )
      }
    ]
    : []
  )
  # PAN-OS static routes out of ethernet1/3, named like ngfw_return_routes:
  # the transit name trimmed to fit the 31-character limit, then the CIDR.
  _ngfw_xt_route_cidrs = (
    local._ngfw_xt_enabled
    ? distinct(concat(
      [for s in local._ngfw_xt_subnets : s.ip_cidr_range],
      local._ngfw_xt.destination_ranges
    ))
    : []
  )
  _ngfw_xt_routes = {
    for cidr in local._ngfw_xt_route_cidrs : join("-", [
      substr(local._ngfw_xt_name, 0, 30 - length(cidr)),
      replace(replace(cidr, ".", "-"), "/", "-")
    ]) => cidr
  }
  _ngfw_xt_bootstrap = {
    for k, r in var.regions : k => (
      local._ngfw_xt_enabled
      ? {
        interface = local._ngfw_xt_interface
        zone      = local._ngfw_xt.zone_name
        routes    = local._ngfw_xt_routes
        gateway_ip = (
          module.ngfw-transit-vpc[0].subnets[
            "${r}/${local._ngfw_xt_subnet}"
          ].gateway_address
        )
      }
      : null
    )
  }
  _ngfw_xt_ilb_routes = (
    local._ngfw_xt_enabled
    ? {
      for cidr in local._ngfw_xt.ilb_route_ranges :
      replace(replace(cidr, ".", "-"), "/", "-") => cidr
    }
    : {}
  )
  _ngfw_xt_hc_rule = {
    "allow-hc-nva-${local._ngfw_xt_name}" = {
      description   = "Allow Google health checks to the NGFW transit NIC."
      source_ranges = local.cidr_ranges["healthchecks"]
      targets       = ["nva"]
      enable_logging = {
        include_metadata = true
      }
      rules = [{ protocol = "tcp", ports = [tostring(local._ngfw_hc_port)] }]
    }
  }
}

# Transit VPC behind ethernet1/3. Keep it off NCC hubs and VPC peering so
# every flow between it and the landing or spoke VPCs crosses the NGFW.
module "ngfw-transit-vpc" {
  source     = "../../../modules/net-vpc"
  count      = local._ngfw_xt_enabled ? 1 : 0
  project_id = module.vdss-host-project.project_id
  name       = "vdss-${local._ngfw_xt_name}-0"
  vpc_reuse = (
    try(local._ngfw_xt.vpc_reuse, false)
    ? { use_data_source = true }
    : null
  )
  delete_default_routes_on_create = true
  mtu                             = 1500
  subnets                         = local._ngfw_xt_subnets
  dns_policy = (
    try(local._ngfw_xt.vpc_reuse, false)
    ? null
    : { logging = var.dns.enable_logging }
  )
  create_googleapis_routes = {
    # Fabric v59 adds a DirectPath route by default; keep the previous routes.
    directpath = false
    private    = true
    restricted = true
  }
}

module "ngfw-transit-firewall" {
  source     = "../../../modules/net-vpc-firewall"
  count      = local._ngfw_xt_enabled ? 1 : 0
  project_id = module.vdss-host-project.project_id
  network    = module.ngfw-transit-vpc[0].name
  default_rules_config = {
    disabled = true
  }
  named_ranges = var.cidrs
  ingress_rules = merge(
    local._ngfw_xt_hc_rule,
    try(var.firewall_rules[local._ngfw_xt_name].ingress, {})
  )
  egress_rules = try(var.firewall_rules[local._ngfw_xt_name].egress, {})
}

# Same backends and connection tracking as the landing and DMZ ILBs, so
# symmetric hashing returns both directions of a flow to one NGFW.
module "ilb-nva-transit" {
  source                 = "../../../modules/net-lb-int"
  for_each               = local._ngfw_xt_enabled ? var.regions : {}
  project_id             = module.vdss-host-project.project_id
  region                 = each.value
  name                   = "nva-${local._ngfw_xt_name}-${each.key}"
  service_label          = var.prefix
  backend_service_config = local._ngfw_ilb_backend_service_config
  forwarding_rules_config = {
    "" = {
      global_access = true
    }
  }
  vpc_config = {
    network = module.ngfw-transit-vpc[0].self_link
    subnetwork = try(
      module.ngfw-transit-vpc[0].subnet_self_links[
        "${each.value}/${local._ngfw_xt_subnet}"
      ],
      null
    )
  }
  backends = [
    for k, v in module.ngfw-mig :
    { group = v.group_manager.instance_group }
    if startswith(k, each.key)
  ]
  health_check_config = local._ngfw_ilb_health_check_config
}

resource "google_compute_route" "ngfw_transit" {
  for_each   = local._ngfw_xt_ilb_routes
  name       = "${local._ngfw_xt_name}-route-nva-${each.key}"
  project    = module.vdss-host-project.project_id
  dest_range = each.value
  network    = module.ngfw-transit-vpc[0].name
  next_hop_ilb = (
    module.ilb-nva-transit["primary"].forwarding_rules[""].id
  )
  priority = 100
}
