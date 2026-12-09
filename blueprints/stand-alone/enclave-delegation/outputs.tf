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

output "assured_workload_name" {
  description = "Resource name of the created Assured Workloads workload, or null when adopting an existing folder or creating a standard folder."
  value       = try(module.enclave-folder.assured_workload.name, null)
}

output "billing_iam_binding_keys" {
  description = "Sorted keys of additive billing account IAM bindings managed for the enclave."
  value       = sort(keys(local._billing_iam_bindings_additive))
}

output "enclave_folder_id" {
  description = "Fully qualified enclave folder ID (`folders/<id>`) for Layer 0b `assured_workloads.existing_folder_id`."
  value       = module.enclave-folder.id
}

output "folder_iam_binding_keys" {
  description = "Sorted keys of additive folder IAM bindings managed on the enclave folder."
  value       = sort(keys(local._folder_iam_bindings_additive))
}

output "org_iam_binding_keys" {
  description = "Sorted keys of additive organization IAM handoff bindings managed for the enclave."
  value       = sort(keys(local._org_iam_bindings_additive))
}

output "scoped_access_policy_iam_binding_keys" {
  description = "Sorted keys of additive IAM bindings delegated on the enclave scoped Access Policy."
  value       = sort(keys(local._scoped_access_policy_iam_bindings_additive))
}

output "scoped_access_policy_id" {
  description = "Numeric ID of the enclave scoped Access Context Manager policy (without `accessPolicies/` prefix) for Stage 3 `vpc_sc.access_policy`, or null if disabled."
  value       = try(module.scoped-access-policy[0].id, null)
}

output "stage0_bootstrap_tfvars" {
  description = "Recommended Layer 0b `0-bootstrap` settings referencing this delegated enclave folder."
  value = {
    assured_workloads = {
      existing_folder_id = module.enclave-folder.id
      location           = lower(var.enclave_folder.location)
      regime             = var.enclave_folder.compliance_regime
    }
    deploy_org_resources = {
      audit_config                  = false
      custom_roles                  = false
      iam                           = false
      logging_settings              = false
      logging_sinks                 = false
      org_policies                  = false
      org_policy_custom_constraints = false
      workforce_identity_pool       = false
    }
  }
}

output "stage3_security_vpc_sc_tfvars" {
  description = "Recommended Layer 0b `3-security` `vpc_sc` settings scoped strictly to this enclave folder and its delegated Access Policy."
  value = {
    access_policy           = try(module.scoped-access-policy[0].id, null)
    project_id_search_scope = module.enclave-folder.id
    resource_discovery = {
      parent = module.enclave-folder.id
    }
  }
}
