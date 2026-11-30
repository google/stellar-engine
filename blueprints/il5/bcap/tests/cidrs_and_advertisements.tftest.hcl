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
mock_provider "google-beta" {}

variables {
  hub_project_id = "test-hub"
  network_name   = "test-bcap-vpc"
  region1        = "us-central1"
  region2        = "us-east4"
  subnet_configs = {
    subnet1 = { name = "bcap-dod-subnet-r1" }
    subnet2 = { name = "bcap-dod-subnet-r2" }
  }
  router_configs = {
    router1 = { name = "bcap-router-r1" }
    router2 = { name = "bcap-router-r2" }
  }
  attachment_configs = {
    r1-ad1 = {
      name                     = "bcap-r1-ad1"
      router_key               = "router1"
      edge_availability_domain = "AVAILABILITY_DOMAIN_1"
    }
    r1-ad2 = {
      name                     = "bcap-r1-ad2"
      router_key               = "router1"
      edge_availability_domain = "AVAILABILITY_DOMAIN_2"
    }
    r2-ad1 = {
      name                     = "bcap-r2-ad1"
      router_key               = "router2"
      edge_availability_domain = "AVAILABILITY_DOMAIN_1"
    }
    r2-ad2 = {
      name                     = "bcap-r2-ad2"
      router_key               = "router2"
      edge_availability_domain = "AVAILABILITY_DOMAIN_2"
    }
  }
}

run "plan_four_region_two_slash_23_blocks_regional_advertisement" {
  command = plan

  variables {
    dod_cidr_blocks            = ["198.18.0.0/23", "198.18.2.0/23"]
    router_advertisement_scope = "REGIONAL"
    additional_regions = {
      region3 = "us-west1"
      region4 = "us-west2"
    }
    subnet_configs = {
      subnet1 = { name = "bcap-dod-subnet-r1" }
      subnet2 = { name = "bcap-dod-subnet-r2" }
      subnet3 = { name = "bcap-dod-subnet-r3" }
      subnet4 = { name = "bcap-dod-subnet-r4" }
    }
    router_configs = {
      router1 = { name = "bcap-router-r1" }
      router2 = { name = "bcap-router-r2" }
      router3 = { name = "bcap-router-r3" }
      router4 = { name = "bcap-router-r4" }
    }
    attachment_configs = {
      r1-ad1 = {
        name                     = "bcap-r1-ad1"
        router_key               = "router1"
        edge_availability_domain = "AVAILABILITY_DOMAIN_1"
      }
      r1-ad2 = {
        name                     = "bcap-r1-ad2"
        router_key               = "router1"
        edge_availability_domain = "AVAILABILITY_DOMAIN_2"
      }
      r2-ad1 = {
        name                     = "bcap-r2-ad1"
        router_key               = "router2"
        edge_availability_domain = "AVAILABILITY_DOMAIN_1"
      }
      r2-ad2 = {
        name                     = "bcap-r2-ad2"
        router_key               = "router2"
        edge_availability_domain = "AVAILABILITY_DOMAIN_2"
      }
      r3-ad1 = {
        name                     = "bcap-r3-ad1"
        router_key               = "router3"
        edge_availability_domain = "AVAILABILITY_DOMAIN_1"
      }
      r3-ad2 = {
        name                     = "bcap-r3-ad2"
        router_key               = "router3"
        edge_availability_domain = "AVAILABILITY_DOMAIN_2"
      }
      r4-ad1 = {
        name                     = "bcap-r4-ad1"
        router_key               = "router4"
        edge_availability_domain = "AVAILABILITY_DOMAIN_1"
      }
      r4-ad2 = {
        name                     = "bcap-r4-ad2"
        router_key               = "router4"
        edge_availability_domain = "AVAILABILITY_DOMAIN_2"
      }
    }
  }

  assert {
    condition = (
      google_compute_subnetwork.bcap_subnets["subnet1"].ip_cidr_range == "198.18.0.0/24" &&
      google_compute_subnetwork.bcap_subnets["subnet2"].ip_cidr_range == "198.18.1.0/24" &&
      google_compute_subnetwork.bcap_subnets["subnet3"].ip_cidr_range == "198.18.2.0/24" &&
      google_compute_subnetwork.bcap_subnets["subnet4"].ip_cidr_range == "198.18.3.0/24"
    )
    error_message = "Expected two /23 blocks split into four /24 regional subnets."
  }

  assert {
    condition = (
      output.dod_split_cidr_blocks["subnet1"] == "198.18.0.0/24" &&
      output.dod_split_cidr_blocks["subnet4"] == "198.18.3.0/24"
    )
    error_message = "Expected dod_split_cidr_blocks output to report resolved /24 CIDRs."
  }

  assert {
    condition = (
      length(google_compute_router.routers["router1"].bgp[0].advertised_ip_ranges) == 1 &&
      one(google_compute_router.routers["router1"].bgp[0].advertised_ip_ranges).range == "198.18.0.0/24" &&
      length(google_compute_router.routers["router2"].bgp[0].advertised_ip_ranges) == 1 &&
      one(google_compute_router.routers["router2"].bgp[0].advertised_ip_ranges).range == "198.18.1.0/24" &&
      length(google_compute_router.routers["router3"].bgp[0].advertised_ip_ranges) == 1 &&
      one(google_compute_router.routers["router3"].bgp[0].advertised_ip_ranges).range == "198.18.2.0/24" &&
      length(google_compute_router.routers["router4"].bgp[0].advertised_ip_ranges) == 1 &&
      one(google_compute_router.routers["router4"].bgp[0].advertised_ip_ranges).range == "198.18.3.0/24"
    )
    error_message = "Expected each regional router to advertise only its local /24 subnet."
  }
}

run "plan_two_region_explicit_dod_cidr_blocks_and_additional_ranges" {
  command = plan

  variables {
    dod_cidr_blocks            = ["198.51.100.0/24", "203.0.113.0/24"]
    router_advertisement_scope = "REGIONAL"
    additional_advertised_ip_ranges = [
      {
        range       = "198.51.102.0/24"
        description = "Shared-Services"
      }
    ]
  }

  assert {
    condition = (
      google_compute_subnetwork.bcap_subnets["subnet1"].ip_cidr_range == "198.51.100.0/24" &&
      google_compute_subnetwork.bcap_subnets["subnet2"].ip_cidr_range == "203.0.113.0/24"
    )
    error_message = "Expected 1-to-1 assignment of two explicit DoD CIDRs."
  }

  assert {
    condition = (
      toset([
        for r in google_compute_router.routers["router1"].bgp[0].advertised_ip_ranges :
        r.range
      ]) == toset(["198.51.100.0/24", "198.51.102.0/24"]) &&
      toset([
        for r in google_compute_router.routers["router2"].bgp[0].advertised_ip_ranges :
        r.range
      ]) == toset(["203.0.113.0/24", "198.51.102.0/24"])
    )
    error_message = "Expected regional subnet plus additional_advertised_ip_ranges per router."
  }
}

run "plan_per_subnet_ip_cidr_range_and_per_router_override" {
  command = plan

  variables {
    subnet_configs = {
      subnet1 = {
        name          = "bcap-dod-subnet-r1"
        ip_cidr_range = "198.51.100.0/25"
      }
      subnet2 = {
        name          = "bcap-dod-subnet-r2"
        ip_cidr_range = "203.0.113.0/25"
      }
    }
    router_configs = {
      router1 = {
        name = "bcap-router-r1"
        advertised_ip_ranges = [
          {
            range       = "198.51.100.0/24"
            description = "East-Summary"
          }
        ]
      }
      router2 = {
        name = "bcap-router-r2"
      }
    }
  }

  assert {
    condition = (
      google_compute_subnetwork.bcap_subnets["subnet1"].ip_cidr_range == "198.51.100.0/25" &&
      google_compute_subnetwork.bcap_subnets["subnet2"].ip_cidr_range == "203.0.113.0/25"
    )
    error_message = "Expected per-subnet ip_cidr_range overrides without base CIDR."
  }

  assert {
    condition = (
      length(google_compute_router.routers["router1"].bgp[0].advertised_ip_ranges) == 1 &&
      one(google_compute_router.routers["router1"].bgp[0].advertised_ip_ranges).range == "198.51.100.0/24" &&
      one(google_compute_router.routers["router1"].bgp[0].advertised_ip_ranges).description == "East-Summary" &&
      toset([
        for r in google_compute_router.routers["router2"].bgp[0].advertised_ip_ranges :
        r.range
      ]) == toset(["198.51.100.0/25", "203.0.113.0/25"])
    )
    error_message = "Expected per-router override on router1 and default ALL scope on router2."
  }
}

run "reject_both_dod_base_cidr_and_dod_cidr_blocks" {
  command = plan

  variables {
    dod_base_cidr_block = "10.0.0.0/24"
    dod_cidr_blocks     = ["198.51.100.0/24", "203.0.113.0/24"]
  }

  expect_failures = [
    var.dod_base_cidr_block,
  ]
}

run "reject_no_cidr_source_configured" {
  command = plan

  expect_failures = [
    var.dod_base_cidr_block,
  ]
}

run "reject_overlapping_dod_cidr_blocks" {
  command = plan

  variables {
    dod_cidr_blocks = ["198.51.100.0/23", "198.51.101.0/24"]
  }

  expect_failures = [
    var.dod_cidr_blocks,
  ]
}

run "reject_invalid_dod_cidr_blocks_count" {
  command = plan

  variables {
    dod_cidr_blocks = [
      "198.51.100.0/24",
      "198.51.101.0/24",
      "203.0.113.0/24",
    ]
    additional_regions = {
      region3 = "us-west1"
      region4 = "us-west2"
    }
    subnet_configs = {
      subnet1 = { name = "bcap-dod-subnet-r1" }
      subnet2 = { name = "bcap-dod-subnet-r2" }
      subnet3 = { name = "bcap-dod-subnet-r3" }
      subnet4 = { name = "bcap-dod-subnet-r4" }
    }
    router_configs = {
      router1 = { name = "bcap-router-r1" }
      router2 = { name = "bcap-router-r2" }
      router3 = { name = "bcap-router-r3" }
      router4 = { name = "bcap-router-r4" }
    }
    attachment_configs = {
      r1-ad1 = {
        name                     = "bcap-r1-ad1"
        router_key               = "router1"
        edge_availability_domain = "AVAILABILITY_DOMAIN_1"
      }
      r1-ad2 = {
        name                     = "bcap-r1-ad2"
        router_key               = "router1"
        edge_availability_domain = "AVAILABILITY_DOMAIN_2"
      }
      r2-ad1 = {
        name                     = "bcap-r2-ad1"
        router_key               = "router2"
        edge_availability_domain = "AVAILABILITY_DOMAIN_1"
      }
      r2-ad2 = {
        name                     = "bcap-r2-ad2"
        router_key               = "router2"
        edge_availability_domain = "AVAILABILITY_DOMAIN_2"
      }
      r3-ad1 = {
        name                     = "bcap-r3-ad1"
        router_key               = "router3"
        edge_availability_domain = "AVAILABILITY_DOMAIN_1"
      }
      r3-ad2 = {
        name                     = "bcap-r3-ad2"
        router_key               = "router3"
        edge_availability_domain = "AVAILABILITY_DOMAIN_2"
      }
      r4-ad1 = {
        name                     = "bcap-r4-ad1"
        router_key               = "router4"
        edge_availability_domain = "AVAILABILITY_DOMAIN_1"
      }
      r4-ad2 = {
        name                     = "bcap-r4-ad2"
        router_key               = "router4"
        edge_availability_domain = "AVAILABILITY_DOMAIN_2"
      }
    }
  }

  expect_failures = [
    var.dod_cidr_blocks,
  ]
}

run "reject_dod_cidr_block_split_smaller_than_slash_29" {
  command = plan

  variables {
    dod_cidr_blocks = ["198.51.100.0/29"]
  }

  expect_failures = [
    var.dod_cidr_blocks,
  ]
}

run "reject_non_canonical_dod_cidr_block" {
  command = plan

  variables {
    dod_cidr_blocks = ["198.18.0.0/23", "203.0.113.0/23"]
  }

  expect_failures = [
    var.dod_cidr_blocks,
  ]
}

run "reject_overlapping_explicit_subnet_cidrs" {
  command = plan

  variables {
    subnet_configs = {
      subnet1 = {
        name          = "bcap-dod-subnet-r1"
        ip_cidr_range = "198.51.100.0/24"
      }
      subnet2 = {
        name          = "bcap-dod-subnet-r2"
        ip_cidr_range = "198.51.100.128/25"
      }
    }
  }

  expect_failures = [
    var.subnet_configs,
  ]
}

run "reject_mixed_override_overlapping_calculated_cidr" {
  command = plan

  variables {
    dod_base_cidr_block = "10.0.0.0/24"
    subnet_configs = {
      subnet1 = {
        name = "bcap-dod-subnet-r1"
      }
      subnet2 = {
        name          = "bcap-dod-subnet-r2"
        ip_cidr_range = "10.0.0.0/26"
      }
    }
  }

  expect_failures = [
    google_compute_subnetwork.bcap_subnets,
  ]
}

run "reject_invalid_router_advertisement_scope" {
  command = plan

  variables {
    dod_base_cidr_block        = "10.0.0.0/24"
    router_advertisement_scope = "NONE"
  }

  expect_failures = [
    var.router_advertisement_scope,
  ]
}

run "reject_duplicate_per_router_advertised_range" {
  command = plan

  variables {
    dod_base_cidr_block = "10.0.0.0/24"
    router_configs = {
      router1 = {
        name = "bcap-router-r1"
        advertised_ip_ranges = [
          { range = "198.51.100.0/24" },
          { range = "198.51.100.0/24" },
        ]
      }
      router2 = {
        name = "bcap-router-r2"
      }
    }
  }

  expect_failures = [
    var.router_configs,
  ]
}

run "reject_invalid_additional_advertised_cidr" {
  command = plan

  variables {
    dod_base_cidr_block = "10.0.0.0/24"
    additional_advertised_ip_ranges = [
      { range = "not-a-cidr" }
    ]
  }

  expect_failures = [
    var.additional_advertised_ip_ranges,
  ]
}
