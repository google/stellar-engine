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

# tfdoc:file:description Decoupled multi-project tenant factory stage.

locals {
  _allowed_shared_vpc_agent_roles = toset([
    "roles/composer.sharedVpcAgent",
    "roles/compute.networkUser",
    "roles/container.hostServiceAgentUser",
    "roles/vpcaccess.user",
  ])
  _api_regex = "^[a-z0-9-]+\\.googleapis\\.com$"
  _cmek_companion_apis = {
    "composer.googleapis.com" = [
      "storage.googleapis.com",
    ]
    "container.googleapis.com" = [
      "compute.googleapis.com",
    ]
    "dataflow.googleapis.com" = [
      "compute.googleapis.com",
    ]
    "datafusion.googleapis.com" = [
      "compute.googleapis.com",
      "dataproc.googleapis.com",
      "pubsub.googleapis.com",
      "spanner.googleapis.com",
      "storage.googleapis.com",
    ]
  }
  _default_lien_reason = (
    "Managed by 4-tenant-factory. Set lifecycle_state to archived first."
  )
  # Roles that tenant IAM inputs never grant on folders, projects, or through
  # iam_self_roles unless var.allowed_privileged_roles exempts them. Keep in
  # sync with definitions.forbidden_role in schemas/tenant.schema.json.
  _forbidden_roles = toset([
    "roles/cloudkms.admin",
    "roles/compute.networkAdmin",
    "roles/compute.securityAdmin",
    "roles/compute.xpnAdmin",
    "roles/dns.admin",
    "roles/editor",
    "roles/iam.denyAdmin",
    "roles/iam.organizationRoleAdmin",
    "roles/iam.roleAdmin",
    "roles/iam.securityAdmin",
    "roles/iam.serviceAccountAdmin",
    "roles/iam.serviceAccountKeyAdmin",
    "roles/iam.serviceAccountTokenCreator",
    "roles/iam.serviceAccountUser",
    "roles/iam.workloadIdentityPoolAdmin",
    "roles/iam.workloadIdentityUser",
    "roles/logging.admin",
    "roles/logging.configWriter",
    "roles/orgpolicy.policyAdmin",
    "roles/owner",
    "roles/resourcemanager.folderAdmin",
    "roles/resourcemanager.folderIamAdmin",
    "roles/resourcemanager.lienModifier",
    "roles/resourcemanager.organizationAdmin",
    "roles/resourcemanager.projectIamAdmin",
    "roles/resourcemanager.tagAdmin",
    "roles/resourcemanager.tagUser",
    "roles/serviceusage.serviceUsageAdmin",
  ])
  _forbidden_roles_lower = toset([
    for role in local._forbidden_roles : lower(role)
  ])
  _allowed_privileged_roles = toset([
    for role in var.allowed_privileged_roles : trimspace(lower(role))
  ])
  _forbidden_project_roles = setsubtract(
    local._forbidden_roles_lower, local._allowed_privileged_roles
  )
  # actAs, token minting, and Workload Identity bound on a single tenant
  # service account are legitimate, so service_accounts.*.iam allows these
  # roles while every project and folder scoped input still rejects them.
  _sa_scoped_privileged_roles = toset([
    "roles/iam.serviceAccountTokenCreator",
    "roles/iam.serviceAccountUser",
    "roles/iam.workloadIdentityUser",
  ])
  _forbidden_sa_roles = setsubtract(
    local._forbidden_project_roles,
    toset([for role in local._sa_scoped_privileged_roles : lower(role)])
  )
  _automation_sa_member_regex = join("", [
    "^(group:|user:|serviceAccount:|",
    "principal(Set)?://iam\\.googleapis\\.com/)[^\\s]+$",
  ])
  _delegated_iam_member_regex = "^(group:|user:|serviceAccount:)[^\\s]+$"
  _default_sod_role_keys = [
    "tenant_key_manager",
    "tenant_project_admin",
    "tenant_readonly",
  ]
  _default_sod_roles = [
    for k in local._default_sod_role_keys : var.custom_roles[k]
    if contains(keys(var.custom_roles), k)
  ]
  _delegated_raw_roles = var.delegated_project_iam_admin.allowed_roles
  _delegated_resolved_roles = (
    !var.delegated_project_iam_admin.enabled
    ? []
    : sort(distinct(
      length(local._delegated_raw_roles) > 0
      ? [
        for role in local._delegated_raw_roles :
        lookup(local._custom_role_refs, role, role)
      ]
      : local._default_sod_roles
    ))
  )
  _delegated_iam_condition_expression = (
    length(local._delegated_resolved_roles) == 0
    ? ""
    : format(
      join("", [
        "api.getAttribute(",
        "'iam.googleapis.com/modifiedGrantsByRole', []",
        ").hasOnly([%s])",
      ]),
      join(",", formatlist("'%s'", local._delegated_resolved_roles))
    )
  )
  _allowed_custom_roles = toset([
    for role in var.allowed_custom_roles : trimspace(role)
  ])
  _custom_role_refs = {
    for k, v in var.custom_roles : "$custom_roles:${k}" => v
  }
  _role_id_regexes = {
    organization = "^organizations/[0-9]+/roles/[A-Za-z0-9_.]{3,64}$"
    predefined   = "^roles/[A-Za-z0-9_.-]+$"
    project      = "^projects/[a-z0-9.:-]+/roles/[A-Za-z0-9_.]{3,64}$"
    reference    = "^\\$custom_roles:[A-Za-z0-9_-]+$"
  }
  _gcp_id_regex = "^[a-z][a-z0-9-]{4,28}[a-z0-9]$"
  _kms_key_id_regex = join("", [
    "^projects/[^/]+/locations/[^/]+/",
    "keyRings/[^/]+/cryptoKeys/[^/]+$",
  ])
  _project_template_keys = toset([
    "contacts",
    "kms_services",
    "labels",
    "metric_scopes",
    "services",
    "shared_vpc_service_grants",
  ])
  _subnet_regex       = "^[a-z]+-[a-z]+[0-9]+/[a-z][a-z0-9-]*$"
  _svpc_grant_regex   = "^\\$service_agents:[a-z0-9-]+\\.googleapis\\.com$"
  _tenant_key_regex   = "^[a-z][a-z0-9-]*/[a-z]([a-z0-9-]{0,18}[a-z0-9])?$"
  _tenant_slug_regex  = "^[a-z]([a-z0-9-]{0,18}[a-z0-9])?$"
  _yaml_content_regex = "(?m)^[ \\t]*[^#\\s]"
  _gcs_resman_outputs = (
    length(data.google_storage_bucket_object_content.resman_outputs) > 0
    ? try(
      jsondecode(
        data.google_storage_bucket_object_content.resman_outputs[0].content
      ),
      {}
    )
    : {}
  )
  _gcs_environment_folders = {
    for k, v in try(local._gcs_resman_outputs.folder_ids.envs, {}) :
    lower(k) => v if v != null
  }
  _var_environment_folders = {
    for k, v in coalesce(try(var.folder_ids.envs, null), {}) :
    lower(k) => v if v != null
  }
  _service_agents_raw = yamldecode(file(
    "${path.module}/../../../modules/project/service-agents.yaml"
  ))
  _service_agent_names = toset([
    for entry in local._service_agents_raw : entry.name
  ])
  # Non-primary Vertex AI service agents are provisioned lazily on first
  # feature use rather than at aiplatform.googleapis.com enablement, so
  # default IAM grants fail on fresh projects unless excluded via skip_iam.
  _lazy_vertex_service_agents = toset([
    for entry in local._service_agents_raw : entry.name
    if try(entry.api, null) == "aiplatform.googleapis.com" &&
    !try(entry.is_primary, false) &&
    try(entry.role, null) != null
  ])
  _service_agent_alias_apis = merge([
    for entry in local._service_agents_raw : {
      for alias in concat([entry.name], try(entry.aliases, [])) :
      alias => coalesce(try(entry.api, null), "compute.googleapis.com")
    }
  ]...)
  _svpc_grants_raw = yamldecode(file(
    "${path.module}/../../../modules/project/sharedvpc-agent-iam.yaml"
  ))
  _svpc_grant_companion_apis = {
    for entry in local._svpc_grants_raw : entry.service => distinct(compact(
      concat(
        [entry.service],
        [
          for agent_alias in keys(try(entry.agents, {})) :
          lookup(local._service_agent_alias_apis, agent_alias, null)
        ]
      )
    ))
  }
  # Host project roles that each modules/project Shared VPC preset grants.
  _svpc_grant_roles = {
    for entry in local._svpc_grants_raw : entry.service => toset(flatten(
      values(try(entry.agents, {}))
    ))
  }
  # Presets granting host project roles outside the agent role allowlist,
  # such as GKE (compute.securityAdmin) and Datastream (compute.networkAdmin).
  _privileged_svpc_grant_apis = toset([
    for svc, roles in local._svpc_grant_roles : svc
    if length(setsubtract(roles, local._allowed_shared_vpc_agent_roles)) > 0
  ])
  _project_templates_path = (
    var.factories_config.project_templates_path == null
    ? null
    : (
      startswith(var.factories_config.project_templates_path, "/") ||
      startswith(var.factories_config.project_templates_path, "~")
      ? pathexpand(var.factories_config.project_templates_path)
      : "${path.module}/${var.factories_config.project_templates_path}"
    )
  )
  # Template and tenant files are decoded without try() so YAML syntax errors
  # abort the plan. Empty or comment-only files skip yamldecode and, like
  # non-mapping documents, fail tenant_validation instead of being dropped.
  _project_template_docs = {
    for f in try(fileset(local._project_templates_path, "**/*.yaml"), []) :
    trimsuffix(f, ".yaml") => (
      length(regexall(
        local._yaml_content_regex,
        file("${local._project_templates_path}/${f}")
      )) == 0
      ? null
      : yamldecode(file("${local._project_templates_path}/${f}"))
    )
  }
  _invalid_project_templates = sort([
    for k, doc in local._project_template_docs : k if !can(keys(doc))
  ])
  _project_templates = {
    for k, doc in local._project_template_docs : k => doc if can(keys(doc))
  }
  _tenants_data_path = (
    var.factories_config.tenants_data_path == null
    ? null
    : (
      startswith(var.factories_config.tenants_data_path, "/") ||
      startswith(var.factories_config.tenants_data_path, "~")
      ? pathexpand(var.factories_config.tenants_data_path)
      : "${path.module}/${var.factories_config.tenants_data_path}"
    )
  )
  _yaml_tenant_docs = {
    for f in try(fileset(local._tenants_data_path, "**/*.yaml"), []) :
    f => (
      length(regexall(
        local._yaml_content_regex,
        file("${local._tenants_data_path}/${f}")
      )) == 0
      ? null
      : yamldecode(file("${local._tenants_data_path}/${f}"))
    )
  }
  _invalid_yaml_tenant_files = sort([
    for f, doc in local._yaml_tenant_docs : f if !can(keys(doc))
  ])
  _yaml_tenant_files = {
    for f, doc in local._yaml_tenant_docs :
    replace(trimsuffix(f, ".yaml"), "/", "-") => doc if can(keys(doc))
  }
  _yaml_tenants = {
    for f, data in local._yaml_tenant_files :
    format(
      "%s/%s",
      try(data.environment, ""),
      coalesce(try(data.tenant_id, null), f)
      ) => {
      data        = data
      tenant_slug = coalesce(try(data.tenant_id, null), f)
    }
  }
  _hcl_tenants = {
    for tk, tv in var.tenants :
    format(
      "%s/%s",
      tv.environment,
      coalesce(tv.tenant_id, trimprefix(tk, "${tv.environment}/"))
      ) => {
      data = tv
      tenant_slug = coalesce(
        tv.tenant_id,
        trimprefix(tk, "${tv.environment}/")
      )
    }
  }
  _tenants_raw = merge(local._yaml_tenants, local._hcl_tenants)
  _tenants_have_org_policies = anytrue(flatten([
    for tk, entry in local._tenants_raw : concat(
      [try(entry.data.org_policies, null) != null],
      [
        for pk, pv in try(entry.data.projects, {}) :
        try(pv.org_policies, null) != null
      ]
    )
  ]))
  # Folder, project, and iam_self_roles grants (project scope) versus grants
  # on a tenant workload service account resource (service account scope).
  _project_scoped_roles = flatten([
    for tk, tv in local.tenants : concat(
      keys(tv.iam),
      flatten([
        for pk, pv in tv.projects : concat(
          keys(pv.iam),
          flatten(values(pv.iam_by_principals)),
          [for bk, bv in pv.iam_bindings_additive : bv.role],
          flatten([
            for sk, sv in pv.service_accounts : sv.iam_self_roles
          ])
        )
      ])
    )
  ])
  _sa_scoped_roles = flatten([
    for tk, tv in local.tenants : [
      for pk, pv in tv.projects : [
        for sk, sv in pv.service_accounts : keys(sv.iam)
      ]
    ]
  ])
  _all_tenant_roles = concat(
    local._project_scoped_roles, local._sa_scoped_roles
  )
  _all_shared_vpc_agent_roles = flatten([
    for pk, pv in local.tenant_projects :
    keys(pv.shared_vpc_service_agent_iam)
  ])
  _all_shared_vpc_agent_members = flatten([
    for pk, pv in local.tenant_projects :
    flatten(values(pv.shared_vpc_service_agent_iam))
  ])
  _all_shared_vpc_grant_apis = flatten([
    for pk, pv in local.tenant_projects : [
      for grant in pv.shared_vpc_service_grants :
      trimprefix(grant, "$service_agents:")
    ]
  ])
  _all_shared_vpc_grants = flatten([
    for pk, pv in local.tenant_projects : pv.shared_vpc_service_grants
  ])
  _all_shared_vpc_subnets = flatten([
    for pk, pv in local.tenant_projects : pv.shared_vpc_subnets
  ])
  _all_kms_services = flatten([
    for pk, pv in local.tenant_projects : keys(pv.kms_services)
  ])
  _all_kms_key_refs = concat(
    flatten([
      for pk, pv in local.tenant_projects : flatten(values(pv.kms_services))
    ]),
    compact([
      for tk, tv in local.tenants : try(tv.automation.bucket_kms_key, null)
    ]),
    compact([
      for tk, tv in local.tenants : try(tv.logging.bucket_kms_key, null)
    ]),
    compact([
      for tk, tv in local.tenants :
      try(tv.logging.siem_pubsub.kms_key, null)
    ]),
    compact([
      var.logging.kms_key,
      var.logging.pubsub_kms_key,
    ])
  )
  _all_automation_sa_iam_roles = flatten([
    for tk, tv in local.tenants :
    tv.automation == null ? [] : [
      for sk, sv in tv.automation.service_accounts : keys(sv.iam)
    ]
  ])
  _all_automation_sa_iam_members = flatten([
    for tk, tv in local.tenants :
    tv.automation == null ? [] : [
      for sk, sv in tv.automation.service_accounts : flatten(values(sv.iam))
    ]
  ])
  _all_automation_sa_iam_non_empty = alltrue(flatten([
    for tk, tv in local.tenants :
    tv.automation == null ? [] : [
      for sk, sv in tv.automation.service_accounts : [
        for role, members in sv.iam : length(members) > 0
      ]
    ]
  ]))
  _all_delegated_iam_principals = flatten([
    for tk, tv in local.tenants : concat(
      tv.delegated_iam_admin_principals,
      flatten([
        for pk, pv in tv.projects : pv.delegated_iam_admin_principals
      ])
    )
  ])
  _all_service_agent_skip_iam = concat(
    var.service_agents_config.skip_iam,
    flatten([
      for tk, tv in local.tenants : [
        for pk, pv in tv.projects : pv.service_agents_config.skip_iam
      ]
    ])
  )
  _all_computed_project_ids = [
    for pk, pv in local.tenant_projects : "${var.prefix}-${pv.name}"
  ]
  _all_automation_sa_ids = flatten([
    for tk, tv in local.tenants :
    tv.automation == null ? [] : [
      for sk in keys(tv.automation.service_accounts) :
      "${replace(tv.folder_key, "/", "-")}-${sk}"
    ]
  ])
  default_storage_location = coalesce(
    var.storage_location,
    try(var.regions.primary, null),
    "us-east4"
  )
  environment_folders = merge(
    local._var_environment_folders,
    local._gcs_environment_folders,
    var.environment_folders
  )
  # Stage 2 host_project_ids is a per-environment fallback and explicit
  # shared_vpc_host_projects entries take precedence. The Stage 2 hub host
  # project is never a tenant attachment target.
  environment_host_projects = merge(
    {
      for k, v in var.host_project_ids : lower(k) => v
      if v != null && lower(k) != "hub"
    },
    var.shared_vpc_host_projects
  )
  tenants = {
    for tk, entry in local._tenants_raw : tk => {
      automation = (
        try(entry.data.automation, null) == null
        ? null
        : {
          # The Stage 0 state key is a fallback only inside the Stage 0
          # automation project, whose GCS service agent Stage 0 authorizes.
          bucket_kms_key = try(coalesce(
            try(entry.data.automation.bucket_kms_key, null),
            (
              try(coalesce(
                try(entry.data.automation.project_id, null),
                try(var.automation.project_id, null)
              ), null) == try(var.automation.project_id, null)
              ? try(var.automation.kms_keys.gcs, null)
              : null
            )
          ), null)
          bucket_location = try(entry.data.automation.bucket_location, null)
          create_bucket = coalesce(
            try(entry.data.automation.create_bucket, null),
            true
          )
          project_id = try(coalesce(
            try(entry.data.automation.project_id, null),
            try(var.automation.project_id, null)
          ), null)
          service_accounts = {
            for sk, sv in try(entry.data.automation.service_accounts, {}) :
            sk => {
              description  = try(sv.description, null)
              display_name = try(sv.display_name, null)
              iam          = try(sv.iam, null) == null ? {} : sv.iam
            }
          }
        }
      )
      contacts = try(entry.data.contacts, {})
      delegated_iam_admin_principals = (
        try(entry.data.delegated_iam_admin_principals, null) == null
        ? []
        : entry.data.delegated_iam_admin_principals
      )
      descriptive_name = coalesce(
        try(entry.data.descriptive_name, null),
        entry.tenant_slug
      )
      environment = try(entry.data.environment, "")
      folder_key = format(
        "%s/%s",
        try(entry.data.environment, ""),
        entry.tenant_slug
      )
      iam    = try(entry.data.iam, {})
      labels = try(entry.data.labels, {})
      lifecycle_state = coalesce(
        try(entry.data.lifecycle_state, null),
        "active"
      )
      logging = (
        try(entry.data.logging, null) == null
        ? null
        : {
          bucket_kms_key = try(entry.data.logging.bucket_kms_key, null)
          bucket_name    = try(entry.data.logging.bucket_name, null)
          enabled = coalesce(
            try(entry.data.logging.enabled, null),
            true
          )
          filter = (
            try(entry.data.logging.filter, null) == null
            ? ""
            : entry.data.logging.filter
          )
          location   = try(entry.data.logging.location, null)
          project_id = try(entry.data.logging.project_id, null)
          retention_days = coalesce(
            try(entry.data.logging.retention_days, null),
            30
          )
          siem_pubsub = (
            try(entry.data.logging.siem_pubsub, null) == null
            ? null
            : {
              ack_deadline_seconds = coalesce(
                try(
                  entry.data.logging.siem_pubsub.ack_deadline_seconds,
                  null
                ),
                60
              )
              enabled = coalesce(
                try(entry.data.logging.siem_pubsub.enabled, null),
                true
              )
              expiration_policy_ttl = (
                try(
                  entry.data.logging.siem_pubsub.expiration_policy_ttl,
                  null
                ) == null
                ? ""
                : entry.data.logging.siem_pubsub.expiration_policy_ttl
              )
              filter   = try(entry.data.logging.siem_pubsub.filter, null)
              kms_key  = try(entry.data.logging.siem_pubsub.kms_key, null)
              location = try(entry.data.logging.siem_pubsub.location, null)
              message_retention_duration = coalesce(
                try(
                  entry.data.logging.siem_pubsub.message_retention_duration,
                  null
                ),
                "604800s"
              )
              subscribers = (
                try(entry.data.logging.siem_pubsub.subscribers, null) == null
                ? []
                : entry.data.logging.siem_pubsub.subscribers
              )
              topic_name = try(
                entry.data.logging.siem_pubsub.topic_name,
                null
              )
            }
          )
        }
      )
      projects = {
        for pk, pv in try(entry.data.projects, {}) : pk => {
          billing_enabled = coalesce(try(pv.billing_enabled, null), true)
          contacts        = try(pv.contacts, {})
          delegated_iam_admin_principals = (
            try(pv.delegated_iam_admin_principals, null) == null
            ? []
            : pv.delegated_iam_admin_principals
          )
          descriptive_name = try(pv.descriptive_name, null)
          iam              = try(pv.iam, {})
          iam_bindings_additive = {
            for bk, bv in try(pv.iam_bindings_additive, {}) : bk => {
              member    = bv.member
              role      = bv.role
              condition = try(bv.condition, null)
            }
          }
          iam_by_principals = try(pv.iam_by_principals, {})
          kms_services      = try(pv.kms_services, {})
          labels            = try(pv.labels, {})
          lien_reason       = try(pv.lien_reason, null)
          metric_scopes     = try(pv.metric_scopes, [])
          name              = try(pv.name, null)
          project_template  = try(pv.project_template, null)
          service_accounts = {
            for sk, sv in try(pv.service_accounts, {}) : sk => {
              description    = try(sv.description, null)
              display_name   = try(sv.display_name, null)
              iam            = try(sv.iam, {})
              iam_self_roles = try(sv.iam_self_roles, [])
            }
          }
          service_agents_config = {
            create_primary_agents = try(
              pv.service_agents_config.create_primary_agents,
              null
            )
            grant_default_roles = try(
              pv.service_agents_config.grant_default_roles,
              null
            )
            skip_iam = (
              try(pv.service_agents_config.skip_iam, null) == null
              ? []
              : pv.service_agents_config.skip_iam
            )
          }
          services                 = try(pv.services, [])
          shared_vpc_host_project  = try(pv.shared_vpc_host_project, null)
          shared_vpc_network_users = try(pv.shared_vpc_network_users, [])
          shared_vpc_service_agent_iam = try(
            pv.shared_vpc_service_agent_iam, {}
          )
          shared_vpc_service_grants = try(pv.shared_vpc_service_grants, [])
          shared_vpc_subnets        = try(pv.shared_vpc_subnets, [])
          tag_bindings              = try(pv.tag_bindings, {})
          vpc_sc_perimeter          = try(pv.vpc_sc_perimeter, null)
        }
      }
      tag_bindings = try(entry.data.tag_bindings, {})
      tenant_slug  = entry.tenant_slug
    }
  }
  pf_folders = {
    for tk, tv in local.tenants : tv.folder_key => merge(
      {
        contacts            = tv.contacts
        deletion_protection = tv.lifecycle_state == "active"
        iam                 = tv.iam
        name                = tv.descriptive_name
        parent = lookup(
          local.environment_folders, tv.environment, null
        )
        tag_bindings = tv.tag_bindings
      },
      (
        tv.automation == null || try(tv.automation.project_id, null) == null
        ? {}
        : {
          automation = merge(
            {
              prefix  = var.prefix
              project = tv.automation.project_id
              service_accounts = {
                for sk, sv in tv.automation.service_accounts : sk => {
                  description = coalesce(
                    sv.description,
                    "Tenant ${tv.tenant_slug} ${sk} automation SA."
                  )
                  display_name = coalesce(
                    sv.display_name,
                    "Tenant ${tv.tenant_slug} ${sk} automation."
                  )
                  iam = sv.iam
                  iam_project_roles = {
                    (tv.automation.project_id) = [
                      "roles/serviceusage.serviceUsageConsumer"
                    ]
                  }
                }
              }
            },
            !tv.automation.create_bucket ? {} : {
              bucket = {
                encryption_key = (
                  tv.automation.bucket_kms_key == null
                  ? null
                  : lookup(
                    var.kms_keys,
                    tv.automation.bucket_kms_key,
                    tv.automation.bucket_kms_key
                  )
                )
                # Only archived tenants can arm state bucket destruction, so a
                # sandbox teardown never arms it on active tenants.
                force_destroy = (
                  tv.lifecycle_state == "archived" && var.force_destroy
                )
                iam = merge(
                  # Evict default GCS legacy object convenience roles so
                  # project basic roles cannot read or tamper with tfstate.
                  {
                    "roles/storage.legacyObjectOwner"  = []
                    "roles/storage.legacyObjectReader" = []
                  },
                  contains(keys(tv.automation.service_accounts), "rw") ? {
                    "roles/storage.objectAdmin" = [
                      format(
                        "$iam_principals:service_accounts/%s/automation/rw",
                        tv.folder_key
                      )
                    ]
                  } : {},
                  contains(keys(tv.automation.service_accounts), "ro") ? {
                    "roles/storage.objectViewer" = [
                      format(
                        "$iam_principals:service_accounts/%s/automation/ro",
                        tv.folder_key
                      )
                    ]
                  } : {}
                )
                location = coalesce(
                  tv.automation.bucket_location,
                  local.default_storage_location
                )
                name                        = "tf-state"
                public_access_prevention    = "enforced"
                uniform_bucket_level_access = true
                versioning                  = true
              }
            }
          )
        }
      )
    )
  }
  # Templates merge only these attributes into each project; unknown template
  # keys fail tenant_validation.
  _tenant_projects_flat = flatten([
    for tk, tv in local.tenants : [
      for pk, pv in tv.projects : [
        for tpl in [
          try(local._project_templates[pv.project_template], {})
          ] : {
          key             = "${tv.environment}/${tv.tenant_slug}/${pk}"
          tenant_slug     = tv.tenant_slug
          project_key     = pk
          environment     = tv.environment
          folder_key      = tv.folder_key
          lifecycle_state = tv.lifecycle_state
          kms_services    = merge(try(tpl.kms_services, {}), pv.kms_services)
          shared_vpc_service_grants = distinct(concat(
            try(tpl.shared_vpc_service_grants, []),
            pv.shared_vpc_service_grants
          ))
          template = {
            contacts      = try(tpl.contacts, {})
            labels        = try(tpl.labels, {})
            metric_scopes = try(tpl.metric_scopes, [])
            services      = try(tpl.services, [])
          }
          tenant  = tv
          project = pv
        }
      ]
    ]
  ])
  _tenant_project_services = {
    for item in local._tenant_projects_flat : item.key => distinct(concat(
      item.template.services,
      item.project.services,
      [
        for svc in keys(item.kms_services) : svc
        if can(regex(local._api_regex, svc))
      ],
      flatten([
        for svc in keys(item.kms_services) :
        lookup(local._cmek_companion_apis, svc, [])
      ]),
      flatten([
        for grant in item.shared_vpc_service_grants : lookup(
          local._svpc_grant_companion_apis,
          trimprefix(grant, "$service_agents:"),
          [trimprefix(grant, "$service_agents:")]
        )
        if endswith(
          trimprefix(grant, "$service_agents:"),
          ".googleapis.com"
        )
      ]),
      compact([
        for member in flatten(
          values(item.project.shared_vpc_service_agent_iam)
          ) : lookup(
          local._service_agent_alias_apis,
          trimprefix(member, "$service_agents:"),
          null
        )
      ])
    ))
  }
  tenant_projects = {
    for item in local._tenant_projects_flat : item.key => {
      bigquery_kms_keys = distinct([
        for ref in lookup(item.kms_services, "bigquery.googleapis.com", []) :
        lookup(var.kms_keys, ref, ref)
      ])
      billing_account = (
        var.billing_linkage_mode == "managed"
        ? try(var.billing_account.id, null)
        : null
      )
      billing_enabled = item.project.billing_enabled
      contacts = merge(
        item.template.contacts,
        item.tenant.contacts,
        item.project.contacts
      )
      delegated_iam_admin_principals = distinct(concat(
        item.tenant.delegated_iam_admin_principals,
        item.project.delegated_iam_admin_principals
      ))
      deletion_policy = (
        item.lifecycle_state == "active"
        ? "PREVENT"
        : (var.force_destroy ? "DELETE" : "ABANDON")
      )
      descriptive_name = coalesce(
        item.project.descriptive_name,
        "${item.tenant.descriptive_name} ${item.project_key}"
      )
      effective_iam_bindings_additive = merge(
        item.project.iam_bindings_additive,
        (
          !var.delegated_project_iam_admin.enabled
          ? {}
          : {
            for principal in distinct(concat(
              item.tenant.delegated_iam_admin_principals,
              item.project.delegated_iam_admin_principals
              )) : format(
              "delegated-project-iam-admin-%s",
              substr(sha256(principal), 0, 12)
              ) => {
              condition = {
                description = join(" ", [
                  "Restricts project IAM changes to allowlisted tenant",
                  "roles.",
                ])
                expression = local._delegated_iam_condition_expression
                title      = "delegated_tenant_project_iam_admin"
              }
              member = principal
              role   = "roles/resourcemanager.projectIamAdmin"
            }
          }
        )
      )
      environment           = item.environment
      folder_key            = item.folder_key
      iam                   = item.project.iam
      iam_bindings_additive = item.project.iam_bindings_additive
      iam_by_principals     = item.project.iam_by_principals
      kms_services          = item.kms_services
      labels = merge(
        item.template.labels,
        item.tenant.labels,
        item.project.labels,
        {
          environment     = item.environment
          lifecycle_state = item.lifecycle_state
          tenant          = item.tenant_slug
        }
      )
      lien_reason = (
        item.lifecycle_state == "active"
        ? coalesce(item.project.lien_reason, local._default_lien_reason)
        : null
      )
      metric_scopes = distinct(concat(
        item.template.metric_scopes,
        item.project.metric_scopes
      ))
      name = coalesce(
        item.project.name,
        "${item.environment}-${item.tenant_slug}-${item.project_key}"
      )
      # shared_vpc_service_grants merges template and project grants, so
      # template-inherited grants also attach the project.
      needs_shared_vpc = (
        item.project.shared_vpc_host_project != null ||
        length(item.project.shared_vpc_subnets) > 0 ||
        length(item.project.shared_vpc_network_users) > 0 ||
        length(item.project.shared_vpc_service_agent_iam) > 0 ||
        length(item.shared_vpc_service_grants) > 0
      )
      project_template = item.project.project_template
      # The host project always comes from the stage environment mapping;
      # shared_vpc_host_project is only an assertion checked at plan time.
      resolved_host_project = lookup(
        local.environment_host_projects, item.environment, null
      )
      service_accounts = item.project.service_accounts
      service_agents_config = {
        create_primary_agents = coalesce(
          item.project.service_agents_config.create_primary_agents,
          var.service_agents_config.create_primary_agents
        )
        grant_default_roles = coalesce(
          item.project.service_agents_config.grant_default_roles,
          var.service_agents_config.grant_default_roles
        )
        # Never allow tenant manifests to grant roles/editor to cloudservices.
        grant_service_agent_editor = false
        skip_iam = setunion(
          (
            var.service_agents_config.skip_lazy_vertex_agents && contains(
              local._tenant_project_services[item.key],
              "aiplatform.googleapis.com"
            )
            ? local._lazy_vertex_service_agents
            : toset([])
          ),
          toset(var.service_agents_config.skip_iam),
          toset(item.project.service_agents_config.skip_iam)
        )
      }
      service_encryption_key_ids = {
        for svc, key_refs in item.kms_services : svc => [
          for ref in key_refs : lookup(var.kms_keys, ref, ref)
        ]
        if(
          svc != "bigquery.googleapis.com" &&
          can(regex(local._api_regex, svc))
        )
      }
      services                     = local._tenant_project_services[item.key]
      shared_vpc_host_project      = item.project.shared_vpc_host_project
      shared_vpc_network_users     = item.project.shared_vpc_network_users
      shared_vpc_service_agent_iam = item.project.shared_vpc_service_agent_iam
      shared_vpc_service_grants    = item.shared_vpc_service_grants
      shared_vpc_subnets           = item.project.shared_vpc_subnets
      tag_bindings                 = item.project.tag_bindings
      vpc_sc = (
        item.project.vpc_sc_perimeter == null
        ? null
        : {
          is_dry_run = coalesce(
            try(item.project.vpc_sc_perimeter.is_dry_run, null),
            false
          )
          perimeter_name = item.project.vpc_sc_perimeter.perimeter_name
        }
      )
    }
  }
  configured_tenant_projects = {
    for pk, pv in local.tenant_projects : pk => pv
    if var.billing_linkage_mode != "external_gate" || pv.billing_enabled
  }
  tenant_project_shared_vpc = {
    for k, v in local.tenant_projects : k => (
      !v.needs_shared_vpc || v.resolved_host_project == null
      ? {
        host_project             = null
        network_subnet_users     = {}
        network_users            = []
        service_agent_iam        = {}
        service_agent_subnet_iam = {}
        service_iam_grants       = []
      }
      : {
        host_project = v.resolved_host_project
        network_subnet_users = (
          length(v.shared_vpc_subnets) == 0 ||
          length(v.shared_vpc_network_users) == 0
          ? {}
          : {
            for subnet in v.shared_vpc_subnets :
            subnet => v.shared_vpc_network_users
          }
        )
        # Never grant host-project-wide roles/compute.networkUser to tenant
        # principals; tenant_validation requires shared_vpc_subnets instead.
        network_users     = []
        service_agent_iam = v.shared_vpc_service_agent_iam
        service_agent_subnet_iam = {
          for subnet in v.shared_vpc_subnets : subnet => distinct(compact([
            contains(v.services, "compute.googleapis.com")
            ? "cloudservices"
            : null,
            contains(v.services, "container.googleapis.com")
            ? "container-engine"
            : null,
          ]))
          if(
            contains(v.services, "compute.googleapis.com") ||
            contains(v.services, "container.googleapis.com")
          )
        }
        service_iam_grants = v.shared_vpc_service_grants
      }
    )
  }
  tenant_bigquery_projects = {
    for pk, pv in local.configured_tenant_projects : pk => pv
    if length(pv.bigquery_kms_keys) > 0
  }
  tenant_bigquery_cmek = merge([
    for pk, pv in local.tenant_bigquery_projects : {
      for idx, key_id in pv.bigquery_kms_keys : "${pk}/${idx}" => {
        crypto_key_id = key_id
        project_key   = pk
      }
    }
  ]...)
  tenant_workload_sas = merge([
    for pk, pv in local.configured_tenant_projects : {
      for sk, sv in pv.service_accounts : "${pk}/${sk}" => {
        description    = sv.description
        display_name   = sv.display_name
        iam            = sv.iam
        iam_self_roles = sv.iam_self_roles
        name           = sk
        project_key    = pk
      }
    }
  ]...)
  project_context = {
    custom_roles = var.custom_roles
    folder_ids   = module.project-factory.folder_ids
    kms_keys     = var.kms_keys
  }
}

data "google_storage_bucket_object_content" "resman_outputs" {
  count = (
    var.read_stage_outputs_from_gcs &&
    try(var.automation.outputs_bucket, null) != null
  ) ? 1 : 0
  bucket = var.automation.outputs_bucket
  name   = "tfvars/1-resman.auto.tfvars.json"
}

resource "terraform_data" "tenant_validation" {
  lifecycle {
    precondition {
      condition = alltrue([
        for tk, tv in local.tenants :
        contains(keys(local.environment_folders), tv.environment)
      ])
      error_message = "Tenant environment must exist in environment_folders."
    }
    precondition {
      condition = alltrue([
        for tk, tv in local.tenants :
        can(regex(local._tenant_slug_regex, tv.tenant_slug))
      ])
      error_message = "Tenant slug must be 1 to 20 lowercase slug characters."
    }
    precondition {
      condition = alltrue([
        for tk, tv in local.tenants :
        contains(["active", "archived"], tv.lifecycle_state)
      ])
      error_message = "Tenant lifecycle_state must be active or archived."
    }
    precondition {
      condition = length(local._invalid_yaml_tenant_files) == 0
      error_message = format(
        "Tenant manifests must be non-empty YAML mappings: %s.",
        join(", ", local._invalid_yaml_tenant_files)
      )
    }
    precondition {
      condition = length(local._invalid_project_templates) == 0
      error_message = format(
        "Project templates must be non-empty YAML mappings: %s.",
        join(", ", local._invalid_project_templates)
      )
    }
    precondition {
      condition = alltrue([
        for k, tpl in local._project_templates :
        length(setsubtract(keys(tpl), local._project_template_keys)) == 0
      ])
      error_message = format(
        "Project templates support only these keys: %s.",
        join(", ", sort(local._project_template_keys))
      )
    }
    precondition {
      condition = alltrue([
        for role in local._all_tenant_roles : (
          startswith(role, "$custom_roles:")
          ? (
            contains(keys(local._custom_role_refs), role) && (
              contains(local._allowed_custom_roles, role) ||
              contains(
                local._allowed_custom_roles,
                lookup(local._custom_role_refs, role, "")
              )
            )
          )
          : (
            can(regex(local._role_id_regexes.predefined, role)) || (
              (
                can(regex(local._role_id_regexes.organization, role)) ||
                can(regex(local._role_id_regexes.project, role))
              ) &&
              contains(local._allowed_custom_roles, role)
            )
          )
        )
      ])
      error_message = join(" ", [
        "Tenant IAM roles must be predefined roles/ IDs, custom role IDs in",
        "allowed_custom_roles, or allowlisted $custom_roles references.",
      ])
    }
    precondition {
      condition = alltrue(concat(
        [
          for role in local._project_scoped_roles :
          !contains(local._forbidden_project_roles, trimspace(lower(role)))
        ],
        [
          for role in local._sa_scoped_roles :
          !contains(local._forbidden_sa_roles, trimspace(lower(role)))
        ],
        [
          for role in local._all_tenant_roles : (
            !strcontains(trimspace(lower(role)), "serviceagent") ||
            contains(local._allowed_privileged_roles, trimspace(lower(role)))
          )
        ]
      ))
      error_message = "Tenant IAM cannot use forbidden or service agent roles."
    }
    precondition {
      condition = alltrue([
        for role in local._all_shared_vpc_agent_roles :
        contains(local._allowed_shared_vpc_agent_roles, role)
      ])
      error_message = "shared_vpc_service_agent_iam role is not allowlisted."
    }
    precondition {
      condition = alltrue([
        for member in local._all_shared_vpc_agent_members :
        can(regex("^\\$service_agents:[a-z0-9-]+$", member))
      ])
      error_message = "shared_vpc_service_agent_iam requires $service_agents."
    }
    precondition {
      condition = alltrue(flatten([
        for pk, pv in local.tenant_projects : [
          for member in flatten(values(pv.shared_vpc_service_agent_iam)) : (
            contains(
              keys(local._service_agent_alias_apis),
              trimprefix(member, "$service_agents:")
            ) &&
            contains(
              pv.services,
              lookup(
                local._service_agent_alias_apis,
                trimprefix(member, "$service_agents:"),
                ""
              )
            )
          )
        ]
      ]))
      error_message = "Unknown $service_agents alias or missing backing API."
    }
    precondition {
      condition = alltrue([
        for grant in local._all_shared_vpc_grants :
        can(regex(local._svpc_grant_regex, grant))
      ])
      error_message = "shared_vpc_service_grants must match service agent API."
    }
    precondition {
      condition = alltrue([
        for api in local._all_shared_vpc_grant_apis :
        contains(keys(local._svpc_grant_roles), api)
      ])
      error_message = "shared_vpc_service_grants must name a known preset."
    }
    precondition {
      condition = alltrue([
        for api in local._all_shared_vpc_grant_apis :
        !contains(local._privileged_svpc_grant_apis, api) ||
        contains(var.privileged_shared_vpc_service_grants, api)
      ])
      error_message = join(" ", [
        "Shared VPC presets that grant host project roles outside the agent",
        "allowlist require privileged_shared_vpc_service_grants.",
      ])
    }
    precondition {
      condition = alltrue([
        for subnet in local._all_shared_vpc_subnets :
        can(regex(local._subnet_regex, subnet))
      ])
      error_message = "shared_vpc_subnets entries must use <region>/<subnet>."
    }
    precondition {
      condition = alltrue([
        for pk, pv in local.tenant_projects :
        pv.shared_vpc_host_project == null ||
        pv.shared_vpc_host_project == pv.resolved_host_project
      ])
      error_message = join(" ", [
        "shared_vpc_host_project must match the host project resolved for",
        "the tenant environment.",
      ])
    }
    precondition {
      condition = alltrue([
        for pk, pv in local.tenant_projects :
        length(pv.shared_vpc_network_users) == 0 ||
        length(pv.shared_vpc_subnets) > 0
      ])
      error_message = "shared_vpc_network_users requires shared_vpc_subnets."
    }
    precondition {
      condition = var.shared_vpc_subnet_allowlist == null ? true : alltrue(
        flatten([
          for pk, pv in local.tenant_projects : [
            for subnet in pv.shared_vpc_subnets : contains(
              lookup(var.shared_vpc_subnet_allowlist, pv.folder_key, []),
              subnet
            )
          ]
        ])
      )
      error_message = "Subnets must be listed in shared_vpc_subnet_allowlist."
    }
    precondition {
      condition = alltrue([
        for pk, pv in local.tenant_projects :
        pv.vpc_sc == null ||
        can(regex(
          "^accessPolicies/[0-9]+/servicePerimeters/[A-Za-z0-9_]+$",
          pv.vpc_sc.perimeter_name
        ))
      ])
      error_message = "vpc_sc_perimeter.perimeter_name is invalid."
    }
    precondition {
      condition     = !local._tenants_have_org_policies
      error_message = "Per-tenant org_policies overrides are forbidden."
    }
    precondition {
      condition = alltrue([
        for tk, tv in local.tenants : length(tv.projects) > 0
      ])
      error_message = "Every tenant manifest must define at least one project."
    }
    precondition {
      condition = alltrue([
        for pk, pv in local.tenant_projects :
        !pv.needs_shared_vpc || pv.resolved_host_project != null
      ])
      error_message = "Shared VPC projects require a resolved host project."
    }
    precondition {
      condition = alltrue([
        for pk, pv in local.tenant_projects :
        pv.project_template == null ||
        contains(keys(local._project_templates), pv.project_template)
      ])
      error_message = "Referenced project_template was not found."
    }
    precondition {
      condition = alltrue([
        for tk, tv in local.tenants :
        tv.automation == null || tv.automation.project_id != null
      ])
      error_message = "Tenant automation requires automation.project_id."
    }
    precondition {
      condition = alltrue([
        for tk, tv in local.tenants :
        tv.automation == null || alltrue([
          for sk in keys(tv.automation.service_accounts) :
          contains(["ro", "rw"], sk)
        ])
      ])
      error_message = "automation.service_accounts allows only rw and ro keys."
    }
    precondition {
      condition = alltrue([
        for tk, tv in local.tenants :
        tv.automation == null ? true : (
          !tv.automation.create_bucket ||
          tv.automation.bucket_kms_key != null ||
          tv.automation.project_id == try(var.automation.project_id, null)
        )
      ])
      error_message = join(" ", [
        "automation.bucket_kms_key is required when automation.project_id",
        "differs from the Stage 0 automation project.",
      ])
    }
    precondition {
      condition = alltrue([
        for svc in local._all_kms_services : can(regex(local._api_regex, svc))
      ])
      error_message = "kms_services keys must be <api>.googleapis.com names."
    }
    precondition {
      condition = alltrue([
        for ref in local._all_kms_key_refs :
        contains(keys(var.kms_keys), ref) ||
        can(regex(local._kms_key_id_regex, ref))
      ])
      error_message = "KMS references must be kms_keys aliases or key IDs."
    }
    precondition {
      condition = alltrue([
        for pid in local._all_computed_project_ids :
        can(regex(local._gcp_id_regex, pid))
      ])
      error_message = "Computed project IDs must be 6-30 valid GCP ID chars."
    }
    precondition {
      condition = (
        length(distinct(local._all_computed_project_ids)) ==
        length(local.tenant_projects)
      )
      error_message = "Computed tenant project IDs must be unique."
    }
    precondition {
      condition = alltrue(concat(
        flatten([
          for pk, pv in local.tenant_projects : [
            for sk in keys(pv.service_accounts) :
            can(regex(local._gcp_id_regex, sk))
          ]
        ]),
        [
          for sa_id in local._all_automation_sa_ids :
          can(regex(local._gcp_id_regex, sa_id))
        ]
      ))
      error_message = "Service account IDs must be 6-30 valid GCP ID chars."
    }
    precondition {
      condition = alltrue([
        for role in local._all_automation_sa_iam_roles :
        contains(local._sa_scoped_privileged_roles, role)
      ])
      error_message = join(" ", [
        "automation.service_accounts.*.iam allows only tokenCreator,",
        "serviceAccountUser, and workloadIdentityUser roles.",
      ])
    }
    precondition {
      condition = (
        local._all_automation_sa_iam_non_empty &&
        alltrue([
          for member in local._all_automation_sa_iam_members :
          can(regex(local._automation_sa_member_regex, member))
        ])
      )
      error_message = join(" ", [
        "automation.service_accounts.*.iam members must be non-empty",
        "group, user, serviceAccount, or iam.googleapis.com WIF principals.",
      ])
    }
    precondition {
      condition = (
        var.billing_linkage_mode == "external_gate" ||
        alltrue([
          for pk, pv in local.tenant_projects : pv.billing_enabled
        ])
      )
      error_message = join(" ", [
        "projects.*.billing_enabled = false is supported only when",
        "billing_linkage_mode is external_gate.",
      ])
    }
    precondition {
      condition = alltrue([
        for agent in local._all_service_agent_skip_iam :
        contains(local._service_agent_names, agent)
      ])
      error_message = join(" ", [
        "service_agents_config.skip_iam entries must match canonical",
        "service agent names in modules/project/service-agents.yaml.",
      ])
    }
    precondition {
      condition = (
        length(local._all_delegated_iam_principals) == 0 ||
        var.delegated_project_iam_admin.enabled
      )
      error_message = join(" ", [
        "delegated_iam_admin_principals requires",
        "delegated_project_iam_admin.enabled = true.",
      ])
    }
    precondition {
      condition = alltrue([
        for member in local._all_delegated_iam_principals :
        can(regex(local._delegated_iam_member_regex, member))
      ])
      error_message = join(" ", [
        "delegated_iam_admin_principals entries must use group:, user:,",
        "or serviceAccount: prefixes.",
      ])
    }
    precondition {
      condition = (
        !var.delegated_project_iam_admin.enabled ||
        length(local._delegated_resolved_roles) > 0
      )
      error_message = join(" ", [
        "delegated_project_iam_admin requires at least one allowed role",
        "or Stage 0 SoD custom_roles when enabled.",
      ])
    }
    precondition {
      condition = alltrue([
        for role in local._delegated_raw_roles : (
          startswith(role, "$custom_roles:")
          ? (
            contains(keys(local._custom_role_refs), role) && (
              contains(
                local._default_sod_role_keys,
                trimprefix(role, "$custom_roles:")
              ) ||
              contains(local._allowed_custom_roles, role) ||
              contains(
                local._allowed_custom_roles,
                lookup(local._custom_role_refs, role, "")
              )
            )
          )
          : (
            can(regex(local._role_id_regexes.predefined, role)) || (
              (
                can(regex(local._role_id_regexes.organization, role)) ||
                can(regex(local._role_id_regexes.project, role))
                ) && (
                contains(local._allowed_custom_roles, role) ||
                contains(local._default_sod_roles, role)
              )
            )
          )
        )
      ])
      error_message = join(" ", [
        "delegated_project_iam_admin.allowed_roles must list valid",
        "predefined roles, Stage 0 SoD roles, or allowlisted custom roles.",
      ])
    }
    precondition {
      condition = alltrue([
        for role in concat(
          local._delegated_raw_roles,
          local._delegated_resolved_roles
          ) : (
          !contains(local._forbidden_roles_lower, trimspace(lower(role))) &&
          !strcontains(trimspace(lower(role)), "serviceagent")
        )
      ])
      error_message = join(" ", [
        "delegated_project_iam_admin.allowed_roles cannot contain",
        "forbidden or service agent roles.",
      ])
    }
    precondition {
      condition = alltrue([
        for tk, v in local.tenant_logging : (
          v.project_id != null &&
          can(regex(local._gcp_id_regex, v.project_id)) &&
          v.bucket_kms_key != null &&
          lower(v.location) != "global" &&
          can(regex(local._logging_location_regex, v.location)) &&
          can(regex(local._log_bucket_name_regex, v.bucket_name)) &&
          v.retention_days >= 1 &&
          v.retention_days <= 3650 &&
          floor(v.retention_days) == v.retention_days
        )
      ])
      error_message = join(" ", [
        "Enabled tenant logging requires a valid project_id, non-global",
        "location, CMEK key, bucket name, and integer retention (1-3650).",
      ])
    }
    precondition {
      condition = (
        length(distinct([
          for tk, v in local.tenant_logging : format(
            "%s/%s/%s",
            v.project_id == null ? "" : v.project_id,
            v.location,
            v.bucket_name
          )
        ])) == length(local.tenant_logging)
      )
      error_message = "Per-tenant logging bucket names must be unique."
    }
    precondition {
      condition = alltrue([
        for tk, v in local.tenant_logging_siem : (
          v.siem_kms_key != null &&
          can(regex(local._pubsub_topic_name_regex, v.siem_topic_name)) &&
          can(regex(local._pubsub_region_regex, v.siem_location)) &&
          v.siem_ack_deadline_seconds >= 10 &&
          v.siem_ack_deadline_seconds <= 600 &&
          floor(v.siem_ack_deadline_seconds) == v.siem_ack_deadline_seconds &&
          can(regex(
            local._pubsub_duration_regex,
            v.siem_message_retention_duration
            )) && (
            v.siem_expiration_policy_ttl == "" ||
            can(regex(
              local._pubsub_duration_regex,
              v.siem_expiration_policy_ttl
            ))
          ) &&
          alltrue([
            for sub in v.siem_subscribers :
            can(regex(local._automation_sa_member_regex, sub))
          ])
        )
      ])
      error_message = join(" ", [
        "Enabled tenant logging.siem_pubsub requires a valid topic name,",
        "regional location, CMEK key, retention/ack bounds, and safe",
        "subscriber principals.",
      ])
    }
    precondition {
      condition = (
        length(distinct([
          for tk, v in local.tenant_logging_siem : format(
            "%s/%s",
            v.project_id == null ? "" : v.project_id,
            v.siem_topic_name
          )
        ])) == length(local.tenant_logging_siem)
      )
      error_message = "Per-tenant SIEM Pub/Sub topic names must be unique."
    }
  }
}

module "project-factory" {
  source = "../../../modules/project-factory"
  context = {
    custom_roles = var.custom_roles
    folder_ids   = local.environment_folders
    kms_keys     = var.kms_keys
  }
  data_defaults = {
    bucket = {
      # Never enable bucket destruction globally; archived tenants opt in
      # per bucket through pf_folders.
      force_destroy = false
    }
    locations = {
      storage = local.default_storage_location
    }
  }
  factories_config = {
    basepath = "${path.module}/.project-factory-empty"
  }
  folders    = local.pf_folders
  depends_on = [terraform_data.tenant_validation]
}

# In external_gate mode, Stage 4 owns a project shell with
# ignore_changes = [billing_account] so out-of-band billing attachment never
# drifts on re-apply, and passes it to modules/project via project_reuse.
resource "google_project" "tenant_project_shells" {
  for_each = (
    var.billing_linkage_mode == "external_gate"
    ? local.tenant_projects
    : {}
  )
  # auto_create_network = false triggers Compute API deletion of the default
  # network, which fails before billing is attached; org policy
  # compute.skipDefaultNetworkCreation prevents default VPC creation.
  auto_create_network = true
  deletion_policy     = each.value.deletion_policy
  folder_id = trimprefix(
    module.project-factory.folder_ids[each.value.folder_key],
    "folders/"
  )
  labels = each.value.labels
  name = trimsuffix(
    replace(substr(each.value.descriptive_name, 0, 30), "_", "-"),
    "-"
  )
  project_id = "${var.prefix}-${each.value.name}"
  lifecycle {
    ignore_changes = [
      auto_create_network,
      billing_account,
    ]
  }
  depends_on = [terraform_data.tenant_validation]
}

module "tenant-projects" {
  source                  = "../../../modules/project"
  for_each                = local.configured_tenant_projects
  auto_create_network     = var.billing_linkage_mode == "external_gate"
  billing_account         = each.value.billing_account
  contacts                = each.value.contacts
  context                 = local.project_context
  default_service_account = "deprivilege"
  deletion_policy         = each.value.deletion_policy
  descriptive_name        = each.value.descriptive_name
  iam                     = each.value.iam
  iam_bindings_additive   = each.value.effective_iam_bindings_additive
  iam_by_principals       = each.value.iam_by_principals
  labels                  = each.value.labels
  lien_reason             = each.value.lien_reason
  metric_scopes           = each.value.metric_scopes
  name                    = each.value.name
  parent                  = "$folder_ids:${each.value.folder_key}"
  prefix                  = var.prefix
  project_reuse = (
    var.billing_linkage_mode == "external_gate"
    ? {
      use_data_source = false
      attributes = {
        name = google_project.tenant_project_shells[each.key].name
        number = tonumber(
          google_project.tenant_project_shells[each.key].number
        )
      }
    }
    : null
  )
  service_agents_config      = each.value.service_agents_config
  service_encryption_key_ids = each.value.service_encryption_key_ids
  services                   = each.value.services
  shared_vpc_service_config  = local.tenant_project_shared_vpc[each.key]
  tag_bindings               = each.value.tag_bindings
  vpc_sc                     = each.value.vpc_sc
  depends_on                 = [terraform_data.tenant_validation]
}

data "google_bigquery_default_service_account" "tenant_bq" {
  for_each   = local.tenant_bigquery_projects
  project    = module.tenant-projects[each.key].project_id
  depends_on = [module.tenant-projects]
}

resource "time_sleep" "tenant_bq_sa_propagation" {
  for_each        = local.tenant_bigquery_projects
  create_duration = "60s"
  triggers = {
    sa_email = (
      data.google_bigquery_default_service_account.tenant_bq[each.key].email
    )
  }
}

resource "google_kms_crypto_key_iam_member" "tenant_bigquery_cmek" {
  for_each      = local.tenant_bigquery_cmek
  crypto_key_id = each.value.crypto_key_id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member = format(
    "serviceAccount:%s",
    time_sleep.tenant_bq_sa_propagation[
      each.value.project_key
    ].triggers["sa_email"]
  )
}

module "tenant-service-accounts" {
  source     = "../../../modules/iam-service-account"
  for_each   = local.tenant_workload_sas
  project_id = module.tenant-projects[each.value.project_key].project_id
  name       = each.value.name
  context = {
    custom_roles = var.custom_roles
  }
  description = each.value.description
  display_name = coalesce(
    each.value.display_name,
    "Workload service account ${each.value.name}."
  )
  iam = each.value.iam
  iam_project_roles = (
    length(each.value.iam_self_roles) == 0
    ? {}
    : {
      (module.tenant-projects[each.value.project_key].project_id) = (
        each.value.iam_self_roles
      )
    }
  )
}
