# Tenant factory stage

This stage provisions multi-project tenant environments from declarative YAML manifests and optional HCL definitions without coupling tenant onboarding to core resource management state.

## Contents

<!-- BEGIN TOC -->
- [1 Architecture and guardrails](#1-architecture-and-guardrails)
- [2 Tenant IAM guardrails](#2-tenant-iam-guardrails)
  - [IAM Deny guardrails](#iam-deny-guardrails)
- [3 Shared VPC isolation and service grants](#3-shared-vpc-isolation-and-service-grants)
- [4 Curated stage outputs](#4-curated-stage-outputs)
- [5 Billing linkage modes](#5-billing-linkage-modes)
- [6 Lifecycle and safe offboarding](#6-lifecycle-and-safe-offboarding)
- [7 VPC Service Controls enrollment](#7-vpc-service-controls-enrollment)
- [8 Project templates](#8-project-templates)
- [9 Per-tenant logging and SIEM](#9-per-tenant-logging-and-siem)
- [10 Per-tenant state isolation](#10-per-tenant-state-isolation)
- [11 Stage runner permissions](#11-stage-runner-permissions)
- [12 Manifest validation](#12-manifest-validation)
- [Variables](#variables)
- [Outputs](#outputs)
<!-- END TOC -->

## 1 Architecture and guardrails

This stage layers a strict tenant translation surface over the vendored [project-factory](../../../modules/project-factory/README.md), [project](../../../modules/project/README.md), and [iam-service-account](../../../modules/iam-service-account/README.md) modules without modifying anything under `modules/`.

* Environment-separated folders place every tenant under its matching parent in `var.environment_folders` using `<environment>/<tenant>` keys so the same tenant slug can coexist across `dev`, `test`, and `prod` without flattening environments into one folder.
* Tenant IAM guardrails reject privilege escalation roles, service agent roles, and unapproved custom roles across JSON Schema validation, `variables.tf` checks, and `terraform_data.tenant_validation` preconditions, as described in [Tenant IAM guardrails](#2-tenant-iam-guardrails).
* Shared VPC attachments always use the host project that the stage maps to the tenant environment, grant `roles/compute.networkUser` only on listed subnets, and gate privileged service presets, as described in [Shared VPC isolation and service grants](#3-shared-vpc-isolation-and-service-grants).
* Project defaults apply `default_service_account = "deprivilege"`, disable automatic `roles/editor` grants for the Google APIs service agent, and automatically exclude non-primary lazy Vertex AI service agents via `service_agents_config.skip_iam` whenever `aiplatform.googleapis.com` is enabled so fresh projects apply cleanly.
* Per-tenant `org_policies` overrides are blocked so `constraints/gcp.restrictServiceUsage` stays enforced once on the Assured Workloads or environment parent folder without `inherit_from_parent = false` drift.
* Controlling-project automation creates isolated per-tenant Terraform state buckets (evicting `roles/storage.legacyObjectOwner` and `roles/storage.legacyObjectReader` so project basic roles cannot read or modify state objects) and `rw` or `ro` service accounts scoped strictly to each tenant bucket, supports allowlisted keyless impersonation and Workload Identity Federation grants on those service accounts, and never grants Organization Admin, `roles/storage.admin` on the core automation project, or decrypt access to central landing zone state KMS keys.
* Malformed YAML aborts the plan: syntax errors stop `yamldecode`, and empty, comment-only, or non-mapping tenant manifests and project templates fail `tenant_validation` instead of silently removing a tenant or template attributes.

## 2 Tenant IAM guardrails

The JSON Schema, `variables.tf`, and `terraform_data.tenant_validation` apply the same role rules, and the Terraform layers trim whitespace and ignore case when they match denylisted and service agent roles. `variables.tf` reuses the role and pattern locals in `main.tf`, and `tests/test_tenant_factory_schema.py` checks that the schema matches them.

Tenant folder and project IAM inputs (`iam`, `iam_by_principals`, `iam_bindings_additive`) and `service_accounts.<name>.iam_self_roles` reject these roles:

* Ownership and hierarchy administration: `roles/owner`, `roles/editor`, `roles/resourcemanager.organizationAdmin`, `roles/resourcemanager.folderAdmin`, `roles/resourcemanager.folderIamAdmin`, `roles/resourcemanager.projectIamAdmin`, and `roles/resourcemanager.lienModifier`.
* IAM, service account, and Workload Identity administration: `roles/iam.securityAdmin`, `roles/iam.roleAdmin`, `roles/iam.organizationRoleAdmin`, `roles/iam.denyAdmin`, `roles/iam.serviceAccountAdmin`, `roles/iam.serviceAccountKeyAdmin`, `roles/iam.serviceAccountTokenCreator`, `roles/iam.serviceAccountUser`, `roles/iam.workloadIdentityUser`, and `roles/iam.workloadIdentityPoolAdmin`.
* Policy, tag, audit, service, and key administration: `roles/orgpolicy.policyAdmin`, `roles/resourcemanager.tagAdmin`, `roles/resourcemanager.tagUser`, `roles/logging.admin`, `roles/logging.configWriter`, `roles/serviceusage.serviceUsageAdmin`, and `roles/cloudkms.admin`.
* Network administration: `roles/compute.networkAdmin`, `roles/compute.securityAdmin`, `roles/compute.xpnAdmin`, and `roles/dns.admin`.

The remaining rules split by scope and role type:

* `service_accounts.<name>.iam` binds roles on that workload service account only. It allows `roles/iam.serviceAccountUser`, `roles/iam.serviceAccountTokenCreator`, and `roles/iam.workloadIdentityUser` so deployers can act as one runtime identity and Kubernetes service accounts can use Workload Identity, and it rejects every other denylisted role.
* `automation.service_accounts.<rw|ro>.iam` accepts only `roles/iam.serviceAccountTokenCreator`, `roles/iam.serviceAccountUser`, and `roles/iam.workloadIdentityUser` bound strictly on that automation service account, restricted to concrete `group:`, `user:`, `serviceAccount:`, or `iam.googleapis.com` Workload and Workforce Identity principals. Project-scope grants of those roles remain denylisted.
* Opt-in conditional delegated `roles/resourcemanager.projectIamAdmin` is disabled by default. Enable `delegated_project_iam_admin.enabled = true` at the stage level and list principals in `delegated_iam_admin_principals` on a tenant or project to emit additive conditional `roles/resourcemanager.projectIamAdmin` bindings guarded by `api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly([<roles>])`. When `delegated_project_iam_admin.allowed_roles` is omitted, the allowlist defaults to the Stage 0 separation-of-duties tenant custom roles present in `custom_roles` (`tenant_key_manager`, `tenant_project_admin`, and `tenant_readonly`). Denylisted and service agent roles are permanently rejected in `allowed_roles`, even if listed in `allowed_privileged_roles`.
* `iam` and `iam_by_principals` are authoritative per role: listing a role replaces every member of that role on the folder or project. Roles whose name contains `serviceAgent` in any case are rejected in every IAM input, because authoritative grants would remove the service agent bindings that `modules/project` manages and service agent roles are meant only for Google-managed service agents. Use `iam_bindings_additive` for roles that other systems also grant.
* Custom role IDs (`organizations/<id>/roles/<name>` or `projects/<id>/roles/<name>`) plan only when listed in `allowed_custom_roles`. Stage 0 `$custom_roles:<key>` references resolve through `custom_roles` and also need an `allowed_custom_roles` entry, either the reference or its resolved ID, because Stage 0 exports administrative roles such as `organization_iam_admin` and `service_project_network_admin`.
* `allowed_privileged_roles` is a deliberate escape hatch that exempts specific denylisted or service agent roles for every tenant, so review each entry as a security exception. The JSON Schema cannot read stage variables and keeps the full denylist, so grant exempted roles through operator-owned HCL `tenants` entries rather than tenant-authored YAML.

### IAM Deny guardrails

Set `iam_deny_guardrails.enabled = true` to attach a consolidated IAM v2 Deny policy (`tenant-baseline-lockdown`) to every Stage 4 tenant folder provisioned under `pf_folders`. Google Cloud only supports `roles/iam.denyAdmin` and `roles/iam.denyReviewer` at the organization scope and rejects bindings on folders or projects. Bind `roles/iam.denyAdmin` for the Stage 4 apply service account and `roles/iam.denyReviewer` for any read-only CI/CD plan service account at the organization scope (through Stage 0 or a manual organization-level IAM grant) before enabling these guardrails.

> [!WARNING]
> Operators running Terraform directly with human Application Default Credentials without impersonating the configured Stage 4 service account must include `principal://goog/subject/<email>` in `iam_deny_guardrails.exception_principals` before applying so they do not lock themselves out of tenant folders, KMS keys, GKE Hub fleets, tagged service accounts, or platform-owned actions.

* Leave `iam_deny_guardrails.enabled` at its default value `false` to create zero `google_iam_deny_policy` resources and keep existing Stage 4 deployments unchanged.
* Consolidates enabled rules from `kms_key_destruction` (default `true`), `kms_iam_lockdown` (default `true`), `tenant_gke_fleet_registration` (default `true`), `sa_impersonation_lockdown` (default `false`), and `tenant_platform_boundary` (default `false`) into one `tenant-baseline-lockdown` policy per `<environment>/<tenant>` folder. Plan-time validation rejects `iam_deny_guardrails.enabled = true` when all five rule toggles are `false`.
* Requires either `stage_service_account` or at least one non-empty IAM v2 principal (`principal://` or `principalSet://`) in `exception_principals` whenever `enabled = true` so Stage 4 cannot lock itself out of managing its own tenant folders and projects.
* `kms_key_destruction` blocks irreversible KMS key-destruction and key-disable verbs (exempting only `stage_service_account`, `exception_principals`, and environment-matched `env_exception_principals`), while `kms_iam_lockdown` restricts KMS IAM and metadata updates and additionally exempts the tenant folder `ServiceAgent` principal set so Google-managed CMEK automation keeps working.
* Enabling `sa_impersonation_lockdown = true` requires `sa_impersonation_tag` with a namespaced tag key and value so `resource.matchTag` scopes `actAs`, token minting, key creation, and service account IAM blocks to tagged service accounts without breaking tenant workload identities; the tenant folder `ServiceAgent` principal set is exempted automatically.
* Set `tenant_platform_boundary = true` to block 44 vendor-verified platform-owned actions under Stage 4 tenant folders even when principals inherit `roles/owner`, `roles/editor`, or out-of-band grants. This rule denies Service Usage enablement, disablement, and consumer policy updates, Resource Manager folder and project lifecycle mutations, folder IAM changes, deletion lien updates, and project billing linkage (`cloudresourcemanager.googleapis.com/projects.createBillingAssignment` and `projects.deleteBillingAssignment`, because `cloudbilling.googleapis.com` permissions are not supported by IAM Deny v2), Network Connectivity Center hub, spoke, and group mutations, Organization Policy v1 and v2 mutations, and Workload Identity Pool, Provider, and Provider Key management. Project-level `projects.setIamPolicy` remains allowed so delegated tenant IAM keeps working.
* `tenant_platform_boundary` exempts `stage_service_account`, `exception_principals`, environment-matched `env_exception_principals`, `platform_boundary_exception_principals`, and the tenant folder `ServiceAgent` principal set. Per-tenant automation `rw` and `ro` service accounts are never auto-exempted from any rule. Use `platform_boundary_exception_principals` to exempt sibling platform runners (such as Stage 1, Stage 2, or Stage 3 automation service accounts) without widening `kms_key_destruction` or other rules.
* Respects Google Cloud IAM v2 limits by attaching one consolidated policy per folder (within the 500 deny rules per policy and per resource limit and 2,500 principals per policy limit). Because the IAM v2 API (`iam.googleapis.com`) enforces a default quota of 5 Read requests per minute and 5 Write requests per minute per quota project, pass `-parallelism=1` to `terraform plan` and `terraform apply` when managing more than 4 tenant folders or request an IAM v2 quota increase on the automation project.

## 3 Shared VPC isolation and service grants

The stage resolves each environment host project from `shared_vpc_host_projects`, then falls back to the Stage 2 `host_project_ids` output for environments without an explicit entry. The Stage 2 `hub` host project is never a fallback target.

* `shared_vpc_host_project` on a project is an assertion only. It must equal the resolved host project for the tenant environment, so a `dev` tenant cannot attach to a `prod` or hub host project.
* `shared_vpc_network_users` requires `shared_vpc_subnets`. The stage grants `roles/compute.networkUser` on each listed `<region>/<subnet>` and never on the whole host project.
* `shared_vpc_service_agent_iam` grants allowlisted roles (`roles/composer.sharedVpcAgent`, `roles/compute.networkUser`, `roles/container.hostServiceAgentUser`, and `roles/vpcaccess.user`) to `$service_agents:<alias>` members at the host project level, not per subnet.
* Set `shared_vpc_subnet_allowlist` to map each `<env>/<tenant>` key to the subnets that Stage 2 allocated to that tenant. Every `shared_vpc_subnets` entry must then appear in the tenant list, and tenants missing from the map cannot attach subnets. The default `null` value disables the check.

```hcl
shared_vpc_subnet_allowlist = {
  "dev/acme" = ["us-east4/dev-acme-app", "us-east4/dev-acme-data"]
}
```

`shared_vpc_service_grants` entries, set on a project or inherited from its template, must match `$service_agents:<api>.googleapis.com` and name a preset in [sharedvpc-agent-iam.yaml](../../../modules/project/sharedvpc-agent-iam.yaml). The stage resolves the host project roles of each preset and fails the plan when any role falls outside the agent role allowlist, unless the API is listed in `privileged_shared_vpc_service_grants`:

* `container.googleapis.com` (GKE) grants the GKE service agent `roles/compute.securityAdmin` to manage firewall rules, plus `roles/compute.networkUser` and `roles/container.hostServiceAgentUser`, and grants `roles/compute.networkUser` to the Google APIs service agent.
* `datastream.googleapis.com` (Datastream) grants the Datastream service agent `roles/compute.networkAdmin`.

These roles apply to the whole environment host project, so an opted-in tenant service agent can change firewall rules or network resources that other tenants on the same host project rely on. Opt in only for host projects whose tenants share that trust level.

## 4 Curated stage outputs

Consume upstream landing zone outputs either by copying curated `.auto.tfvars.json` files into this directory or by setting `read_stage_outputs_from_gcs = true` with `automation.outputs_bucket` populated.

* Stage 0 (`0-bootstrap.auto.tfvars.json`) exports `automation` (outputs bucket, project ID, and `kms_keys.gcs`), `logging` (`project_id` and `project_number` for optional per-tenant logging), and `custom_roles`. Stage 0 sets `custom_roles` to `null` when it skips custom roles, which this stage treats as an empty map. This stage forwards `custom_roles` into the folder, project, and service account IAM contexts so allowlisted `$custom_roles:<key>` references resolve.
* Stage 0 also exports `regions` in `0-bootstrap.auto.tfvars.json`. When `storage_location` is `null`, per-tenant automation state buckets, project-factory storage defaults, and per-tenant logging and SIEM Pub/Sub location fallbacks resolve to `regions.primary`, or `us-east4` when both `storage_location` and `regions.primary` are unset. Because `read_stage_outputs_from_gcs = true` reads only `tfvars/1-resman.auto.tfvars.json` and `1-resman` does not export `regions`, operators using GCS stage outputs without copying `0-bootstrap.auto.tfvars.json` still fall back to `us-east4` unless `regions` or `storage_location` is supplied explicitly.
* Stage 1 (`1-resman.auto.tfvars.json`) exports environment folder IDs under `folder_ids.envs`, which this stage normalizes to lowercase keys and merges when `environment_folders` lacks an entry, with explicit `environment_folders` entries taking precedence.
* Stage 2 (`2-networking.auto.tfvars.json`) exports `host_project_ids` keyed by lowercase environment from both [2-networking-a-fedramp](../2-networking-a-fedramp/README.md) and [2-networking-b-il5-ngfw](../2-networking-b-il5-ngfw/README.md). This stage uses it as the per-environment fallback for `shared_vpc_host_projects`.

When `read_stage_outputs_from_gcs` is enabled, this stage reads only `tfvars/1-resman.auto.tfvars.json` from `automation.outputs_bucket` through `data.google_storage_bucket_object_content.resman_outputs` and never touches core Stage 0 through Stage 3 Terraform state buckets. Because `1-resman` does not export `regions`, operators using GCS stage outputs without copying `0-bootstrap.auto.tfvars.json` still fall back to `us-east4` unless `regions` or `storage_location` is supplied explicitly.

> [!WARNING]
> Existing Stage 4 deployments with `regions.primary != "us-east4"` that omit `storage_location` must pin `storage_location = "us-east4"` before upgrading to avoid `ForceNew` replacement of tenant `tf-state` buckets, Log Analytics buckets, and SIEM Pub/Sub regions. Ensure regional KMS key regions such as `logging.bucket_kms_key` match `default_storage_location`.

Per-tenant `tf-state` buckets fall back to the Stage 0 `automation.kms_keys.gcs` key only when the tenant `automation.project_id` equals the Stage 0 automation project, because Stage 0 grants `roles/cloudkms.cryptoKeyEncrypterDecrypter` on that key only to the Cloud Storage service agent of its own automation project. Any other automation project requires `automation.bucket_kms_key`, and the operator must grant that project's Cloud Storage service agent access to the key. Every tenant on the fallback shares the central Stage 0 GCS key, so rotating, disabling, or destroying that key affects all of them and any landing zone buckets that use it. Prefer a per-tenant key to rotate, revoke, or crypto-shred one tenant's state at offboarding.

Every `kms_services` reference and `automation.bucket_kms_key` must be a `kms_keys` alias or a full `projects/<project>/locations/<location>/keyRings/<ring>/cryptoKeys/<key>` ID, and `kms_services` keys must be `<api>.googleapis.com` names.

## 5 Billing linkage modes

Set `billing_linkage_mode` to select how projects attach to a Cloud Billing account:

* Use `managed` when this stage links `billing_account.id` directly during project creation. Terraform rejects a null `billing_account.id` at plan time in this mode.
* Use `external_gate` when an external financial or governance workflow attaches billing accounts out of band. In this mode, Stage 4 creates a stage-owned `google_project.tenant_project_shells` resource with `lifecycle { ignore_changes = [auto_create_network, billing_account] }` and passes it to `modules/project` through `project_reuse` (`use_data_source = false`), so re-applying Terraform never strips an externally attached billing account.
* Set `billing_enabled = false` on a project in `external_gate` mode to create only the project shell during initial onboarding and hold billable service activation, project IAM, Shared VPC attachment, BigQuery CMEK, and workload service accounts until the external workflow links billing. Flip `billing_enabled` back to `true` after billing is active to finish configuring the project without recreating the shell.

## 6 Lifecycle and safe offboarding

Set `lifecycle_state` on every tenant manifest to prevent accidental project deletion when editing or removing YAML files. Active tenants keep folder `deletion_protection`, project `deletion_policy = "PREVENT"`, a Resource Manager deletion lien, and `force_destroy = false` on their `tf-state` bucket regardless of `var.force_destroy`.

To archive a production tenant while keeping its projects and state in Google Cloud:

1. Set `lifecycle_state: archived` and apply with `force_destroy = false`. Terraform switches project `deletion_policy` to `ABANDON` and removes the project liens and folder deletion protection, while the tenant `tf-state` bucket keeps `force_destroy = false`.
2. Remove the tenant folder and the non-empty state bucket from Terraform state, using the `module.project-factory.module.folder-2["<env>/<tenant>"].google_folder.folder[0]` and `module.project-factory.module.automation-bucket["<env>/<tenant>/automation/tf-state"].google_storage_bucket.bucket[0]` addresses with `terraform state rm`. To keep the abandoned projects fully working, also remove each `module.tenant-projects["<env>/<tenant>/<project>"]`, `google_project.tenant_project_shells["<env>/<tenant>/<project>"]` (in `external_gate` mode), `module.tenant-service-accounts["<env>/<tenant>/<project>/<sa>"]`, and `google_kms_crypto_key_iam_member.tenant_bigquery_cmek["<env>/<tenant>/<project>/<idx>"]` instance, plus any `google_iam_deny_policy.tenant_baseline_lockdown["<env>/<tenant>"]`, `module.tenant-log-buckets["<env>/<tenant>"]`, `module.tenant-siem-pubsub["<env>/<tenant>"]`, and `module.tenant-logging-folder-sinks["<env>/<tenant>"]` instances when IAM Deny guardrails or per-tenant logging are enabled, or the next apply revokes their IAM, deny policies, CMEK grants, sinks, and Shared VPC attachments. `terraform state list | grep -F '"<env>/<tenant>'` lists every per-tenant instance to remove.
3. Delete the tenant manifest and apply. Terraform removes only the tenant objects left in state, such as folder IAM bindings, automation service accounts, and state bucket IAM.

To tear down a sandbox tenant completely:

1. Set `lifecycle_state: archived` and apply with `-var="force_destroy=true"`. Only archived tenants switch projects to `deletion_policy = "DELETE"` and arm `force_destroy` on their `tf-state` bucket.
2. Delete only that tenant manifest and run `terraform apply -var="force_destroy=true"`. Terraform deletes the tenant projects, versioned state bucket, and folder, and leaves every other tenant unchanged.

Never run `terraform destroy` to offboard one tenant. It plans the removal of every tenant in this stage, so it can delete active tenants' IAM bindings, service accounts, Shared VPC attachments, and empty state buckets before it fails on projects protected by `PREVENT`.

## 7 VPC Service Controls enrollment

Set `vpc_sc_perimeter` on any project to manage additive perimeter membership via `google_access_context_manager_service_perimeter_resource` or `google_access_context_manager_service_perimeter_dry_run_resource`.

Set `ignore_resource_changes = true` on `perimeters.default` in `module.vpc-sc` inside [3-security](../3-security/README.md) (`3-security/vpc-sc.tf`) before enabling additive enrollment here so Stage 3 ignores external changes to `status.0.resources` and `spec.0.resources`. In brownfield environments where Stage 3 previously managed `google_access_context_manager_service_perimeter.regular["default"]` inline, add a `moved` block to `google_access_context_manager_service_perimeter.additive["default"]` in Stage 3 and import existing perimeter resource memberships before switching ownership to Stage 4.

## 8 Project templates

Set `factories_config.project_templates_path` to a directory of `**/*.yaml` templates and reference each template from a project by its relative path without the `.yaml` suffix. A template may set only the keys below, and any other key fails the plan:

| key | merge behavior |
|---|---|
| `contacts` | Merged as a map, with tenant and then project entries taking precedence. |
| `kms_services` | Merged per API, with project lists replacing template lists for the same API. |
| `labels` | Merged as a map, with tenant and then project labels taking precedence and the stage `environment`, `lifecycle_state`, and `tenant` labels always applied. |
| `metric_scopes` | Combined with project entries. |
| `services` | Combined with project entries. |
| `shared_vpc_service_grants` | Combined with project entries. Inherited grants attach the project to the environment host project and pass the same preset checks. |

Templates never carry IAM, subnets, or network users, so every IAM and network grant stays in the tenant manifest where the guardrails apply.

## 9 Per-tenant logging and SIEM

Add an opt-in `logging` block to any tenant manifest or HCL tenant entry to isolate tenant logs into a dedicated regional CMEK-encrypted Log Analytics bucket and optional Tier-1 SIEM Pub/Sub topic. This capability is off by default and creates zero resources when omitted or when `logging.enabled = false`.

* Bucket provisioning uses [logging-bucket](../../../modules/logging-bucket/README.md) in `logging.project_id` (falling back to Stage 0 `var.logging.project_id`), enables Log Analytics, enforces a non-global regional location, and requires a CMEK key from `logging.bucket_kms_key`, `var.logging.kms_key`, or `var.automation.kms_keys`.
* CMEK authorization reads `data.google_logging_project_settings` for the target logging project, grants `roles/cloudkms.cryptoKeyEncrypterDecrypter` to the Cloud Logging project CMEK service account (and to the Cloud Pub/Sub service agent when `siem_pubsub` is enabled), and waits 60 seconds per unique `(project_id, kms_key)` grant before creating buckets or topics so live IL5 applies succeed on the first pass.
* Folder log sinks use [folder](../../../modules/folder/README.md) (`folder_create = false`) with `include_children = true` and `iam = true`, which automatically grants bucket-conditioned `roles/logging.bucketWriter` and topic-scoped `roles/pubsub.publisher` to each sink writer identity.
* Optional Tier-1 SIEM forwarding (`logging.siem_pubsub.enabled = true`) uses [pubsub](../../../modules/pubsub/README.md) with a regional `message_storage_policy`, CMEK encryption, a pull subscription, and a default filter capturing Cloud Audit Logs and VPC Flow Logs. Subscribers receive `roles/pubsub.subscriber` only and do not need KMS decrypt grants because the Pub/Sub service agent handles envelope decryption.

## 10 Per-tenant state isolation

By default, all manifests under `factories_config.tenants_data_path` share one Terraform state. To limit the blast radius of a bad apply or teardown to a single tenant, run this stage with one remote GCS backend prefix and one single-tenant manifest directory per tenant.

1. Place each tenant manifest in its own subdirectory, such as `data/tenants/dev/acme/acme.yaml` and `data/tenants/prod/beta/beta.yaml`.
2. Initialize Terraform with a tenant-specific backend prefix and pass that tenant directory as `factories_config.tenants_data_path`:

```bash
terraform init \
  -backend-config="bucket=<stage4-state-bucket>" \
  -backend-config="prefix=4-tenant-factory/dev/acme" \
  -reconfigure

terraform plan \
  -var='factories_config={tenants_data_path="data/tenants/dev/acme"}'
```

3. In CI/CD, detect changed directories under `data/tenants/<env>/<tenant>/` from `git diff` and fan out separate plan and manual apply jobs per changed tenant so unrelated tenants never re-plan or lock the same state file:

```bash
git diff --name-only origin/main...HEAD -- data/tenants/ \
  | awk -F/ 'NF >= 4 {print $3 "/" $4}' \
  | sort -u
```

Cross-manifest plan checks such as unique computed project IDs, unique per-tenant logging bucket or SIEM topic names, and shared template checks inspect only the manifests loaded into the active state. When running one state per tenant, enforce unique project IDs and tenant slugs across directories in CI alongside `tenant.schema.json` validation.

## 11 Stage runner permissions

The tenant guardrails restrict what manifests grant, not the identity that runs this stage. Grant the Stage 4 service account these permissions, preferring IAM conditions that limit delegated grants where noted:

| scope | purpose | example roles |
|---|---|---|
| Each `environment_folders` parent | Tenant folders, folder log sinks, projects, project IAM, liens, services, workload service accounts, and essential contacts | `roles/resourcemanager.folderAdmin`, `roles/resourcemanager.projectCreator`, `roles/logging.configWriter` (when per-tenant logging is enabled), and `roles/owner` or the narrower `roles/resourcemanager.projectIamAdmin`, `roles/serviceusage.serviceUsageAdmin`, `roles/iam.serviceAccountAdmin`, `roles/resourcemanager.lienModifier`, and `roles/essentialcontacts.admin` set, plus `roles/resourcemanager.projectDeleter` only for sandbox teardown |
| Billing account | Project billing links in `managed` mode | `roles/billing.user` |
| Shared VPC host projects and their parent folder or organization | Service project attachment plus host project and subnet IAM | `roles/compute.xpnAdmin`, the Stage 0 `service_project_network_admin` custom role, and `roles/resourcemanager.projectIamAdmin` conditioned on the agent role allowlist plus any opted-in preset roles |
| Tenant automation projects | Automation service accounts, automation SA IAM, state buckets, and `roles/serviceusage.serviceUsageConsumer` grants | `roles/iam.serviceAccountAdmin`, `roles/storage.admin`, and `roles/resourcemanager.projectIamAdmin` conditioned on `roles/serviceusage.serviceUsageConsumer` |
| Central or tenant logging projects | Opt-in per-tenant Log Analytics buckets, sink writer bindings, and optional SIEM Pub/Sub topics and subscriptions | `roles/logging.configWriter`, `roles/pubsub.admin` (when `siem_pubsub` is enabled), and `roles/resourcemanager.projectIamAdmin` conditioned on `roles/logging.bucketWriter` |
| Referenced Cloud KMS keys | Service agent CMEK grants for projects, logging buckets, and SIEM topics | `roles/cloudkms.admin` on tenant key rings, or a custom role with `cloudkms.cryptoKeys.getIamPolicy` and `cloudkms.cryptoKeys.setIamPolicy` |
| VPC Service Controls access policy | Additive perimeter membership | `roles/accesscontextmanager.policyEditor` |
| Tag values | Folder and project tag bindings | `roles/resourcemanager.tagUser` |
| Organization | Opt-in `iam_deny_guardrails` policies on tenant folders (organization scope only) | `roles/iam.denyAdmin` for apply and `roles/iam.denyReviewer` for read-only plan |
| Stage 0 outputs bucket | `read_stage_outputs_from_gcs` reads | `roles/storage.objectViewer` |

## 12 Manifest validation

Copy [example-tenant.yaml.sample](./data/tenants/example-tenant.yaml.sample) to `data/tenants/<tenant>.yaml` to onboard a tenant. The stage loads only `*.yaml` files under `tenants_data_path`, so the sample never deploys, and the Terraform tests read manifests from `tests/fixtures/` instead.

Validate tenant YAML files against [tenant.schema.json](./schemas/tenant.schema.json) in CI before running Terraform plans. The schema enforces the static rules of each manifest, while cross-manifest checks such as unique computed project IDs, unique logging targets, template checks, and rules that depend on stage variables run only at plan time: host project matching, `shared_vpc_subnet_allowlist`, `kms_keys` alias resolution, `allowed_custom_roles`, `allowed_privileged_roles`, `delegated_project_iam_admin` role resolution, `service_agents_config.skip_iam` agent names, Shared VPC preset resolution, `billing_enabled = false` mode gating, and the automation bucket KMS requirement.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [prefix](variables.tf#L416) | Lowercase prefix up to 10 characters for tenant resources. | <code>string</code> | ✓ |  |
| [allowed_custom_roles](variables.tf#L23) | Custom role IDs or $custom_roles refs tenant IAM may grant. | <code>list&#40;string&#41;</code> |  | <code>&#91;&#93;</code> |
| [allowed_privileged_roles](variables.tf#L39) | Denylisted or service agent roles deliberately exempted. | <code>list&#40;string&#41;</code> |  | <code>&#91;&#93;</code> |
| [automation](variables.tf#L54) | Optional Stage 0 outputs bucket, KMS keys, and project ID. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [billing_account](variables.tf#L69) | Optional billing account used when billing mode is managed. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [billing_linkage_mode](variables.tf#L84) | Billing attachment mode: managed or external_gate. | <code>string</code> |  | <code>&#34;managed&#34;</code> |
| [custom_roles](variables.tf#L105) | Optional Stage 0 custom role IDs keyed by role name. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#125;</code> |
| [delegated_project_iam_admin](variables.tf#L121) | Opt-in conditional delegated projectIamAdmin allowlist. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [environment_folders](variables.tf#L178) | Map of environment keys to folders/<id> parent folder IDs. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#125;</code> |
| [factories_config](variables.tf#L193) | Paths to YAML tenant manifests and optional templates. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [folder_ids](variables.tf#L203) | Optional Stage 1 folder IDs mapping with envs fallback. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [force_destroy](variables.tf#L223) | Allow DELETE and state bucket destroy for archived tenants. | <code>bool</code> |  | <code>false</code> |
| [host_project_ids](variables.tf#L230) | Optional Stage 2 host project IDs keyed by environment. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#125;</code> |
| [iam_deny_guardrails](variables.tf#L245) | Opt-in IAM v2 Deny baseline guardrails applied to Stage 4 tenant folders. Requires roles/iam.denyAdmin for apply and roles/iam.denyReviewer for read-only plan bound at the organization scope rather than on folders or projects. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [kms_keys](variables.tf#L358) | Map of CMEK aliases to Cloud KMS crypto key resource IDs. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#125;</code> |
| [logging](variables.tf#L371) | Optional Stage 0 central logging project and CMEK keys. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [privileged_shared_vpc_service_grants](variables.tf#L432) | APIs allowed to use privileged Shared VPC service presets. | <code>list&#40;string&#41;</code> |  | <code>&#91;&#93;</code> |
| [read_stage_outputs_from_gcs](variables.tf#L446) | Read curated Stage 1 JSON outputs from automation bucket. | <code>bool</code> |  | <code>false</code> |
| [regions](variables.tf#L460) | Optional Stage 0 regions used for storage fallback. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [service_agents_config](variables.tf#L470) | Default service agent settings applied to tenant projects. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [shared_vpc_host_projects](variables.tf#L492) | Map of environment keys to Shared VPC host project IDs. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#125;</code> |
| [shared_vpc_subnet_allowlist](variables.tf#L507) | Optional <env>/<tenant> map of allocated Shared VPC subnets. | <code>map&#40;list&#40;string&#41;&#41;</code> |  | <code>null</code> |
| [storage_location](variables.tf#L524) | Default storage location; falls back to regions.primary. | <code>string</code> |  | <code>null</code> |
| [tenants](variables.tf#L531) | Optional HCL tenant definitions merged with YAML manifests. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [iam_deny_policy_ids](outputs.tf#L19) | Map of environment/tenant keys to IAM Deny policy IDs. |  |
| [tenant_folders](outputs.tf#L26) | Map of environment/tenant keys to tenant folder IDs. |  |
| [tenant_log_buckets](outputs.tf#L31) | Map of tenant keys to per-tenant Log Analytics bucket IDs. |  |
| [tenant_log_sinks](outputs.tf#L38) | Map of tenant keys to folder log sink writer identities. |  |
| [tenant_project_numbers](outputs.tf#L46) | Map of project keys to created tenant project numbers. |  |
| [tenant_projects](outputs.tf#L57) | Map of project keys to created tenant project IDs. |  |
| [tenant_service_accounts](outputs.tf#L68) | Map of tenant automation and workload service accounts. |  |
| [tenant_siem_pubsub](outputs.tf#L82) | Map of tenant keys to SIEM Pub/Sub topic and sub IDs. |  |
| [tenant_state_buckets](outputs.tf#L92) | Map of tenant automation state bucket keys to names. |  |
<!-- END TFDOC -->
