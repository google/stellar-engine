# Opt-in organization policy guardrail packs

These curated YAML packs provide production-tested Google Cloud organization policy and custom constraint baselines that you can adopt incrementally without modifying default Stage 0 Terraform state or consuming organization custom constraint capacity until needed.

Keeping opt-in packs under `fast/assets/org-policy-packs/` rather than `fast/stages-aw/0-bootstrap/data/org-policies/` prevents unexpected drift on existing deployments and lets each platform team trial controls in dry-run mode before live enforcement.

## 1. Available packs

Select individual packs or individual YAML files based on the services enabled in your compliance boundary.

| Pack | Path | Contents | Default mode |
| :--- | :--- | :--- | :--- |
| GKE managed guardrails | [gke-managed/gke_managed_policy.yaml](./gke-managed/gke_managed_policy.yaml) | Twelve `container.managed.*` policies covering node service accounts, private nodes, Workload Identity Federation, Binary Authorization, Secrets encryption, kubelet read-only port, network policy, Cloud Logging, security bulletins, control-plane egress mode `NONE`, the `DenyServiceExternalIPs` admission controller blocking `spec.externalIPs`, and system RBAC bindings | Enforced, supports `dry_run:` prefix |
| Compute, Dataflow, and KMS guardrails | [compute-data-managed/managed_policy.yaml](./compute-data-managed/managed_policy.yaml) | Four managed constraints for FIPS machine types in Preview, container startup agent removal in Preview, private Dataflow workers, and IP forwarding, plus `cloudkms.allowedProtectionLevels` allowing `is:HSM` | Enforced, managed rules support `dry_run:` prefix |
| Organization managed hardening | [org-managed-hardening/org_managed_hardening_policy.yaml](./org-managed-hardening/org_managed_hardening_policy.yaml) | Seven vetted organization-level controls absent from Stage 0 defaults covering Cloud Build default service accounts, Compute Engine preview features, service-account API key bindings, Vertex AI partner model features, and dry-run GKE Autopilot privileged admission | Mixed enforced and `dry_run:` for GKE Autopilot admission |
| Vertex AI grounding guardrails | [vertex-ai-grounding/vertex_ai_grounding_policy.yaml](./vertex-ai-grounding/vertex_ai_grounding_policy.yaml) | `vertexai.disableGenAIGoogleSearchGrounding` paired with `vertexai.genAIGroundingSources` restricted to `VertexAiSearch` and `VertexRagStore` | Enforced, legacy constraints do not support `dry_run:` |
| Tenant Workload Identity Federation guardrails | [tenant-wif-guardrails/tenant_wif_policy.yaml](./tenant-wif-guardrails/tenant_wif_policy.yaml) | Folder-scoped `iam.workloadIdentityPoolProviders` issuer allowlist (`https://<ALLOWED_DOMAIN>`) paired with `iam.workloadIdentityPoolAwsAccounts` deny-all | Enforced, legacy constraints do not support `dry_run:` |
| Tenant service usage allowlist sample | [tenant-service-allowlist/tenant_service_allowlist_policy.yaml](./tenant-service-allowlist/tenant_service_allowlist_policy.yaml) | Sample tenant-folder `dry_run:gcp.restrictServiceUsage` baseline containing 30 governed IL5-compatible workload APIs with `inherit_from_parent: false` | Dry-run audit only |
| Custom CEL constraints and dry-run bindings | [custom-constraints-dry-run/constraints/](./custom-constraints-dry-run/constraints/) and [custom-constraints-dry-run/policies/custom_constraints_dry_run_policy.yaml](./custom-constraints-dry-run/policies/custom_constraints_dry_run_policy.yaml) | Seventeen custom constraint definitions across AlloyDB, Artifact Registry, BigQuery, Cloud Build, Cloud Composer, Cloud DNS, Cloud Logging, Dataproc, Filestore, GKE, IAM, Pub/Sub, and Vertex AI, paired with matching `dry_run:custom.*` bindings | Dry-run audit only |

## 2. Adopting packs in Terraform

Each YAML file conforms to the JSON schemas enforced by `modules/organization-se` and `modules/folder`. Every policy YAML file uses the `*_policy.yaml` filename suffix and avoids existing `fast/stages-aw/0-bootstrap/data/org-policies/` filenames so copying packs into Stage 0 does not overwrite baseline files or drop silently.

Replace template placeholders such as `<ORGANIZATION_ID>`, `<FOLDER_ID>`, `<PROJECT_ID>`, and `<ALLOWED_DOMAIN>` before applying any pack that targets customer-specific issuers, folders, or partner model features.

### Using Stage 0 bootstrap factories

In `fast/stages-aw/0-bootstrap/organization.tf`, the `factories_config.org_policy` path loads every `*.yaml` file in the directory you specify before merging `data/org-policies/*_policy.yaml` and `data/custom-org-policies/*_policy.yaml`, while `factories_config.org_policy_custom_constraints` reads from `data/custom-constraint-policies/`.

1. Copy the desired `*_policy.yaml` files from `gke-managed/`, `compute-data-managed/`, or `org-managed-hardening/` into a dedicated factory directory and point `factories_config.org_policy` at that directory in your `terraform.tfvars` file, or copy those files directly into `fast/stages-aw/0-bootstrap/data/org-policies/`.
2. Confirm that no duplicate constraint key exists in `fast/stages-aw/0-bootstrap/data/org-policies/` because files in `data/org-policies/` override keys with the same name loaded from `factories_config.org_policy`.
3. Copy only the custom constraint definition files you plan to use from `custom-constraints-dry-run/constraints/` into `fast/stages-aw/0-bootstrap/data/custom-constraint-policies/` so you do not consume unused custom constraint slots.
4. Copy `custom-constraints-dry-run/policies/custom_constraints_dry_run_policy.yaml` into your active policy factory directory or `fast/stages-aw/0-bootstrap/data/org-policies/`, keeping only the `dry_run:custom.*` bindings that match the constraint definitions you installed.

```hcl
factories_config = {
  org_policy = "../../assets/org-policy-packs/gke-managed"
}
```

### Using Stage 1 folder factories

Attach workload packs such as `tenant-service-allowlist/`, `tenant-wif-guardrails/`, `vertex-ai-grounding/`, `gke-managed/`, or `compute-data-managed/` to Stage 1 environment and tenant folders through the opt-in `factories_config.folder_org_policies` factory in `fast/stages-aw/1-resman`, which passes one subdirectory per folder to the `modules/folder` org policy factory.

1. Create a base directory per scope, such as `data/folder-org-policies/envs/` and `data/folder-org-policies/tenants/`, inside `fast/stages-aw/1-resman/`.
2. Add one subdirectory per target folder: the lowercased `envs_folders` key, such as `prod/`, for environment folders, or the lowercased `<env>-<tenant>` key, such as `prod-app/`, for tenant folders.
3. Copy the desired `*_policy.yaml` pack files into each subdirectory and replace template placeholders.
4. Point `factories_config.folder_org_policies` at the base directories in your Stage 1 `terraform.tfvars` file.

```hcl
factories_config = {
  folder_org_policies = {
    envs    = "data/folder-org-policies/envs"
    tenants = "data/folder-org-policies/tenants"
  }
}
```

Stage 1 fails the plan in these cases so that a typo never silently skips a guardrail and no file overrides an Assured Workloads control:

- A base path is empty or contains no `<folder-key>/*.yaml` file.
- Any `*.yaml` or `*.yml` file sits outside `<folder-key>/*.yaml`, such as a top-level file, a nested subdirectory file, or a `.yml` file.
- A factory file fails YAML parsing, contains only comments, decodes to a non-mapping value, sets a non-object constraint value, or sets a non-list `rules` attribute.
- A subdirectory does not match an existing environment or `<env>-<tenant>` folder key.
- A factory file or inline `tenants.<key>.org_policies` map sets an Assured Workloads internal regulatory constraint listed in [Quotas, scoping, and system limits](#4-quotas-scoping-and-system-limits) or `resourcemanager.accessBoundaries`.
- A `dry_run:` key targets a constraint that does not support dry-run mode.

Account for these Stage 1 behaviors before enabling folder factories:

- Stage 0 appends the alphanumeric characters of a non-empty `var.prefix` to `custom.*` constraint names via `modules/organization-se`, such as `custom.kmsRotationacme` for prefix `acme`, whereas Stage 1 `modules/folder` passes policy keys verbatim without appending a prefix, so include the Stage 0 prefix suffix on `custom.*` keys in Stage 1 YAML files.
- `module.tenant-self-iac-projects` binds `parent = module.tenant-top-folders[each.key].id` without waiting on `organization_policies_ids` and enables its 24 Stage 1 automation APIs unconditionally, so attaching a live narrowed `gcp.restrictServiceUsage` pack to a tenant folder can race or fail Stage 1 apply if any of those APIs is omitted; retain the required Stage 1 automation APIs or stage the policy in dry-run mode first.
- Neither `branch-envs.tf` nor `branch-tenants.tf` passes `var.context.condition_vars` to `modules/folder`, so `${name}` template placeholders in Stage 1 folder YAML files or inline `org_policies` fail `templatestring()`.
- Read the [Stage 1 folder organization policies](../../stages-aw/1-resman/README.md#folder-organization-policies) section for inheritance and permission caveats.

### Using standalone organization or folder modules

When you manage guardrails in a separate policy repository, define custom constraints at the organization, or attach packs to folders that Stage 1 does not create, pass pack paths directly to `modules/organization-se` or `modules/folder`.

```hcl
module "organization_guardrails" {
  source          = "./modules/organization-se"
  organization_id = "organizations/<ORGANIZATION_ID>"
  prefix          = ""
  factories_config = {
    org_policy_custom_constraints = "./fast/assets/org-policy-packs/custom-constraints-dry-run/constraints"
    org_policies                  = "./fast/assets/org-policy-packs/custom-constraints-dry-run/policies"
  }
}
```

Check how the `prefix` variable affects `custom.*` names before splitting constraint definitions and folder policy attachments across modules.

- `modules/organization-se` appends the alphanumeric characters of a non-empty `prefix` value to both `google_org_policy_custom_constraint` names and `google_org_policy_policy` names that start with `custom.`.
- `modules/folder` passes policy keys directly to `google_org_policy_policy` without appending a `prefix` suffix, so set `prefix = ""` on the organization module or include the exact suffixed constraint name in folder-level YAML files.
- Never manage the same constraint on the same organization or folder from two separate Terraform states because each `terraform apply` overwrites the other.

### Tenant allowlist and ungoverned API caveats

Attach `tenant-service-allowlist/tenant_service_allowlist_policy.yaml` to tenant folders through the Stage 1 `factories_config.folder_org_policies.tenants` factory rather than the Assured Workloads root folder, and confirm every entry exists on the parent Assured Workloads regime allowlist before applying.

- `gcp.restrictServiceUsage` does not govern core management APIs including `billingbudgets.googleapis.com`, `cloudasset.googleapis.com`, `cloudbilling.googleapis.com`, `cloudquotas.googleapis.com`, `cloudresourcemanager.googleapis.com`, `essentialcontacts.googleapis.com`, `iam.googleapis.com`, `iamcredentials.googleapis.com`, `logging.googleapis.com`, `monitoring.googleapis.com`, `servicenetworking.googleapis.com`, `serviceusage.googleapis.com`, and `sts.googleapis.com`. Leave these APIs out of child `gcp.restrictServiceUsage` allowlists and govern them via IAM Deny and least-privilege RBAC.
- A child folder or project that declares its own live `gcp.restrictServiceUsage` policy overrides both live and dry-run parent policies. Audit and remove legacy child overrides before relying on a central parent allowlist.
- Pair `tenant-wif-guardrails/tenant_wif_policy.yaml` (`iam.workloadIdentityPoolProviders` with `https://<ALLOWED_DOMAIN>` and `https://<ALLOWED_DOMAIN>/`, plus `iam.workloadIdentityPoolAwsAccounts` deny-all) on tenant folders after running the Workload Identity Federation preflight inventory in the rubric guide.

## 3. Dry-run and enforcement lifecycle

Dry-run mode populates the `dry_run_spec` block on `google_org_policy_policy`, logging violations to `cloudaudit.googleapis.com/policy` without blocking requests.

1. Prefix any supported constraint key with `dry_run:` in YAML to write a dry-run policy only.
2. You can supply both `constraint.name` and `dry_run:constraint.name` in the same factory directory to enforce a current baseline in `spec` while auditing a stricter proposal in `dry_run_spec`.
3. Run Policy Simulator before enforcement to discover existing non-compliant resources because dry-run audit logs record only new `CREATE` and `UPDATE` API calls.
4. Observe dry-run logs across at least two weeks and at least one deployment cycle per active workload team.
5. Promote one constraint per pull request by removing the `dry_run:` prefix so any regression isolates cleanly and rolls back in a single revert.

Verify dry-run eligibility before adding a `dry_run:` prefix because the Organization Policy API rejects unsupported constraints with an error.

- Custom constraints starting with `custom.` support dry-run mode.
- Managed constraints containing `.managed.` support dry-run mode.
- Among legacy constraints, only `gcp.restrictServiceUsage`, `gcp.restrictEndpointUsage`, `gcp.restrictTLSVersion`, and `gcp.restrictTLSCipherSuites` support dry-run mode.
- Legacy constraints such as `cloudkms.allowedProtectionLevels`, `cloudbuild.disableCreateDefaultServiceAccount`, `cloudbuild.useBuildServiceAccount`, `cloudbuild.useComputeServiceAccount`, `iam.workloadIdentityPoolProviders`, `iam.workloadIdentityPoolAwsAccounts`, `vertexai.allowedPartnerModelFeatures`, `vertexai.disableGenAIGoogleSearchGrounding`, and `vertexai.genAIGroundingSources` do not support dry-run mode; run preflight inventories and canary on a non-production folder before production rollout.

## 4. Quotas, scoping, and system limits

Plan custom constraint adoption against Google Cloud Organization Policy system limits, which cannot be increased through quota requests.

- Google Cloud enforces a system limit of 20 custom constraints per REST resource type across an organization.
- Individual organization policy documents are limited to 32 KB.
- Creating a custom constraint definition at the organization level does not enforce the rule until a policy binding attaches that constraint to an organization, folder, or project.
- Keep `custom.composerRequirePrivateIp` and `custom.composerRestrictWebServerAccess` as separate single-field constraints because Cloud Composer `UPDATE` RPCs modify one configuration block at a time and combining both checks in a single `ALLOW` rule deadlocks remediation on existing environments.
- Scope `custom.loggingRestrictTenantSinkDestinations` and `custom.preventServiceAccountPrivilegeEscalation` to workload or tenant folders rather than the organization root so platform log sinks and bootstrap automation service accounts retain required behavior. The IAM custom constraint uses `MemberTypeMatches` for `iam.googleapis.com/ServiceAccount` plus legacy default service account suffixes, which protects Google-managed service agents (`iam.googleapis.com/ServiceAgent`) from accidental denial.
- Keep `custom.alloydbRequirePrivateEncrypted` (`alloydb.googleapis.com/Instance`) and `custom.vertexaiEndpointRequirePrivate` (`aiplatform.googleapis.com/Endpoint`, `CREATE`-only so publisher-model `UPDATE` RPCs remain unblocked) in dry-run mode while those custom constraint resource types remain in Google Cloud Preview.
- Validate `compute.managed.disableNonFIPSMachineTypes` and `compute.managed.disableVmsWithContainerStartupAgent` in dry-run mode before live enforcement because both constraints are in Google Cloud Preview.
- Keep `dry_run:container.managed.autopilotPrivilegedAdmission` in dry-run until every GKE cluster pipeline sets `--autopilot-privileged-admission` because setting `allowAnyGKEPath` to `false` affects both Standard and Autopilot clusters across the target scope.
- Exempt dedicated network firewall, NAT, or proxy appliance folders or VMs from `compute.managed.vmCanIpForward` before enforcing it at a parent folder.
- Do not add Assured Workloads internal regulatory constraints (`compute.disableInstanceDataAccessApis`, `pubsub.managed.disableSubscriptionMessageTransforms`, `pubsub.managed.disableTopicMessageTransforms`, `spanner.disableMultiRegionInstanceIfNoLocationSelected`, `sql.restrictNoncompliantDiagnosticDataAccess`, and `sql.restrictNoncompliantResourceCreation`) to operator-managed packs because Google Cloud configures them during Assured Workloads onboarding and documents not to modify them manually.

## 5. Related guides

- Read the [Guardrails rubric and test plan](../../../docs/guardrails-rubric-and-test-plan.md) for the five-layer service review model, dry-run audit queries, Policy Simulator commands, and block and allow test cases.
- Read the [Assured Workloads Day-2 operations guide](../../../docs/assured-workloads-operations.md) for regional updates API reconciliation, child violation triage, and Exception to Policy governance.
- Review the [organization module documentation](../../../modules/organization-se/README.md) and [folder module documentation](../../../modules/folder/README.md) for complete factory variable specifications.
