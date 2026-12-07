# Multi-enclave single-organization topology

Deploy multiple isolated Stellar Engine enclaves inside a single Google Cloud organization without collapsing non-production and production trust boundaries or introducing circular dependencies between Stage 0 and Stage 1.

<!-- BEGIN TOC -->
- [1. Architecture overview](#1-architecture-overview)
- [2. Trust boundaries](#2-trust-boundaries)
- [3. Naming and prefix rules](#3-naming-and-prefix-rules)
- [4. Org-root bootstrap configuration](#4-org-root-bootstrap-configuration)
- [5. Enclave bootstrap configuration](#5-enclave-bootstrap-configuration)
  - [Folder placement and pre-created folder adoption](#folder-placement-and-pre-created-folder-adoption)
  - [Folder-mode policies, logging sinks, and custom role passthrough](#folder-mode-policies-logging-sinks-and-custom-role-passthrough)
  - [Required Layer 0a / out-of-band handoff grants](#required-layer-0a--out-of-band-handoff-grants)
- [6. Deployment order](#6-deployment-order)
<!-- END TOC -->

## 1. Architecture overview

A single Google Cloud organization can host separate development, staging, and production landing zones when you split Stage 0 into two independent layers:

- Run one organization-root bootstrap instance, layer 0a, to own organization-wide IAM, custom roles, organization policies, custom organization policy constraints, organization logging settings, organization log sinks, audit configuration, billing export, and Workforce Identity pools.
- Run one folder-scoped enclave bootstrap instance, layer 0b, for each isolated enclave such as `dev` and `prod` with every flag in the `deploy_org_resources` variable set to `false`.
- Optionally run the standalone [enclave-delegation blueprint](../blueprints/stand-alone/enclave-delegation/README.md) from the organization administrator context to pre-create (or adopt) each enclave folder, provision a folder-scoped Access Context Manager policy with least-privilege `roles/accesscontextmanager.policyEditor` / `roles/accesscontextmanager.policyReader` delegation, and manage minimal additive handoff grants.

Layer 0a holds zero downstream enclave dependencies, and you do not run Stage 1 under layer 0a. Each layer 0b instance provisions its own Assured Workloads folder, automation project, Terraform state buckets, automation service accounts, KMS keys, and folder-scoped audit log project, then feeds its own independent Stage 1 through Stage 3 pipeline.

```mermaid
flowchart TD
  Org["Google Cloud Organization (123456789012)"]

  Org --> Root0a["Layer 0a: Org-Root Bootstrap (env = org)"]
  Org --> Dev0b["Layer 0b: Dev Enclave (env = dev)"]
  Org --> Prod0b["Layer 0b: Prod Enclave (env = prod)"]

  subgraph Layer0a["Layer 0a: Run-Once Org Governance"]
    Root0a --> RootPolicies["Org IAM, Custom Roles, Org Policies, Log Sinks"]
    Root0a --> RootAW["Assured Workloads Folder (StellarEngine-acme-org)"]
    RootAW --> RootAuto["acme-org-iac-core-0 (Org State Buckets and SAs)"]
    RootAW --> RootLogs["acme-org-audit-logs-0 and acme-org-billing-exp-0"]
  end

  subgraph DevEnclave["Layer 0b: Dev Enclave (deploy_org_resources all false)"]
    Dev0b --> DevAW["Assured Workloads Folder (StellarEngine-acmedev-dev)"]
    DevAW --> DevFolderCfg["root-folder-config: Folder IAM, Policies, Sinks, Audit"]
    DevAW --> DevAuto["acmedev-dev-iac-core-0 (Dev State Buckets and SAs)"]
    DevAW --> DevLogs["acmedev-dev-audit-logs-0"]
    DevAuto --> DevStages["Dev Stage 1 through Stage 3"]
  end

  subgraph ProdEnclave["Layer 0b: Prod Enclave (deploy_org_resources all false)"]
    Prod0b --> ProdAW["Assured Workloads Folder (StellarEngine-acmeprd)"]
    ProdAW --> ProdFolderCfg["root-folder-config: Folder IAM, Policies, Sinks, Audit"]
    ProdAW --> ProdAuto["acmeprd-prod-iac-core-0 (Prod State Buckets and SAs)"]
    ProdAW --> ProdLogs["acmeprd-prod-audit-logs-0"]
    ProdAuto --> ProdStages["Prod Stage 1 through Stage 3"]
  end
```

## 2. Trust boundaries

Separating layer 0a from each layer 0b enclave enforces hard blast-radius boundaries across environments:

- Enclave Stage 0 and Stage 1 deployments create zero organization-level IAM bindings because `module.organization` skips every IAM binding, `module.root-folder-config` and `module.root-folder-iam` strip organization-only roles, and read-only service accounts omit `iam_organization_roles` when `deploy_org_resources.iam` is `false`. Provision the targeted billing, workload refresh, organization policy, and Access Context Manager handoff grants documented in [Required Layer 0a / out-of-band handoff grants](#required-layer-0a--out-of-band-handoff-grants).
- Enclave Terraform state buckets live inside each enclave automation project under separate KMS keys, so non-production pipelines hold zero read or write access to production or organization-root state buckets.
- Folder-level IAM, organization policies, essential contacts, log sinks, and audit logging attach strictly to the enclave Assured Workloads folder through `module.root-folder-config` and `google_folder_iam_audit_config.folder`.
- Each enclave creates an independent Assured Workloads folder, allowing distinct compliance regimes, regional boundaries, or promotion cadences per enclave.
- Layer 0a never reads outputs from any enclave Stage 1 deployment, eliminating circular dependencies between Stage 0 and Stage 1.

## 3. Naming and prefix rules

Stage 0 combines the `prefix` and `env` variables into `local.prefix` as `<prefix>-<env>` for globally unique resources, including automation projects, audit logging projects, Cloud Storage state buckets, service account emails, KMS bindings, and Workload Identity pools.

- Leaving `env` unset defaults to `prod` and preserves existing `<prefix>-prod-*` resource names and the `StellarEngine-<prefix>` Assured Workloads folder display name.
- Setting a non-production `env` value such as `org` or `dev` sets the Assured Workloads folder display name to `StellarEngine-<prefix>-<env>` so sibling enclave folders under the same organization never collide.
- The `env` variable accepts 1 to 6 lowercase alphanumeric characters or interior hyphens, starting with a letter and ending with a letter or digit. Combined with the 7-character `prefix` limit, every Stage 0 project ID, service account ID, and folder display name stays within the 30-character Google Cloud limit.
- Downstream Stage 1 through Stage 3 modules derive several state bucket and project names directly from `prefix`. Assign each enclave a distinct short `prefix` value such as `acmedev` and `acmeprd` alongside `env` when you deploy full Stage 1 through Stage 3 stacks in parallel inside one organization.

Tooling considerations for non-`prod` enclaves:

- The `stellar preflight` command currently assumes `env = "prod"`, while `cli/src/stellar_engine/naming.py` supports the parameterized `env` helper.
- The Stage 3 lockdown verification script `fast/stages-aw/3-security/validation.sh` matches `-prod-iac-core-0` during default project discovery and with the `--prefix` flag, so pass an explicit `--project` flag such as `--project acmedev-dev-iac-core-0` when validating non-`prod` enclaves.

## 4. Org-root bootstrap configuration

Configure layer 0a with the default `deploy_org_resources` behavior so every organization-level control deploys once and remains owned by a single state file. Set `env = "org"` so layer 0a projects and buckets never collide with production or non-production enclaves.

```hcl
# Layer 0a: fast/stages-aw/0-bootstrap/terraform.tfvars
prefix = "acme"
env    = "org"

organization = {
  id          = 123456789012
  domain      = "example.com"
  customer_id = "C00000000"
}

billing_account = {
  id           = "000000-AAAAAA-000000"
  is_org_level = true
  no_iam       = false
}

assured_workloads = {
  regime   = "IL5"
  location = "us-east4"
}

regions = {
  primary = "us-east4"
}

bootstrap_project    = "org-bootstrap-project"
alert_email          = "org-alerts@example.com"
kms_protection_level = "HSM"
outputs_location     = "~/fast-config-org"
```

Keep all `deploy_org_resources` flags at their `true` defaults in layer 0a so organization IAM, custom roles, custom organization policy constraints, organization logging settings, organization log sinks, and organization audit logging are managed in one place. Set `assured_workloads.regime = "COMPLIANCE_REGIME_UNSPECIFIED"` if your organization prefers a standard management folder instead of an Assured Workloads folder for layer 0a.

## 5. Enclave bootstrap configuration

Configure each layer 0b enclave in its own working directory or repository with a dedicated `outputs_location` directory, a unique `env` token, and all eight `deploy_org_resources` flags disabled. Set `billing_account.no_iam = true` when layer 0a manages organization-level billing IAM and the shared billing export project.

```hcl
# Layer 0b (Dev Enclave): fast/stages-aw/0-bootstrap/terraform.tfvars
prefix = "acmedev"
env    = "dev"

organization = {
  id          = 123456789012
  domain      = "example.com"
  customer_id = "C00000000"
}

billing_account = {
  id           = "000000-AAAAAA-000000"
  is_org_level = true
  no_iam       = true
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

assured_workloads = {
  regime   = "IL5"
  location = "us-east4"
  # Optional (mutually exclusive):
  # provisioned_resources_parent = "folders/112233445566" # place new AW/fallback folder beneath a delegated parent
  # existing_folder_id           = "folders/998877665544" # adopt a pre-created enclave folder instead of creating one
}

# Optional: reuse Layer 0a organization custom roles when deploy_org_resources.custom_roles = false
# existing_custom_roles = {
#   organization_admin_viewer   = "organizations/123456789012/roles/organizationAdminViewer"
#   service_project_network_admin = "organizations/123456789012/roles/serviceProjectNetworkAdmin"
#   storage_viewer              = "organizations/123456789012/roles/storage_viewer"
#   tag_viewer                  = "organizations/123456789012/roles/tagViewer"
#   tenant_network_admin        = "organizations/123456789012/roles/tenantNetworkAdmin"
# }

regions = {
  primary = "us-east4"
}

fast_features = {
  envs = true
}

bootstrap_project    = "dev-bootstrap-project"
alert_email          = "dev-alerts@example.com"
kms_protection_level = "HSM"
outputs_location     = "~/fast-config-dev"
```

Repeat the same layer 0b configuration for the production enclave with `prefix = "acmeprd"`, `env = "prod"`, a separate `bootstrap_project` value, and `outputs_location = "~/fast-config-prod"`.

### Folder placement and pre-created folder adoption

Layer 0b supports three mutually exclusive ways to establish the enclave root folder in `assured_workloads`:

- **Default (organization-root creation):** Leave both `provisioned_resources_parent` and `existing_folder_id` unset so Stage 0 creates `google_assured_workloads_workload.primary[0]` (or `module.no-compliance-folder[0]` for `COMPLIANCE_REGIME_UNSPECIFIED`) directly under the organization.
- **Delegated parent folder (`provisioned_resources_parent`):** Set `assured_workloads.provisioned_resources_parent = "folders/<id>"` so Stage 0 creates its Assured Workloads consumer folder (or non-AW fallback folder) underneath an existing parent folder delegated by the organization administrator.
- **Adopt a pre-created enclave folder (`existing_folder_id`):** Set `assured_workloads.existing_folder_id = "folders/<id>"` (for example, the `enclave_folder_id` output of the [enclave-delegation blueprint](../blueprints/stand-alone/enclave-delegation/README.md)) to adopt an out-of-band Assured Workloads or standard folder without creating `google_assured_workloads_workload.primary` or `module.no-compliance-folder`.
  - Because Stage 0 skips `google_assured_workloads_workload.primary`, organization-level `roles/assuredworkloads.admin` and `roles/assuredworkloads.reader` are not required for Stage 0.
  - Match `assured_workloads.regime` to the adopted folder's compliance posture so folder-scoped organization policy exclusions align with Assured Workloads managed baselines.
  - When `deploy_org_resources.iam = false` or `audit_config = false`, Stage 0 manages authoritative folder IAM bindings (`module.root-folder-config[0]`) and authoritative `allServices` audit logging (`google_folder_iam_audit_config.folder[0]`) on the adopted folder; declare any required pre-existing direct bindings in `var.groups`, `var.iam`, or `var.iam_by_principals`.
  - Before enabling `existing_folder_id` on an existing deployment whose state already tracks `google_assured_workloads_workload.primary[0]` or `module.no-compliance-folder[0]`, release those resources from state using `moved` and `removed` blocks with `lifecycle { destroy = false }` so Terraform does not plan folder destruction.

### Folder-mode policies, logging sinks, and custom role passthrough

When `deploy_org_resources` flags are disabled in layer 0b, Stage 0 applies the following folder-scoped behaviors automatically:

- **Regime-aware Assured Workloads policy exclusions:** When `deploy_org_resources.org_policies = false`, Stage 0 loads regime-specific Assured Workloads managed policy exclusions from `fast/stages-aw/0-bootstrap/data/assured-workloads/<regime>.yaml` (falling back to `_default.yaml`) so folder-scoped policies do not collide with Assured Workloads managed baseline constraints.
- **Decoupled custom organization policy constraints:** `deploy_org_resources.org_policy_custom_constraints` defaults to `deploy_org_resources.org_policies` when unset, keeping organization-level custom constraint definitions owned solely by layer 0a. Set `org_policies_config.enforce_custom_constraints_on_folder = true` only after layer 0a (or an organization administrator) has created the corresponding organization-level custom constraints (such as `custom.kmsRotation<prefix>`).
- **Folder-scoped logging sinks:** When `deploy_org_resources.logging_sinks = false`, Stage 0 automatically skips the organization-only `workspace-audit-logs` sink (Google Workspace `login.googleapis.com` logs are only emitted at the organization resource) and attaches the remaining sinks to the enclave folder via `module.root-folder-config[0]`. Keep `deploy_org_resources.logging_settings = false` in layer 0b because default log bucket settings are inherited from layer 0a.
- **Custom role passthrough:** When `deploy_org_resources.custom_roles = false`, pass layer 0a's `custom_roles` output map into `existing_custom_roles` so Stage 0 through Stage 2 can bind shared organization custom roles without redefining them. Otherwise, grant folder-scoped `roles/iam.securityReviewer` to read-only CI/CD service accounts (`<prefix>-<env>-bootstrap-0r` and `<prefix>-<env>-resman-0r`) to replace the `getIamPolicy` permissions normally supplied by `organizationAdminViewer` and `storageViewer`.

### Required Layer 0a / out-of-band handoff grants

When `billing_account.no_iam` is `true` and all eight `deploy_org_resources` flags are `false`, Stage 0 (`module.root-folder-config`) and Stage 1 (`module.root-folder-iam`) strip organization-only IAM roles so enclave plans never mutate organization IAM directly. You can automate these minimal additive grants (plus folder-scoped VPC Service Controls delegation) with the standalone [enclave-delegation blueprint](../blueprints/stand-alone/enclave-delegation/README.md), or add them directly in layer 0a so layer 0b Pass 2, split CI/CD `plan` jobs, Stage 1, Stage 2, and Stage 3 succeed without granting broad organization administrator roles:

- Grant `roles/billing.user` on the billing account to the layer 0b automation service accounts (`<prefix>-<env>-bootstrap-0`, `<prefix>-<env>-resman-0`, and downstream Stage 1 through Stage 3 project-creating service accounts), or configure the `billing_override` variable, so billing-linked project creation succeeds.
- Grant `roles/assuredworkloads.reader` at the organization scope to `<prefix>-<env>-bootstrap-0` (and `<prefix>-<env>-bootstrap-0r` for read-only plans) only when layer 0b creates and refreshes `google_assured_workloads_workload.primary[0]`. This grant is not needed when adopting a pre-created folder via `assured_workloads.existing_folder_id`.
- Grant `roles/orgpolicy.policyAdmin` at the organization scope to `<prefix>-<env>-bootstrap-0` and `<prefix>-<env>-resman-0` because Organization Policy v2 evaluates `roles/orgpolicy.policyAdmin` only at the organization resource even when Stage 0 and Stage 1 manage folder-scoped and project-scoped policies inside the enclave.
- Grant `roles/orgpolicy.policyViewer` (or layer 0a's `organizations/<org_id>/roles/organizationAdminViewer` custom role) at the organization scope to the read-only `<prefix>-<env>-bootstrap-0r` and `<prefix>-<env>-resman-0r` service accounts so split CI/CD `plan` jobs can read inherited policy state without `403 PERMISSION_DENIED`.
- Grant either the single-permission custom role `organizations/<org_id>/roles/tenantNetworkAdmin` or the predefined role `roles/compute.orgFirewallPolicyUser` at the organization scope to Stage 2's `<prefix>-prod-resman-net-0` service account so Terraform can poll organization-scoped Compute Engine LROs for hierarchical firewall policies.
- Grant `roles/cloudasset.viewer` at the organization scope to Stage 3's `<prefix>-security-0` service account when `vpc_sc.resource_discovery.enabled = true` (or set `vpc_sc.resource_discovery.enabled = false` when `vpc_sc.perimeter_default` is unset).
- For VPC Service Controls in Stage 3, prefer delegating a folder-scoped Access Context Manager policy (`scopes = ["folders/<enclave_folder_id>"]`) using the [enclave-delegation blueprint](../blueprints/stand-alone/enclave-delegation/README.md), granting `roles/accesscontextmanager.policyEditor` to `<prefix>-security-0` and `roles/accesscontextmanager.policyReader` to `<prefix>-security-0r` directly on that scoped policy, and passing its bare numeric policy ID (without the `accessPolicies/` prefix) to Stage 3 `vpc_sc.access_policy` alongside `vpc_sc.resource_discovery.parent = "folders/<enclave_folder_id>"` and `vpc_sc.project_id_search_scope = "folders/<enclave_folder_id>"`. Only grant organization-level `roles/accesscontextmanager.policyAdmin` if the enclave intentionally shares the organization-wide Access Policy.
- On the enclave folder itself, when `deploy_org_resources.custom_roles = false` and `existing_custom_roles` is unset, grant additive `roles/iam.securityReviewer` to `<prefix>-<env>-bootstrap-0r` and `<prefix>-<env>-resman-0r` (Stage 0 manages `roles/iam.securityReviewer` additively so this binding does not conflict with `terraform apply`).
- If layer 0b enables `iam_deny_guardrails` reusing layer 0a's shared organization-parented tags (`existing_scope_platform_value_id` / `existing_bucket_lockdown_value_id`), grant `roles/resourcemanager.tagUser` to `<prefix>-<env>-bootstrap-0` either at the organization scope via layer 0a's `iam` variable (not `iam_bindings_additive`, because Stage 0 manages `roles/resourcemanager.tagUser` authoritatively) or directly on the shared `tagValues/<id>` resources, plus organization-scoped `roles/iam.denyAdmin` (and `roles/iam.denyReviewer` for `<prefix>-<env>-bootstrap-0r`), because folder-scoped `roles/resourcemanager.tagUser` cannot bind an organization-parented tag value.

Add the organization-scoped Stage 0 and Stage 1 handoff bindings to layer 0a's `terraform.tfvars` (or apply the [enclave-delegation blueprint](../blueprints/stand-alone/enclave-delegation/README.md)) after layer 0b Pass 1 creates the enclave automation service accounts, and add the Stage 2/3 service account bindings after enclave Stage 1 creates `networking` and `security` service accounts:

```hcl
# Layer 0a: fast/stages-aw/0-bootstrap/terraform.tfvars
iam_bindings_additive = {
  # Required only when layer 0b creates its own AW workload (not needed with existing_folder_id):
  acmedev_bootstrap_aw_reader = {
    member = "serviceAccount:acmedev-dev-bootstrap-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
    role   = "roles/assuredworkloads.reader"
  }
  acmedev_bootstrap_orgpolicy_admin = {
    member = "serviceAccount:acmedev-dev-bootstrap-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
    role   = "roles/orgpolicy.policyAdmin"
  }
  acmedev_resman_orgpolicy_admin = {
    member = "serviceAccount:acmedev-dev-resman-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
    role   = "roles/orgpolicy.policyAdmin"
  }
  acmedev_bootstrap_r_orgpolicy_viewer = {
    member = "serviceAccount:acmedev-dev-bootstrap-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
    role   = "roles/orgpolicy.policyViewer"
  }
  acmedev_resman_r_orgpolicy_viewer = {
    member = "serviceAccount:acmedev-dev-resman-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
    role   = "roles/orgpolicy.policyViewer"
  }
  # Enable after acmedev Stage 1 creates Stage 2/3 service accounts:
  # acmedev_net_org_fw_lro = {
  #   member = "serviceAccount:acmedev-prod-resman-net-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
  #   role   = "roles/compute.orgFirewallPolicyUser"
  # }
  # acmedev_sec_cai_viewer = {
  #   member = "serviceAccount:acmedev-security-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
  #   role   = "roles/cloudasset.viewer"
  # }
  # Only needed when sharing the org-wide Access Policy instead of delegating a scoped policy:
  # acmedev_sec_acm_admin = {
  #   member = "serviceAccount:acmedev-security-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
  #   role   = "roles/accesscontextmanager.policyAdmin"
  # }
}
```

## 6. Deployment order

Follow this sequence to stand up the organization root and each isolated enclave without permission or state conflicts:

1. Deploy layer 0a using the standard two-pass bootstrap flow in the [Detailed Deployment Guide](ddg.md) and migrate layer 0a state to its `acme-org-iac-core-bootstrap-0` bucket.
2. Verify that layer 0a created organization logging settings, custom roles, organization policies, custom organization policy constraints, and organization audit sinks before provisioning enclaves.
3. *(Optional)* Run Phase 1 of the [enclave-delegation blueprint](../blueprints/stand-alone/enclave-delegation/README.md) to pre-create each enclave folder and its folder-scoped Access Context Manager policy before enclave bootstrap starts, and pass the resulting `enclave_folder_id` into Layer 0b `assured_workloads.existing_folder_id`.
4. Run Pass 1 of each layer 0b enclave (`bootstrap_user` set and all eight `deploy_org_resources` flags set to `false`) to create the enclave automation project, state buckets, and automation service accounts (and enclave folder when not using `existing_folder_id`), then apply the [Required Layer 0a / out-of-band handoff grants](#required-layer-0a--out-of-band-handoff-grants) in layer 0a (or Phase 2 of `enclave-delegation`) and on the billing account before running layer 0b Pass 2 and migrating state to `<prefix>-<env>-iac-core-bootstrap-0`.
5. Link each enclave output directory, such as `~/fast-config-dev` or `~/fast-config-prod`, into that enclave's own Stage 1, Stage 2, and Stage 3 runs. After Stage 1 creates `<prefix>-prod-resman-net-0` and `<prefix>-security-0`, apply the Stage 2/3 handoff grants (including scoped Access Policy delegation via `enclave-delegation`) and configure Stage 3 `vpc_sc` with the bare numeric `access_policy` ID, `resource_discovery.parent`, and `project_id_search_scope` scoped to the enclave folder so every enclave consumes only its own automation project, service accounts, Assured Workloads folder, Access Policy, and state buckets.
