# Google Cloud organization bootstrap

Stage 0 enables organization-level Google Cloud capabilities that require broad administrative permissions, provisions automation prerequisites for downstream stages, and establishes the Assured Workloads compliance boundary for the landing zone.

<!-- BEGIN TOC -->
- [1 Design overview](#1-design-overview)
  - [Assured Workloads](#assured-workloads)
  - [User groups](#user-groups)
  - [Organization IAM](#organization-iam)
  - [Organization policies](#organization-policies)
  - [Automation project](#automation-project)
  - [Billing account](#billing-account)
    - [Billing budgets](#billing-budgets)
  - [Organization logging](#organization-logging)
  - [Central monitoring project](#central-monitoring-project)
  - [Resource naming](#resource-naming)
  - [Workforce Identity Federation](#workforce-identity-federation)
  - [Workload Identity Federation](#workload-identity-federation)
- [2 Stage deployment](#2-stage-deployment)
- [3 Customizations](#3-customizations)
  - [Group names](#group-names)
  - [IAM bindings](#iam-bindings)
  - [Tenant separation-of-duties custom roles](#tenant-separation-of-duties-custom-roles)
  - [Multi-enclave custom role passthrough](#multi-enclave-custom-role-passthrough)
  - [Multi-enclave delegation](#multi-enclave-delegation)
  - [Log sinks](#log-sinks)
    - [Tiered SIEM export](#tiered-siem-export)
  - [Naming convention](#naming-convention)
  - [Pre-created resources](#pre-created-resources)
  - [Federated identity providers](#federated-identity-providers)
  - [CI/CD repositories](#cicd-repositories)
  - [Platform tags and IAM Deny guardrails](#platform-tags-and-iam-deny-guardrails)
  - [Feature toggles](#feature-toggles)
  - [Organization-level resources](#organization-level-resources)
- [Variables](#variables)
- [Outputs](#outputs)
<!-- END TOC -->

## 1 Design overview

Stage 0 bootstraps Assured Workloads, automation projects, service accounts, and foundational audit and billing exports before downstream stages deploy network, resource hierarchy, and security controls.

### Assured Workloads

Stage 0 provisions the top-level [Assured Workloads](https://cloud.google.com/security/products/assured-workloads) folder so every downstream folder, project, and workload stays within the selected compliance regime.

- Set optional `assured_workloads.provisioned_resources_parent` in `folders/<id>` format to place the Assured Workloads consumer folder (or the non-AW fallback folder under `COMPLIANCE_REGIME_UNSPECIFIED`) beneath an existing delegated parent folder instead of the organization root.
- Set optional `assured_workloads.existing_folder_id` in `folders/<id>` format to adopt a pre-created Assured Workloads or non-compliance enclave folder instead of creating `google_assured_workloads_workload.primary` or `module.no-compliance-folder`. This field is mutually exclusive with `assured_workloads.provisioned_resources_parent`.
- Setting `assured_workloads.existing_folder_id` on an existing Stage 0 deployment whose state already manages `google_assured_workloads_workload.primary[0]` or `module.no-compliance-folder[0]` drops `count` to `0` and plans destruction of the live enclave workload or folder. Release those resources from state first using `moved` and `removed` blocks with `lifecycle { destroy = false }`.
- When `deploy_org_resources.org_policies` is `false`, `local.aw_managed_policies` keys strictly off `var.assured_workloads.regime` without verifying the adopted folder against the Assured Workloads API. Match `assured_workloads.regime` to the adopted folder's actual compliance posture to avoid policy collisions or skipped baseline policies.
- Stage 0 normalizes `assured_workloads.location` to lowercase before calling the Assured Workloads API and exporting `0-bootstrap.auto.tfvars.json`.

### User groups

User groups decouple human operational permissions from the stages where individual resources are created. For example, the networking group receives organization-level roles such as Shared VPC Admin and Cloud Asset Viewer in Stage 0 and folder-level roles in Stage 1.

Stage 0 standardizes the initial group keys on the [Google Cloud Enterprise Setup Checklist](https://cloud.google.com/docs/enterprise/setup-checklist) to simplify adoption. You can map custom group names or add groups as described in [Customizations](#3-customizations).

### Organization IAM

The [Stage 1 resource management](../1-resman) service account grants targeted organization-level permissions required by downstream network, security, and billing workflows.

To avoid granting full Organization Admin privileges, Stage 0 defines a custom role scoped to setting organization IAM policies and binds it through a [delegated role grant](https://cloud.google.com/iam/docs/setting-limits-on-granting-roles) limited to an explicit allowlist of roles. Because both Stage 0 and Stage 1 manage bindings for those delegated roles, Stage 0 configures them as additive bindings so neither stage overwrites the other during `terraform apply`.

When `deploy_org_resources.iam` is set to `false`, Stage 0 does not manage IAM on the organization node and instead applies non-org-only bindings on the Assured Workloads root folder (`module.root-folder-config[0]`). Because Google Cloud only allows `roles/assuredworkloads.admin` and `roles/orgpolicy.policyAdmin` at the organization level—and `google_assured_workloads_workload.primary` is evaluated at the organization level—grant the following roles manually before running Stage 0 (or Stage 0 CI/CD plan/apply workflows):

- **On the organization (`organizations/<organization_id>`)**:
  - `roles/assuredworkloads.admin` to `<prefix>-prod-bootstrap-0@<prefix>-prod-iac-core-0.iam.gserviceaccount.com` (manages the Assured Workloads workload and folder-level organization policies; also grant `roles/orgpolicy.policyAdmin` if custom organization policy constraints are managed).
  - `roles/assuredworkloads.reader` (or `roles/assuredworkloads.viewer`) to `<prefix>-prod-bootstrap-0r@<prefix>-prod-iac-core-0.iam.gserviceaccount.com` (required by read-only `terraform plan` workflows to read `google_assured_workloads_workload.primary`).
  - If Stage 1 also manages organization policies or Assured Workloads resources with `deploy_org_resources.iam = false`, grant `roles/assuredworkloads.admin` (and `roles/orgpolicy.policyAdmin` if needed) to `<prefix>-prod-resman-0` and `roles/assuredworkloads.reader` to `<prefix>-prod-resman-0r` at the organization level.
  - For Stage 2 hierarchical firewall policies (`module.firewall-policy-default`), grant either the single-permission custom role `organizations/<organization_id>/roles/tenantNetworkAdmin` (defined in `data/custom-roles/tenant_network_admin.yaml`, containing only `compute.globalOperations.get`) or the least-privilege predefined role `roles/compute.orgFirewallPolicyUser` to `<prefix>-prod-resman-net-0@<prefix>-prod-iac-core-0.iam.gserviceaccount.com` so Terraform can poll organization-scoped Compute Engine LROs (`locations/global/operations/org-<organization_id>-...`).
  - For Stage 3 VPC Service Controls resource discovery (`vpc_sc.resource_discovery.enabled = true`), grant `roles/cloudasset.viewer` to `<prefix>-security-0@<prefix>-prod-iac-core-0.iam.gserviceaccount.com` (or set `vpc_sc.resource_discovery.enabled = false` when `vpc_sc.perimeter_default` is unset).
- **On the Assured Workloads root folder (`folders/<folder_id>`) when `deploy_org_resources.custom_roles` is `false`**:
  - `roles/iam.securityReviewer` to `<prefix>-prod-bootstrap-0r@<prefix>-prod-iac-core-0.iam.gserviceaccount.com` (and `<prefix>-prod-resman-0r` for Stage 1 read-only plans). Stage 0 manages `roles/iam.securityReviewer` additively, so this grant replaces the `getIamPolicy` permissions normally supplied by the `organizationAdminViewer` and `storageViewer` custom roles without conflicting with `terraform apply`.

When `assured_workloads.existing_folder_id` is set to adopt a pre-created enclave folder, Stage 0 skips creating `google_assured_workloads_workload.primary`, so organization-level `roles/assuredworkloads.admin` and `roles/assuredworkloads.reader` are unnecessary for Stage 0. Keep organization-level `roles/orgpolicy.policyAdmin` when Stage 0 manages folder organization policies or custom constraints.

When adopting a pre-created folder with `deploy_org_resources.iam` set to `false`, `module.root-folder-config[0]` manages authoritative folder IAM bindings on that folder and overwrites pre-existing direct bindings on any managed role unless you declare them in `var.groups`, `var.iam`, or `var.iam_by_principals`. Similarly, when `deploy_org_resources.audit_config` is `false`, `google_folder_iam_audit_config.folder[0]` manages the authoritative `allServices` audit log configuration on the adopted folder and replaces any pre-existing `allServices` audit config on that folder.

See [IAM.md](./IAM.md) for the full list of IAM roles managed by this stage.

### Organization policies

Deploying organization policies during Stage 0 enforces location restrictions, default network removal, and IAM guardrails before downstream projects exist.

`organization.tf` merges YAML constraint definitions from `factories_config.org_policy` (when set), `data/org-policies/*_policy.yaml`, and templated `data/custom-org-policies/*_policy.yaml` in that order, so any constraint key defined in `data/custom-org-policies/` overrides the same key in `data/org-policies/` or `factories_config.org_policy`:

- `org_policies_config.constraints.allowed_policy_member_domains` appends customer IDs to `iam.allowedPolicyMemberDomains` in `data/custom-org-policies/platform_policy.yaml`.
- `org_policies_config.constraints.allowed_vpc_peering_producers` populates `compute.restrictVpcPeering` in `data/custom-org-policies/networking_policy.yaml`.
- `terraform_data.org_policy_placeholder_validation` fails the plan when a loaded rule value or condition expression still contains a `<UPPER_CASE>` placeholder, such as `<ORGANIZATION_ID>` in a copied [org policy pack](../../assets/org-policy-packs/README.md), because these files load through `yamldecode()` without templating.
- Stage 0 does not create or export Resource Manager tag keys or values (`modules/organization-se` defines no tag resources, `org_policies_config.tag_values` is unused, and `0-bootstrap.auto.tfvars.json` exports no tag IDs); Stage 1 (`1-resman`) manages hierarchy tags alongside the folder structure.

To customize a constraint or add a conditional rule (such as a `resource.matchTag('<org_id>/<tag_key>', '<tag_value>')` exception referencing a tag created outside Stage 0), edit the policy file that stays active after the merge for your compliance regime. For example, `data/custom-org-policies/compute_policy.yaml` defines `compute.requireOsLogin` (`enforce: true`) on non-`IL4`/`IL5` regimes (including `FEDRAMP_MODERATE` and `FEDRAMP_HIGH`) and overrides any `compute.requireOsLogin` entry in `data/org-policies/compute_policy.yaml`, whereas on `IL4` and `IL5` that custom template renders `{}` so `compute.requireOsLogin` rules belong in `data/org-policies/compute_policy.yaml`:

```yaml
compute.requireOsLogin:
  rules:
  - enforce: true
  - enforce: false
    condition:
      expression: resource.matchTag('12345678/<tag-key>', '<tag-value>')
```

### Automation project

Stage 0 uses a single automation Google Cloud project across all foundational stages. Consolidating API quota usage and service activation into one project simplifies operations while preserving separation through resource-level IAM on state buckets and service accounts.

### Billing account

Stage 0 supports three billing account models:

- When the billing account belongs to the same Google Cloud organization, Stage 0 manages billing IAM bindings at the organization level using a custom role and delegated role grant.
- When the billing account belongs to an external organization or stands alone, Stage 0 sets billing IAM bindings directly on the billing account.
- When billing IAM is managed outside Terraform (`no_iam = true`), Terraform skips billing IAM bindings for development environments that require manual billing linkage.

See [Stage deployment](#2-stage-deployment) for prerequisites and setup steps.

Because Cloud Billing export to BigQuery is not configurable via API, enable export to the Stage 0 `billing_export` BigQuery dataset manually in the Cloud Console by following the [BigQuery billing export guide](https://cloud.google.com/billing/docs/how-to/export-data-bigquery-setup#enable-bq-export). In org-level billing mode, Stage 0 encrypts `billing_export` with CMEK (defaulting to the Stage 0 logging KMS key in `regions.primary`, or an optional regional `billing_kms_key`) and grants `roles/cloudkms.cryptoKeyEncrypterDecrypter` to the billing export project's BigQuery encryption service agent.

#### Billing budgets

Set the `billing_budget_amount` variable to create a default billing budget covering all projects under the Assured Workloads folder or fallback root folder. The object variable accepts the budget amount and optional alert threshold rules, which default to `0.5`, `0.75`, and `0.9`.

### Organization logging

Stage 0 creates organization-level log sinks during bootstrap so audit trails are active before downstream resources deploy. Default log filters route [Cloud Audit Logs](https://cloud.google.com/logging/docs/audit), [VPC Service Controls violations](https://cloud.google.com/vpc-service-controls/docs/troubleshooting#vpc-sc-errors), and [Google Workspace logs](https://cloud.google.com/logging/docs/audit/configure-gsuite-audit-logs) into Cloud Logging buckets in the top-level audit logging project, alongside an unfiltered sink for [CIS Benchmark](https://cloud.google.com/security/compliance/cis) compliance.

See [Log sinks](#log-sinks) to customize log filters, exclusions, Pub/Sub pull subscriptions, or tiered regional SIEM exports.

### Central monitoring project

Set the optional `monitoring_project` variable to create a central Cloud Monitoring scoping project under the Common Services folder (or under `monitoring_project.parent_id` or `project_parent_ids.monitoring` when specified). Leaving `monitoring_project` as `null` keeps the default bootstrap plan unchanged.

- The project deprivileges its default service account, applies a deletion lien, coalesces `monitoring_project.deletion_policy` to `project_deletion_policies.monitoring` (`DELETE` by default so Terraform can destroy or disable the project cleanly after removing its lien), and enables only `monitoring.googleapis.com` and `logging.googleapis.com`.
- Project IAM grants `roles/owner` to the bootstrap service account (plus `bootstrap_user` during the initial bootstrap pass) and `roles/viewer` to the read-only bootstrap service account.
- When `scope_core_projects` stays `true`, Stage 0 enables `monitoring.googleapis.com` on the core Stage 0 projects and attaches the automation, log export, and optional billing export projects to the metrics scope alongside any additional project IDs listed in `monitored_projects`. Scoping external projects through `monitoring_project.monitored_projects` requires granting `roles/monitoring.metricsScopesAdmin` to `automation-tf-bootstrap-sa` on those projects.
- Stage 0 exports the scoping project details (`project_id` and `project_number`, or `null` when disabled) under `monitoring` in `0-bootstrap.auto.tfvars.json` and the `monitoring` output, alongside `monitoring_project_id` and `project_ids.monitoring`.

```hcl
monitoring_project = {
  name                = "monitoring-0"
  scope_core_projects = true
  monitored_projects  = ["my-app-project-0"]
}
```

### Resource naming

Stage 0 uses deterministic resource naming rather than random prefixes or suffixes so production deployments follow a predictable naming convention.

Globally unique resources such as Google Cloud projects and Cloud Storage buckets combine five hyphen-separated tokens ordered by scope:

- Static organization prefix up to 7 characters in `prefix`, such as `myco`
- Environment identifier, such as `prod`
- Team or owner identifier, such as `sec`
- Context identifier, such as `core` or `kms`
- Instance sequence identifier, such as `0` or `1`

Joining tokens with `-` keeps resource names readable and enables automated cost attribution in BigQuery billing exports. Project-scoped resources use shorter names because their parent project provides the organization and environment context.

See [Naming convention](#naming-convention) for token customization options.

### Workforce Identity Federation

Stage 0 supports [Workforce Identity Federation](https://cloud.google.com/iam/docs/workforce-identity-federation) so external identity providers can authenticate and authorize workforce users through IAM.

The following example configures an organization-level Workforce Identity pool:

```hcl
# stage 0 wif tfvars
workforce_identity_pool = {
  display_name     = "Bootstrap workforce pool"
  description      = "Workforce Identity pool"
  disabled         = false
  session_duration = "3600s"
}
```

### Workload Identity Federation

Stage 0 optionally configures two related automation capabilities when their variables are populated:

- [Workload Identity Federation](https://cloud.google.com/iam/docs/workload-identity-federation) pools and OIDC providers exported to downstream stages for IAM bindings and service account impersonation.
- CI/CD repository bindings and generated workflow templates for GitHub, GitLab, and Cloud Build.

See [Federated identity providers](#federated-identity-providers) and [CI/CD repositories](#cicd-repositories) for configuration details.

## 2 Stage deployment

Follow the [Detailed Deployment Guide](/docs/ddg.md) for prerequisites, bootstrap permissions, and step-by-step deployment commands.

## 3 Customizations

Most required variables such as `billing_account` and `organization` supply environment identifiers directly. Use the variables below to customize group mappings, IAM bindings, log exports, naming, and CI/CD integration.

### Group names

The `groups` variable maps logical group keys from the [Google Cloud Enterprise Setup Checklist](https://cloud.google.com/docs/enterprise/setup-checklist) to your organization's group local-parts so you can customize group addresses without modifying module code.

For example, to map the network administrator group to `net-rockstars@example.com`, set the override in `terraform.tfvars` without modifying `variables.tf` (`var.groups` uses an `object` type with defaults matching the setup checklist):

```tfvars
groups = {
  gcp-vpc-network-admins = "net-rockstars"
}
```

In `variables.tf`, `var.groups` defines the six supported group keys as optional object attributes (`gcp-billing-admins`, `gcp-devops`, `gcp-vpc-network-admins`, `gcp-organization-admins`, `gcp-security-admins`, and `gcp-support`). If your group structure requires additional custom group keys beyond those six, add them to `variables.tf` and update the role mappings in `organization-iam.tf`.

### IAM bindings

All FAST stages separate human and machine principals across module IAM inputs:

- Human operational roles bind to groups through `iam_groups` variables.
- Automation roles bind to service accounts through `iam` variables.

Stage 0 also distinguishes between authoritative and additive IAM bindings:

- Authoritative bindings manage the complete principal list for a role and prevent configuration drift when a single Terraform stage owns that role.
- Additive bindings manage individual role-and-principal pairs and prevent conflicts when multiple stages grant the same role, such as `roles/compute.networkUser` on Shared VPCs.

All default organization IAM bindings live in [organization-iam.tf](./organization-iam.tf). Use three stage variables to inject custom organization-level bindings:

- Set `group_iam` to add authoritative role bindings for groups.
- Set `iam` to add authoritative role bindings for any principal type, merged with internal `iam` locals and group bindings.
- Set `iam_bindings_additive` to add individual role-and-principal pairs with optional IAM conditions.

See the [project module](../../../modules/project/) documentation for examples of this shared IAM variable interface.

### Tenant separation-of-duties custom roles

Set `enable_tenant_sod_roles = true` alongside `deploy_org_resources.custom_roles = true` to create four hardened organization-level custom roles from `data/custom-roles-sod/`:

- `tenantKeyManager` (`tenant_key_manager`) manages Cloud KMS key rings, crypto keys, key versions, and import jobs while excluding encrypt, decrypt, sign, log entry payload reads (`logging.logEntries.list` and `logging.views.access`), tag binding writes, and IAM policy modification permissions.
- `tenantReadOnly` (`tenant_readonly`) grants metadata-only visibility across compute, networking, data stores, analytics, logging, and monitoring while excluding object reads, table data reads, log entry payload reads, secret version access, and write operations.
- `tagEditor` (`tag_editor`) inspects resources and is the only one of the four roles that creates or deletes resource tag bindings, without organization IAM, organization policy, tag key, hierarchy node tag binding, or Access Context Manager permissions.
- `tenantProjectAdmin` (`tenant_project_admin`) administers tenant workload services while excluding central networking, network tag writes, Cloud KMS, organization policy, IAM policy modification, tag binding writes, service account impersonation, service account key creation, and service account enable, disable, delete, or undelete.

The toggle defaults to `false` so existing deployments upgrade without creating new organization roles. When enabled, Stage 0 exports all four role IDs under `custom_roles` and `0-bootstrap.auto.tfvars.json` using `snake_case` map keys (`tag_editor`, `tenant_key_manager`, `tenant_project_admin`, and `tenant_readonly`) that match the baseline Stage 0 `custom_roles` convention while preserving each YAML file's `camelCase` Google Cloud `role_id` (`tagEditor`, `tenantKeyManager`, `tenantProjectAdmin`, and `tenantReadOnly`).

Stage 0 fails the plan when a role from `custom_roles` or `factories_config.custom_roles` reuses one of these map keys or Google Cloud `role_id` values, instead of overwriting the exported `custom_roles` entry or failing the apply with `409 AlreadyExists`. Roles that already exist in the organization outside Terraform state still fail the apply, so run `stellar preflight --enable-tenant-sod-roles`, or set `enable_tenant_sod_roles` in the `overrides.0-bootstrap` answer, to list them before the first apply with the toggle enabled.

Note that `tenantProjectAdmin` treats a tenant project as a single trust-tier boundary; isolate workloads with distinct blast-radius or sensitivity requirements into separate tenant projects, and grant `roles/iam.serviceAccountUser` directly on specific workload service accounts when deployments attach a service account because `tenantProjectAdmin` omits project-wide `iam.serviceAccounts.actAs`. `tenantProjectAdmin` also omits `compute.instances.setTags`, which Compute Engine checks both when changing tags and when creating an instance with network tags, because network tags select Shared VPC firewall rules (such as the Stage 2b sample rules that match the `nva` and `bastion` tags); network administrators apply any required network tags, and host firewall rules should prefer service account or secure tag targets. Bind `tagEditor` on **both** the target tenant project or folder and the allowed `TagValue` resource(s) (never at the organization level or on restricted policy-exception tag values) so tag binding operations satisfy both resource-side `*.createTagBinding` checks and tag-side `resourcemanager.tagValueBindings.create` checks without allowing cross-tenant tag changes.

### Multi-enclave custom role passthrough

When `deploy_org_resources.custom_roles` is `false` (for example in a per-enclave bootstrap sharing organization custom roles created once by a root bootstrap), pass the pre-existing `key => organizations/<id>/roles/<role_id>` map through `existing_custom_roles`. Stage 0 binds matching passthrough roles on folder or organization IAM where applicable and exports the map in `custom_roles` and `0-bootstrap.auto.tfvars.json` so Stage 1 through Stage 4 keep least-privilege custom roles and `$custom_roles:<key>` references instead of falling back to predefined roles. Leaving `existing_custom_roles` empty preserves the default `null` export in `0-bootstrap.auto.tfvars.json`.

### Multi-enclave delegation

When running Stage 0 as an organization-root Layer 0a deployment (`deploy_org_resources.iam = true`), set the optional `enclaves` map (`default = {}`) to delegate isolated Layer 0b enclaves directly from Layer 0a without a separate standalone blueprint or manual IAM boilerplate. Leaving `enclaves` empty creates zero enclave resources and adds no extra IAM bindings to Layer 0a service accounts.

- **Two-phase delegation:** Configure `enclave_folder` and optional `scoped_access_policy` with `enclave_service_accounts = {}` in Phase 1 to pre-create (or adopt via `existing_folder_id`) each enclave folder and folder-scoped Access Context Manager policy (`scopes = [module.enclave-folders[k].id]`), then populate `enclave_service_accounts` (`bootstrap`, `bootstrap_ro`, `resman`, `resman_ro`, `networking`, `security`, `security_ro`) in Phase 2 once Layer 0b Pass 1 and Stage 1 create them.
- **Access Context Manager prerequisite:** `enableServices.sh` intentionally omits `accesscontextmanager.googleapis.com` to preserve single-enclave bootstrap ergonomics. When any entry in `enclaves` sets `scoped_access_policy`, enable `accesscontextmanager.googleapis.com` on `bootstrap_project` and ensure the Layer 0a Pass 1 operator holds `roles/accesscontextmanager.policyAdmin` on the organization. Layer 0a conditionally binds additive `roles/accesscontextmanager.policyAdmin` to `automation-tf-bootstrap-sa` and `roles/accesscontextmanager.policyReader` to `automation-tf-bootstrap-r-sa` so Pass 2 and CI/CD runs manage scoped Access Policies automatically.
- **Organization Policy blast radius (`grant_org_policy_roles`):** `org_handoff_grants.grant_org_policy_roles` defaults to `false` so enclaves do not inherit organization-root `roles/orgpolicy.policyAdmin` by default (which can modify policies on sibling enclaves because Google Cloud Organization Policy v2 evaluates it only at the organization root). Keep it `false` and manage enclave folder policies centrally from Layer 0a when strict cross-enclave policy isolation is required, or explicitly set `grant_org_policy_roles = true` if Layer 0b `module.root-folder-config[0]` will manage folder-level organization policies on Pass 2.
- **Adopted Stage 0 folders (`grant_folder_security_reviewer`):** When using `enclave_folder.existing_folder_id` to adopt a folder whose Stage 0 deployment already manages `roles/iam.securityReviewer` bindings out of band, set `org_handoff_grants.grant_folder_security_reviewer = false` so removing or tearing down the `enclaves` entry does not revoke those pre-existing folder bindings.
- **Authoritative Assured Workloads merge:** Optional `grant_assured_workloads_admin` and `grant_assured_workloads_reader` grants merge directly into `module.organization.iam` (authoritative) instead of `iam_bindings_additive`, avoiding Terraform conflicts with Layer 0a's authoritative `roles/assuredworkloads.*` bindings.
- **Handoff outputs:** Read `output.enclaves[k].stage0_bootstrap_tfvars` (including `existing_custom_roles` when Layer 0a manages custom roles) and `output.enclaves[k].stage3_security_vpc_sc_tfvars` for Layer 0b configuration. `enclaves` is intentionally excluded from `0-bootstrap.auto.tfvars.json` so downstream Stage 1 runs receive no undeclared variables.

See the [Multi-enclave single-organization topology](../../../docs/multi-enclave.md) guide for full Phase 1 / Phase 2 examples and deployment order.

### Log sinks

Customize organization-level log exports through the `log_sinks` variable to add sinks with custom filters, sink-level `exclusions`, or Pub/Sub pull `subscriptions`, and route logs to Cloud Logging buckets, BigQuery datasets, Cloud Storage buckets, or Pub/Sub topics.

- Add `exclusions` as a map of exclusion name to Cloud Logging filter string on any sink type.
- Add `subscriptions` on `pubsub` sinks to provision CMEK-backed pull subscriptions with configurable `ack_deadline_seconds` between 10 and 600, `message_retention_duration`, non-expiring `expiration_policy_ttl` defaulting to `""`, and subscription-scoped `roles/pubsub.subscriber` IAM bindings for each principal in `subscribers`.

```hcl
log_sinks = {
  security-events = {
    type   = "pubsub"
    filter = "logName:\"cloudaudit.googleapis.com\""
    exclusions = {
      exclude-health-checks = "protoPayload.methodName=\"health.check\""
    }
    subscriptions = {
      siem-pull = {
        ack_deadline_seconds       = 60
        message_retention_duration = "604800s"
        subscribers = [
          "serviceAccount:siem-reader@my-project.iam.gserviceaccount.com"
        ]
      }
    }
  }
}
```

#### Tiered SIEM export

Set the optional `siem_export` variable to provision multi-tier, multi-region Pub/Sub topics, pull subscriptions, and matching log sinks keyed by `"${tier}-${region}"`. Leaving `siem_export` as `null` creates no SIEM topics or sinks.

- Each topic pins its message storage policy to a single region and encrypts messages with a matching regional Cloud KMS key from `kms_keys`, falling back to the Stage 0 logging KMS key only when the region matches `regions.primary`.
- When `manage_kms_iam` stays `true`, Stage 0 grants `roles/cloudkms.cryptoKeyEncrypterDecrypter` to the log-export Pub/Sub service agent on each CryptoKey in `siem_export.kms_keys`, which requires Stage 0's automation service account to hold KMS IAM permissions on external keys; set `manage_kms_iam = false` when those key bindings are managed externally.
- Each tier creates one pull subscription per region with `roles/pubsub.subscriber` bound only at the subscription level to the principals listed in `subscribers`.
- Cloud Logging sink writer identities receive `roles/pubsub.publisher` on their destination topics automatically from the provider response.
- Stage 0 exports created SIEM Pub/Sub topic IDs keyed by `"${tier}-${region}"` under `logging.siem_topics` in `0-bootstrap.auto.tfvars.json` alongside the `siem_export` output.

```hcl
siem_export = {
  regions = ["us-east4", "us-west1"]
  kms_keys = {
    "us-west1" = "projects/my-project/locations/us-west1/keyRings/siem/cryptoKeys/pubsub"
  }
  tiers = {
    tier-1 = {
      filter = "logName:\"cloudaudit.googleapis.com\""
      exclusions = {
        exclude-noisy-reads = "protoPayload.methodName=\"storage.objects.get\""
      }
      subscribers = [
        "serviceAccount:siem-ingestor@my-project.iam.gserviceaccount.com"
      ]
    }
    tier-2 = {
      filter = "resource.type=\"gce_firewall_rule\""
      subscribers = [
        "serviceAccount:siem-ingestor@my-project.iam.gserviceaccount.com"
      ]
    }
  }
}
```

See [Scenarios for exporting Cloud Logging data](https://cloud.google.com/architecture/exporting-stackdriver-logging-for-security-and-access-analytics) for filter examples.

### Naming convention

Customize resource naming tokens according to scope:

- Set the organization prefix once through the `prefix` variable.
- Set the `env` variable to override the default `prod` environment token when deploying multiple enclaves in one organization. See the [Multi-enclave single-organization topology](../../../docs/multi-enclave.md) guide for the two-layer org-root and enclave-only reference pattern.
- Edit resource-specific context tokens directly in module `name` attributes while keeping internal Terraform module labels unchanged to preserve state addresses and references.

### Pre-created resources

Import Stage 0 projects and the Assured Workloads workload when an administrator provisions them ahead of time, such as when only a human principal holds billing linkage permissions.

- The workload resource ignores changes to `billing_account`, `provisioned_resources_parent`, and `resource_settings` because the Assured Workloads API does not return those fields on read.
- Pre-create the workload with the billing account, regime, and location matching `google_assured_workloads_workload.primary`.
- Configure a `CONSUMER_FOLDER` resource setting named `StellarEngine-<prefix>` and enable violation notifications on the workload.
- Import the workload into `google_assured_workloads_workload.primary[0]` using `organizations/<organization_id>/locations/<location>/workloads/<workload_id>`.
- Import pre-created projects into `module.automation-project.google_project.project[0]` and `module.log-export-project.google_project.project[0]` using their project IDs.
- Run `terraform plan` after each import and halt if Terraform proposes replacing an imported resource.

Set `project_deletion_policies` to retain pre-created projects during `terraform destroy`:

- Valid map keys `automation`, `billing`, `logging`, and `monitoring` match `project_parent_ids` and default to `DELETE`.
- Setting `ABANDON` removes the project from Terraform state on destroy while still deleting stage-managed resources and liens inside the project.
- Setting `PREVENT` blocks any Terraform destroy plan that targets the project.

```hcl
project_deletion_policies = {
  automation = "ABANDON"
  logging    = "ABANDON"
}
```

### Federated identity providers

Configure a Workload Identity Federation pool and OIDC providers at any point in Stage 0 through `federated_identity_providers`. Stage 0 exports configured provider names in generated `.auto.tfvars.json` files for Stage 1 and `cicd_repositories`.

The `workload-identity.tf` file includes built-in issuer definitions for GitHub and GitLab, and you can extend it to support additional OIDC providers. For self-hosted GitHub Enterprise or GitLab instances used with `cicd_repositories`, keep `issuer` set to `"github"` or `"gitlab"` so both Stage 0 and Stage 1 inherit the default attribute mappings and principal templates, and configure `custom_settings`:

- Set `issuer_uri` to override the public platform issuer URL.
- Set `audiences` to override the default [Workload Identity Federation provider audience](https://cloud.google.com/iam/docs/best-practices-for-using-workload-identity-federation#provider-audience).
- Set `jwks_json` to upload custom signing keys.
- Set `attribute_condition` on multi-tenant providers such as public GitHub or GitLab to restrict authentication to your organization or namespace and exclude `pull_request_target` workflows where applicable.

```tfvars
federated_identity_providers = {
  # Use the public GitHub and specify an attribute condition
  github-public-sample = {
    attribute_condition = "attribute.repository_owner==\"my-github-org\""
    issuer              = "github"
  }
  # Use a private instance of Gitlab and specify a custom issuer_uri
  gitlab-private-sample = {
    issuer              = "gitlab"
    custom_settings     = {
      issuer_uri = "https://gitlab.fast.example.com"
    }
  }
  # Use a private instance of Gitlab.
  # Specify a custom audience and a custom issuer_uri
  gitlab-private-aud-sample = {
    attribute_condition = "attribute.namespace_path==\"my-gitlab-org\""
    issuer              = "gitlab"
    custom_settings = {
      audiences = ["https://gitlab.fast.example.com"]
      issuer_uri        = "https://gitlab.fast.example.com"
    }
  }
}
```

### CI/CD repositories

Configure external CI/CD repository impersonation and workflow generation through the optional `cicd_repositories` variable. The multi-repository layout uses one central repository for shared Terraform modules and one repository per stage:

```tfvars
cicd_repositories = {
  bootstrap = {
    branch            = "main"
    identity_provider = "github-public-sample"
    name              = "my-gh-org/fast-bootstrap"
    type              = "github"
  }
  resman = {
    branch            = "main"
    identity_provider = "github-public-sample"
    name              = "my-gh-org/fast-resman"
    type              = "github"
  }
}
```

Set `type` to `github`, `gitlab`, or `ssm` (`ssm` is supported for `FEDRAMP_MODERATE` and `FEDRAMP_HIGH`, and is not supported for `IL4` or `IL5`; in the US, SSM supports `us-central1` and `us-east1`, defaulting to `us-central1` via `ssm_config.location`). For external repositories, `branch` scopes Workload Identity Federation impersonation of the `-1` apply service account to that branch; leaving `branch` set to `null` grants no Workload Identity Federation binding on the apply service account while still allowing pull-request plans through the `-1r` read-only account. Applying Stage 0 creates `prod-<stage>-cicd-1` (apply) and `prod-<stage>-cicd-1r` (plan) CI/CD service accounts and writes pre-configured workflow and trigger files.

Complete the repository setup manually after `terraform apply`:

- Create a central modules repository populated with the repository `modules/` directory and configure read access for CI/CD runners:
  - On GitHub, generate an SSH key pair, register the public key as a [deploy key](https://docs.github.com/en/developers/overview/managing-deploy-keys#deploy-keys) on the modules repository, and store the private key in a `CICD_MODULES_KEY` secret in each stage repository.
  - On GitLab, Base64-encode the SSH private key before storing it in `CICD_MODULES_KEY` so runner log masking applies.
  - On Secure Source Manager, grant `roles/securesourcemanager.repoReader` on the modules repository to each CI/CD service account.
- Create one repository per stage populated with that stage's Terraform files and rewrite relative module `source` paths (`source\s*= "../../../modules/([^"]+)"`) to reference your versioned modules repository:
  - For GitHub, use `source = "git@github.com:my-org/fast-modules.git//$1?ref=v1.0"`.
  - For GitLab, use `source = "git::ssh://git@gitlab.com/my-org/fast-modules.git//$1?ref=v1.0"`.
  - For Secure Source Manager, configure the `gcloud.sh` credential helper (`git config --global credential.'https://*.*.sourcemanager.dev'.helper gcloud.sh`) and use `source = "git::https://<instance-id>-<project-number>-git.<location>.sourcemanager.dev/<project-id>/fast-modules.git//$1?ref=v1.0"`.
  - Once the default branch of each newly created SSM repository has been seeded with its initial commit, enable default-branch protection by setting `ssm_config.branch_protection.enabled = true` (which requires pull requests and at least one approval on the default branch).
- Copy each generated workflow file from the Stage 0 outputs bucket or local `outputs_location` directory into `.github/workflows/` for GitHub, `.gitlab-ci.yml` for GitLab, or `.cloudbuild/workflow.yaml` and `.cloudbuild/triggers.yaml` (from `<stage>-triggers.yaml`) on the default branch for Secure Source Manager.
- If `deploy_org_resources.iam` or `deploy_org_resources.custom_roles` is set to `false`, ensure the manual service account IAM grants described in [Organization IAM](#organization-iam) are applied before triggering CI/CD `plan` and `apply` runs.

### Platform tags and IAM Deny guardrails

Set `iam_deny_guardrails.enabled = true` to create an organization-level Secure Tag taxonomy (`scope=platform` and `iac-bucket-lockdown=protected`) and attach a consolidated IAM v2 Deny policy (`platform-baseline-lockdown`) protecting Stage 0 logging, SIEM Pub/Sub exports, Secret Manager secrets, Terraform state and output buckets, and platform service accounts. Google Cloud only supports `roles/iam.denyAdmin` and `roles/iam.denyReviewer` at the organization scope and rejects bindings on folders or projects. Bind `roles/iam.denyAdmin` for the apply service accounts and `roles/iam.denyReviewer` for the read-only plan service accounts at the organization scope before enabling these guardrails, or set `iam_deny_guardrails.provision_org_iam_roles = true` while `deploy_org_resources.iam = true` to provision those organization-level bindings automatically.

> [!WARNING]
> Operators running Terraform directly with human Application Default Credentials without impersonating the `bootstrap-0` automation service account and without `bootstrap_user` set must include `principal://goog/subject/<email>` in `iam_deny_guardrails.exception_principals` before applying so they do not lock themselves out of Stage 0 state buckets, logging sinks, SIEM Pub/Sub topics, or platform service accounts.

- Leave `iam_deny_guardrails.enabled` at its default value `false` to create zero Secure Tags, zero tag bindings, zero `google_iam_deny_policy` resources, and zero organization-level deny IAM bindings on existing deployments, returning `null` from `output.platform_tags`.
- When `enabled = true`, `deploy_org_resources.iam = true`, and `create_tags = true`, Stage 0 creates the organization-level `scope=platform` and `iac-bucket-lockdown=protected` Secure Tags using the short names configured under `iam_deny_guardrails.tags`.
- Stage 0 attaches `scope=platform` to the `automation-project` and `log-export-project` platform projects, plus `monitoring-project` and `billing-export-project` when created.
- Stage 0 attaches `iac-bucket-lockdown=protected` through regional `google_tags_location_tag_binding` resources to the `automation-tf-bootstrap-gcs`, `automation-tf-resman-gcs`, and `automation-tf-output-gcs` buckets, plus `automation-tf-checklist-gcs` when `factories_config.checklist_data` or `factories_config.checklist_org_iam` creates it.
- In multi-enclave deployments where `deploy_org_resources.iam = false`, Stage 0 skips creating organization-level tag keys, tag values, and organization IAM role bindings. Pass `tags.existing_scope_platform_value_id` and `tags.existing_bucket_lockdown_value_id` from the organization root `platform_tags` output to bind the shared organization tags to enclave projects and buckets while keeping the deny policy attached at `attachment_scope = "folder"` (`local.assured_workload_folder`). Because folder-scoped `roles/resourcemanager.tagUser` cannot bind an organization-parented tag value, grant `roles/resourcemanager.tagUser` to the enclave `bootstrap-0` service account at the organization scope (via the organization root's `iam` variable) or directly on the shared `tagValues/<id>` resources.
- Deployments that bind tags out of band with `deploy_org_resources.iam = true` and `create_tags = false` must still pass `tags.existing_scope_platform_value_id` for platform-scope rules or `tags.existing_bucket_lockdown_value_id` for `tfstate_bucket_lockdown`. The `tagValues/[0-9]+` format validation checks ID syntax only and does not verify short-name alignment against `iam_deny_guardrails.tags` without a `google_tags_tag_value` lookup.
- Set `attachment_scope = "organization"` only when `deploy_org_resources.iam = true` to attach `platform-baseline-lockdown` to `organizations/<organization.id>` instead of the Assured Workloads folder.
- Consolidates enabled rules from `platform_logging_protection` (default `true`, NIST SP 800-53 AU-9), `platform_siem_pubsub_protection` (default `true`, including `pubsub.googleapis.com/topics.attachSubscription`), `platform_secret_protection` (default `true`, including `secretmanager.googleapis.com/versions.access`), `tfstate_bucket_lockdown` (default `true`), and `platform_sa_impersonation_lockdown` (default `false`) into one `google_iam_deny_policy` resource, creating zero policies when all five rule toggles are `false`.
- Enabling `tfstate_bucket_lockdown` protects `automation-tf-output-gcs` and the optional `automation-tf-checklist-gcs` bucket alongside the Stage 0 and Stage 1 state buckets, exempting `bootstrap-0`, `bootstrap-0r`, `resman-0`, `resman-0r`, Stage 0 CI/CD service accounts, `bootstrap_user` when set, and the automation project service agent set. Add downstream stage service accounts, including Stage 2 networking, Stage 3 security, and Stage 4 tenant factory identities, to `state_bucket_exception_principals` or `exception_principals` so those stages can read `outputs-0`.
- Enabling `platform_sa_impersonation_lockdown = true` requires `bootstrap_user` or at least one IAM v2 principal in `exception_principals` or `sa_impersonation_exception_principals` (such as an organization administrator group or CI/CD Workload Identity Federation `principalSet://` identifier) so plan-time validation prevents impersonation lockout.
- Setting `provision_org_iam_roles = true` with `deploy_org_resources.iam = true` binds `roles/iam.denyAdmin` for `bootstrap-0`, `resman-0`, `bootstrap_user` when set, and `additional_deny_admin_members`, plus `roles/iam.denyReviewer` for `bootstrap-0r`, `resman-0r`, and `additional_deny_reviewer_members`, strictly at the organization scope via `google_organization_iam_member`.
- The Google Cloud IAM v2 API (`iam.googleapis.com`) enforces a default quota of 5 Read requests per minute and 5 Write requests per minute per quota project. Pass `-parallelism=1` or request an IAM v2 quota increase when managing multiple IAM Deny policies from the same quota project.

```hcl
iam_deny_guardrails = {
  enabled                 = true
  provision_org_iam_roles = true
  exception_principals = [
    "principalSet://goog/group/gcp-organization-admins@example.com",
  ]
  state_bucket_exception_principals = [
    "principal://iam.googleapis.com/projects/-/serviceAccounts/my-prod-resman-net-0@my-prod-iac-core-0.iam.gserviceaccount.com",
    "principal://iam.googleapis.com/projects/-/serviceAccounts/my-prod-resman-sec-0@my-prod-iac-core-0.iam.gserviceaccount.com",
  ]
  additional_deny_admin_members = [
    "serviceAccount:my-prod-resman-net-0@my-prod-iac-core-0.iam.gserviceaccount.com",
    "serviceAccount:my-prod-resman-sec-0@my-prod-iac-core-0.iam.gserviceaccount.com",
  ]
  additional_deny_reviewer_members = [
    "serviceAccount:my-prod-resman-net-0r@my-prod-iac-core-0.iam.gserviceaccount.com",
    "serviceAccount:my-prod-resman-sec-0r@my-prod-iac-core-0.iam.gserviceaccount.com",
  ]
}
```

### Feature toggles

Feature toggles in `fast_features` are experimental (except `envs`, which the Detailed Deployment Guide and `scripts/deploy.sh` set to `true`) and control optional hierarchy branches provisioned by Stage 1:

- The `data_platform` toggle provisions folders, service accounts, buckets, and IAM bindings for the [3-data-platform](https://github.com/GoogleCloudPlatform/cloud-foundation-fabric/tree/master/fast/stages/3-data-platform) stage.
- The `envs` toggle creates the `prod-resman-envs-0` service account and grants it Owner, Folder Admin, Project Creator, Shared VPC Admin, and Logging Admin on the environment folders, which Stage 1 creates from `envs_folders` whether or not the toggle is set.
- The `gcve` toggle provisions a `GCVE` folder with `Development` and `Production` subfolders, automation service accounts, state buckets, and IAM bindings for Google Cloud VMware Engine (`3-gcve`) stages.
- The `gke` toggle provisions prerequisites for the [3-gke-multitenant](https://github.com/GoogleCloudPlatform/cloud-foundation-fabric/tree/master/fast/stages/3-gke-multitenant) stage.
- The `project_factory` toggle provisions prerequisites for the [3-project-factory](https://github.com/GoogleCloudPlatform/cloud-foundation-fabric/tree/master/fast/stages/3-project-factory) stage.
- The `sandbox` toggle creates a top-level `Sandbox` folder with relaxed policies for experimentation.
- The `teams` toggle creates a top-level `Teams` folder for the [Stage 1 teams feature](https://github.com/GoogleCloudPlatform/cloud-foundation-fabric/tree/master/fast/stages/1-resman#team-folders).

### Organization-level resources

Use `deploy_org_resources` when sharing a Google Cloud organization across multiple environments or lacking organization-level administrative permissions:

- Each attribute (`iam`, `custom_roles`, `logging_sinks`, `logging_settings`, `audit_config`, `org_policies`, and `workforce_identity_pool`) defaults to `true` and can be set to `false` independently.
- Setting `deploy_org_resources.org_policies = false` omits organization-level policy deployment and applies non-Assured Workloads baseline policies on `module.root-folder-config[0]` instead (excluding `custom.*`, `org_only_policies`, and the 12 Assured Workloads baseline policies).
- Running `./import.sh` detects `var.deploy_org_resources.org_policies`: when `true`, it imports organization policies into `module.organization`; when `false`, it queries `local.assured_workload_folder` and imports folder-level policies into `module.root-folder-config[0]`.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [alert_email](variables.tf#L17) | Email to receive log alerts. | <code>string</code> | ✓ |  |
| [billing_account](variables.tf#L68) | Billing account id. If billing account is not part of the same org set `is_org_level` to `false`. To disable handling of billing IAM roles set `no_iam` to `true`. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [bootstrap_project](variables.tf#L116) | Bootstrap project ID. | <code>string</code> | ✓ |  |
| [organization](variables.tf#L899) | Organization details. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [prefix](variables.tf#L914) | Prefix used for resources that need unique names. Use 7 characters or less. | <code>string</code> | ✓ |  |
| [assured_workloads](variables.tf#L22) | Configuration for Assured Workloads. Set `existing_folder_id` in `folders/<id>` format to adopt a pre-created enclave folder instead of creating a workload or folder. Before setting `existing_folder_id` on an existing deployment, release `google_assured_workloads_workload.primary[0]` or `module.no-compliance-folder[0]` from state using `moved` and `removed` blocks with `destroy = false`. Match `regime` to the adopted folder's compliance posture when `deploy_org_resources.org_policies` is `false`, and expect authoritative folder IAM and audit config management when `deploy_org_resources.iam` or `audit_config` is `false`. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#8230;&#125;</code> |
| [billing_budget_amount](variables.tf#L78) | Optional Budget configuration for the AW folder. Includes amount and optional threshold rules (defaults to 0.5, 0.75, 0.9). If null, no budget will be created. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [billing_kms_key](variables.tf#L87) | Optional Cloud KMS CryptoKey ID for the billing export BigQuery dataset. Defaults to the Stage 0 logging KMS key in regions.primary. | <code>string</code> |  | <code>null</code> |
| [billing_override](variables.tf#L107) | Optional billing override configuration. If set, disables service account impersonation for project billing linkage and runs under the user account using the specified quota projects. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [bootstrap_user](variables.tf#L121) | Email of the nominal user running this stage for the first time. Set it only for the initial applies on local state: while it is set, Stage 0 drops organization policies and essential contacts, so an apply with it after state migration destroys them. | <code>string</code> |  | <code>null</code> |
| [cicd_repositories](variables.tf#L127) | CI/CD repository configuration. Identity providers reference keys in the `federated_identity_providers` variable. Set to null to disable, or set individual repositories to null if not needed. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [custom_roles](variables.tf#L203) | Map of role names => list of permissions to additionally create at the organization level. | <code>map&#40;list&#40;string&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [deploy_org_resources](variables.tf#L210) | Selective control for deploying organization-level resources. `org_policy_custom_constraints` defaults to `org_policies` when unset, allowing org-level custom constraint definitions to be managed independently from org-level policy enforcement. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [enable_tenant_sod_roles](variables.tf#L226) | Create optional organization-level separation-of-duties custom roles for tenant operations from data/custom-roles-sod when deploy_org_resources.custom_roles is true. | <code>bool</code> |  | <code>false</code> |
| [enclaves](variables.tf#L233) | Optional Layer 0b enclaves delegated from Layer 0a (`deploy_org_resources.iam = true`). Each entry creates or adopts an enclave folder, optionally provisions a folder-scoped Access Context Manager policy, and manages targeted least-privilege organization, folder, scoped Access Policy, and billing handoff bindings. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [env](variables.tf#L455) | Short environment identifier combined with prefix for globally unique resource names. | <code>string</code> |  | <code>&#34;prod&#34;</code> |
| [essential_contacts](variables.tf#L466) | Email or map of emails to notification category lists used for essential contacts, unset if null or empty. | <code>any</code> |  | <code>&#123;&#125;</code> |
| [existing_custom_roles](variables.tf#L480) | Pre-existing organization custom role IDs in key => organizations/<id>/roles/<role_id> format passed through when deploy_org_resources.custom_roles is false. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#125;</code> |
| [factories_config](variables.tf#L503) | Configuration for the resource factories or external data. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [fast_features](variables.tf#L515) | Selective control for top-level FAST features. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [federated_identity_providers](variables.tf#L530) | Workload Identity Federation providers. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [force_destroy](variables.tf#L564) | Toggles force_destroy for GCS buckets. | <code>bool</code> |  | <code>false</code> |
| [groups](variables.tf#L570) | Group names or IAM-format principals to grant organization-level permissions. If just the name is provided, the 'group:' principal and organization domain are interpolated. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [iam](variables.tf#L586) | Organization-level custom IAM settings in role => [principal] format. | <code>map&#40;list&#40;string&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [iam_bindings_additive](variables.tf#L593) | Organization-level custom additive IAM bindings. Keys are arbitrary. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [iam_by_principals](variables.tf#L608) | Authoritative IAM binding in {PRINCIPAL => [ROLES]} format. Principals need to be statically defined to avoid cycle errors. Merged internally with the `iam` variable. | <code>map&#40;list&#40;string&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [iam_deny_guardrails](variables.tf#L615) | Opt-in platform Secure Tag taxonomy and IAM v2 Deny guardrails protecting Stage 0 logging, SIEM Pub/Sub, Secret Manager, state buckets, and platform service accounts. Requires roles/iam.denyAdmin for apply and roles/iam.denyReviewer for read-only plan bound at the organization scope rather than on folders or projects, plus roles/resourcemanager.tagAdmin and roles/resourcemanager.tagUser for tag management. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [kms_protection_level](variables.tf#L748) | KMS protection level. | <code>string</code> |  | <code>null</code> |
| [locations](variables.tf#L759) | Optional locations for GCS, BigQuery, and logging buckets created here. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [log_sinks](variables.tf#L775) | Org-level log sinks, in name => {type, filter, exclusions, subscriptions} format. Valid types: 'logging' (routes to Cloud Logging bucket with 365-day default retention), 'pubsub' (routes to Pub/Sub topic with 7-day default retention; requires an active consumer to avoid log loss), 'storage' (routes to GCS bucket), 'bigquery' (routes to BigQuery dataset). | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#8230;&#125;</code> |
| [logging_bucket_retention](variables.tf#L842) | Retention period (in days) for the Cloud Logging buckets created for organization log exports. | <code>number</code> |  | <code>365</code> |
| [logging_kms_key](variables.tf#L848) | value of the KMS key used for logging. | <code>string</code> |  | <code>null</code> |
| [monitoring_project](variables.tf#L854) | Optional central Cloud Monitoring scoping project configuration. Set to null to disable. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [org_policies_config](variables.tf#L880) | Organization policies customization. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [outputs_location](variables.tf#L908) | Enable writing provider, tfvars and CI/CD workflow files to local filesystem. Leave null to disable. | <code>string</code> |  | <code>null</code> |
| [project_deletion_policies](variables.tf#L923) | Deletion policy of each Stage 0 project. Use ABANDON for projects that you create outside Terraform and import, so terraform destroy leaves them in place. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [project_parent_ids](variables.tf#L942) | Optional parents for projects created here in folders/nnnnnnn format. Null values will use the organization as parent. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [regime_mapping](variables.tf#L954) | Mapping of compliance regime names to short codes. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#8230;&#125;</code> |
| [regions](variables.tf#L987) | Region definitions. Must be specified in terraform.tfvars. Example: us-east4 for FedRAMP High compliance. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#8230;&#125;</code> |
| [siem_export](variables.tf#L998) | Optional multi-tier, multi-region Pub/Sub SIEM log export configuration. Set to null to disable. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [ssm_config](variables.tf#L1109) | Optional Secure Source Manager instance configuration. Defaults location to 'us-central1' (in the US, SSM supports 'us-central1' and 'us-east1') and default-branch protection opt-in via branch_protection.enabled. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [workforce_identity_pool](variables.tf#L1127) | Workforce Identity Federation pool configuration. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [alert_email](outputs.tf#L182) | Email to receive log alerts. |  |
| [assured_workload](outputs.tf#L187) | Assured Workload folder for the deployment. |  |
| [automation](outputs.tf#L192) | Automation resources. |  |
| [billing_dataset](outputs.tf#L197) | BigQuery dataset prepared for billing export. |  |
| [cicd_repositories](outputs.tf#L202) | CI/CD repository configurations. |  |
| [common_services_folder](outputs.tf#L214) | Common services folder where non-tenant related resources should be kept. |  |
| [custom_roles](outputs.tf#L219) | Organization-level custom roles. |  |
| [enclaves](outputs.tf#L224) | Delegated Layer 0b enclave folders, scoped Access Policies, handoff IAM binding keys, and recommended Layer 0b tfvars snippets. |  |
| [kms_protection_level](outputs.tf#L273) | KMS protection level. |  |
| [monitoring](outputs.tf#L278) | Central Cloud Monitoring scoping project details, or null when disabled. |  |
| [monitoring_project_id](outputs.tf#L283) | Central Cloud Monitoring scoping project ID, or null when disabled. |  |
| [outputs_bucket](outputs.tf#L288) | GCS bucket where generated output files are stored. |  |
| [platform_tags](outputs.tf#L293) | Platform Secure Tag key and value IDs when iam_deny_guardrails is enabled, or null when disabled. |  |
| [project_ids](outputs.tf#L317) | Projects created by this stage. |  |
| [providers](outputs.tf#L328) | Terraform provider files for this stage and dependent stages. | ✓ |
| [service_accounts](outputs.tf#L335) | Automation service accounts created by this stage. |  |
| [siem_export](outputs.tf#L343) | Tiered regional SIEM Pub/Sub topic and subscription IDs. |  |
| [tfvars](outputs.tf#L363) | Terraform variable files for the following stages. | ✓ |
| [workforce_identity_pool](outputs.tf#L369) | Workforce Identity Federation pool. |  |
| [workload_identity_pool](outputs.tf#L378) | Workload Identity Federation pool and providers. |  |
<!-- END TFDOC -->
