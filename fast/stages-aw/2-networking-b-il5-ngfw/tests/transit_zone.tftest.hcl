# Copyright 2026 Google LLC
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

mock_provider "google" {}

mock_provider "google" {
  alias = "billing"
}

mock_provider "google-beta" {}

mock_provider "google-beta" {
  alias = "billing"
}

mock_provider "external" {}

mock_provider "local" {}

mock_provider "random" {}

mock_provider "time" {}

mock_provider "tls" {}

override_data {
  target = data.google_compute_zones.available
  values = {
    names = ["us-east4-a", "us-east4-b", "us-east4-c"]
  }
}

override_data {
  target = data.external.openssl
  values = {
    result = {
      hash = "$5$testsalt$testhashvalue"
    }
  }
}

variables {
  alert_email = "admin@example.com"
  automation = {
    outputs_bucket = "test-bucket"
  }
  billing_account = {
    id = "000000-AAAAAA-000000"
  }
  cidrs = {
    healthchecks = ["35.191.0.0/16", "130.211.0.0/22"]
    iap          = ["35.235.240.0/20"]
    internal     = ["10.0.0.0/8"]
  }
  envs_folders = {
    Prod = { admin = "group:prod-admins@example.com" }
    Int  = { admin = "group:int-admins@example.com" }
  }
  folder_ids = {
    networking = "folders/123456789012"
  }
  organization = {
    domain      = "example.com"
    id          = 123456789012
    customer_id = "C00000000"
  }
  prefix = "test"
  proxy_subnets = {
    Prod = "10.1.1.0/24"
    Int  = "10.1.2.0/24"
  }
  regions = {
    primary = "us-east4"
  }
  subnets = {
    landing = [
      { name = "landing-default", ip_cidr_range = "10.64.0.0/24", region = "us-east4" },
    ]
    dmz = [
      { name = "dmz-default", ip_cidr_range = "10.64.128.0/24", region = "us-east4" },
    ]
    mgmt = [
      { name = "mgmt-default", ip_cidr_range = "10.64.129.0/24", region = "us-east4" },
    ]
    prod = [
      { name = "prod-tenant-1-subnet", ip_cidr_range = "10.201.0.0/16", region = "us-east4", tenant = "ten-1" },
    ]
    int = [
      { name = "int-tenant-1-subnet", ip_cidr_range = "10.150.0.0/16", region = "us-east4", tenant = "ten-1" },
    ]
  }
  tenant_accounts = {}
}

run "disabled_default_keeps_three_nics_and_bootstrap" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  assert {
    condition = (
      length(
        google_compute_region_instance_template.ngfw_template["primary"].network_interface
      ) == 3
    )
    error_message = "Default deployment must keep exactly three NGFW NICs."
  }

  assert {
    condition = (
      length(module.ngfw-transit-vpc) == 0 &&
      length(module.ngfw-transit-firewall) == 0 &&
      length(module.ilb-nva-transit) == 0 &&
      length(google_compute_route.ngfw_transit) == 0
    )
    error_message = "Default deployment must not plan any transit zone VPC, firewall, ILB, or route."
  }

  assert {
    condition = (
      local._ngfw_xt_bootstrap["primary"] == null &&
      length(local._ngfw_xt_routes) == 0 &&
      local._ngfw_log_default_security_rules == false
    )
    error_message = "Default deployment must pass a null transit zone and keep default security rule logging off."
  }

  assert {
    condition = (
      length(regexall(
        "<entry name=\"ethernet1/",
        templatefile("./templates/bootstrap.xml.tpl", {
          password_hash                 = "mock"
          ssh_pubkey                    = "ssh-rsa mock"
          healthcheck_cidrs             = var.cidrs["healthchecks"]
          iap_cidrs                     = var.cidrs["iap"]
          return_routes                 = {}
          lz_gateway_ip                 = "10.64.0.1"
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
          transit_zone                  = null
        })
      )) == 2 &&
      alltrue([
        for expected in [
          "<member>ethernet1/2</member>\n            </interface>\n            <routing-table>",
          "<member>ethernet1/2</member>\n              </interface>\n            </network>\n          </import>",
          "</entry>\n          </zone>",
          "                  \n                </static-route>",
          ] : strcontains(
          templatefile("./templates/bootstrap.xml.tpl", {
            password_hash                 = "mock"
            ssh_pubkey                    = "ssh-rsa mock"
            healthcheck_cidrs             = var.cidrs["healthchecks"]
            iap_cidrs                     = var.cidrs["iap"]
            return_routes                 = {}
            lz_gateway_ip                 = "10.64.0.1"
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
            transit_zone                  = null
          }),
          expected
        )
      ])
    )
    error_message = "Default bootstrap.xml must keep the origin layout with only ethernet1/1 and ethernet1/2."
  }
}

run "enabled_adds_nic_vpc_ilb_routes_and_zone" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_extra_transit_zone = {
      destination_ranges = ["172.16.0.0/12"]
      subnets = {
        primary = { ip_cidr_range = "10.64.140.0/24" }
      }
    }
  }

  assert {
    condition = (
      length(
        google_compute_region_instance_template.ngfw_template["primary"].network_interface
      ) == 4
    )
    error_message = "Enabling the transit zone must append a fourth NGFW NIC."
  }

  assert {
    condition = (
      module.ngfw-transit-vpc[0].name == "vdss-transit-0" &&
      toset(keys(module.ngfw-transit-vpc[0].subnets)) ==
      toset(["us-east4/transit-default"]) &&
      module.ngfw-transit-vpc[0].subnets["us-east4/transit-default"].ip_cidr_range == "10.64.140.0/24" &&
      module.ngfw-transit-vpc[0].subnets["us-east4/transit-default"].log_config[0].aggregation_interval == "INTERVAL_5_SEC" &&
      module.ngfw-transit-vpc[0].subnets["us-east4/transit-default"].log_config[0].flow_sampling == 1 &&
      module.ngfw-transit-vpc[0].subnets["us-east4/transit-default"].log_config[0].metadata == "INCLUDE_ALL_METADATA"
    )
    error_message = "Transit zone must create vdss-transit-0 with a flow-logged transit-default subnet."
  }

  assert {
    condition = (
      toset(keys(module.ilb-nva-transit)) == toset(["primary"]) &&
      module.ilb-nva-transit["primary"].forwarding_rules[""].name == "nva-transit-primary" &&
      module.ilb-nva-transit["primary"].forwarding_rules[""].allow_global_access == true
    )
    error_message = "Transit zone must create one global-access internal passthrough load balancer per region."
  }

  assert {
    condition = (
      toset(keys(google_compute_route.ngfw_transit)) == toset(["0-0-0-0-0"]) &&
      google_compute_route.ngfw_transit["0-0-0-0-0"].name == "transit-route-nva-0-0-0-0-0" &&
      google_compute_route.ngfw_transit["0-0-0-0-0"].dest_range == "0.0.0.0/0" &&
      google_compute_route.ngfw_transit["0-0-0-0-0"].priority == 100 &&
      google_compute_route.ngfw_transit["0-0-0-0-0"].network == "vdss-transit-0"
    )
    error_message = "Transit zone must default the transit VPC route to the transit ILB."
  }

  assert {
    condition = (
      toset(keys(module.ngfw-transit-firewall[0].rules)) ==
      toset(["allow-hc-nva-transit"]) &&
      module.ngfw-transit-firewall[0].rules["allow-hc-nva-transit"].source_ranges ==
      toset(var.cidrs["healthchecks"]) &&
      module.ngfw-transit-firewall[0].rules["allow-hc-nva-transit"].target_tags ==
      toset(["nva"]) &&
      module.ngfw-transit-firewall[0].rules["allow-hc-nva-transit"].log_config[0].metadata ==
      "INCLUDE_ALL_METADATA" &&
      anytrue([
        for a in module.ngfw-transit-firewall[0].rules["allow-hc-nva-transit"].allow :
        a.protocol == "tcp" && tolist(a.ports) == tolist(["22"])
      ])
    )
    error_message = "Transit firewall must only allow logged health checks to the NGFW by default."
  }

  assert {
    condition = (
      local._ngfw_xt_routes == {
        "transit-10-64-140-0-24" = "10.64.140.0/24"
        "transit-172-16-0-0-12"  = "172.16.0.0/12"
      } &&
      local._ngfw_xt_bootstrap["primary"].interface == "ethernet1/3" &&
      local._ngfw_xt_bootstrap["primary"].zone == "Transit" &&
      local._ngfw_log_default_security_rules == true
    )
    error_message = "Transit zone must route its subnet and destination_ranges out of ethernet1/3 and log default security rules."
  }

  assert {
    condition = alltrue([
      for expected in [
        "<entry name=\"ethernet1/3\">",
        "<interface-management-profile>ssh-healthcheck</interface-management-profile>\n              </layer3>\n            </entry>\n          </ethernet>",
        "<member>ethernet1/3</member>\n            </interface>\n            <routing-table>",
        "<entry name=\"transit-172-16-0-0-12\">",
        "<ip-address>10.64.140.1</ip-address>",
        "<destination>172.16.0.0/12</destination>",
        "<entry name=\"Transit\">",
        "<member>ethernet1/3</member>\n              </interface>\n            </network>\n          </import>",
        "<entry name=\"interzone-default\">\n                  <action>deny</action>\n                  <log-start>no</log-start>\n                  <log-end>yes</log-end>",
        ] : strcontains(
        templatefile("./templates/bootstrap.xml.tpl", {
          password_hash                 = "mock"
          ssh_pubkey                    = "ssh-rsa mock"
          healthcheck_cidrs             = var.cidrs["healthchecks"]
          iap_cidrs                     = var.cidrs["iap"]
          return_routes                 = {}
          lz_gateway_ip                 = "10.64.0.1"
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
          transit_zone = {
            interface  = local._ngfw_xt_bootstrap["primary"].interface
            zone       = local._ngfw_xt_bootstrap["primary"].zone
            routes     = local._ngfw_xt_bootstrap["primary"].routes
            gateway_ip = "10.64.140.1"
          }
        }),
        expected
      )
    ])
    error_message = "Transit zone must render ethernet1/3, its zone, router membership, static routes, and a logged interzone deny."
  }

  assert {
    condition = alltrue([
      for omitted in [
        "<member>Transit</member>",
        "<interface>ethernet1/3</interface>\n                      </interface-address>",
        ] : !strcontains(
        templatefile("./templates/bootstrap.xml.tpl", {
          password_hash                 = "mock"
          ssh_pubkey                    = "ssh-rsa mock"
          healthcheck_cidrs             = var.cidrs["healthchecks"]
          iap_cidrs                     = var.cidrs["iap"]
          return_routes                 = {}
          lz_gateway_ip                 = "10.64.0.1"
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
          transit_zone = {
            interface  = local._ngfw_xt_bootstrap["primary"].interface
            zone       = local._ngfw_xt_bootstrap["primary"].zone
            routes     = local._ngfw_xt_bootstrap["primary"].routes
            gateway_ip = "10.64.140.1"
          }
        }),
        omitted
      )
    ])
    error_message = "Transit zone must not add security, NAT, or allow rules that reference the new zone."
  }
}

run "enabled_reuse_vpc_custom_rules_and_routes" {
  command = plan

  override_data {
    target = module.ngfw-transit-vpc[0].data.google_compute_network.network[0]
    values = {
      id        = "projects/test-net-vdss-host/global/networks/vdss-partner-0"
      name      = "vdss-partner-0"
      self_link = "https://www.googleapis.com/compute/v1/projects/test-net-vdss-host/global/networks/vdss-partner-0"
    }
  }

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_machine_type = "n2-custom-4-16384"
    firewall_rules = {
      partner = {
        ingress = {
          allow-partner-nva = {
            description   = "Allow partner ranges to the NGFW transit NIC."
            source_ranges = ["192.168.0.0/16"]
            targets       = ["nva"]
          }
        }
      }
    }
    ngfw_extra_transit_zone = {
      name               = "partner"
      zone_name          = "Partner"
      vpc_reuse          = true
      destination_ranges = ["192.168.0.0/16"]
      ilb_route_ranges   = ["10.201.0.0/16", "10.150.0.0/16"]
      subnets = {
        primary = {
          ip_cidr_range = "10.64.141.0/24"
          flow_logs_config = {
            aggregation_interval = "INTERVAL_30_SEC"
            flow_sampling        = 0.5
          }
        }
      }
    }
  }

  assert {
    condition = (
      module.ngfw-transit-vpc[0].self_link == "https://www.googleapis.com/compute/v1/projects/test-net-vdss-host/global/networks/vdss-partner-0" &&
      google_compute_region_instance_template.ngfw_template["primary"].network_interface[3].network == "https://www.googleapis.com/compute/v1/projects/test-net-vdss-host/global/networks/vdss-partner-0" &&
      module.ngfw-transit-vpc[0].subnets["us-east4/partner-default"].log_config[0].aggregation_interval == "INTERVAL_30_SEC" &&
      module.ngfw-transit-vpc[0].subnets["us-east4/partner-default"].log_config[0].flow_sampling == 0.5
    )
    error_message = "vpc_reuse must read the existing VPC and keep custom flow log settings."
  }

  assert {
    condition = (
      toset(keys(module.ngfw-transit-firewall[0].rules)) ==
      toset(["allow-hc-nva-partner", "allow-partner-nva"])
    )
    error_message = "firewall_rules keyed by the transit name must merge with the health check rule."
  }

  assert {
    condition = (
      toset(keys(google_compute_route.ngfw_transit)) ==
      toset(["10-201-0-0-16", "10-150-0-0-16"]) &&
      toset(keys(module.ilb-nva-transit)) == toset(["primary"]) &&
      module.ilb-nva-transit["primary"].forwarding_rules[""].name == "nva-partner-primary" &&
      local._ngfw_xt_bootstrap["primary"].zone == "Partner" &&
      local._ngfw_xt_routes == {
        "partner-10-64-141-0-24" = "10.64.141.0/24"
        "partner-192-168-0-0-16" = "192.168.0.0/16"
      } &&
      length(
        google_compute_region_instance_template.ngfw_template["primary"].network_interface
      ) == 4
    )
    error_message = "Custom transit name, zone, ILB routes, and destination_ranges must wire through."
  }
}

run "rejects_reserved_transit_name" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_extra_transit_zone = { name = "dmz", subnets = { primary = { ip_cidr_range = "10.64.140.0/24" } } }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}

run "rejects_environment_transit_name" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_extra_transit_zone = { name = "prod", subnets = { primary = { ip_cidr_range = "10.64.140.0/24" } } }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}

run "rejects_trust_zone_name" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_extra_transit_zone = { zone_name = "trust", subnets = { primary = { ip_cidr_range = "10.64.140.0/24" } } }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}

run "rejects_xml_chars_in_zone_name" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_extra_transit_zone = { zone_name = "Transit<x>", subnets = { primary = { ip_cidr_range = "10.64.140.0/24" } } }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}

run "rejects_missing_region_subnet" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_extra_transit_zone = { subnets = {} }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}

run "rejects_invalid_subnet_cidr" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_extra_transit_zone = { subnets = { primary = { ip_cidr_range = "10.64.140.0/33" } } }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}

run "rejects_default_destination_range" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_extra_transit_zone = { destination_ranges = ["0.0.0.0/0"], subnets = { primary = { ip_cidr_range = "10.64.140.0/24" } } }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}

run "rejects_ipv6_destination_range" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_extra_transit_zone = { destination_ranges = ["fd00::/8"], subnets = { primary = { ip_cidr_range = "10.64.140.0/24" } } }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}

run "rejects_empty_ilb_route_ranges" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_extra_transit_zone = { ilb_route_ranges = [], subnets = { primary = { ip_cidr_range = "10.64.140.0/24" } } }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}

run "rejects_destination_range_matching_spoke" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_extra_transit_zone = { destination_ranges = ["10.201.0.0/16"], subnets = { primary = { ip_cidr_range = "10.64.140.0/24" } } }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}

run "rejects_subnet_matching_landing" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_extra_transit_zone = { subnets = { primary = { ip_cidr_range = "10.64.0.0/24" } } }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}

run "rejects_two_vcpu_machine_type" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_machine_type       = "n2d-standard-2"
    ngfw_extra_transit_zone = { subnets = { primary = { ip_cidr_range = "10.64.140.0/24" } } }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}

run "rejects_shared_core_machine_type" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_machine_type       = "e2-medium"
    ngfw_extra_transit_zone = { subnets = { primary = { ip_cidr_range = "10.64.140.0/24" } } }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}

run "rejects_two_vcpu_custom_machine_type" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_machine_type       = "n2-custom-2-8192"
    ngfw_extra_transit_zone = { subnets = { primary = { ip_cidr_range = "10.64.140.0/24" } } }
  }

  expect_failures = [
    var.ngfw_extra_transit_zone,
  ]
}
