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

# tfdoc:file:description Opt-in environment and tenant folder org policies.

locals {
  _fop_config = (
    var.factories_config.folder_org_policies == null
    ? { envs = null, tenants = null }
    : var.factories_config.folder_org_policies
  )
  # Base directories. Each holds one subdirectory per folder key.
  _fop_bases = {
    for scope, path in {
      envs    = local._fop_config.envs
      tenants = local._fop_config.tenants
    } : scope => pathexpand(path) if path != null && trimspace(path) != ""
  }
  # Subdirectory names accepted under each base directory.
  _fop_folder_keys = {
    envs    = { for k, _ in var.envs_folders : k => lower(k) }
    tenants = { for k, _ in local.tenant_envs : k => lower(k) }
  }
  _fop_files = flatten([
    for scope, base in local._fop_bases : [
      for f in fileset(base, "*/*.yaml") : {
        dir   = dirname(f)
        path  = "${base}/${f}"
        scope = scope
      }
    ]
  ])
  _fop_unexpected_files = distinct(flatten([
    for scope, base in local._fop_bases : [
      for f in setsubtract(
        toset(concat(
          tolist(fileset(base, "*.yaml")),
          tolist(fileset(base, "*.yml")),
          tolist(fileset(base, "**/*.yaml")),
          tolist(fileset(base, "**/*.yml")),
        )),
        fileset(base, "*/*.yaml")
      ) : "${scope}/${f}"
    ]
  ]))
  _fop_unknown_dirs = distinct([
    for f in local._fop_files : "${f.scope}/${f.dir}"
    if !contains(values(local._fop_folder_keys[f.scope]), f.dir)
  ])
  _fop_invalid_yaml_files = distinct([
    for f in local._fop_files : f.path
    if !can(keys(yamldecode(file(f.path)))) ? true : !alltrue([
      for v in values(yamldecode(file(f.path))) : (
        v == null ? true : (
          !can(keys(v)) ? false : (
            # rules must be a sequence of mappings. Rules of different shapes,
            # such as one with a condition and one without, decode to a tuple
            # that tolist() rejects, so check each element instead.
            contains(keys(v), "rules")
            ? (
              v.rules != null &&
              !can(keys(v.rules)) &&
              can([for r in v.rules : keys(r)])
            )
            : true
          )
        )
      )
    ])
  ])
  _fop_valid_files = [
    for f in local._fop_files : f
    if !contains(local._fop_invalid_yaml_files, f.path)
  ]
  _fop_tenant_org_policies = {
    for k, v in var.tenants :
    k => (v.org_policies == null ? {} : v.org_policies)
  }
  # Constraint keys from factory YAML files and inline tenant maps.
  _fop_keys = distinct(concat(
    flatten([
      for f in local._fop_valid_files :
      keys(yamldecode(file(f.path)))
    ]),
    flatten([
      for _, policies in local._fop_tenant_org_policies : keys(policies)
    ])
  ))
  # Assured Workloads internal regulatory constraints, which Google Cloud
  # configures during onboarding and documents as not to be modified, plus
  # organization-only constraints that folders cannot carry.
  _fop_blocked_constraints = [
    "compute.disableInstanceDataAccessApis",
    "pubsub.managed.disableSubscriptionMessageTransforms",
    "pubsub.managed.disableTopicMessageTransforms",
    "resourcemanager.accessBoundaries",
    "spanner.disableMultiRegionInstanceIfNoLocationSelected",
    "sql.restrictNoncompliantDiagnosticDataAccess",
    "sql.restrictNoncompliantResourceCreation",
  ]
  # Legacy constraints that accept dry-run policies. Custom and managed
  # constraints always accept them.
  _fop_dry_run_legacy_constraints = [
    "gcp.restrictEndpointUsage",
    "gcp.restrictServiceUsage",
    "gcp.restrictTLSCipherSuites",
    "gcp.restrictTLSVersion",
  ]
  _fop_blocked_keys = [
    for k in local._fop_keys : k
    if contains(
      local._fop_blocked_constraints, trimprefix(k, "dry_run:")
    )
  ]
  _fop_invalid_dry_run_keys = [
    for k in local._fop_keys : k
    if startswith(k, "dry_run:") && !(
      can(regex(
        "^custom\\.[a-zA-Z][a-zA-Z0-9]{0,70}$",
        trimprefix(k, "dry_run:")
      )) ||
      can(regex(
        "^[a-z][a-z0-9-]*\\.managed\\.[a-zA-Z][a-zA-Z0-9]*$",
        trimprefix(k, "dry_run:")
      )) ||
      contains(
        local._fop_dry_run_legacy_constraints, trimprefix(k, "dry_run:")
      )
    )
  ]
  # Policy files and inline maps reach the API without templating, so a pack
  # placeholder such as <ORGANIZATION_ID> must be replaced before planning.
  _fop_placeholder_keys = distinct([
    for e in concat(
      flatten([
        for f in local._fop_valid_files : [
          for k, v in yamldecode(file(f.path)) : {
            name  = "${f.scope}/${f.dir}: ${k}"
            rules = try(v.rules[*], [])
          }
        ]
      ]),
      flatten([
        for t, policies in local._fop_tenant_org_policies : [
          for k, v in policies : {
            name  = "tenants.${t}.org_policies: ${k}"
            rules = try(v.rules[*], [])
          }
        ]
      ]),
    ) : e.name
    if anytrue([
      for s in flatten([
        for r in e.rules : concat(
          try(r.allow.values[*], []),
          try(r.deny.values[*], []),
          try([r.condition.expression], []),
        )
      ]) : can(regex("<[A-Z][A-Z0-9_]*>", s))
    ])
  ])
  _fop_enabled = (
    length(local._fop_bases) > 0 ||
    anytrue([
      for _, policies in local._fop_tenant_org_policies :
      length(policies) > 0
    ])
  )
  # Per-folder factory paths passed to modules/folder; null disables.
  folder_org_policy_paths = {
    for scope, folders in local._fop_folder_keys : scope => {
      for k, dir in folders : k => (
        lookup(local._fop_bases, scope, null) == null ||
        length(local._fop_invalid_yaml_files) > 0
        ? null
        : "${local._fop_bases[scope]}/${dir}"
      )
    }
  }
  folder_tenant_org_policies = local._fop_tenant_org_policies
}

# Plan-time guardrails for the opt-in folder org policy factories. Created
# only when a factory path or inline tenant map is set.
resource "terraform_data" "folder_org_policy_validation" {
  count = local._fop_enabled ? 1 : 0
  lifecycle {
    precondition {
      condition = length(local._fop_unexpected_files) == 0
      error_message = join(" ", [
        "Folder org policy factory files must reside directly under",
        "<folder-key>/*.yaml; move or rename unexpected files:",
        "${join(", ", local._fop_unexpected_files)}.",
      ])
    }
    precondition {
      condition = length(local._fop_unknown_dirs) == 0
      error_message = join(" ", [
        "Folder org policy factory subdirectories must match lowercased",
        "envs_folders keys (envs) or <env>-<tenant> keys (tenants):",
        "${join(", ", local._fop_unknown_dirs)}.",
      ])
    }
    precondition {
      condition = length(local._fop_invalid_yaml_files) == 0
      error_message = join(" ", [
        "Folder org policy factory files must decode to YAML mappings",
        "with object values and rules given as a list of mappings:",
        "${join(", ", local._fop_invalid_yaml_files)}.",
      ])
    }
    precondition {
      condition = length(local._fop_blocked_keys) == 0
      error_message = join(" ", [
        "Folder org policies must not manage Assured Workloads internal",
        "regulatory constraints or organization-only constraints:",
        "${join(", ", local._fop_blocked_keys)}.",
      ])
    }
    precondition {
      condition = length(local._fop_placeholder_keys) == 0
      error_message = join(" ", [
        "Folder org policy rule values or condition expressions contain an",
        "unreplaced <PLACEHOLDER>; replace it in the copied pack first:",
        "${join(", ", local._fop_placeholder_keys)}.",
      ])
    }
    precondition {
      condition = length(local._fop_invalid_dry_run_keys) == 0
      error_message = join(" ", [
        "The dry_run: prefix only supports custom constraints, managed",
        "constraints, gcp.restrictServiceUsage, gcp.restrictEndpointUsage,",
        "gcp.restrictTLSVersion, or gcp.restrictTLSCipherSuites:",
        "${join(", ", local._fop_invalid_dry_run_keys)}.",
      ])
    }
  }
}
