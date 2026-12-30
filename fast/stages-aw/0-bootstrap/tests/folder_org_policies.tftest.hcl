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

test {
  parallel = true
}

mock_provider "google" {
  mock_resource "google_assured_workloads_workload" {
    defaults = {
      display_name = "StellarEngine-test"
      resources = [
        {
          resource_id   = 111111111111
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }
}

mock_provider "google-beta" {}

mock_provider "local" {}

mock_provider "null" {}

mock_provider "time" {}

variables {
  alert_email = "admin@example.com"
  billing_account = {
    id = "000000-AAAAAA-000000"
  }
  bootstrap_project = "test-bootstrap-0"
  deploy_org_resources = {
    org_policies = false
  }
  factories_config = {
    org_policy = "./tests/fixtures/org-policies"
  }
  kms_protection_level = "HSM"
  organization = {
    domain      = "example.com"
    id          = 123456789012
    customer_id = "C00000000"
  }
  prefix = "test"
  regions = {
    primary = "us-east4"
  }
}

run "il5_folder_mode_excludes_aw_managed_baseline_policies" {
  command   = plan
  state_key = "il5_folder_mode_excludes_aw_managed_baseline_policies"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime   = "IL5"
      location = "us-east4"
    }
  }

  assert {
    condition = toset(local.aw_managed_policies) == toset([
      "cloudkms.allowedProtectionLevels",
      "compute.disableGlobalCloudArmorPolicy",
      "compute.disableGlobalLoadBalancing",
      "compute.setNewProjectDefaultToZonalDNSOnly",
      "compute.skipDefaultNetworkCreation",
      "gcp.resourceLocations",
      "gcp.restrictCmekCryptoKeyProjects",
      "gcp.restrictNonCmekServices",
      "gcp.restrictServiceUsage",
      "gcp.restrictTLSVersion",
      "iam.automaticIamGrantsForDefaultServiceAccounts",
      "iam.disableServiceAccountKeyCreation",
      "storage.publicAccessPrevention",
    ])
    error_message = "IL5 must populate the exact 13 AW-managed baseline policies."
  }

  assert {
    condition = alltrue([
      for c in local.aw_managed_policies : contains(keys(local.org_policies), c)
    ])
    error_message = "Test inputs must include all 13 AW-managed policies in local.org_policies."
  }

  assert {
    condition = alltrue([
      for c in local.aw_managed_policies : !contains(keys(local._root_folder_org_policies), c)
    ])
    error_message = "IL5 folder mode must exclude every constraint in local.aw_managed_policies."
  }

  assert {
    condition     = contains(keys(local._root_folder_org_policies), "storage.uniformBucketLevelAccess")
    error_message = "IL5 folder mode must keep non-AW-managed folder policies."
  }
}

run "il4_folder_mode_excludes_il4_aw_managed_policies" {
  command   = plan
  state_key = "il4_folder_mode_excludes_il4_aw_managed_policies"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime   = "IL4"
      location = "us-east4"
    }
  }

  assert {
    condition = toset(local.aw_managed_policies) == toset([
      "cloudkms.allowedProtectionLevels",
      "compute.disableGlobalCloudArmorPolicy",
      "compute.disableGlobalLoadBalancing",
      "gcp.resourceLocations",
      "gcp.restrictServiceUsage",
      "gcp.restrictTLSVersion",
    ])
    error_message = "IL4 must populate the exact 6 AW-managed policies."
  }

  assert {
    condition = alltrue([
      for c in local.aw_managed_policies : contains(keys(local.org_policies), c)
    ])
    error_message = "IL4 test inputs must include all 6 AW-managed policies in local.org_policies."
  }

  assert {
    condition = alltrue([
      for c in local.aw_managed_policies : !contains(keys(local._root_folder_org_policies), c)
    ])
    error_message = "IL4 folder mode must exclude every constraint in local.aw_managed_policies."
  }

  assert {
    condition     = contains(keys(local._root_folder_org_policies), "storage.publicAccessPrevention")
    error_message = "IL4 folder mode must keep IL5-only AW policies like storage.publicAccessPrevention."
  }
}

run "il2_folder_mode_excludes_il2_aw_managed_policies" {
  command   = plan
  state_key = "il2_folder_mode_excludes_il2_aw_managed_policies"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime   = "IL2"
      location = "us-east4"
    }
  }

  assert {
    condition = toset(local.aw_managed_policies) == toset([
      "compute.disableGlobalCloudArmorPolicy",
      "compute.disableGlobalLoadBalancing",
      "compute.requireOsLogin",
      "gcp.resourceLocations",
      "gcp.restrictServiceUsage",
      "gcp.restrictTLSVersion",
    ])
    error_message = "IL2 must populate the exact 6 AW-managed policies."
  }

  assert {
    condition = alltrue([
      for c in local.aw_managed_policies : contains(keys(local.org_policies), c)
    ])
    error_message = "IL2 test inputs must include all 6 AW-managed policies in local.org_policies."
  }

  assert {
    condition = alltrue([
      for c in local.aw_managed_policies : !contains(keys(local._root_folder_org_policies), c)
    ])
    error_message = "IL2 folder mode must exclude every constraint in local.aw_managed_policies."
  }

  assert {
    condition     = contains(keys(local._root_folder_org_policies), "storage.publicAccessPrevention")
    error_message = "IL2 folder mode must keep IL5-only AW policies like storage.publicAccessPrevention."
  }
}

run "fedramp_high_folder_mode_excludes_require_os_login" {
  command   = plan
  state_key = "fedramp_high_folder_mode_excludes_require_os_login"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime   = "FEDRAMP_HIGH"
      location = "us-east4"
    }
  }

  assert {
    condition = toset(local.aw_managed_policies) == toset([
      "compute.disableGlobalCloudArmorPolicy",
      "compute.disableGlobalLoadBalancing",
      "compute.requireOsLogin",
      "gcp.resourceLocations",
      "gcp.restrictServiceUsage",
      "gcp.restrictTLSVersion",
    ])
    error_message = "FedRAMP High must populate the exact 6 AW-managed policies."
  }

  assert {
    condition = alltrue([
      for c in local.aw_managed_policies : contains(keys(local.org_policies), c)
    ])
    error_message = "FedRAMP High test inputs must include all 6 AW-managed policies in local.org_policies."
  }

  assert {
    condition = alltrue([
      for c in local.aw_managed_policies : !contains(keys(local._root_folder_org_policies), c)
    ])
    error_message = "FedRAMP High folder mode must exclude every constraint in local.aw_managed_policies."
  }

  assert {
    condition     = contains(keys(local._root_folder_org_policies), "storage.publicAccessPrevention")
    error_message = "FedRAMP High folder mode must keep IL5-only AW policies like storage.publicAccessPrevention."
  }

  assert {
    condition     = contains(keys(local._root_folder_org_policies), "storage.uniformBucketLevelAccess")
    error_message = "FedRAMP High folder mode must keep non-AW-managed folder policies."
  }
}

run "fedramp_moderate_folder_mode_excludes_require_os_login" {
  command   = plan
  state_key = "fedramp_moderate_folder_mode_excludes_require_os_login"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime   = "FEDRAMP_MODERATE"
      location = "us-east4"
    }
  }

  assert {
    condition = toset(local.aw_managed_policies) == toset([
      "compute.requireOsLogin",
      "gcp.resourceLocations",
      "gcp.restrictServiceUsage",
      "gcp.restrictTLSVersion",
    ])
    error_message = "FedRAMP Moderate must populate the exact 4 AW-managed policies."
  }

  assert {
    condition = alltrue([
      for c in local.aw_managed_policies : contains(keys(local.org_policies), c)
    ])
    error_message = "FedRAMP Moderate test inputs must include all 4 AW-managed policies in local.org_policies."
  }

  assert {
    condition = alltrue([
      for c in local.aw_managed_policies : !contains(keys(local._root_folder_org_policies), c)
    ])
    error_message = "FedRAMP Moderate folder mode must exclude every constraint in local.aw_managed_policies."
  }

  assert {
    condition     = contains(keys(local._root_folder_org_policies), "iam.disableServiceAccountKeyCreation")
    error_message = "FedRAMP Moderate folder mode must keep iam.disableServiceAccountKeyCreation."
  }

  assert {
    condition     = contains(keys(local._root_folder_org_policies), "storage.publicAccessPrevention")
    error_message = "FedRAMP Moderate folder mode must keep storage.publicAccessPrevention."
  }
}

run "data_boundary_for_il5_normalizes_to_il5_policies" {
  command   = plan
  state_key = "data_boundary_for_il5_normalizes_to_il5_policies"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime   = "DATA_BOUNDARY_FOR_IL5"
      location = "us-east4"
    }
  }

  assert {
    condition = toset(local.aw_managed_policies) == toset([
      "cloudkms.allowedProtectionLevels",
      "compute.disableGlobalCloudArmorPolicy",
      "compute.disableGlobalLoadBalancing",
      "compute.setNewProjectDefaultToZonalDNSOnly",
      "compute.skipDefaultNetworkCreation",
      "gcp.resourceLocations",
      "gcp.restrictCmekCryptoKeyProjects",
      "gcp.restrictNonCmekServices",
      "gcp.restrictServiceUsage",
      "gcp.restrictTLSVersion",
      "iam.automaticIamGrantsForDefaultServiceAccounts",
      "iam.disableServiceAccountKeyCreation",
      "storage.publicAccessPrevention",
    ])
    error_message = "DATA_BOUNDARY_FOR_IL5 must normalize to the exact 13 IL5 AW-managed policies."
  }

  assert {
    condition = alltrue([
      for c in local.aw_managed_policies : !contains(keys(local._root_folder_org_policies), c)
    ])
    error_message = "DATA_BOUNDARY_FOR_IL5 folder mode must exclude every IL5 AW-managed policy."
  }
}

run "unlisted_regime_falls_back_to_default_policies" {
  command   = plan
  state_key = "unlisted_regime_falls_back_to_default_policies"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime   = "US_REGIONAL_ACCESS"
      location = "us-east4"
    }
  }

  assert {
    condition = toset(local.aw_managed_policies) == toset([
      "gcp.resourceLocations",
      "gcp.restrictServiceUsage",
      "gcp.restrictTLSVersion",
    ])
    error_message = "Unlisted regimes must fall back to the exact 3 policies in _default.yaml."
  }

  assert {
    condition = alltrue([
      for c in local.aw_managed_policies : !contains(keys(local._root_folder_org_policies), c)
    ])
    error_message = "Unlisted regime folder mode must exclude every constraint in _default.yaml."
  }
}

run "unspecified_regime_folder_mode_keeps_baseline_policies" {
  command   = plan
  state_key = "unspecified_regime_folder_mode_keeps_baseline_policies"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime   = "COMPLIANCE_REGIME_UNSPECIFIED"
      location = "us-east4"
    }
  }

  assert {
    condition     = length(local.aw_managed_policies) == 0
    error_message = "COMPLIANCE_REGIME_UNSPECIFIED must not exclude AW policies."
  }

  assert {
    condition = alltrue([
      for c in [
        "cloudkms.allowedProtectionLevels",
        "compute.disableGlobalCloudArmorPolicy",
        "compute.disableGlobalLoadBalancing",
        "compute.requireOsLogin",
        "compute.setNewProjectDefaultToZonalDNSOnly",
        "compute.skipDefaultNetworkCreation",
        "gcp.resourceLocations",
        "gcp.restrictCmekCryptoKeyProjects",
        "gcp.restrictNonCmekServices",
        "gcp.restrictServiceUsage",
        "gcp.restrictTLSVersion",
        "iam.automaticIamGrantsForDefaultServiceAccounts",
        "iam.disableServiceAccountKeyCreation",
        "storage.publicAccessPrevention",
      ] : contains(keys(local._root_folder_org_policies), c)
    ])
    error_message = "Non-AW folder mode must retain all baseline policies and compute.requireOsLogin."
  }
}

run "invalid_regime_rejected_by_validation" {
  command   = plan
  state_key = "invalid_regime_rejected_by_validation"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime   = "../_default"
      location = "us-east4"
    }
  }

  expect_failures = [
    var.assured_workloads,
  ]
}

run "compute_data_managed_pack_keeps_kms_pqc_tag_condition" {
  command   = plan
  state_key = "compute_data_managed_pack_keeps_kms_pqc_tag_condition"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime   = "COMPLIANCE_REGIME_UNSPECIFIED"
      location = "us-east4"
    }
    factories_config = {
      org_policy = "./tests/fixtures/org-policy-packs/compute-data-managed"
    }
  }

  assert {
    condition = file("./tests/fixtures/org-policy-packs/compute-data-managed/managed_policy.yaml") == replace(
      file("../../assets/org-policy-packs/compute-data-managed/managed_policy.yaml"),
      "<ORGANIZATION_ID>",
      tostring(var.organization.id)
    )
    error_message = "The fixture must equal the pack with <ORGANIZATION_ID> replaced by the test organization ID."
  }

  assert {
    condition = (
      local._root_folder_org_policies["cloudkms.allowedProtectionLevels"].rules[0].allow.values == ["SOFTWARE"] &&
      local._root_folder_org_policies["cloudkms.allowedProtectionLevels"].rules[0].condition.expression == "resource.matchTag('123456789012/pqc-kms', 'software-keys')"
    )
    error_message = "The pack must allow SOFTWARE only under the pqc-kms/software-keys tag condition."
  }

  assert {
    condition = (
      local._root_folder_org_policies["cloudkms.allowedProtectionLevels"].rules[1].allow.values == ["HSM"] &&
      local._root_folder_org_policies["cloudkms.allowedProtectionLevels"].rules[1].condition == null
    )
    error_message = "The pack must keep an unconditional HSM rule."
  }

  assert {
    condition     = length(local._org_policy_placeholder_keys) == 0
    error_message = "A pack with its placeholder replaced must pass the placeholder guard."
  }
}

run "compute_data_managed_pack_kms_skipped_on_il5" {
  command   = plan
  state_key = "compute_data_managed_pack_kms_skipped_on_il5"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime   = "IL5"
      location = "us-east4"
    }
    factories_config = {
      org_policy = "./tests/fixtures/org-policy-packs/compute-data-managed"
    }
  }

  assert {
    condition     = contains(keys(local.org_policies), "cloudkms.allowedProtectionLevels")
    error_message = "The pack must load cloudkms.allowedProtectionLevels into local.org_policies."
  }

  assert {
    condition     = !contains(keys(local._root_folder_org_policies), "cloudkms.allowedProtectionLevels")
    error_message = "IL5 folder mode must not overwrite the Assured Workloads cloudkms.allowedProtectionLevels policy."
  }

  assert {
    condition     = contains(keys(local._root_folder_org_policies), "compute.managed.vmCanIpForward")
    error_message = "IL5 folder mode must keep the other pack policies."
  }
}

run "unreplaced_pack_placeholder_rejected" {
  command   = plan
  state_key = "unreplaced_pack_placeholder_rejected"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    assured_workloads = {
      regime   = "COMPLIANCE_REGIME_UNSPECIFIED"
      location = "us-east4"
    }
    factories_config = {
      org_policy = "../../assets/org-policy-packs/compute-data-managed"
    }
  }

  expect_failures = [
    terraform_data.org_policy_placeholder_validation,
  ]
}
