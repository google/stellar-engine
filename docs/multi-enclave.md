# Multi-enclave single-organization topology

Deploy multiple isolated Stellar Engine enclaves inside a single Google Cloud organization without collapsing non-production and production trust boundaries or introducing circular dependencies between Stage 0 and Stage 1.

<!-- BEGIN TOC -->
- [1. Architecture overview](#1-architecture-overview)
- [2. Trust boundaries](#2-trust-boundaries)
- [3. Naming and prefix rules](#3-naming-and-prefix-rules)
- [4. Org-root bootstrap configuration](#4-org-root-bootstrap-configuration)
  - [Delegating enclaves from Layer 0a (`enclaves`)](#delegating-enclaves-from-layer-0a-enclaves)
- [5. Enclave bootstrap configuration](#5-enclave-bootstrap-configuration)
  - [Folder placement and pre-created folder adoption](#folder-placement-and-pre-created-folder-adoption)
  - [Folder-mode policies, logging sinks, and custom role passthrough](#folder-mode-policies-logging-sinks-and-custom-role-passthrough)
  - [Required Layer 0a / out-of-band handoff grants](#required-layer-0a--out-of-band-handoff-grants)
- [6. Deployment order](#6-deployment-order)
<!-- END TOC -->

## 1. Architecture overview

A single Google Cloud organization can host separate development, staging, and production landing zones when you split Stage 0 into two independent layers:

- Run one organization-root bootstrap instance, layer 0a, to own organization-wide IAM, custom roles, organization policies, custom organization policy constraints, organization logging settings, organization log sinks, audit configuration, billing export, Workforce Identity pools, and optional multi-enclave delegation via the `enclaves` variable in [fast/stages-aw/0-bootstrap](../fast/stages-aw/0-bootstrap/README.md).
- Run one folder-scoped enclave bootstrap instance, layer 0b, for each isolated enclave such as `dev` and `prod` with every flag in the `deploy_org_resources` variable set to `false`.

Layer 0a holds zero downstream enclave dependencies, and you do not run Stage 1 under layer 0a. Using the optional `enclaves` map in layer 0a lets organization administrators pre-create (or adopt) each enclave folder, provision a folder-scoped Access Context Manager policy with least-privilege `roles/accesscontextmanager.policyEditor` / `roles/accesscontextmanager.policyReader` delegation, and manage minimal handoff grants directly from layer 0a's state. Each layer 0b instance provisions its own automation project, Terraform state buckets, automation service accounts, KMS keys, and folder-scoped audit log project (either creating or adopting its enclave folder), then feeds its own independent Stage 1 through Stage 3 pipeline.

```mermaid
flowchart TD
  Org["Google Cloud Organization (123456789012)"]

  Org --> Root0a["Layer 0a: Org-Root Bootstrap (env = org)"]
  Org --> Dev0b["Layer 0b: Dev Enclave (env = dev)"]
  Org --> Prod0b["Layer 0b: Prod Enclave (env = prod)"]

  subgraph Layer0a["Layer 0a: Run-Once Org Governance & Delegation"]
    Root0a --> RootPolicies["Org IAM, Custom Roles, Org Policies, Log Sinks"]
    Root0a --> RootEnclaves["var.enclaves: Enclave Folders, Scoped Access Policies, Handoff IAM"]
    Root0a --> RootAW["Assured Workloads Folder (StellarEngine-acme-org)"]
    RootAW --> RootAuto["acme-org-iac-core-0 (Org State Buckets and SAs)"]
    RootAW --> RootLogs["acme-org-audit-logs-0 and acme-org-billing-exp-0"]
  end

  subgraph DevEnclave["Layer 0b: Dev Enclave (deploy_org_resources all false)"]
    Dev0b --> DevAW["Enclave Folder (StellarEngine-acmedev-dev)"]
    DevAW --> DevFolderCfg["root-folder-config: Folder IAM, Policies, Sinks, Audit"]
    DevAW --> DevAuto["acmedev-dev-iac-core-0 (Dev State Buckets and SAs)"]
    DevAW --> DevLogs["acmedev-dev-audit-logs-0"]
    DevAuto --> DevStages["Dev Stage 1 through Stage 3"]
  end

  subgraph ProdEnclave["Layer 0b: Prod Enclave (deploy_org_resources all false)"]
    Prod0b --> ProdAW["Enclave Folder (StellarEngine-acmeprd)"]
    ProdAW --> ProdFolderCfg["root-folder-config: Folder IAM, Policies, Sinks, Audit"]
    ProdAW --> ProdAuto["acmeprd-prod-iac-core-0 (Prod State Buckets and SAs)"]
    ProdAW --> ProdLogs["acmeprd-prod-audit-logs-0"]
    ProdAuto --> ProdStages["Prod Stage 1 through Stage 3"]
  end
```

## 2. Trust boundaries

Separating layer 0a from each layer 0b enclave enforces hard blast-radius boundaries across environments:

- Enclave Stage 0 and Stage 1 deployments create zero organization-level IAM bindings because `module.organization` skips every IAM binding, `module.root-folder-config` and `module.root-folder-iam` strip organization-only roles, and read-only service accounts omit `iam_organization_roles` when `deploy_org_resources.iam` is `false`. Provision the targeted billing, workload refresh, organization policy, and Access Context Manager handoff grants via layer 0a's `enclaves` variable or out of band as documented in [Required Layer 0a / out-of-band handoff grants](#required-layer-0a--out-of-band-handoff-grants).
- Enclave Terraform state buckets live inside each enclave automation project under separate KMS keys, so non-production pipelines hold zero read or write access to production or organization-root state buckets.
- Folder-level IAM, organization policies, essential contacts, log sinks, and audit logging attach strictly to the enclave Assured Workloads folder through `module.root-folder-config` and `google_folder_iam_audit_config.folder`.
- Each enclave creates or adopts an independent Assured Workloads folder (and optionally its own folder-scoped Access Context Manager policy), allowing distinct compliance regimes, regional boundaries, VPC Service Controls perimeters, or promotion cadences per enclave.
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

### Delegating enclaves from Layer 0a (`enclaves`)

Rather than maintaining separate boilerplate or hand-crafted `iam_bindings_additive` maps for every enclave, declare delegated enclaves directly in Layer 0a's `enclaves` variable (`default = {}`, requiring `deploy_org_resources.iam = true`). Leaving `enclaves` empty creates zero enclave resources and adds no permissions to Layer 0a service accounts.

Each entry in `enclaves` supports a two-phase lifecycle:

- **Phase 1 (before Layer 0b runs):** Leave `enclave_service_accounts = {}` to pre-create (or adopt via `existing_folder_id`) the enclave Assured Workloads or standard folder and an optional folder-scoped Access Context Manager policy (`scopes = [module.enclave-folders[k].id]`). Layer 0a emits copy-paste-ready `stage0_bootstrap_tfvars` (including `existing_custom_roles` when Layer 0a manages custom roles) and `stage3_security_vpc_sc_tfvars` under `output.enclaves[k]`.
- **Phase 2 (after Layer 0b Pass 1 and Stage 1 create service accounts):** Populate `enclave_service_accounts` (`bootstrap`, `bootstrap_ro`, `resman`, `resman_ro`, `networking`, `security`, `security_ro`) and re-apply Layer 0a to bind least-privilege folder, scoped Access Policy, organization, and billing handoff roles.

```hcl
# Layer 0a: fast/stages-aw/0-bootstrap/terraform.tfvars
enclaves = {
  dev = {
    enclave_folder = {
      compliance_regime = "FEDRAMP_HIGH"
      display_name      = "StellarEngine-acmedev-dev"
      location          = "us-east4"
    }
    scoped_access_policy = {
      title = "acmedev-dev-vpc-sc"
    }
    # Phase 1: omit or leave empty while pre-creating the enclave folder and scoped Access Policy.
    # Phase 2: populate after Layer 0b Pass 1 (bootstrap/resman SAs) and Stage 1 (networking/security SAs).
    enclave_service_accounts = {
      bootstrap    = "serviceAccount:acmedev-dev-bootstrap-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      bootstrap_ro = "serviceAccount:acmedev-dev-bootstrap-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      resman       = "serviceAccount:acmedev-dev-resman-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      resman_ro    = "serviceAccount:acmedev-dev-resman-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      networking   = "serviceAccount:acmedev-prod-resman-net-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      security     = "serviceAccount:acmedev-security-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
      security_ro  = "serviceAccount:acmedev-prod-resman-sec-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com"
    }
    org_handoff_grants = {
      # Prefer Layer 0a's single-permission custom role when deploy_org_resources.custom_roles = true:
      # networking_lro_role = "organizations/123456789012/roles/tenantNetworkAdmin"
      # Opt in only when Layer 0b manages folder-level org policies (grants org-root roles/orgpolicy.policyAdmin):
      # grant_org_policy_roles       = true
      grant_folder_security_reviewer = true
    }
  }
}
```

Key operational and security details when using `enclaves`:

- **Access Context Manager prerequisite:** `fast/stages-aw/0-bootstrap/enableServices.sh` intentionally omits `accesscontextmanager.googleapis.com` so single-enclave deployments keep minimal API enablement. When any enclave configures `scoped_access_policy`, enable `accesscontextmanager.googleapis.com` on `bootstrap_project` and ensure the Layer 0a Pass 1 operator holds `roles/accesscontextmanager.policyAdmin` on the organization. Layer 0a then conditionally grants additive `roles/accesscontextmanager.policyAdmin` to `automation-tf-bootstrap-sa` and `roles/accesscontextmanager.policyReader` to `automation-tf-bootstrap-r-sa` so Pass 2 and CI/CD runs can manage scoped Access Policies automatically.
- **Organization Policy blast radius (`grant_org_policy_roles`):** `grant_org_policy_roles` defaults to `false` so enclaves do not inherit organization-root `roles/orgpolicy.policyAdmin` by default. Because Google Cloud Organization Policy v2 only evaluates `roles/orgpolicy.policyAdmin` at the organization root, an organization-scoped binding allows its holder to modify policies on sibling enclaves as well. Keep `grant_org_policy_roles = false` and manage enclave folder policies centrally from Layer 0a when strict cross-enclave policy isolation is required, or explicitly set `grant_org_policy_roles = true` if Layer 0b's `module.root-folder-config[0]` will manage folder-level organization policies during Pass 2.
- **Adopting an existing Stage 0 folder (`grant_folder_security_reviewer`):** When using `enclave_folder.existing_folder_id` to adopt a folder that already has Stage 0 `roles/iam.securityReviewer` bindings managed outside Layer 0a, set `org_handoff_grants.grant_folder_security_reviewer = false` so removing or destroying that `enclaves` entry in Layer 0a never revokes the enclave's pre-existing folder bindings.
- **Authoritative Assured Workloads roles:** When `grant_assured_workloads_admin` or `grant_assured_workloads_reader` is enabled (only needed when Layer 0b creates its own workload instead of adopting a pre-created folder), Layer 0a merges those members directly into `module.organization.iam` rather than `iam_bindings_additive` so Terraform never conflicts with Layer 0a's authoritative `roles/assuredworkloads.admin` / `roles/assuredworkloads.reader` bindings.
- **Billing account inheritance:** When `org_handoff_grants.grant_billing_user` is `true` (default), Layer 0a grants additive `roles/billing.user` on `enclaves.<name>.billing_account_id` if specified, otherwise on `var.billing_account.id` whenever `var.billing_account.no_iam` is `false`. When `var.billing_account.no_iam = true` and `enclaves.<name>.billing_account_id` is omitted, no billing IAM bindings are created.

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
  # existing_folder_id           = "folders/998877665544" # adopt Layer 0a output.enclaves["dev"].enclave_folder_id
}

# Optional: reuse Layer 0a organization custom roles when deploy_org_resources.custom_roles = false
# (or copy output.enclaves["dev"].stage0_bootstrap_tfvars.existing_custom_roles)
# existing_custom_roles = {
#   organization_admin_viewer     = "organizations/123456789012/roles/organizationAdminViewer"
#   service_project_network_admin = "organizations/123456789012/roles/serviceProjectNetworkAdmin"
#   storage_viewer                = "organizations/123456789012/roles/storage_viewer"
#   tag_viewer                    = "organizations/123456789012/roles/tagViewer"
#   tenant_network_admin          = "organizations/123456789012/roles/tenantNetworkAdmin"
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
- **Adopt a pre-created enclave folder (`existing_folder_id`):** Set `assured_workloads.existing_folder_id = "folders/<id>"` (for example, `output.enclaves["dev"].enclave_folder_id` from Layer 0a) to adopt an out-of-band Assured Workloads or standard folder without creating `google_assured_workloads_workload.primary` or `module.no-compliance-folder`.
  - Because Stage 0 skips `google_assured_workloads_workload.primary`, organization-level `roles/assuredworkloads.admin` and `roles/assuredworkloads.reader` are not required for Stage 0.
  - Match `assured_workloads.regime` to the adopted folder's compliance posture so folder-scoped organization policy exclusions align with Assured Workloads managed baselines.
  - When `deploy_org_resources.iam = false` or `audit_config = false`, Stage 0 manages authoritative folder IAM bindings (`module.root-folder-config[0]`) and authoritative `allServices` audit logging (`google_folder_iam_audit_config.folder[0]`) on the adopted folder; declare any required pre-existing direct bindings in `var.groups`, `var.iam`, or `var.iam_by_principals`.
  - Before enabling `existing_folder_id` on an existing deployment whose state already tracks `google_assured_workloads_workload.primary[0]` or `module.no-compliance-folder[0]`, release those resources from state using `moved` and `removed` blocks with `lifecycle { destroy = false }` so Terraform does not plan folder destruction.

### Folder-mode policies, logging sinks, and custom role passthrough

When `deploy_org_resources` flags are disabled in layer 0b, Stage 0 applies the following folder-scoped behaviors automatically:

- **Regime-aware Assured Workloads policy exclusions:** When `deploy_org_resources.org_policies = false`, Stage 0 loads regime-specific Assured Workloads managed policy exclusions from `fast/stages-aw/0-bootstrap/data/assured-workloads/<regime>.yaml` (falling back to `_default.yaml`) so folder-scoped policies do not collide with Assured Workloads managed baseline constraints.
- **Decoupled custom organization policy constraints:** `deploy_org_resources.org_policy_custom_constraints` defaults to `deploy_org_resources.org_policies` when unset, keeping organization-level custom constraint definitions owned solely by layer 0a. Set `org_policies_config.enforce_custom_constraints_on_folder = true` only after layer 0a (or an organization administrator) has created the corresponding organization-level custom constraints (such as `custom.kmsRotation<prefix>`).
- **Folder-scoped logging sinks:** When `deploy_org_resources.logging_sinks = false`, Stage 0 automatically skips the organization-only `workspace-audit-logs` sink (Google Workspace `login.googleapis.com` logs are only emitted at the organization resource) and attaches the remaining sinks to the enclave folder via `module.root-folder-config[0]`. Keep `deploy_org_resources.logging_settings = false` in layer 0b because default log bucket settings are inherited from layer 0a.
- **Custom role passthrough:** When `deploy_org_resources.custom_roles = false`, pass layer 0a's `custom_roles` output map (or `output.enclaves[k].stage0_bootstrap_tfvars.existing_custom_roles`) into `existing_custom_roles` so Stage 0 through Stage 2 can bind shared organization custom roles without redefining them. Otherwise, grant folder-scoped `roles/iam.securityReviewer` to read-only CI/CD service accounts (`<prefix>-<env>-bootstrap-0r` and `<prefix>-<env>-resman-0r`) to replace the `getIamPolicy` permissions normally supplied by `organizationAdminViewer` and `storageViewer`.

### Required Layer 0a / out-of-band handoff grants

When `billing_account.no_iam` is `true` and all eight `deploy_org_resources` flags are `false`, Stage 0 (`module.root-folder-config`) and Stage 1 (`module.root-folder-iam`) strip organization-only IAM roles so enclave plans never mutate organization IAM directly. Automate these minimal handoff grants (plus folder-scoped VPC Service Controls delegation) through Layer 0a's [`enclaves`](#delegating-enclaves-from-layer-0a-enclaves) variable, or add them manually in Layer 0a so Layer 0b Pass 2, split CI/CD `plan` jobs, Stage 1, Stage 2, and Stage 3 succeed without granting broad organization administrator roles:

- Grant `roles/billing.user` on the billing account to the layer 0b automation service accounts (`<prefix>-<env>-bootstrap-0`, `<prefix>-<env>-resman-0`, and downstream Stage 1 through Stage 3 project-creating service accounts), or configure the `billing_override` variable, so billing-linked project creation succeeds.
- Grant `roles/assuredworkloads.reader` at the organization scope to `<prefix>-<env>-bootstrap-0` (and `<prefix>-<env>-bootstrap-0r` for read-only plans) only when layer 0b creates and refreshes `google_assured_workloads_workload.primary[0]`. Because Layer 0a manages `roles/assuredworkloads.reader` authoritatively, use `enclaves.<name>.org_handoff_grants.grant_assured_workloads_reader = true` or Layer 0a's `iam` variable (not `iam_bindings_additive`). This grant is not needed when adopting a pre-created folder via `assured_workloads.existing_folder_id`.
- Grant `roles/orgpolicy.policyAdmin` at the organization scope to `<prefix>-<env>-bootstrap-0` and `<prefix>-<env>-resman-0` (opt in via `enclaves.<name>.org_handoff_grants.grant_org_policy_roles = true` when using `var.enclaves`, or bind manually) only when Stage 0 and Stage 1 manage folder-scoped and project-scoped policies inside the enclave, because Organization Policy v2 evaluates `roles/orgpolicy.policyAdmin` only at the organization resource. Note the cross-enclave blast radius described in [Delegating enclaves from Layer 0a (`enclaves`)](#delegating-enclaves-from-layer-0a-enclaves) if strict sibling-enclave policy isolation is required.
- Grant `roles/orgpolicy.policyViewer` (via `enclaves.<name>.org_handoff_grants.grant_org_policy_roles = true`, or via layer 0a's `organizations/<org_id>/roles/organizationAdminViewer` custom role) at the organization scope to the read-only `<prefix>-<env>-bootstrap-0r` and `<prefix>-<env>-resman-0r` service accounts so split CI/CD `plan` jobs can read inherited policy state without `403 PERMISSION_DENIED`.
- Grant either the single-permission custom role `organizations/<org_id>/roles/tenantNetworkAdmin` or the predefined role `roles/compute.orgFirewallPolicyUser` at the organization scope to Stage 2's `<prefix>-prod-resman-net-0` service account so Terraform can poll organization-scoped Compute Engine LROs for hierarchical firewall policies.
- Grant `roles/cloudasset.viewer` at the organization scope to Stage 3's `<prefix>-security-0` service account when `vpc_sc.resource_discovery.enabled = true` (or set `vpc_sc.resource_discovery.enabled = false` when `vpc_sc.perimeter_default` is unset).
- For VPC Service Controls in Stage 3, prefer delegating a folder-scoped Access Context Manager policy (`scopes = ["folders/<enclave_folder_id>"]`) via Layer 0a `enclaves.<name>.scoped_access_policy`, granting `roles/accesscontextmanager.policyEditor` to `<prefix>-security-0` and `roles/accesscontextmanager.policyReader` to `<prefix>-prod-resman-sec-0r` directly on that scoped policy, and passing its bare numeric policy ID (without the `accessPolicies/` prefix) to Stage 3 `vpc_sc.access_policy` alongside `vpc_sc.resource_discovery.parent = "folders/<enclave_folder_id>"` and `vpc_sc.project_id_search_scope = "folders/<enclave_folder_id>"`. Only grant organization-level `roles/accesscontextmanager.policyAdmin` if the enclave intentionally shares the organization-wide Access Policy.
- On the enclave folder itself, when `deploy_org_resources.custom_roles = false` and `existing_custom_roles` is unset, grant additive `roles/iam.securityReviewer` to `<prefix>-<env>-bootstrap-0r` and `<prefix>-<env>-resman-0r` (Stage 0 manages `roles/iam.securityReviewer` additively so this binding does not conflict with `terraform apply`).
- If layer 0b enables `iam_deny_guardrails` reusing layer 0a's shared organization-parented tags (`existing_scope_platform_value_id` / `existing_bucket_lockdown_value_id`), grant `roles/resourcemanager.tagUser` to `<prefix>-<env>-bootstrap-0` either at the organization scope via layer 0a's `iam` variable (not `iam_bindings_additive`, because Stage 0 manages `roles/resourcemanager.tagUser` authoritatively) or directly on the shared `tagValues/<id>` resources, plus organization-scoped `roles/iam.denyAdmin` (and `roles/iam.denyReviewer` for `<prefix>-<env>-bootstrap-0r`) via `enclaves.<name>.org_handoff_grants.grant_iam_deny_roles = true`, because folder-scoped `roles/resourcemanager.tagUser` cannot bind an organization-parented tag value.

If you prefer manual bindings instead of `var.enclaves`, add the additive organization-scoped Stage 0 and Stage 1 bindings to Layer 0a's `iam_bindings_additive` (and any `roles/assuredworkloads.reader` binding to Layer 0a's authoritative `iam` variable) after Layer 0b Pass 1 creates the enclave automation service accounts, and add Stage 2/3 bindings after Stage 1 creates `networking` and `security` service accounts:

```hcl
# Layer 0a: fast/stages-aw/0-bootstrap/terraform.tfvars (manual alternative to var.enclaves)
# Required only when layer 0b creates its own AW workload (not needed with existing_folder_id):
iam = {
  "roles/assuredworkloads.reader" = [
    "serviceAccount:acmedev-dev-bootstrap-0@acmedev-dev-iac-core-0.iam.gserviceaccount.com",
    "serviceAccount:acmedev-dev-bootstrap-0r@acmedev-dev-iac-core-0.iam.gserviceaccount.com",
  ]
}

iam_bindings_additive = {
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

1. Deploy layer 0a using the standard two-pass bootstrap flow in the [Detailed Deployment Guide](ddg.md) and migrate layer 0a state to its `acme-org-iac-core-bootstrap-0` bucket. If delegating enclaves with `scoped_access_policy` during Pass 1, ensure `accesscontextmanager.googleapis.com` is enabled on `bootstrap_project` and the Pass 1 operator holds `roles/accesscontextmanager.policyAdmin`.
2. Verify that layer 0a created organization logging settings, custom roles, organization policies, custom organization policy constraints, and organization audit sinks before provisioning enclaves.
3. *(Optional)* Add Phase 1 entries to layer 0a's `enclaves` variable (`enclave_service_accounts = {}`) and run `terraform apply` to pre-create each enclave folder and its folder-scoped Access Context Manager policy before enclave bootstrap starts. Copy `output.enclaves[k].stage0_bootstrap_tfvars` (including `assured_workloads.existing_folder_id`) into Layer 0b.
4. Run Pass 1 of each layer 0b enclave (`bootstrap_user` set and all eight `deploy_org_resources` flags set to `false`) to create the enclave automation project, state buckets, and automation service accounts (and enclave folder when not using `existing_folder_id`), then populate `bootstrap`, `bootstrap_ro`, `resman`, and `resman_ro` in layer 0a's `enclaves[k].enclave_service_accounts` (or apply the manual handoff grants in [Required Layer 0a / out-of-band handoff grants](#required-layer-0a--out-of-band-handoff-grants)) and re-apply layer 0a before running layer 0b Pass 2 and migrating state to `<prefix>-<env>-iac-core-bootstrap-0`.
5. Link each enclave output directory, such as `~/fast-config-dev` or `~/fast-config-prod`, into that enclave's own Stage 1, Stage 2, and Stage 3 runs. After Stage 1 creates `<prefix>-prod-resman-net-0`, `<prefix>-security-0`, and `<prefix>-prod-resman-sec-0r`, populate `networking`, `security`, and `security_ro` in layer 0a's `enclaves[k].enclave_service_accounts` and re-apply layer 0a. Configure Stage 3 `vpc_sc` from `output.enclaves[k].stage3_security_vpc_sc_tfvars` (bare numeric `access_policy` ID, `resource_discovery.parent`, and `project_id_search_scope` scoped to the enclave folder) so every enclave consumes only its own automation project, service accounts, Assured Workloads folder, Access Policy, and state buckets.
