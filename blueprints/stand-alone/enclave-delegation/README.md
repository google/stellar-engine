# Multi-enclave delegation blueprint

This standalone organization-admin blueprint prepares and delegates a single isolated Stellar Engine enclave inside a shared Google Cloud organization. It composes the existing `modules/folder`, `modules/vpc-sc`, `modules/organization-se`, and `modules/billing-account` modules to:

- Pre-create an Assured Workloads enclave folder, create a standard (non-Assured Workloads) enclave folder, or adopt an existing enclave folder (`existing_folder_id`).
- Provision a folder-scoped Access Context Manager policy (`scopes = [module.enclave-folder.id]`) and delegate least-privilege `roles/accesscontextmanager.policyEditor` (or optionally `roles/accesscontextmanager.policyAdmin`) and `roles/accesscontextmanager.policyReader` bindings strictly on that scoped policy via `google_access_context_manager_access_policy_iam_member`, avoiding organization-wide `roles/accesscontextmanager.policyAdmin` grants.
- Apply strictly additive, least-privilege organization, billing account, and non-conflicting folder handoff IAM bindings for Layer 0b enclave automation service accounts.

<!-- BEGIN TOC -->
- [1 Architecture and workflow](#1-architecture-and-workflow)
- [2 Compliance scope](#2-compliance-scope)
- [3 Prerequisites](#3-prerequisites)
- [4 Deployment steps](#4-deployment-steps)
- [5 Authoritative IAM and state notes](#5-authoritative-iam-and-state-notes)
- [Variables](#variables)
- [Outputs](#outputs)
<!-- END TOC -->

## 1 Architecture and workflow

Run this blueprint once per enclave from the organization administrator (Layer 0a) context, following a two-phase handoff with Layer 0b (`fast/stages-aw/0-bootstrap` through `3-security`):

1. **Phase 1 (before Layer 0b Stage 0 Pass 1):** Create (or reference) the enclave folder and its folder-scoped Access Context Manager policy while leaving `enclave_service_accounts = {}`. Hand off the `enclave_folder_id` output to the enclave team for `assured_workloads.existing_folder_id` in `fast/stages-aw/0-bootstrap/terraform.tfvars`.
2. **Phase 2 (after Layer 0b Stage 0 Pass 1 and Stage 1):** Populate `enclave_service_accounts` with the enclave's newly created `bootstrap`, `bootstrap_ro`, `resman`, `resman_ro`, `networking`, `security`, and `security_ro` service account emails and re-apply. This grants:
   - Additive `roles/orgpolicy.policyAdmin` / `roles/orgpolicy.policyViewer` on the organization (required by Organization Policy v2 even for folder-scoped policies).
   - Additive `roles/compute.orgFirewallPolicyUser` (or a caller-specified `organizations/<org_id>/roles/tenantNetworkAdmin` custom role) on the organization for Stage 2 hierarchical firewall policy LRO polling.
   - Additive `roles/cloudasset.viewer` on the organization for Stage 3 VPC Service Controls resource discovery.
   - Additive `roles/billing.user` on `billing_account_id` for project-creating enclave service accounts so the enclave operates with `billing_account.no_iam = true`.
   - Additive `roles/iam.securityReviewer` on the enclave folder for `bootstrap_ro` and `resman_ro` (replaces `getIamPolicy` permissions when `deploy_org_resources.custom_roles = false` without conflicting with Stage 0).
   - Additive `roles/accesscontextmanager.policyEditor` (for `security`) and `roles/accesscontextmanager.policyReader` (for `security_ro`) strictly on the enclave's folder-scoped Access Policy, which Stage 3 consumes via `stage3_security_vpc_sc_tfvars`.

See [Multi-enclave single-organization topology](../../../docs/multi-enclave.md) for the complete Layer 0a / Layer 0b deployment guide.

## 2 Compliance scope

- Applicable across FedRAMP Moderate (`FEDRAMP_MODERATE`), FedRAMP High (`FEDRAMP_HIGH`), DoD IL2 (`IL2`), DoD IL4 (`IL4`), DoD IL5 (`IL5`), and non-regulated (`COMPLIANCE_REGIME_UNSPECIFIED`) enclaves coexisting inside a single Google Cloud organization.
- Enforces least-privilege separation of duties (NIST 800-53r5 AC-6, SC-7): enclave security automation can manage access levels and VPC Service Controls perimeters only within the enclave folder's scoped Access Policy and cannot modify the organization-wide Access Policy or sibling enclaves.

## 3 Prerequisites

The organization administrator running this blueprint needs:

- `roles/resourcemanager.folderCreator` (or `roles/assuredworkloads.admin` when pre-creating an Assured Workloads folder) on the organization or parent folder.
- `roles/accesscontextmanager.policyAdmin` on the organization when creating and delegating a scoped Access Context Manager policy.
- `roles/resourcemanager.organizationIamAdmin` on the organization when applying additive organization handoff IAM bindings.
- `roles/billing.admin` on `billing_account_id` when granting additive `roles/billing.user` bindings.
- If authenticating with Application Default Credentials (ADC), set `quota_project_id` to a project with Cloud Billing, Resource Manager, Assured Workloads, and Access Context Manager APIs enabled.

## 4 Deployment steps

1. Copy the sample variables file and configure your organization ID, billing account ID, enclave folder, and scoped Access Policy settings:

```bash
cp terraform.tfvars.sample terraform.tfvars
```

2. Initialize Terraform:

```bash
terraform init
```

3. For Phase 1 (before the enclave's service accounts exist), set `enclave_service_accounts = {}` in `terraform.tfvars` and run:

```bash
terraform plan
terraform apply
```

4. Capture `enclave_folder_id` and `stage0_bootstrap_tfvars` from `terraform output` and configure Layer 0b `fast/stages-aw/0-bootstrap/terraform.tfvars` with `assured_workloads.existing_folder_id` and all `deploy_org_resources` flags set to `false`.

5. After Layer 0b Stage 0 Pass 1 (and again after Stage 1 creates `networking` and `security` service accounts), populate `enclave_service_accounts` in `terraform.tfvars` and re-apply:

```bash
terraform plan
terraform apply
```

6. Pass `stage3_security_vpc_sc_tfvars` (`access_policy`, `project_id_search_scope`, and `resource_discovery.parent`) into Layer 0b `fast/stages-aw/3-security/terraform.tfvars`.

## 5 Authoritative IAM and state notes

- Every organization, billing, folder, and Access Policy IAM binding created by this blueprint is **additive** (`*_iam_member`), so it does not clobber existing bindings managed by Layer 0a or sibling enclaves.
- When Layer 0b `0-bootstrap` adopts `enclave_folder_id` via `assured_workloads.existing_folder_id` with `deploy_org_resources.iam = false`, Stage 0's `module.root-folder-config[0]` manages several folder roles authoritatively (such as `roles/resourcemanager.folderAdmin` and `roles/resourcemanager.projectCreator`), while managing `roles/iam.securityReviewer` additively. Avoid adding Stage 0 authoritative roles to `folder_iam_bindings_additive` unless those principals are also declared in Stage 0 `var.groups`, `var.iam`, or `var.iam_by_principals`.
- Because `0-bootstrap` skips `google_assured_workloads_workload.primary` when `existing_folder_id` is set, `org_handoff_grants.grant_assured_workloads_reader` and `grant_assured_workloads_admin` default to `false`. Enable `grant_assured_workloads_reader = true` only when Layer 0b creates and refreshes its own Assured Workloads workload under a delegated `provisioned_resources_parent` folder.
- Set `org_handoff_grants.grant_iam_deny_roles = true` only if the enclave enables `iam_deny_guardrails` reusing Layer 0a's shared organization-parented tags (and also grant `roles/resourcemanager.tagUser` on the shared `tagValues/<id>` resources or via Layer 0a's `iam` variable).
- Google Cloud enforces one scoped Access Policy per folder; deleting a folder also deletes any Access Policy scoped to it.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [enclave_folder](variables.tf#L28) | Target enclave folder configuration. Set `existing_folder_id` to delegate an existing folder, or leave it null to create either an Assured Workloads folder or a standard folder (`compliance_regime = 'COMPLIANCE_REGIME_UNSPECIFIED'`). | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [organization_id](variables.tf#L150) | Numeric Google Cloud organization ID. | <code>string</code> | ✓ |  |
| [billing_account_id](variables.tf#L15) | Optional Cloud Billing account ID (XXXXXX-XXXXXX-XXXXXX) on which additive roles/billing.user handoff bindings are granted to project-creating enclave service accounts. | <code>string</code> |  | <code>null</code> |
| [enclave_service_accounts](variables.tf#L80) | Layer 0b enclave automation service accounts (in `serviceAccount:<email>` format) that receive targeted least-privilege handoff grants. Leave fields null during Phase 1 before enclave Stage 0 or Stage 1 creates them. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [folder_iam_bindings_additive](variables.tf#L113) | Optional extra additive IAM bindings applied to the enclave folder. Avoid roles managed authoritatively by Stage 0 root-folder-config when Stage 0 adopts this folder via existing_folder_id. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [org_handoff_grants](variables.tf#L128) | Fine-grained toggles controlling targeted additive organization and folder handoff IAM bindings for the enclave service accounts. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [quota_project_id](variables.tf#L159) | Optional Google Cloud project ID used as the provider billing_project when running with Application Default Credentials. | <code>string</code> |  | <code>null</code> |
| [scoped_access_policy](variables.tf#L165) | Optional folder-scoped Access Context Manager policy configuration. Creates a policy scoped strictly to the enclave folder (or attaches delegated IAM to an existing numeric policy ID) and grants least-privilege access policy roles without organization-wide roles/accesscontextmanager.policyAdmin. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [assured_workload_name](outputs.tf#L15) | Resource name of the created Assured Workloads workload, or null when adopting an existing folder or creating a standard folder. |  |
| [billing_iam_binding_keys](outputs.tf#L20) | Sorted keys of additive billing account IAM bindings managed for the enclave. |  |
| [enclave_folder_id](outputs.tf#L25) | Fully qualified enclave folder ID (`folders/<id>`) for Layer 0b `assured_workloads.existing_folder_id`. |  |
| [folder_iam_binding_keys](outputs.tf#L30) | Sorted keys of additive folder IAM bindings managed on the enclave folder. |  |
| [org_iam_binding_keys](outputs.tf#L35) | Sorted keys of additive organization IAM handoff bindings managed for the enclave. |  |
| [scoped_access_policy_iam_binding_keys](outputs.tf#L40) | Sorted keys of additive IAM bindings delegated on the enclave scoped Access Policy. |  |
| [scoped_access_policy_id](outputs.tf#L45) | Numeric ID of the enclave scoped Access Context Manager policy (without `accessPolicies/` prefix) for Stage 3 `vpc_sc.access_policy`, or null if disabled. |  |
| [stage0_bootstrap_tfvars](outputs.tf#L50) | Recommended Layer 0b `0-bootstrap` settings referencing this delegated enclave folder. |  |
| [stage3_security_vpc_sc_tfvars](outputs.tf#L71) | Recommended Layer 0b `3-security` `vpc_sc` settings scoped strictly to this enclave folder and its delegated Access Policy. |  |
<!-- END TFDOC -->
