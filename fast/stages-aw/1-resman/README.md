# Resource hierarchy

Stage 1 provisions environment folders (`Int`, `Test`, and `Prod`), tenant projects, and the `Networking` and `Security` folders consumed by downstream stages. Unlike upstream Cloud Foundation Fabric, every folder and project resides beneath the Stage 0 Assured Workloads folder to keep all workloads and audit logs inside the compliance boundary.

<!-- BEGIN TOC -->
- [1 Design overview](#1-design-overview)
- [2 Stage deployment](#2-stage-deployment)
  - [Service account impersonation](#service-account-impersonation)
  - [Lightweight multitenancy](#lightweight-multitenancy)
  - [Team folders](#team-folders)
  - [IAM bindings](#iam-bindings)
  - [IAM Deny guardrails](#iam-deny-guardrails)
  - [Folder organization policies](#folder-organization-policies)
  - [Additional folders](#additional-folders)
- [Variables](#variables)
- [Outputs](#outputs)
<!-- END TOC -->

## 1 Design overview

Placing the entire resource hierarchy inside the Assured Workloads folder ensures every tenant project, host network, and log sink inherits regional data residency and compliance guardrails automatically.

## 2 Stage deployment

Follow the [Detailed Deployment Guide](/docs/ddg.md) for prerequisites and step-by-step deployment commands.

### Service account impersonation

The generated provider configuration impersonates the Stage 1 automation service account. Ensure your active user identity belongs to `gcp-devops` or `gcp-organization-admins`, both of which receive impersonation permissions in Stage 0.

### Lightweight multitenancy

When your organization requires tenant isolation without separate per-tenant FAST pipelines, define lightweight tenants in the `tenants` variable and shared tenant IAM settings in the `tenants_config` variable.

This configuration creates one `Project <tenant> <env>` folder directly under each configured `<Regime> <Env>` environment folder beneath the Assured Workloads folder, with a centrally managed core automation account and state bucket in the Stage 0 automation project and tenant-managed IaC and main projects inside each tenant folder. Downstream stages can provision centralized networking for each tenant while tenant administrators manage their own application projects.

Stage 1 binds default IAM roles across three scopes for each `(env, tenant)` pair:

- Top-level tenant folder (`Project <tenant> <env>`) bindings:
  - `roles/cloudasset.owner`, `roles/compute.xpnAdmin`, `roles/logging.admin`, `roles/owner`, `roles/resourcemanager.folderAdmin`, `roles/resourcemanager.projectCreator`, and `roles/resourcemanager.tagUser` for the core tenant service account (`<prefix>-tn-<env>-<tenant>-prod-0`, which also receives `roles/serviceusage.serviceUsageConsumer` on the Stage 0 automation project and `roles/storage.objectAdmin` on `<prefix>-tn-<env>-<tenant>-0` and `<prefix>-<env>-<tenant>-iac-outputs-0`)
  - `roles/viewer` (plus any custom folder roles in `tenants_config`) for the tenant admin principal and tenant IaC service account (`<prefix>-<env>-<tenant>-iac-0`, which also receives `roles/storage.admin` on `<prefix>-<env>-<tenant>-iac-outputs-0` and `<prefix>-<env>-<tenant>-iac-0`)
  - `roles/browser` for the tenant admin principal unless `tenants_config` grants `roles/browser`
- Tenant IaC core project (`<prefix>-<env>-<tenant>-iac-core-0`) direct bindings (plus `roles/owner` inherited from the parent folder by `<prefix>-tn-<env>-<tenant>-prod-0`):
  - `roles/owner` for the Stage 1 automation service account (`var.automation.service_accounts.resman`)
  - `local.custom_roles.storage_viewer` and `roles/viewer` for the Stage 1 read-only automation service account (`var.automation.service_accounts.resman-r`)
  - `roles/iam.serviceAccountAdmin`, `roles/iam.serviceAccountTokenCreator`, and `roles/iam.workloadIdentityPoolAdmin` for the tenant admin principal
- Tenant main workload project (`<prefix>-<env>-<tenant>-main-0`) direct bindings (plus `roles/owner` inherited from the parent folder by `<prefix>-tn-<env>-<tenant>-prod-0`):
  - `roles/owner` for the Stage 1 automation service account (`var.automation.service_accounts.resman`)
  - `local.custom_roles.storage_viewer` and `roles/viewer` for the Stage 1 read-only automation service account (`var.automation.service_accounts.resman-r`)
  - `roles/iam.serviceAccountAdmin`, `roles/iam.serviceAccountTokenCreator`, and `roles/iam.workloadIdentityPoolAdmin` for the tenant admin principal

Customize the folder role grants through the `tenants_config` variable.

```mermaid
%%{init: {'theme':'base'}}%%
classDiagram
    Assured_Workloads~📁~ -- Common_Services~📁~
    Assured_Workloads~📁~ -- Environments_Env~📁~
    Common_Services~📁~ -- org_iac
    Environments_Env~📁~ -- Tenant_0_folder~📁~
    Environments_Env~📁~ -- Tenant_1_folder~📁~
    Tenant_0_folder~📁~ -- tenant0_iac_core
    Tenant_0_folder~📁~ -- tenant0_main
    Tenant_1_folder~📁~ -- tenant1_iac_core
    Tenant_1_folder~📁~ -- tenant1_main
    class Assured_Workloads~📁~["Assured Workloads folder"] {
    }
    class Common_Services~📁~["&lt;Regime&gt; Common Services"] {
    }
    class org_iac["org_iac (from stage 0)"] {
        - GCS buckets (core tenant states)
        - service accounts (&lt;prefix&gt;-tn-&lt;env&gt;-&lt;tenant&gt;-prod-0)
    }
    class Environments_Env~📁~["&lt;Regime&gt; &lt;Env&gt;"] {
        - IAM bindings()
    }
    class Tenant_0_folder~📁~["Project &lt;ten1&gt; &lt;Env&gt;"] {
        - IAM bindings()
    }
    class tenant0_iac_core["&lt;prefix&gt;-&lt;env&gt;-&lt;ten1&gt;-iac-core-0"] {
        - GCS state and output buckets
        - &lt;prefix&gt;-&lt;env&gt;-&lt;ten1&gt;-iac-0 SA
        - IAM bindings()
    }
    class tenant0_main["&lt;prefix&gt;-&lt;env&gt;-&lt;ten1&gt;-main-0"] {
        - IAM bindings()
    }
    class Tenant_1_folder~📁~["Project &lt;ten2&gt; &lt;Env&gt;"] {
        - IAM bindings()
    }
    class tenant1_iac_core["&lt;prefix&gt;-&lt;env&gt;-&lt;ten2&gt;-iac-core-0"] {
        - GCS state and output buckets
        - &lt;prefix&gt;-&lt;env&gt;-&lt;ten2&gt;-iac-0 SA
        - IAM bindings()
    }
    class tenant1_main["&lt;prefix&gt;-&lt;env&gt;-&lt;ten2&gt;-main-0"] {
        - IAM bindings()
    }
```

Tenant keys must be shorter than 7 characters (`length(k) < 7`, such as `alpha` or `ten1`). The following example configures two tenants named `alpha` and `beta`, generating dedicated provider and `.tfvars` files for each tenant:

```tfvars
tenants = {
  alpha = {
    admin_principal  = "group:team-alpha-admins@example.com"
    descriptive_name = "Alpha Workload Group"
    locations = {
      gcs = "us-east4"
      kms = "us-east4" # Must match gcs region for tenant GCS CMEK
    }
  }
  beta = {
    admin_principal  = "group:team-beta-admins@example.com"
    descriptive_name = "Beta Analytics Group"
    locations = {
      gcs = "us-west1"
      kms = "us-west1" # Must match gcs region for tenant GCS CMEK
    }
  }
}
```

### Team folders

Enable `fast_features.teams = true` in Stage 0 (`fast/stages-aw/0-bootstrap/terraform.tfvars`), re-apply Stage 0, and refresh `0-globals.auto.tfvars.json` in Stage 1 before setting `team_folders` in Stage 1 `terraform.tfvars`. Because Terraform loads `0-globals.auto.tfvars.json` after `terraform.tfvars`, setting `fast_features` inside Stage 1 `terraform.tfvars` is overridden by the Stage 0 export (`teams = false` by default); to override `fast_features` directly in Stage 1 without re-applying Stage 0, place it in a lexically later `*.auto.tfvars` file (such as `z-teams.auto.tfvars`) or pass `-var='fast_features={"envs":true,"teams":true}'`:

```tfvars
# fast/stages-aw/0-bootstrap/terraform.tfvars (or Stage 1 z-teams.auto.tfvars)
fast_features = {
  envs  = true
  teams = true
}
```

Configure `team_folders` in `fast/stages-aw/1-resman/terraform.tfvars` to group workloads by application or business unit under a `Teams` folder branch with dedicated automation service accounts and IAM bindings. Each entry requires `descriptive_name`, `iam_by_principals`, and `impersonation_principals`:

```tfvars
# fast/stages-aw/1-resman/terraform.tfvars
team_folders = {
  alpha = {
    descriptive_name = "Alpha Workload Group"
    iam_by_principals = {
      "group:team-alpha@example.com" = [
        "roles/viewer"
      ]
    }
    impersonation_principals = ["group:team-alpha-admins@example.com"]
  }
  beta = {
    descriptive_name = "Beta Analytics Group"
    iam_by_principals = {
      "group:team-beta@example.com" = [
        "roles/viewer"
      ]
    }
    impersonation_principals = ["group:team-beta-admins@example.com"]
  }
}
```

Applying this configuration provisions the team resources required to delegate folder management to a CI/CD pipeline or team administrator group:

- Team folders (`Alpha Workload Group` and `Beta Analytics Group`, each with `Development` and `Production` subfolders) under the `Teams` folder with `roles/viewer` bound to each team's configured group.
- CMEK-encrypted Cloud Storage state buckets in the automation project that satisfy IL5 encryption requirements.
- Per-team automation service accounts in the automation project with folder and bucket IAM bindings and group impersonation policies.

### IAM bindings

Use `folder_iam.envs` to manage environment folder IAM bindings; the optional `admin` attribute in `envs_folders` is unused and kept only for compatibility. Use the `folder_iam` variable to manage authoritative IAM bindings on top-level folders. For finer-grained adjustments, edit the `iam`, `iam_bindings`, and `iam_bindings_additive` module inputs in the corresponding `branch-*.tf` file following the human-versus-machine principal pattern documented in the [Stage 0 customizations](../0-bootstrap/README.md#3-customizations) section.

When using Secure Source Manager (`type = "ssm"`), Stage 1 repositories inherit `ssm_config.branch_protection` from Stage 0 (disabled by default so newly created empty repositories can accept their initial push; set `ssm_config.branch_protection.enabled = true` in Stage 0 and re-apply Stage 1 after seeding). Because `prod-resman-0` receives only `roles/securesourcemanager.repoCreator` at the project level (never project-wide `repoAdmin`, to isolate Stage 0's `fast-bootstrap` repository), SSM automatically grants `prod-resman-0` `repoAdmin` on each newly created Stage 1 repository; if a first-time `terraform apply` hits a transient `403` during SSM's up-to-2-minute IAM propagation window, re-run `terraform apply` once propagation completes.

See [IAM.md](./IAM.md) for the full list of IAM roles managed by this stage.

### IAM Deny guardrails

Set `iam_deny_guardrails.enabled = true` to attach a consolidated IAM v2 Deny policy (`tenant-baseline-lockdown`) to every tenant folder through the `folder` module. Google Cloud only supports `roles/iam.denyAdmin` and `roles/iam.denyReviewer` at the organization scope and rejects bindings on folders or projects. Bind `roles/iam.denyAdmin` for the Stage 1 automation service account (`resman`) and `roles/iam.denyReviewer` for the read-only plan service account (`resman-r` / `<prefix>-prod-resman-0r`) at the organization scope before enabling these guardrails.

> [!WARNING]
> Operators running Terraform directly with human Application Default Credentials without impersonating the `resman` automation service account must include `principal://goog/subject/<email>` in `iam_deny_guardrails.exception_principals` before applying so they do not lock themselves out of tenant KMS keys, GKE Hub fleets, tagged service accounts, or platform-owned tenant folder actions.

- Leave `iam_deny_guardrails.enabled` at its default value `false` to create zero `google_iam_deny_policy` resources and zero additional IAM bindings on existing deployments.
- Consolidates enabled rules from `kms_key_destruction` (default `true`), `kms_iam_lockdown` (default `true`), `tenant_gke_fleet_registration` (default `true`), `sa_impersonation_lockdown` (default `false`), and `tenant_platform_boundary` (default `false`) into a single multi-rule `tenant-baseline-lockdown` policy per `(env, tenant)` folder, creating zero policies when all five rule toggles are `false`. Google Cloud IAM v2 allows up to 500 deny rules per policy and per resource, so consolidating all five rules into one policy keeps API usage minimal.
- `kms_key_destruction` blocks irreversible key-destruction and key-disable verbs (exempting only `resman`, `tenant-core-sa`, and operator exceptions), while `kms_iam_lockdown` restricts KMS IAM and metadata updates (also exempting environment-scoped automation SAs, `tenant-self-iac-sa`, and folder service agents so CMEK automation keeps working).
- Enabling `sa_impersonation_lockdown = true` requires `sa_impersonation_tag` with a namespaced tag key and value so `resource.matchTag` scopes `actAs`, token minting, key creation, and IAM blocks to tagged service accounts without locking out tenant workloads; folder service agents and `tenant-self-iac-sa` are exempted automatically.
- Set `tenant_platform_boundary = true` to block platform-owned actions under tenant folders even when principals inherit `roles/owner`, `roles/editor`, or out-of-band grants. This opt-in rule denies Service Usage enablement, disablement, and consumer policy updates (closing the gap for APIs ungoverned by `gcp.restrictServiceUsage`), Resource Manager project and folder lifecycle mutations, folder IAM changes, deletion lien updates, and project billing linkage (`cloudresourcemanager.googleapis.com/projects.createBillingAssignment` and `projects.deleteBillingAssignment`, because `cloudbilling.googleapis.com` permissions are not supported by IAM Deny v2), Network Connectivity Center hub, spoke, and group mutations, Organization Policy v1 and v2 mutations (`orgpolicy.googleapis.com/policies.*` and `policy.set`), and Workload Identity Pool, Provider, and Provider Key management. Project-level `projects.setIamPolicy` remains allowed so tenant workloads can manage delegated project IAM; note that enabling this rule overrides `roles/iam.workloadIdentityPoolAdmin` on lightweight tenant projects unless the caller is exempted.
- `tenant_platform_boundary` automatically exempts platform automation service accounts (`resman`, `tenant-core-sa`, `networking`, `security`, and environment-matched `project-factory` apply service accounts), the tenant folder `ServiceAgent` principal set, and operator exceptions, while intentionally excluding `tenant-self-iac-sa` and read-only plan service accounts. When deploying Stage 4 (`4-tenant-factory`) or another platform runner beneath Stage 1 tenant folders, add its IAM v2 principal (`principal://iam.googleapis.com/projects/-/serviceAccounts/<email>`) to `platform_boundary_exception_principals` so it can manage projects, APIs, and billing linkage without being exempted from `kms_key_destruction` or other rules.
- Provide break-glass IAM v2 identifiers (`principal://` or `principalSet://`) in `exception_principals`, environment-scoped `env_exception_principals` maps, or `platform_boundary_exception_principals`; all non-prod environments (`Dev`, `Int`, `Test`) map to non-prod automation SAs and `Prod` maps strictly to production automation SAs.
- When `iam_deny_guardrails.enabled` is `true`, Stage 1 binds `roles/resourcemanager.tagViewer` for `networking-r` (`<prefix>-prod-resman-net-0r`) on the `Networking` folder so Stage 2 read-only plans can inspect NGFW bootstrap tags. Because Google Cloud restricts `roles/iam.denyAdmin` and `roles/iam.denyReviewer` to the organization scope rather than folders or projects, bind `roles/iam.denyReviewer` at the organization level for split read-only CI/CD `plan` service accounts (`resman-r` / `<prefix>-prod-resman-0r`, `networking-r` / `<prefix>-prod-resman-net-0r`, and `security-r` / `<prefix>-prod-resman-sec-0r`) alongside the organization-level `roles/iam.denyAdmin` prerequisites for the apply service accounts.
- The Google Cloud IAM v2 API (`iam.googleapis.com`) enforces a default quota of 5 Read requests per minute and 5 Write requests per minute per quota project. On enclaves with more than 4 tenant-environment folders, pass `-parallelism=1` to `terraform plan` and `terraform apply` or request an IAM v2 quota increase on the `<prefix>-prod-iac-core-0` automation project.

### Folder organization policies

Attach organization policy guardrail packs, such as tenant `gcp.restrictServiceUsage` subsets or the packs under [`fast/assets/org-policy-packs/`](../../assets/org-policy-packs/README.md), directly to Stage 1 environment and tenant folders. Both factories are disabled by default and plan zero policy resources until you set a path or an inline map.

- `factories_config.folder_org_policies.envs` points to a base directory with one subdirectory per environment folder, named after the lowercased `envs_folders` key, such as `prod/`.
- `factories_config.folder_org_policies.tenants` points to a base directory with one subdirectory per tenant folder, named after the lowercased `<env>-<tenant>` key, such as `prod-app/`, matching the tenant project factory naming.
- `tenants.<key>.org_policies` sets inline policies on every environment folder of that tenant. When the same constraint appears in both, the inline entry wins because `modules/folder` merges factory YAML first and inline policies second.

Each subdirectory holds `*.yaml` files in the [`modules/folder` org policy format](../../../modules/folder/README.md), including `dry_run:` keys for dry-run policies. A subdirectory that is missing leaves that folder unchanged.

```tfvars
factories_config = {
  folder_org_policies = {
    envs    = "data/folder-org-policies/envs"    # envs/prod/*.yaml
    tenants = "data/folder-org-policies/tenants" # tenants/prod-app/*.yaml
  }
}
```

Stage 1 fails the plan in these cases so that a typo never silently skips a guardrail and no file overrides an Assured Workloads control:

- A base path is empty or contains no `<folder-key>/*.yaml` file.
- Any `*.yaml` or `*.yml` file sits outside `<folder-key>/*.yaml`, such as a top-level file, a nested subdirectory file, or a `.yml` file.
- A factory file fails YAML parsing, contains only comments, decodes to a non-mapping value, sets a non-object constraint value, or sets a non-list `rules` attribute.
- A subdirectory does not match an existing environment or `<env>-<tenant>` folder key.
- A factory file or inline map sets an Assured Workloads internal regulatory constraint (`compute.disableInstanceDataAccessApis`, `pubsub.managed.disableSubscriptionMessageTransforms`, `pubsub.managed.disableTopicMessageTransforms`, `spanner.disableMultiRegionInstanceIfNoLocationSelected`, `sql.restrictNoncompliantDiagnosticDataAccess`, or `sql.restrictNoncompliantResourceCreation`), which Google Cloud configures during onboarding and documents as not to be modified, or the organization-only `resourcemanager.accessBoundaries` constraint.
- A rule value or condition expression in a factory file or inline map still contains a `<UPPER_CASE>` placeholder, such as `<ORGANIZATION_ID>` from a copied pack.
- A `dry_run:` key targets a constraint that does not support dry-run mode. Only custom constraints, managed constraints, `gcp.restrictServiceUsage`, `gcp.restrictEndpointUsage`, `gcp.restrictTLSVersion`, and `gcp.restrictTLSCipherSuites` support it.

Review inheritance and permissions before you enable the factories:

- A live list policy with `inherit_from_parent: false` on an environment folder narrows every tenant folder below it that does not set its own policy for that constraint.
- Assured Workloads reports any child `gcp.restrictServiceUsage` or `gcp.resourceLocations` value outside the regime allowlist on the Assured Workloads folder as a violation, so keep child lists as subsets.
- Stage 0 appends the alphanumeric characters of a non-empty `var.prefix` to `custom.*` constraint names via `modules/organization-se`, whereas Stage 1 `modules/folder` does not, so include that Stage 0 prefix suffix on `custom.*` keys in Stage 1 YAML files.
- Stage 0 keeps owning policies on the Assured Workloads folder; these factories target only the environment and tenant folders that Stage 1 creates beneath it.
- The factories are folder-scoped and apply regardless of `deploy_org_resources`. Google Cloud grants `roles/orgpolicy.policyAdmin` only at the organization scope, so when `deploy_org_resources.iam` is `false`, provide that grant to the Stage 1 service account through the [layer 0a handoff grants](../../../docs/multi-enclave.md#required-layer-0a--out-of-band-handoff-grants).
- The `tenant_platform_boundary` IAM Deny rule exempts the Stage 1 service account, so Stage 1 keeps managing these policies while tenant principals cannot change them.
- `module.tenant-self-iac-projects` binds `parent = module.tenant-top-folders[each.key].id` without waiting on `organization_policies_ids` and enables its 24 Stage 1 automation APIs unconditionally, so attaching a live narrowed `gcp.restrictServiceUsage` pack to a tenant folder can race or fail Stage 1 apply if any of those APIs is omitted; retain the required Stage 1 automation APIs or stage the policy in dry-run mode first.
- Neither `branch-envs.tf` nor `branch-tenants.tf` passes `var.context.condition_vars` to `modules/folder`, so `${name}` template placeholders in Stage 1 folder YAML files or inline `org_policies` fail `templatestring()`.

### Additional folders

Clone an existing `branch-*.tf` file and update its module names and folder identifiers to add a new top-level hierarchy branch, such as shared GKE clusters.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [alert_email](variables.tf#L19) | Email to receive log alerts. | <code>string</code> | ✓ |  |
| [automation](variables.tf#L35) | Automation resources created by the bootstrap stage. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [billing_account](variables.tf#L71) | Billing account id. If billing account is not part of the same org set `is_org_level` to `false`. To disable handling of billing IAM roles set `no_iam` to `true`. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [common_services_folder](variables.tf#L194) | Common services folder where non-tenant related resources should be kept. | <code>string</code> | ✓ |  |
| [envs_folders](variables.tf#L227) | List of environments to be created for projects to go into. The optional admin attribute is unused and kept for compatibility; manage environment folder IAM via folder_iam.envs. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> | ✓ |  |
| [organization](variables.tf#L389) | Organization details. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [prefix](variables.tf#L405) | Prefix used for resources that need unique names. Use 7 characters or less. | <code>string</code> | ✓ |  |
| [regime_mapping](variables.tf#L416) | Mapping of compliance regime names to short codes. | <code>map&#40;string&#41;</code> | ✓ |  |
| [regions](variables.tf#L421) | Region definitions. Inherited from 0-bootstrap outputs. Must be specified in bootstrap terraform.tfvars. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [assured_workloads](variables.tf#L24) | Configuration for Assured Workloads. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [billing_override](variables.tf#L82) | Optional billing override configuration. If set, disables service account impersonation for project billing linkage and runs under the user account using the specified quota projects. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [cicd_repositories](variables.tf#L91) | CI/CD repository configuration. Identity providers reference keys in the `automation.federated_identity_providers` variable. Set to null to disable, or set individual repositories to null if not needed. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [custom_roles](variables.tf#L199) | Custom roles defined at the org level, in key => id format. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [deploy_org_resources](variables.tf#L211) | Granular control over the deployment of organization-level resources. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [factories_config](variables.tf#L234) | Configuration for the resource factories or external data. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [fast_features](variables.tf#L271) | Selective control for top-level FAST features. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [folder_iam](variables.tf#L287) | Authoritative IAM for top-level folders. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [force_destroy](variables.tf#L304) | Toggles force_destroy for GCS buckets. | <code>bool</code> |  | <code>false</code> |
| [groups](variables.tf#L310) | Group names or IAM-format principals to grant organization-level permissions. If just the name is provided, the 'group:' principal and organization domain are interpolated. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [iam_deny_guardrails](variables.tf#L325) | Opt-in IAM v2 Deny baseline guardrails applied to tenant folders. Requires roles/iam.denyAdmin for apply and roles/iam.denyReviewer for read-only plan bound at the organization scope rather than on folders or projects. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [kms_protection_level](variables.tf#L381) | KMS protection level. | <code>string</code> |  | <code>null</code> |
| [outputs_location](variables.tf#L399) | Enable writing provider, tfvars and CI/CD workflow files to local filesystem. Leave null to disable. | <code>string</code> |  | <code>null</code> |
| [team_folders](variables.tf#L430) | Team folders to be created. Format is described in a code comment. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>null</code> |
| [tenants](variables.tf#L475) | Lightweight tenant definitions. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [tenants_config](variables.tf#L528) | Lightweight tenants shared configuration. Roles will be assigned to tenant admin group and service accounts. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [cicd_repositories](outputs.tf#L419) | WIF configuration for CI/CD repositories. |  |
| [dataplatform](outputs.tf#L433) | Data for the Data Platform stage. |  |
| [envs](outputs.tf#L449) | Environments folders created for the tenants. |  |
| [gcve](outputs.tf#L454) | Data for the GCVE stage. |  |
| [gke_multitenant](outputs.tf#L475) | Data for the GKE multitenant stage. |  |
| [networking](outputs.tf#L496) | Data for the networking stage. |  |
| [project_factories](outputs.tf#L505) | Data for the project factories stage. |  |
| [providers](outputs.tf#L520) | Terraform provider files for this stage and dependent stages. | ✓ |
| [sandbox](outputs.tf#L527) | Data for the sandbox stage. |  |
| [security](outputs.tf#L541) | Data for the security stage. |  |
| [team_cicd_repositories](outputs.tf#L551) | WIF configuration for Team CI/CD repositories. |  |
| [teams](outputs.tf#L565) | Data for the teams stage. |  |
| [tfvars](outputs.tf#L577) | Terraform variable files for the following stages. | ✓ |
<!-- END TFDOC -->
