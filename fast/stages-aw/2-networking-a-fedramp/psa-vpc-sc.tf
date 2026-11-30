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
  _psa_vpc_sc_envs = !var.enable_psa_vpc_sc ? {} : {
    for k, v in var.envs_folders : k => v
    if contains(
      [
        for c in lookup(
          var.psa_ranges,
          lower(k),
          lookup(var.psa_ranges, k, [])
        ) : c.service_producer
      ],
      "servicenetworking.googleapis.com"
    )
  }
}

resource "google_service_networking_vpc_service_controls" "psa" {
  for_each   = local._psa_vpc_sc_envs
  project    = module.env-spoke-vpc[each.key].project_id
  network    = module.env-spoke-vpc[each.key].name
  service    = "servicenetworking.googleapis.com"
  enabled    = true
  depends_on = [module.env-spoke-vpc]
}
