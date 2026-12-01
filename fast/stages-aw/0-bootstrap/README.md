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
  - [Log sinks](#log-sinks)
    - [Tiered SIEM export](#tiered-siem-export)
  - [Naming convention](#naming-convention)
  - [Pre-created resources](#pre-created-resources)
  - [Federated identity providers](#federated-identity-providers)
  - [CI/CD repositories](#cicd-repositories)
  - [Platform tags and IAM Deny guardrails](#platform-tags-and-iam-deny-guardrails)
  - [Guardrail pipeline identity](#guardrail-pipeline-identity)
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
- Stage 0 normalizes `assured_workloads.location` to lowercase before calling the Assured Workloads API and exporting `0-bootstrap.auto.tfvars.json`.

### User groups

User groups decouple human operational permissions from the stages where individual resources are created. For example, the networking group receives organization-level roles such as Shared VPC Admin and Cloud Asset Viewer in Stage 0 and folder-level roles in Stage 1.

Stage 0 standardizes the initial group keys on the [Google Cloud Enterprise Setup Checklist](https://cloud.google.com/docs/enterprise/setup-checklist) to simplify adoption. You can map custom group names or add groups as described in [Customizations](#3-customizations).

### Organization IAM

The [Stage 1 resource management](../1-resman) service account grants targeted organization-level permissions required by downstream network, security, and billing workflows.

To avoid granting full Organization Admin privileges, Stage 0 defines a custom role scoped to setting organization IAM policies and binds it through a [delegated role grant](https://cloud.google.com/iam/docs/setting-limits-on-granting-roles) limited to an explicit allowlist of roles. Because both Stage 0 and Stage 1 manage bindings for those delegated roles, Stage 0 configures them as additive bindings so neither stage overwrites the other during `terraform apply`.

See [IAM.md](./IAM.md) for the full list of IAM roles managed by this stage.

### Organization policies

Deploying organization policies during Stage 0 enforces location restrictions, default network removal, and IAM guardrails before downstream projects exist.

`organization.tf` merges YAML constraint definitions from `factories_config.org_policy` (when set), `data/org-policies/*_policy.yaml`, and templated `data/custom-org-policies/*_policy.yaml` in that order, so any constraint key defined in `data/custom-org-policies/` overrides the same key in `data/org-policies/` or `factories_config.org_policy`:

- `org_policies_config.constraints.allowed_policy_member_domains` appends customer IDs to `iam.allowedPolicyMemberDomains` in `data/custom-org-policies/platform_policy.yaml`.
- `org_policies_config.constraints.allowed_vpc_peering_producers` populates `compute.restrictVpcPeering` in `data/custom-org-policies/networking_policy.yaml`.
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

Set `type` to `github`, `gitlab`, or `sourcerepo`. For external repositories, `branch` scopes Workload Identity Federation impersonation of the `-1` apply service account to that branch; leaving `branch` set to `null` grants no Workload Identity Federation binding on the apply service account while still allowing pull-request plans through the `-1r` read-only account. Applying Stage 0 writes pre-configured workflow files that authenticate via Workload Identity Federation using a dedicated CI/CD service account per repository.

Complete the repository setup manually after `terraform apply`:

- Create a central modules repository populated with the repository `modules/` directory and configure read access for CI/CD runners:
  - On GitHub, generate an SSH key pair, register the public key as a [deploy key](https://docs.github.com/en/developers/overview/managing-deploy-keys#deploy-keys) on the modules repository, and store the private key in a `CICD_MODULES_KEY` secret in each stage repository.
  - On GitLab, Base64-encode the SSH private key before storing it in `CICD_MODULES_KEY` so runner log masking applies.
  - On Cloud Source Repositories, grant `roles/source.reader` to each CI/CD service account.
- Create one repository per stage populated with that stage's Terraform files and rewrite relative module `source` paths (`source\s*= "../../../modules/([^"]+)"`) to reference your versioned modules repository:
  - For GitHub, use `source = "git@github.com:my-org/fast-modules.git//$1?ref=v1.0"`.
  - For GitLab, use `source = "git::ssh://git@gitlab.com/my-org/fast-modules.git//$1?ref=v1.0"`.
  - For Cloud Source Repositories, use `source = "git::https://source.developers.google.com/p/my-project/r/my-repository//$1?ref=v1.0"` after configuring the `gcloud.sh` credential helper as documented in the [Cloud Source Repositories remote setup guide](https://cloud.google.com/source-repositories/docs/adding-repositories-as-remotes#add_the_repository_as_a_remote).
- Copy each generated workflow file from the Stage 0 outputs bucket or local `outputs_location` directory into `.github/workflows/` for GitHub, `.gitlab-ci.yml` for GitLab, or `.cloudbuild/workflow.yaml` for Cloud Build.

### Platform tags and IAM Deny guardrails

Set `iam_deny_guardrails.enabled = true` to create an organization-level Secure Tag taxonomy (`scope=platform` and `iac-bucket-lockdown=protected`) and attach a consolidated IAM v2 Deny policy (`platform-baseline-lockdown`) protecting Stage 0 logging, SIEM Pub/Sub exports, Secret Manager secrets, Terraform state and output buckets, and platform service accounts. Google Cloud only supports `roles/iam.denyAdmin` and `roles/iam.denyReviewer` at the organization scope and rejects bindings on folders or projects. Bind `roles/iam.denyAdmin` for the apply service accounts and `roles/iam.denyReviewer` for the read-only plan service accounts at the organization scope before enabling these guardrails, or set `iam_deny_guardrails.provision_org_iam_roles = true` while `deploy_org_resources.iam = true` to provision those organization-level bindings automatically.

> [!WARNING]
> Operators running Terraform directly with human Application Default Credentials without impersonating the `bootstrap-0` automation service account and without `bootstrap_user` set must include `principal://goog/subject/<email>` in `iam_deny_guardrails.exception_principals` before applying so they do not lock themselves out of Stage 0 state buckets, logging sinks, SIEM Pub/Sub topics, or platform service accounts.

- Leave `iam_deny_guardrails.enabled` at its default value `false` to create zero Secure Tags, zero tag bindings, zero `google_iam_deny_policy` resources, and zero organization-level deny IAM bindings on existing deployments, returning `null` from `output.platform_tags`.
- When `enabled = true`, `deploy_org_resources.iam = true`, and `create_tags = true`, Stage 0 creates the organization-level `scope=platform` and `iac-bucket-lockdown=protected` Secure Tags (with customizable short names under `iam_deny_guardrails.tags`), attaches `scope=platform` to Stage 0 platform projects (`automation-project`, `log-export-project`, and `monitoring-project` or `billing-export-project` when created), and attaches `iac-bucket-lockdown=protected` to Stage 0 GCS buckets (`automation-tf-bootstrap-gcs`, `automation-tf-resman-gcs`, and `automation-tf-output-gcs`) through regional `google_tags_location_tag_binding` resources.
- In multi-enclave deployments where `deploy_org_resources.iam = false`, Stage 0 skips creating organization-level tag keys, tag values, and organization IAM role bindings. Pass `tags.existing_scope_platform_value_id` and `tags.existing_bucket_lockdown_value_id` from the organization root `platform_tags` output to bind the shared organization tags to enclave projects and buckets while keeping the deny policy attached at `attachment_scope = "folder"` (`local.assured_workload_folder`).
- Set `attachment_scope = "organization"` only when `deploy_org_resources.iam = true` to attach `platform-baseline-lockdown` to `organizations/<organization.id>` instead of the Assured Workloads folder.
- Consolidates enabled rules from `platform_logging_protection` (default `true`, NIST SP 800-53 AU-9), `platform_siem_pubsub_protection` (default `true`, including `pubsub.googleapis.com/topics.attachSubscription`), `platform_secret_protection` (default `true`, including `secretmanager.googleapis.com/versions.access`), `tfstate_bucket_lockdown` (default `true`), and `platform_sa_impersonation_lockdown` (default `false`) into one `google_iam_deny_policy` resource, creating zero policies when all five rule toggles are `false`.
- Enabling `tfstate_bucket_lockdown` protects `automation-tf-output-gcs` alongside the Stage 0 and Stage 1 state buckets, exempting `bootstrap-0`, `bootstrap-0r`, `resman-0`, `resman-0r`, Stage 0 CI/CD service accounts, `bootstrap_user` when set, and the automation project service agent set. Add downstream stage service accounts (such as Stage 2 networking, Stage 3 security, and Stage 4 tenant factory identities) to `state_bucket_exception_principals` or `exception_principals` so those stages can read `outputs-0`.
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

### Guardrail pipeline identity

Set `guardrail_pipeline.enabled = true` to run organization policies, custom constraints, IAM Deny policies, and Secure Tags from a separate pipeline under dedicated identities instead of the broad `bootstrap-0` service account. The feature is opt-in: the default `enabled = false` creates no resources and leaves the Stage 0 plan unchanged.

When enabled, Stage 0 creates the following in `iac-core-0`:

- The `<prefix>-<env>-policy-0` apply and `<prefix>-<env>-policy-0r` read-only plan service accounts through `modules/iam-service-account`, each with `roles/serviceusage.serviceUsageConsumer` on `iac-core-0`.
- The `<prefix>-<env>-iac-core-policy-0` state bucket, encrypted with the Stage 0 GCS CMEK key, versioned, and locked down like the other Stage 0 state buckets: legacy object convenience roles are cleared, `policy-0` holds `roles/storage.objectAdmin`, and `policy-0r` holds `roles/storage.objectViewer` and `roles/storage.legacyBucketReader`.
- The `0-policy-providers.tf` and `0-policy-r-providers.tf` provider files in the outputs bucket (and `outputs_location` when set), with a GCS backend on the new bucket. The `guardrail_pipeline` output lists the service accounts, bucket, and provider file names.

Organization grants follow least privilege and apply only while `deploy_org_resources.iam = true`:

| Service account | Organization roles |
|---|---|
| `policy-0` | `roles/orgpolicy.policyAdmin` (includes custom constraint management), `roles/resourcemanager.organizationViewer`, `roles/resourcemanager.tagAdmin` and `roles/resourcemanager.tagUser` when `manage_tags = true`, `roles/iam.denyAdmin` when `manage_iam_deny = true` |
| `policy-0r` | `roles/orgpolicy.policyViewer`, `roles/resourcemanager.organizationViewer`, `roles/resourcemanager.tagViewer` when `manage_tags = true`, `roles/iam.denyReviewer` when `manage_iam_deny = true` |

- Stage 0 binds `roles/iam.denyAdmin` and `roles/iam.denyReviewer` only together with the existing organization deny roles, which requires `iam_deny_guardrails.enabled = true` and `iam_deny_guardrails.provision_org_iam_roles = true`.
- In folder mode (`deploy_org_resources.iam = false`), Stage 0 still creates the service accounts and bucket but grants no organization roles, because `roles/orgpolicy.policyAdmin`, `roles/iam.denyAdmin`, and `roles/iam.denyReviewer` cannot be bound on folders. An organization administrator grants the roles listed in `output.guardrail_pipeline.org_role_prerequisites` out of band before the pipeline runs.
- This feature does not remove or narrow any `bootstrap-0` permission. Migrate guardrail resources to the new pipeline first, then narrow `bootstrap-0` in a later change.
- Stage 0 writes `policy-0` and `policy-0r` under the `policy` and `policy-r` keys of `automation.service_accounts` in `0-bootstrap.auto.tfvars.json`, so the 3-security `sa_lockdown.sh` script disables them and `validation.sh` checks them like the `bootstrap` and `resman` pairs. Run `./sa_lockdown.sh --enable --sa "policy,policy-r"` before the next guardrail pipeline run. The `policy-1` and `policy-1r` CI/CD service accounts stay enabled like the other Stage 0 CI/CD accounts.

Stage 0 also hardens the new identities against the existing automation principals:

- The policy service accounts join the `gcp-devops` impersonation and `resman-0` service account admin exclusions on `iac-core-0`.
- The policy state bucket joins the buckets excluded from the conditional `roles/storage.admin` grant of `resman-0`.
- With `iam_deny_guardrails.enabled = true`, the policy state bucket receives the `iac-bucket-lockdown=protected` tag, and the policy service accounts join the state bucket and service account impersonation deny exceptions. They are not exempt from the platform logging, SIEM Pub/Sub, or Secret Manager rules.

Set `cicd_repository` to generate a CI/CD workflow for the guardrail repository through an existing `github` or `gitlab` entry in `federated_identity_providers`. Stage 0 then creates the `policy-1` and `policy-1r` CI/CD service accounts and writes `workflows/policy-workflow.yaml`, following the same plan and apply split as `cicd_repositories`: `policy-1` impersonates `policy-0` only from `branch`, while `policy-1r` impersonates `policy-0r` from any ref of the repository. Restrict the federated provider with an `attribute_condition` on the repository owner, and on GitLab add `assertion.ref_protected == "true"` when every pipeline run must come from a protected branch. When `platform_sa_impersonation_lockdown = true`, add the Workload Identity Federation principal set of the guardrail repository to `iam_deny_guardrails.sa_impersonation_exception_principals`, as for the other Stage 0 repositories.

```hcl
guardrail_pipeline = {
  enabled = true
  cicd_repository = {
    branch            = "main"
    identity_provider = "github-public-sample"
    name              = "my-gh-org/fast-guardrails"
    type              = "github"
  }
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
| [billing_account](variables.tf#L46) | Billing account id. If billing account is not part of the same org set `is_org_level` to `false`. To disable handling of billing IAM roles set `no_iam` to `true`. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [bootstrap_project](variables.tf#L94) | Bootstrap project ID. | <code>string</code> | ✓ |  |
| [organization](variables.tf#L690) | Organization details. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [prefix](variables.tf#L705) | Prefix used for resources that need unique names. Use 7 characters or less. | <code>string</code> | ✓ |  |
| [assured_workloads](variables.tf#L22) | Configuration for Assured Workloads. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#8230;&#125;</code> |
| [billing_budget_amount](variables.tf#L56) | Optional Budget configuration for the AW folder. Includes amount and optional threshold rules (defaults to 0.5, 0.75, 0.9). If null, no budget will be created. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [billing_kms_key](variables.tf#L65) | Optional Cloud KMS CryptoKey ID for the billing export BigQuery dataset. Defaults to the Stage 0 logging KMS key in regions.primary. | <code>string</code> |  | <code>null</code> |
| [billing_override](variables.tf#L85) | Optional billing override configuration. If set, disables service account impersonation for project billing linkage and runs under the user account using the specified quota projects. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [bootstrap_user](variables.tf#L99) | Email of the nominal user running this stage for the first time. | <code>string</code> |  | <code>null</code> |
| [cicd_repositories](variables.tf#L105) | CI/CD repository configuration. Identity providers reference keys in the `federated_identity_providers` variable. Set to null to disable, or set individual repositories to null if not needed. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [custom_roles](variables.tf#L172) | Map of role names => list of permissions to additionally create at the organization level. | <code>map&#40;list&#40;string&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [deploy_org_resources](variables.tf#L179) | Selective control for deploying organization-level resources. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [enable_tenant_sod_roles](variables.tf#L194) | Create optional organization-level separation-of-duties custom roles for tenant operations from data/custom-roles-sod when deploy_org_resources.custom_roles is true. | <code>bool</code> |  | <code>false</code> |
| [env](variables.tf#L201) | Short environment identifier combined with prefix for globally unique resource names. | <code>string</code> |  | <code>&#34;prod&#34;</code> |
| [essential_contacts](variables.tf#L212) | Email or map of emails to notification category lists used for essential contacts, unset if null or empty. | <code>any</code> |  | <code>&#123;&#125;</code> |
| [existing_custom_roles](variables.tf#L226) | Pre-existing organization custom role IDs in key => organizations/<id>/roles/<role_id> format passed through when deploy_org_resources.custom_roles is false. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#125;</code> |
| [factories_config](variables.tf#L249) | Configuration for the resource factories or external data. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [fast_features](variables.tf#L261) | Selective control for top-level FAST features. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [federated_identity_providers](variables.tf#L276) | Workload Identity Federation providers. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [force_destroy](variables.tf#L310) | Toggles force_destroy for GCS buckets. | <code>bool</code> |  | <code>false</code> |
| [groups](variables.tf#L316) | Group names or IAM-format principals to grant organization-level permissions. If just the name is provided, the 'group:' principal and organization domain are interpolated. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [guardrail_pipeline](variables.tf#L332) | Opt-in dedicated guardrail pipeline identity. When enabled, Stage 0 creates the policy-0 apply and policy-0r plan service accounts, a CMEK state bucket, and provider files for a separate org policy, custom constraint, IAM Deny, and Secure Tag pipeline. Organization-level grants apply only when deploy_org_resources.iam is true. Set cicd_repository to generate a CI/CD workflow through an existing github or gitlab federated_identity_providers entry. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [iam](variables.tf#L378) | Organization-level custom IAM settings in role => [principal] format. | <code>map&#40;list&#40;string&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [iam_bindings_additive](variables.tf#L385) | Organization-level custom additive IAM bindings. Keys are arbitrary. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [iam_by_principals](variables.tf#L400) | Authoritative IAM binding in {PRINCIPAL => [ROLES]} format. Principals need to be statically defined to avoid cycle errors. Merged internally with the `iam` variable. | <code>map&#40;list&#40;string&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [iam_deny_guardrails](variables.tf#L407) | Opt-in platform Secure Tag taxonomy and IAM v2 Deny guardrails protecting Stage 0 logging, SIEM Pub/Sub, Secret Manager, state buckets, and platform service accounts. Requires roles/iam.denyAdmin for apply and roles/iam.denyReviewer for read-only plan bound at the organization scope rather than on folders or projects, plus roles/resourcemanager.tagAdmin and roles/resourcemanager.tagUser for tag management. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [kms_protection_level](variables.tf#L540) | KMS protection level. | <code>string</code> |  | <code>null</code> |
| [locations](variables.tf#L551) | Optional locations for GCS, BigQuery, and logging buckets created here. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [log_sinks](variables.tf#L567) | Org-level log sinks, in name => {type, filter, exclusions, subscriptions} format. Valid types: 'logging' (routes to Cloud Logging bucket with 365-day default retention), 'pubsub' (routes to Pub/Sub topic with 7-day default retention; requires an active consumer to avoid log loss), 'storage' (routes to GCS bucket), 'bigquery' (routes to BigQuery dataset). | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#8230;&#125;</code> |
| [logging_bucket_retention](variables.tf#L634) | Retention period (in days) for the Cloud Logging buckets created for organization log exports. | <code>number</code> |  | <code>365</code> |
| [logging_kms_key](variables.tf#L640) | value of the KMS key used for logging. | <code>string</code> |  | <code>null</code> |
| [monitoring_project](variables.tf#L646) | Optional central Cloud Monitoring scoping project configuration. Set to null to disable. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [org_policies_config](variables.tf#L672) | Organization policies customization. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [outputs_location](variables.tf#L699) | Enable writing provider, tfvars and CI/CD workflow files to local filesystem. Leave null to disable. | <code>string</code> |  | <code>null</code> |
| [project_deletion_policies](variables.tf#L714) | Deletion policy of each Stage 0 project. Use ABANDON for projects that you create outside Terraform and import, so terraform destroy leaves them in place. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [project_parent_ids](variables.tf#L733) | Optional parents for projects created here in folders/nnnnnnn format. Null values will use the organization as parent. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [regime_mapping](variables.tf#L745) | Mapping of compliance regime names to short codes. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#8230;&#125;</code> |
| [regions](variables.tf#L778) | Region definitions. Must be specified in terraform.tfvars. Example: us-east4 for FedRAMP High compliance. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#8230;&#125;</code> |
| [siem_export](variables.tf#L789) | Optional multi-tier, multi-region Pub/Sub SIEM log export configuration. Set to null to disable. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [workforce_identity_pool](variables.tf#L900) | Workforce Identity Federation pool configuration. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [alert_email](outputs.tf#L161) | Email to receive log alerts. |  |
| [assured_workload](outputs.tf#L166) | Assured Workload folder for the deployment. |  |
| [automation](outputs.tf#L171) | Automation resources. |  |
| [billing_dataset](outputs.tf#L176) | BigQuery dataset prepared for billing export. |  |
| [cicd_repositories](outputs.tf#L181) | CI/CD repository configurations. |  |
| [common_services_folder](outputs.tf#L193) | Common services folder where non-tenant related resources should be kept. |  |
| [custom_roles](outputs.tf#L198) | Organization-level custom roles. |  |
| [guardrail_pipeline](outputs.tf#L203) | Guardrail pipeline service accounts, state bucket, provider file names, and organization role prerequisites, or null when disabled. |  |
| [kms_protection_level](outputs.tf#L208) | KMS protection level. |  |
| [monitoring](outputs.tf#L213) | Central Cloud Monitoring scoping project details, or null when disabled. |  |
| [monitoring_project_id](outputs.tf#L218) | Central Cloud Monitoring scoping project ID, or null when disabled. |  |
| [outputs_bucket](outputs.tf#L223) | GCS bucket where generated output files are stored. |  |
| [platform_tags](outputs.tf#L228) | Platform Secure Tag key and value IDs when iam_deny_guardrails is enabled, or null when disabled. |  |
| [project_ids](outputs.tf#L252) | Projects created by this stage. |  |
| [providers](outputs.tf#L263) | Terraform provider files for this stage and dependent stages. | ✓ |
| [service_accounts](outputs.tf#L270) | Automation service accounts created by this stage. |  |
| [siem_export](outputs.tf#L278) | Tiered regional SIEM Pub/Sub topic and subscription IDs. |  |
| [tfvars](outputs.tf#L298) | Terraform variable files for the following stages. | ✓ |
| [workforce_identity_pool](outputs.tf#L304) | Workforce Identity Federation pool. |  |
| [workload_identity_pool](outputs.tf#L313) | Workload Identity Federation pool and providers. |  |
<!-- END TFDOC -->
