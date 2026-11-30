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

# tfdoc:file:description Opt-in VPC Service Controls on PSA peerings.

locals {
  # Mirror the psa_configs lookup in branch-net-envs.tf and psc.tf so PSA
  # VPC-SC attaches whenever an environment has a servicenetworking.googleapis.com
  # peering (either via default peering in psc.tf or via var.psa_ranges).
  _psa_configs_by_env = {
    for k, _ in var.envs_folders : k => try(
      var.psa_ranges[lower(k)],
      var.psa_ranges[k],
      var.psa_ranges["dev"],
      []
    )
  }
  _psa_vpc_sc_envs = !var.enable_psa_vpc_sc ? {} : {
    for k, v in var.envs_folders : k => v
    if length(local._psa_configs_by_env[k]) == 0 || contains(
      [for c in local._psa_configs_by_env[k] : c.service_producer],
      "servicenetworking.googleapis.com"
    )
  }
}

resource "google_service_networking_vpc_service_controls" "psa" {
  for_each = local._psa_vpc_sc_envs
  project  = module.env-spoke-vpc[each.key].project_id
  network  = module.env-spoke-vpc[each.key].name
  service  = "servicenetworking.googleapis.com"
  enabled  = true
  depends_on = [
    module.env-spoke-vpc,
    google_service_networking_connection.default,
  ]
}
