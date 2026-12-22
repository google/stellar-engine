# **Stellar Engine**

Cloud Foundation Fabric Detailed Deployment Guide

| **Created:**             | June 04, 2023 |
| :----------------------- | :------------ |
| **Updated:**             | December 02, 2026 |
| **Version:**             | v8.0.0        |
| **Most recent changes:** | [CHANGELOG.md](../CHANGELOG.md) |

## Introduction

### Stellar Engine

Stellar Engine is a project aimed at providing Infrastructure as Code (IaC) for
Google Cloud Platform (GCP) customers who need to create a landing zone
environment with the Assured Workload overlays. The project has been confirmed
to work with (DISA) Impact Level 5 (IL5), Impact Level 4 (IL4), and FedRAMP
High, but will function as a starting point for any other Assured Workloads
overlay. In addition to the IaC, there is documentation available for the
IL5, FedRAMP High, and FedRAMP Moderate compliance regimes that provides a mapping of National
Institute of Standards and Technology (NIST) 800-53r5 controls to enable
projects that leverage the Stellar Engine codebase to accelerate the speed at
which an Authorization to Operate (ATO) can be attained. These responses are
provided purely as examples, and should be reviewed in depth after the Stellar
Engine deployment process. Many of the controls are handled via IaC, so any
deviations from the outlined systems should be cross-checked with the control
responses.

### Instructions

**_Note: Please make a copy of this deployment guide before filling out the
variable section below._**

After completing the **Variables** section below, you may proceed to each stage
and complete the steps listed in that section. After filling out these
variables, commands will be updated to reflect your specific environment making
it easy to copy and paste.

The deployment process is broken up into stages. During each stage, certain
variables are required to be added to the **`terraform.tfvars`** file. Upon
completion of a stage, the Terraform code will write out a **`<stage-name>.auto.tfvars.json`** file to the Google Cloud Storage
(GCS) bucket created in the initial **0-bootstrap stage**. Subsequent stages
will use the **gcloud** command line interface (CLI) to copy the files into the
new stage folder, as well as a provider file that impersonates a stage-specific
service account.

> [!NOTE]
> This guide describes a fresh deployment of Stages 0 through 3 plus the
> optional Stage 4 tenant factory. Before re-applying any stage on an existing
> deployment, review the v8.0.0 breaking changes in
> [upgrade-v8.md](upgrades/upgrade-v8.md) and [CHANGELOG.md](../CHANGELOG.md). For example, Stage 3 keys that omit
> `locations` now default to `regions.primary`, and Stage 2b now honors
> `kms_protection_level` for the VDSS key.

### Conventions

- Code to be executed in a bash-like environment has the following form:
  - **/bin/my-fun-command.sh --with arguments**
- Commands and service account names in this guide assume the default Stage 0
  `env = "prod"`, which produces `<prefix>-prod-*` resource names such as the
  `<prefix>-prod-iac-core-0` automation project and the
  `<prefix>-prod-iac-core-outputs-0` outputs bucket. If you set a different
  `env` for a [multi-enclave](multi-enclave.md) deployment, replace `prod` in
  the Stage 0 automation project, bucket, and Stage 0 service account names
  (such as `<prefix>-<env>-resman-0`) with your `env` value. Stage 1 service
  account IDs keep a literal `prod` (such as `<prefix>-prod-resman-net-0` and
  `<prefix>-prod-resman-sec-0r`) and change only their
  `@<prefix>-<env>-iac-core-0.iam.gserviceaccount.com` domain, and Stage 0
  names the Assured Workloads folder `StellarEngine-<prefix>-<env>` (unless
  you adopt a pre-created folder via `assured_workloads.existing_folder_id`,
  which keeps the adopted folder's existing name).

### Deployment Times

Depending on the number of tenants, current deployment of a clean environment
takes approximately 1 hour.

## Variables

To make using this deployment guide easier, the variables described below need to be populated into specific `terraform.tfvars` files in the repository.

**Most of these variables are configured in the Stage 0 Bootstrap `terraform.tfvars` file (a sample can be found at [`fast/stages-aw/0-bootstrap/terraform.tfvars.sample`](../fast/stages-aw/0-bootstrap/terraform.tfvars.sample)), except for the Tenant names, which are configured in Stage 1 (a sample can be found at [`fast/stages-aw/1-resman/terraform.tfvars.sample`](../fast/stages-aw/1-resman/terraform.tfvars.sample)).**

| **VARIABLE**             | **TFVARS LOCATION**          | **DESCRIPTION**                                                                                                                                                                                                                                                                             |
| :----------------------- | :--------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **Billing Account**      | `billing_account.id`         | The billing account to use for the deployment of the environments. [Console Link](https://console.cloud.google.com/billing)                                                                                                                                                                 |
| **Bootstrap Project ID** | `bootstrap_project`          | The bootstrap project id (created below)                                                                                                                                                                                                                                                    |
| **Compliance Regime**    | `assured_workloads.regime`   | The [compliance regime](https://assuredworkloads.googleapis.com/$discovery/rest?version=v1) for this environment, (confirmed working in IL4, IL5, FEDRAMP_MODERATE, FEDRAMP_HIGH, and COMPLIANCE_REGIME_UNSPECIFIED)                                                                        |
| **Customer ID**          | `organization.customer_id`   | The Google Workspace Directory Customer ID. Run **gcloud organizations list** to view.                                                                                                                                                                                                      |
| **Domain Name**          | `organization.domain`        | The primary Fully Qualified Domain Name (FQDN). Run **gcloud organizations list** to view (make sure you have authorized as per prerequisites below)                                                                                                                                        |
| **Alert Email**          | `alert_email`                | The email address used for logging alerts notifications.                                                                                                                                                                                                                                    |
| **Organization ID**      | `organization.id`            | The Organization ID for the GCP Organization. Run **gcloud organizations list** to view.                                                                                                                                                                                                    |
| **Prefix**               | `prefix`                     | This is the prefix appended to the beginning of projects and resources deployed selected by you or your organization. **Full project names must be globally unique and the prefix must use a maximum of 7 characters** (Stages 0 through 3 validate this limit). A 409 error will occur if a globally unique project name is not created. |
| **Region**               | `regions.primary` and `assured_workloads.location` | This is the (US) based region that we are deploying resources into. Stage 0 derives GCS, BigQuery, KMS, and logging locations from `regions.primary`, and Stages 2 through 4 default their regional resources to it. Set `assured_workloads.location` to the same region (Dual regions like “NAM9” or continents are currently not supported) |
| **Tenant Name**          | `tenants` (Stage 1)          | The name for the first tenant that will be deployed via this document. **Full project names must be globally unique and the tenant-name must use a maximum of 6 characters**.                                                                                                               |
| **KMS Protection Level** | `kms_protection_level`       | Optional Cloud KMS protection level for the keys the FAST stages create (`0-bootstrap`, `1-resman`, the `2-networking-b-il5-ngfw` VDSS key, and `3-security` keys that set no `version_template`). Leave it unset (`null`) for the regime-aware default: `"SOFTWARE"` for `FEDRAMP_MODERATE` and `"HSM"` for every other regime, including FedRAMP High, IL4, and IL5. Set `"HSM"` or `"SOFTWARE"` explicitly to override. |
| **Environment (optional)** | `env`                      | Optional short environment identifier (1 to 6 lowercase characters, default `prod`) that Stage 0 combines with `prefix` as `<prefix>-<env>` for globally unique names. Leave it unset for a single enclave; see [Multi-enclave single-organization topology](multi-enclave.md) before changing it. |
| **Existing Enclave Folder (optional)** | `assured_workloads.existing_folder_id` | Optional pre-created Assured Workloads or non-compliance folder ID in `folders/<id>` format. When set, Stage 0 adopts that folder instead of creating a new workload or folder; mutually exclusive with `assured_workloads.provisioned_resources_parent`. |


## Prerequisites

Before starting Stage 0, review the centralized
[deployment prerequisites checklist](prerequisites.md). It collects the local
tooling, bootstrap project, required APIs, IAM grants, administrative groups,
and quota checks that must be ready before the deployment steps below.

In a testing environment, it is possible that one user may have administrator
roles of all three types of resources. However, in a production environment, it
is more likely that we need to have multiple administrators involved during the
initial setup. **Note: If you have access issues either grant the roles for
yourself on the organization node or have your Administrator grant them for you.
A hard refresh of the cloud console may be required to be able to use the active
permissions.**

### Local Environment Setup:
- Use Linux, macOS, or a WSL2 Linux filesystem on Windows workstations, as
  described in [Prerequisites](prerequisites.md#local-workstation). Native
  Windows shells are not supported. Google Cloud Shell is not an approved
  service for IL2, IL4, or IL5 deployments, so use a local workstation or an
  approved bastion host there.
- Clone [Stellar Engine Github](https://github.com/google/stellar-engine/)
- Install [Google Cloud SDK](https://cloud.google.com/sdk/docs/install)
- Install [Terraform](https://developer.hashicorp.com/terraform/tutorials/aws-get-started/install-cli) at the version that the `required_version` constraints in `modules/*/versions.tf` and `default-versions.tf` require (currently `>= 1.12.2`; CI validates with Terraform `1.13.3`)
- Install [uv](https://docs.astral.sh/uv/getting-started/installation/) to run the `stellar` command from the `cli/` project
- Install [jq binary](https://jqlang.github.io/jq/download/)
- If your workstation sits behind a TLS-inspecting proxy, configure the
  corporate CA bundle and proxy variables described in
  [Corporate proxy and custom CA](prerequisites.md#corporate-proxy-and-custom-ca)

### Google Cloud Setup:
- A Google Cloud Organization
  - If creating a new organization, see [Appendix](#appendices) below
  - Login into admin.google.com at least once
- [Create a bootstrap project manually in Google
  Cloud](https://console.cloud.google.com/projectcreate) if you do not already
  have one
  - Enable billing on the bootstrap project by going to [Account
    Management](https://console.cloud.google.com/billing/manage)
- Edit [Variables](#variables) Section above
- Authenticate and set the active project
  - **gcloud auth login**
  - **gcloud config set project `<bootstrap_project_id>`**
  - **gcloud auth application-default login**

> [!TIP]
> Run [`./fast/stages-aw/0-bootstrap/enableServices.sh`](../fast/stages-aw/0-bootstrap/enableServices.sh)
> from the repository root to enable all 12 prerequisite Stage 0 APIs in the
> active bootstrap project automatically. Alternatively, enable each API listed
> below manually in the console or with the `gcloud services enable` command.

- Enable the following Google Cloud APIs in the bootstrap project.
  - `assuredworkloads.googleapis.com`
  - `bigquery.googleapis.com`
  - `cloudbilling.googleapis.com`
  - `cloudkms.googleapis.com`
  - `cloudresourcemanager.googleapis.com`
  - `iam.googleapis.com`
  - `iamcredentials.googleapis.com`
  - `logging.googleapis.com`
  - `monitoring.googleapis.com` through `gcloud services enable monitoring.googleapis.com` or the [Cloud Monitoring API](https://console.developers.google.com/apis/api/monitoring.googleapis.com/overview) console page
  - `orgpolicy.googleapis.com`
  - `pubsub.googleapis.com`
  - `serviceusage.googleapis.com`

> [!TIP]
> Run [`./fast/stages-aw/0-bootstrap/setIAM.sh`](../fast/stages-aw/0-bootstrap/setIAM.sh)
> `<user_email> <organization_id>` from the repository root, such as
> `./fast/stages-aw/0-bootstrap/setIAM.sh admin@example.com 123456789012`, to
> grant the required organization-level roles from the
> [`setIAM.yaml.sample`](../fast/stages-aw/0-bootstrap/setIAM.yaml.sample)
> template automatically while preserving existing IAM bindings. The script
> requires `jq` and `gcloud`, validates the email address and numeric
> organization ID before calling any API, and adds only roles that the user
> does not already hold. That template also grants the
> `roles/resourcemanager.projectDeleter` role, so review it before applying the
> policy in production. If your billing account belongs to another
> organization, grant the `roles/billing.admin` role directly on the billing
> account as well. Alternatively, assign each role below manually at the
> organization level in [IAM and Admin](https://console.cloud.google.com/iam-admin/iam).

- Assign the following IAM roles to the deploying user at the organization level
  in [IAM and Admin](https://console.cloud.google.com/iam-admin/iam) rather than
  on an individual project.
  - Access Transparency Admin (roles/axt.admin)
  - Assured Workloads Administrator (roles/assuredworkloads.admin) (not required at the organization level when adopting a pre-created enclave folder via `assured_workloads.existing_folder_id`)
  - Billing Account Administrator (roles/billing.admin) on the organization or
    on the billing account
  - Logging Admin (roles/logging.admin)
  - Organization Administrator (roles/resourcemanager.organizationAdmin)
  - Organization Policy Admin (roles/orgpolicy.policyAdmin)
  - Organization Role Administrator (roles/iam.organizationRoleAdmin)
  - Owner (roles/owner)
  - Project Creator (roles/resourcemanager.projectCreator)
  - Service Account Admin (roles/iam.serviceAccountAdmin)
  - Service Account Token Creator (roles/iam.serviceAccountTokenCreator)
  - Tag Admin (roles/resourcemanager.tagAdmin)
  - Tag User (roles/resourcemanager.tagUser)

- Navigate to the [Super Admin](https://admin.google.com/ac/roles) roles
  section in Google Workspace to ensure that the deploying user is a Super
  Admin
- Add the groups below, as described in Cloud Setup's [Users and
  groups](https://docs.cloud.google.com/docs/enterprise/advanced-production#checklist-section-2)
  task. The FAST stages bind these names (`0-bootstrap/variables.tf` through
  `3-security`). Cloud Setup recommends `gcp-network-admins` for the network
  group, so rename it to `gcp-vpc-network-admins` or override it in the
  `groups` variable of `0-bootstrap`.
  - If prompted, skip the IDP step for now
- Note: You do not have to complete subsequent steps but make sure you finish
  Step 2. Google may change their default group names. You can manually create
  the [group](https://console.cloud.google.com/iam-admin/groups) if it is not
  contained in the wizard.

  **Required FAST Stage Groups:**
  - `gcp-billing-admins@<domain>`
  - `gcp-devops@<domain>` (`gcp-support` is aliased to `gcp-devops`)
  - `gcp-vpc-network-admins@<domain>`
  - `gcp-organization-admins@<domain>`
  - `gcp-security-admins@<domain>`
- [Enable Access
  Transparency](https://console.cloud.google.com/iam-admin/settings) for your
  organization
  - Note: If this is unavailable, make sure you have the Access Transparency
    Admin role and try again
- Request project quota of at least `10 + 6 * <tenants>` new projects (`22`
  projects for the default 3-environment, 2-tenant deployment) at
  <https://support.google.com/code/contact/billing_quota_increase> if your
  quota is below that threshold
  - [View and Manage
    Quotas](https://cloud.google.com/docs/quotas/view-manage)
- Verify the prerequisites with the `stellar preflight` command and fix every
  failed check before Stage 0, as the [CLI README](../cli/README.md) describes
  - `uv run --project cli stellar preflight --org <organization_id> --billing-account <billing_account_id> --project <bootstrap_project_id> --prefix <prefix> --regime <compliance_regime> --region <region>`
  - Add `--billing-no-iam` when you set `billing_account.no_iam = true`, add
    `--enable-tenant-sod-roles` when you set `enable_tenant_sod_roles = true`,
    and add `--transport rest` (or set `STELLAR_GCP_TRANSPORT=rest`) when a
    TLS-inspecting proxy interrupts gRPC streams.

## Stage 0 - Bootstrap

### Description

This is the beginning stage where we align the existing parts of our network
with the Terraform state. It creates the initial IaC bootstrap service accounts
and projects. It is designed to transition from whatever project the user
initially has into a newly created “core” project and migrate the Terraform
state.

### Steps

- Enable [billing](https://console.cloud.google.com/billing/projects) for your
  bootstrap project if it is not enabled
- Change directory into **fast/stages-aw/0-bootstrap**
- Copy file **terraform.tfvars.sample** to **terraform.tfvars**
  - `cp terraform.tfvars.sample terraform.tfvars`
- Copy file **providers.tf.tmp** to **0-bootstrap-providers.tf**
  - `cp providers.tf.tmp 0-bootstrap-providers.tf`
- If your billing account belongs to a different organization, set `is_org_level = false` in `billing_account` (and ensure your deploying user holds `roles/billing.admin` on that billing account).
- If Stage 0 must not manage billing IAM (for example, a shared billing account), set `no_iam = true` in `billing_account` and grant `roles/billing.user` (`Billing Account User`) on the billing account instead of `roles/billing.admin`.
- If deploying into a shared organization without organization-level policy administration permissions, set `deploy_org_resources = { org_policies = false }` in `terraform.tfvars`. Stage 0 attaches the remaining baseline policies to the Assured Workloads folder (`module.root-folder-config[0]`) and skips organization-only custom constraints (`custom.kmsRotation`, `custom.kmsRotationRequired`, `custom.restrictFirewallRanges`), the organization-only `resourcemanager.accessBoundaries` policy (`org_only_policies`), and, for every regime other than `COMPLIANCE_REGIME_UNSPECIFIED`, the regime-specific baseline policies that Assured Workloads manages on the enclave folder (`aw_managed_policies`), loaded from `fast/stages-aw/0-bootstrap/data/assured-workloads/<regime>.yaml` (stripping any `DATA_BOUNDARY_FOR_` prefix across `il5.yaml`, `il4.yaml`, `fedramp_high.yaml`, `il2.yaml`, and `fedramp_moderate.yaml`, with `_default.yaml` as the fallback for unlisted regimes). To define those custom constraints at the organization level (requiring organization-level policy admin permissions) and enforce them only on the enclave folder while keeping organization-wide policy enforcement disabled, set `deploy_org_resources.org_policy_custom_constraints = true`. When those custom constraints already exist at the organization level and this deployment should not manage their definitions, leave `org_policy_custom_constraints` unset (or `false`) and set `org_policies_config.enforce_custom_constraints_on_folder = true` instead.
- To adopt a pre-created Assured Workloads or non-compliance enclave folder created out of band, set `assured_workloads.existing_folder_id` in `folders/<id>` format (`^folders/[0-9]+$`). Stage 0 skips creating `google_assured_workloads_workload.primary` and `module.no-compliance-folder` (so organization-level `roles/assuredworkloads.admin` and `roles/assuredworkloads.reader` are unnecessary), falls back `budgets.tf` `local.folder_name` to `local.enclave_display_name`, and keeps the unchanged three-key `{ regime, location, folder }` contract in `0-bootstrap.auto.tfvars.json`. Keep these constraints in mind:
  - `assured_workloads.existing_folder_id` is mutually exclusive with `assured_workloads.provisioned_resources_parent`.
  - Match `assured_workloads.regime` to the adopted folder's actual compliance posture when `deploy_org_resources.org_policies = false`, because `local.aw_managed_policies` keys strictly off `var.assured_workloads.regime` without querying the Assured Workloads API.
  - When `deploy_org_resources.iam = false`, `module.root-folder-config[0]` manages authoritative folder IAM bindings on the adopted folder (declare pre-existing direct bindings on managed roles in `var.groups`, `var.iam`, or `var.iam_by_principals` to avoid overwriting them); when `deploy_org_resources.audit_config = false`, `google_folder_iam_audit_config.folder[0]` replaces any pre-existing `allServices` audit log configuration on the adopted folder.
  - Never set `existing_folder_id` on an existing Stage 0 deployment whose state already manages `google_assured_workloads_workload.primary[0]` or `module.no-compliance-folder[0].google_folder.folder[0]` without first releasing that resource using `moved` and `removed` blocks with `lifecycle { destroy = false }`.
- Optionally configure CI/CD repositories in `cicd_repositories` (commented examples are in `terraform.tfvars.sample`). Supported `type` values are `github`, `gitlab`, and `ssm` (Secure Source Manager). Secure Source Manager replaced Cloud Source Repositories in v8.0.0, so `sourcerepo` is rejected, and `ssm` is rejected for the `IL4` and `IL5` regimes; see the [Stage 0 README](../fast/stages-aw/0-bootstrap/README.md) for the generated workflow files and `ssm_config`.
- Optional guardrails stay off by default and change nothing unless you enable them:
  - Platform Secure Tags and IAM Deny guardrails (`iam_deny_guardrails`), described in [Platform tags and IAM Deny guardrails](../fast/stages-aw/0-bootstrap/README.md#platform-tags-and-iam-deny-guardrails). Stages 1, 2b, 3, and 4 expose their own opt-in `iam_deny_guardrails` variable, documented in each stage README. Before you set `iam_deny_guardrails.enabled = true` in Stage 0:
    - Grant `roles/iam.denyAdmin` (apply) and `roles/iam.denyReviewer` (plan) at the organization scope, either with `iam_deny_guardrails.provision_org_iam_roles = true` (which requires `deploy_org_resources.iam = true`) or out of band, because neither `setIAM.yaml.sample` nor `roles/owner` includes IAM Deny administration.
    - Add the Stage 2, Stage 3, and Stage 4 service accounts and the operators or groups who copy stage files from the outputs bucket to `iam_deny_guardrails.state_bucket_exception_principals` or `exception_principals` (using IAM v2 principal identifiers starting with `principal://` or `principalSet://`, not `serviceAccount:` or `group:`), because the default `tfstate_bucket_lockdown = true` denies object reads on the Stage 0 and Stage 1 state and outputs buckets to every other principal.
  - Separation-of-duties tenant custom roles (`enable_tenant_sod_roles = true`), consumed by Stage 4 and described in the [Tenant engineering and onboarding guide](tenant-guide.md).
  - Organization policy guardrail packs, described in [Opt-in organization policy guardrail packs](../fast/assets/org-policy-packs/README.md).
  - Optional monitoring scoping project (`monitoring_project`) and SIEM Pub/Sub log exports (`siem_export`), described in the [Stage 0 README](../fast/stages-aw/0-bootstrap/README.md).
- Update information in **terraform.tfvars** as follows below, the variables
  from the above sections are already included

**`fast/stages-aw/0-bootstrap/terraform.tfvars`**

```hcl
# use `gcloud billing accounts list`
billing_account = {
  id = "<billing_account_id>" # taken from Google Cloud Console Billing Accounts -> Manage Billing Account
}
# Optional billing budget for the Assured Workload folder. If not set, no budget will be created.
# billing_budget_amount = {
#   amount = 1000
# }
# region configuration - this will automatically populate locations for GCS, BigQuery, KMS, and logging buckets
# Default to us-east4 for IL5/FedRAMP High/Moderate compliance - adjust as needed
regions = {
  primary = "<region>"
}
# use `gcloud organizations list`
organization = {
  domain      = "<domain>" # DISPLAY_NAME
  id          = "<organization_id>"
  customer_id = "<customer_id>"
}
outputs_location = "~/fast-config"
# Retention period (in days) for organization logging buckets (defaults to 365 days for compliance)
# logging_bucket_retention = 365
# use something unique and no longer than 7 characters
prefix = "<prefix>" # full project names must be globally unique
log_sinks = {
  audit-logs = {
    filter = "logName:\"/logs/cloudaudit.googleapis.com%2Factivity\" OR logName:\"/logs/cloudaudit.googleapis.com%2Fsystem_event\" OR protoPayload.metadata.@type=\"type.googleapis.com/google.cloud.audit.TransparencyLog\""
    type   = "logging"
  }
  vpc-sc = {
    filter = "protoPayload.metadata.@type=\"type.googleapis.com/google.cloud.audit.VpcServiceControlAuditMetadata\""
    type   = "logging"
  }
  workspace-audit-logs = {
    filter = "logName:\"/logs/cloudaudit.googleapis.com%2Fdata_access\" and protoPayload.serviceName:\"login.googleapis.com\""
    type   = "logging"
  }
  # CIS Compliance Benchmark 2.2
  empty-audit-logs = {
    filter = ""
    type   = "logging"
  }
}
org_policies_config = {
  import_defaults = false # No policies to import as of 27 SEP 2024
  constraints = {
    allowed_policy_member_domains = []                             # Update with additional customer IDs if needed
    allowed_vpc_peering_producers = ["under:folders/832634261155"] # Google's Service Networking producer folder. Add other Google producers if needed
  }
}
fast_features = {
  envs = true
}
# Regime must be in all caps
assured_workloads = {
  regime   = "<compliance_regime>" # "IL4, IL5, FEDRAMP_HIGH, etc... if you wish to not use assured_workloads, set this value to COMPLIANCE_REGIME_UNSPECIFIED"
  location = "<region>"            # Uses the same region as other resources for consistency - change to match your regions.primary if different
  # Optional: adopt a pre-created enclave folder instead of creating a workload/folder (mutually exclusive with provisioned_resources_parent)
  # existing_folder_id = "folders/<folder_id>"
}
bootstrap_project = "<bootstrap_project_id>"
alert_email       = "<alert_email>"
# KMS protection level for CMEK keys. Leave unset to get a regime-aware default:
# SOFTWARE for FEDRAMP_MODERATE, HSM for all other regimes (including FEDRAMP_HIGH and IL5).
# Explicitly set to "SOFTWARE" or "HSM" to override the default.
# kms_protection_level = "HSM"
```

- Export the prefix as an environment variable to simplify subsequent commands:
  - `export FAST_PREFIX=$(sed -n 's/^[[:space:]]*prefix[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' terraform.tfvars)`
  - **Note:** If you open a new terminal or change directories during the deployment, you can re-run this command from anywhere inside the repository to restore the variable:
    - `export FAST_PREFIX=$(sed -n 's/^[[:space:]]*prefix[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' $(git rev-parse --show-toplevel)/fast/stages-aw/0-bootstrap/terraform.tfvars)`
- Run `terraform init`
- Run `terraform apply -var bootstrap_user=$(gcloud config list --format 'value(core.account)')`
  - Type `yes` when prompted
  - **Note:** You may receive a `403` error in this stage:
    `Request is disallowed by organization's constraints/gcp.restrictServiceUsage constraint ... attempting to use service 'bigquery.googleapis.com'`.
    - If you see this error, go to the [Assured Workloads
    ](https://console.cloud.google.com/compliance/assuredworkloads) page
    - Click the `StellarEngine-<prefix>` folder (or your pre-created enclave folder when using `assured_workloads.existing_folder_id`, plus the Networking folder if applicable)
    - Click “Review Available Updates”
    - Go to “Allowed Services”
    - Click “Allow services” to bring in the BigQuery family of APIs.
    - If prompted, say yes to the additional dialog confirming your choice.
    - After making this change, you should wait \~2 minutes and then re-run:
      - `terraform apply -var bootstrap_user=$(gcloud config list --format 'value(core.account)')`
  - Type `yes` when prompted
  - **Note:** You may encounter a bug where your bootstrap project loses
    access to your billing account. If so [re-enable billing for your
    bootstrap project](https://console.cloud.google.com/billing/projects)
- Switch project to your new project
  - `gcloud config set project ${FAST_PREFIX}-prod-iac-core-0`
- Copy the new providers local
  - `gcloud storage cp gs://${FAST_PREFIX}-prod-iac-core-outputs-0/providers/0-bootstrap-providers.tf ./`
- Migrate the state from local to remote using
  - `terraform init --migrate-state`
  - Type `yes` when prompted
- Run `./import.sh <organization_id>` (passing the organization ID avoids failures when your account can view multiple GCP organizations; the script runs on Bash 3.2 and later, including the macOS default shell; when `deploy_org_resources.org_policies = false`, `import.sh` detects folder mode and imports folder-level policies into `module.root-folder-config[0]` while skipping org-only constraints)
- Apply Terraform one more time before moving on to the next stage via
  `terraform apply`
  - Type `yes` when prompted
  - **Note:** Do not pass `bootstrap_user` to this or any later Stage 0
    apply. While it is set, Stage 0 sets its organization policies to null
    and its essential contacts to `{}`, so an apply with it against the
    migrated state destroys every organization policy in that state,
    including the ones `import.sh` just imported. This apply also removes
    your individual grants of the roles Stage 0 manages; keep them through
    membership in the `gcp-organization-admins` group.

## Stage 1 - Resource Management

### Description

In this stage, we begin to build out the different folders, projects, and
service accounts that will be used at the organization level for subsequent
stages. In order to build out the environment, you will have to update the
**terraform.tfvars** file in **fast/stages-aw/1-resman** to include a tenants
variable as seen below.

### Steps

- **Note:** If you are using an environment variable for the prefix, make sure it is set:
  - `export FAST_PREFIX=$(sed -n 's/^[[:space:]]*prefix[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' $(git rev-parse --show-toplevel)/fast/stages-aw/0-bootstrap/terraform.tfvars)`
- If you are using an external billing account (`is_org_level = false`), Stage 0 grants `roles/billing.admin` on that billing account when `no_iam = false`. If `no_iam = true` (including on a same-org shared billing account) or if you manage billing IAM externally, grant Billing Account User (`roles/billing.user`) on the billing account to:
  - `<prefix>-prod-resman-0@<prefix>-prod-iac-core-0.iam.gserviceaccount.com`

- If you are using an external billing account where the resman service account cannot be granted billing permissions,
you can use a **billing override** to run the project creation and billing links under your personal credentials.
To do this, define the `billing_override` variable in your **fast/stages-aw/1-resman/terraform.tfvars**:

  ```hcl
  billing_override = {
    project         = "<your-quota-project-id>"
    billing_project = "<your-quota-project-id>"
  }
  ```

  If you add the external billing account principal in the Google Cloud console instead:
  - Open **Billing** and then **Account management** for the external billing account.
  - Click **Add principal**.
  - Enter `<prefix>-prod-resman-0@<prefix>-prod-iac-core-0.iam.gserviceaccount.com` in the **New principals** field.
  - Select the **Billing Account User** (`roles/billing.user`) role.
  - Click **Save**.
- Change directory into **fast/stages-aw/1-resman**
- Copy file **terraform.tfvars.sample** to **terraform.tfvars**
  - `cp terraform.tfvars.sample terraform.tfvars`
- Update information in **terraform.tfvars** as follows
  - Note: Change “tenant_name(s)” below
  - The `admin` attribute in `envs_folders` is optional and unused; manage
    environment folder IAM through `folder_iam.envs` instead.
  - Optional opt-in features, documented in the
    [Stage 1 README](../fast/stages-aw/1-resman/README.md), include folder
    organization policy factories for environment and tenant folders (see
    [Using Stage 1 folder factories](../fast/assets/org-policy-packs/README.md#using-stage-1-folder-factories))
    and tenant IAM Deny guardrails (`iam_deny_guardrails`).

**`fast/stages-aw/1-resman/terraform.tfvars`**

```hcl
tenants = {
  ten-1 = { ## Change tenant_name here - 6 or less characters
    admin_principal  = "group:gcp-devops@<domain>"
    descriptive_name = "tenant-1" ## Change descriptive_name here
    locations = {
      gcs = "<region>"
      kms = "<region>"
    }
  },
  ten-2 = { ## Change tenant_name-2 here - 6 or less characters
    admin_principal  = "group:gcp-devops@<domain>"
    descriptive_name = "tenant-2" ## Change descriptive_name here
    locations = {
      gcs = "<region>"
      kms = "<region>"
    }
  }
  ## You can have “n” number of tenants; update subnets.<env>[*].tenant in Stage 2 terraform.tfvars to match these keys
}
fast_features = {
  envs = true
}
envs_folders = {
  Prod = {
    admin = "gcp-organization-admins@<domain>"
  },
  Int = {
    admin = "gcp-organization-admins@<domain>"
  },
  Test = {
    admin = "gcp-organization-admins@<domain>"
  }
}
```

- Copy the provider and tfvars files from GCS using service account impersonation (or copy them directly from your local `outputs_location`, such as `~/fast-config`). After Stage 0 Pass 2 drops `bootstrap_user_admin` and evicts legacy bucket object ACLs (and because `roles/owner` grants no `storage.objects.*` permissions), plain `gcloud storage cp` against `gs://${FAST_PREFIX}-prod-iac-core-outputs-0` returns HTTP 403 (`storage.objects.get` denied):
```bash
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/providers/1-resman-providers.tf ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/0-globals.auto.tfvars.json ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/0-bootstrap.auto.tfvars.json ./
```
- Run `terraform init`
- Run `terraform apply`
  - Type `yes` when prompted

## Stage 2 - Network Creation

### FedRAMP High / Moderate / IL2 - Stage 2.1 Networking

#### Steps

- **Note:** If you are using an environment variable for the prefix, make sure it is set:
  - `export FAST_PREFIX=$(sed -n 's/^[[:space:]]*prefix[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' $(git rev-parse --show-toplevel)/fast/stages-aw/0-bootstrap/terraform.tfvars)`
- If you are using an external billing account (`is_org_level = false`), Stage 1 grants `roles/billing.user` and `roles/billing.costsManager` directly on that billing account when `no_iam = false`. If `no_iam = true` (including on a same-org shared billing account) or if you manage billing IAM externally, grant Billing Account User (`roles/billing.user`) on the billing account to:
  - `<prefix>-prod-resman-net-0@<prefix>-prod-iac-core-0.iam.gserviceaccount.com`

- If you are using an external billing account where the networking service account cannot be granted billing permissions,
you can use a **billing override** to run the project creation and billing links under your personal credentials.
To do this, define the `billing_override` variable in **fast/stages-aw/2-networking-a-fedramp/terraform.tfvars** file

  ```hcl
  billing_override = {
    project         = "<your-quota-project-id>"
    billing_project = "<your-quota-project-id>"
  }
  ```

  If you add the external billing account principal in the Google Cloud console instead:
  - Open **Billing** and then **Account management** for the external billing account.
  - Click **Add principal**.
  - Enter `<prefix>-prod-resman-net-0@<prefix>-prod-iac-core-0.iam.gserviceaccount.com` in the **New principals** field.
  - Select the **Billing Account User** (`roles/billing.user`) role.
  - Click **Save**.
- Change directory into **fast/stages-aw/2-networking-a-fedramp**
- Copy the provider and global tfvars files from the GCS bucket using service account impersonation (or copy them from local `outputs_location`):
```bash
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-net-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/providers/2-networking-providers.tf ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-net-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/0-globals.auto.tfvars.json ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-net-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/0-bootstrap.auto.tfvars.json ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-net-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/1-resman.auto.tfvars.json ./
```
- Copy the sample `terraform.tfvars` file and configure your network settings:
  - `cp terraform.tfvars.sample terraform.tfvars`
- Update custom subnets, proxy subnets, global network firewall policy rules (`firewall_policy_rules`), named CIDRs (`cidrs`), Private Service Connect settings (`psc_google_apis`), optional Private Services Access ranges (`psa_ranges`, keyed by environment such as `prod`, `int`, or `test`) for workloads such as `blueprints/fedramp-high/postgresql` that need them, optional centralized Secure Web Proxy egress (`centralized_egress`), and optional hybrid NCC spokes (`ncc_hubs`) inside **`terraform.tfvars`** (built-in Google APIs DNS response policy rules load automatically from `data/dns-policy-rules.yaml`).
  - Private Service Connect endpoints register in Service Directory in `regions.primary` unless you set `psc_google_apis.service_directory_registration.region`.
  - Set `enable_psa_vpc_sc = true` to enable VPC Service Controls on the Private Services Access peerings of spoke VPCs listed in `psa_ranges` (default `false`).
  - Whenever you rename, add, or remove `tenants` keys in Stage 1, update `subnets.<env>[*].tenant` in Stage 2 `terraform.tfvars` to match so `google_compute_subnetwork_iam_member.allow_admin_principals` grants `roles/compute.networkUser` to each tenant's `admin_principal` on its spoke subnet(s) (Stage 2 skips unmapped tenants with a plan warning rather than failing).
- Replace every `<region>` placeholder in **`terraform.tfvars`** with the `regions.primary` value from the Stage 0 **`terraform.tfvars`** file.
- Run `terraform init`
- Run `terraform apply`
  - Type `yes` when prompted

### IL4/IL5 Stage 2.1 - Networking

#### Description

This step deploys a pair of Palo Alto VM-Series Next-Generation Firewalls
(NGFWs) into the network account. They use the Bring Your Own License (BYOL)
deployment image and will require you to use the Palo Alto web console to upload
a VM code and register them, unless you automate BYOL activation with
`ngfw_byol_license`. For more instructions, see the
[README](../fast/stages-aw/2-networking-b-il5-ngfw/README.md) in the
**2-networking-b-il5-ngfw** stage folder.

#### Steps

- **Note:** If you are using an environment variable for the prefix, make sure it is set:
  - `export FAST_PREFIX=$(sed -n 's/^[[:space:]]*prefix[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' $(git rev-parse --show-toplevel)/fast/stages-aw/0-bootstrap/terraform.tfvars)`
- If you are using an external billing account (`is_org_level = false`), Stage 1 grants `roles/billing.user` and `roles/billing.costsManager` directly on that billing account when `no_iam = false`. If `no_iam = true` (including on a same-org shared billing account) or if you manage billing IAM externally, grant Billing Account User (`roles/billing.user`) on the billing account to:
  - `<prefix>-prod-resman-net-0@<prefix>-prod-iac-core-0.iam.gserviceaccount.com`

- If you are using an external billing account where the networking service account cannot be granted billing permissions,
you can use a **billing override** to run the project creation and billing links under your personal credentials.
To do this, define the `billing_override` variable in **fast/stages-aw/2-networking-b-il5-ngfw/terraform.tfvars** file

  ```hcl
  billing_override = {
    project         = "<your-quota-project-id>"
    billing_project = "<your-quota-project-id>"
  }
  ```

  If you add the external billing account principal in the Google Cloud console instead:
  - Open **Billing** and then **Account management** for the external billing account.
  - Click **Add principal**.
  - Enter `<prefix>-prod-resman-net-0@<prefix>-prod-iac-core-0.iam.gserviceaccount.com` in the **New principals** field.
  - Select the **Billing Account User** (`roles/billing.user`) role.
  - Click **Save**.
- Change directory into **fast/stages-aw/2-networking-b-il5-ngfw**
- Copy the provider and global tfvars files from the GCS bucket using service account impersonation (or copy them from local `outputs_location`):
```bash
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-net-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/providers/2-networking-providers.tf ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-net-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/0-globals.auto.tfvars.json ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-net-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/0-bootstrap.auto.tfvars.json ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-net-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/1-resman.auto.tfvars.json ./
```
- Copy the sample `terraform.tfvars` file and configure your network settings:
  - `cp terraform.tfvars.sample terraform.tfvars`
- Update custom subnets (including mgmt), proxy subnets, firewall rules (`firewall_rules`), named CIDRs (`cidrs`), and DNS response policy rules (`dns_policy_rules`) directly inside **`terraform.tfvars`**.
  - Whenever you rename, add, or remove `tenants` keys in Stage 1, update `subnets.<env>[*].tenant` in Stage 2 `terraform.tfvars` to match so `google_compute_subnetwork_iam_member.allow_admin_principals` grants `roles/compute.networkUser` to each tenant's `admin_principal` on its spoke subnet(s) (Stage 2 skips unmapped tenants with a plan warning rather than failing).
  - Private Services Access: for each environment, Stage 2b looks up `psa_ranges` by lowercase key, then by exact key, then falls back to the `dev` entry (for any environment, including `Prod`, that has no key of its own). An environment that resolves to no ranges gets an automatic `/22` `default-peering` PSA connection to `servicenetworking.googleapis.com` on its spoke VPC. Set `enable_psa_vpc_sc = true` to enable VPC Service Controls on those default peerings and on any custom `psa_ranges` peerings.
  - For DoD IL5, remove the sample `allow-iap-ssh*` rules from `firewall_rules` and drop `iap` (`35.235.240.0/20`) from the remaining `source_ranges`, because IAP TCP forwarding is not compliant with the Assured Workloads Data Boundary for IL5. Administer the environment over BCAP, HA VPN, or Interconnect instead, as [Administrative access boundaries](assured-workloads-operations.md#administrative-access-boundaries) describes.
  - The VDSS Cloud KMS key inherits `kms_protection_level` from `0-bootstrap.auto.tfvars.json` and uses `HSM` when it is unset.
  - The NGFW image lookup (`data.google_compute_image.vmseries`) AND-joins `vmseries_image` (image family, default `vmseries-112`) and `vmseries_image_name` (exact image name, default `vmseries-flex-byol-1120`) whenever both are set. To stay within `vmseries-112`, set `vmseries_image_name` to another image in that family. Moving to a different PAN-OS family requires setting both `vmseries_image_name` and either `vmseries_image = null` or the matching family, because setting only `vmseries_image_name` from another family returns no matching image.
  - Optional opt-in features, all disabled by default, include Network Connectivity Center transit (`transit_mode = "ncc"`), per-VPC Private Service Connect endpoints (`psc_google_apis`), Cloud DNS forwarding zones (`dns_forwarding_zones`), and NGFW hardening (`ngfw_stig_config`, `ngfw_syslog_config`, and `ngfw_byol_license`), as the [Stage 2b README](../fast/stages-aw/2-networking-b-il5-ngfw/README.md) describes. Tune NGFW managed instance group rollouts with `ngfw_mig_update_policy`.
- Replace every `<region>` placeholder in **`terraform.tfvars`** with the `regions.primary` value from the Stage 0 **`terraform.tfvars`** file.
- Run `terraform init`
- Run `terraform apply`
  - Type `yes` when prompted
  - **Note:** If you receive an error relating to a service account and/or
    KMS not existing, open **Cloud Storage** and then **Settings** in the
    `<prefix>-net-vdss-host` project in the console, which provisions the
    Cloud Storage service agent, and then rerun `terraform apply`

## Stage 3 - Security and Audit Account Configuration

### Description

This stage configures the security and audit projects. The security project
contains KMS services that support the CMEK requirements, it can also host
Secret Manager service.

CMEK enforcement comes from two layers of the `gcp.restrictNonCmekServices`
organization policy:

- On `IL5` (and `DATA_BOUNDARY_FOR_IL5`), Assured Workloads manages both
  `gcp.restrictNonCmekServices` and `gcp.restrictCmekCryptoKeyProjects` on the
  enclave folder as part of its regime baseline (`data/assured-workloads/il5.yaml`
  in Stage 0), so newly created resources of the CMEK-required services, such
  as Compute Engine, Google Kubernetes Engine, Cloud Storage, and Cloud SQL,
  must use a customer-managed key. On all other regimes, Assured Workloads does
  not manage those two constraints, so folder-scoped deployments
  (`deploy_org_resources.org_policies = false`) enforce the
  `cloudkms_policy.yaml` rules through `module.root-folder-config[0]`. Review
  the effective list with
  `gcloud org-policies describe gcp.restrictNonCmekServices --effective --folder=<assured_workloads_folder_id>`.
- Stage 0 sets `gcp.restrictNonCmekServices` to deny
  `documentai.googleapis.com` in
  `fast/stages-aw/0-bootstrap/data/org-policies/cloudkms_policy.yaml` (attached
  at the organization in org mode, or on the enclave folder via
  `module.root-folder-config[0]` in folder mode for non-`IL5` regimes).
- `gcp.restrictCmekCryptoKeyProjects` (commented out by default in
  `fast/stages-aw/0-bootstrap/data/org-policies/cloudkms_policy.yaml`):
  uncomment and list allowed CMEK key projects if you want Stage 0 to restrict
  which projects may host CMEK keys (managed by Assured Workloads rather than
  `module.root-folder-config[0]` in `IL5` folder mode).

In this step, `<prefix>-prod-sec-core-0` and `<prefix>-dev-sec-core-0` projects are created to host centralized Cloud KMS keyrings and keys, optional Secret Manager secrets, and CIS log metric alerts and monitoring policies. A restricted admin role (can grant decrypt permissions to
other services) is granted to the KMS restricted admins. KMS key rings in
different locations are also provisioned. (KMS Key ring locations must match the
service locations, for example, a multi-regional keyring cannot be used in a
single region storage bucket, or vice versa).

Organization audit logging, the `<prefix>-prod-audit-logs-0` project, and its CIS log metrics and alert policies are provisioned in Stage 0 (`0-bootstrap`). By default, Stage 0 routes organization audit logs to CMEK-encrypted Cloud Logging buckets within `<prefix>-prod-audit-logs-0` (`type = "logging"`). Stage 3 adds CIS log metrics and alert policies for `<prefix>-prod-sec-core-0` and `<prefix>-dev-sec-core-0`, plus VPC Service Controls ingress rules for Stage 0 log sink writer identities when `vpc_sc.perimeter_default` is configured.

#### Audit Log Retention
- The default retention for Cloud Logging buckets created in Stage 0 (`0-bootstrap`) is 365 days (1 year) to comply with regulatory standards (such as NIST 800-53 AU-9 requirements).
- To use a different retention period, configure the `logging_bucket_retention` variable in Stage 0. For long-term archival or external analytics, change the Stage 0 log sink routing type to `storage` (for GCS buckets) or `bigquery` (for BigQuery datasets).

#### Transitioning to Pub/Sub Routing (SIEM Integration)
To stream logs to an external SIEM or analytical platform, you can configure your log sinks to route to Pub/Sub (`type = "pubsub"`), or enable the tiered Stage 0 `siem_export` Pub/Sub exports.
- **Important Retention Risk:** If you change the log sink type to `pubsub` without a connector or subscriber pipeline actively consuming and storing the messages, **logs will be lost** once they pass their short Pub/Sub retention period (default 7 days).
- **Configuration:** Ensure a consumer is configured and active for the Pub/Sub topics before switching the sink type to `pubsub`.

Security administrators are responsible for the security project, and auditors
are responsible for the audit project.

### Steps

- **Note:** If you are using an environment variable for the prefix, make sure it is set:
  - `export FAST_PREFIX=$(sed -n 's/^[[:space:]]*prefix[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' $(git rev-parse --show-toplevel)/fast/stages-aw/0-bootstrap/terraform.tfvars)`
- If you are using an external billing account (`is_org_level = false`), Stage 1 grants `roles/billing.user` and `roles/billing.costsManager` directly on that billing account when `no_iam = false`. If `no_iam = true` (including on a same-org shared billing account) or if you manage billing IAM externally, grant Billing Account User (`roles/billing.user`) on the billing account to:
  - `<prefix>-security-0@<prefix>-prod-iac-core-0.iam.gserviceaccount.com`

- If you are using an external billing account where the security service account cannot be granted billing permissions,
you can use a **billing override** to run the project creation and billing links under your personal credentials.
To do this, define the `billing_override` variable in **fast/stages-aw/3-security/terraform.tfvars** file

  ```hcl
  billing_override = {
    project         = "<your-quota-project-id>"
    billing_project = "<your-quota-project-id>"
  }
  ```

  If you add the external billing account principal in the Google Cloud console instead:
  - Open **Billing** and then **Account management** for the external billing account.
  - Click **Add principal**.
  - Enter `<prefix>-security-0@<prefix>-prod-iac-core-0.iam.gserviceaccount.com` in the **New principals** field.
  - Select the **Billing Account User** (`roles/billing.user`) role.
  - Click **Save**.
- Change directory into **fast/stages-aw/3-security**
- Copy the provider and **terraform.tfvars** files from the GCS bucket using service account impersonation (or copy them from local `outputs_location`):
```bash
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-security-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/providers/3-security-providers.tf ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-security-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/0-globals.auto.tfvars.json ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-security-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/0-bootstrap.auto.tfvars.json ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-security-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/1-resman.auto.tfvars.json ./
```
- Copy the sample `terraform.tfvars` file and configure centralized KMS keys:
  - `cp terraform.tfvars.sample terraform.tfvars`
  - Review `kms_keys`. A key that omits `locations` is created only in `regions.primary`; set explicit `locations` (such as `["us", "us-east4", "us-central1"]`) to match your workload regions. Note that Stage 3 creates **no** KMS keyrings or keys if `kms_keys` is omitted or `{}` (`terraform.tfvars` is absent or empty), and comment out or remove `version_template` in `terraform.tfvars` (if set) when you want Stage 3 keys to inherit `kms_protection_level` from Stage 0.
  - Post-quantum signing keys need their own `purpose` and a `version_template` with `protection_level = "SOFTWARE"`, because Cloud KMS offers the post-quantum algorithms at the `SOFTWARE` protection level only. See [Protection level and post-quantum keys](../fast/stages-aw/3-security/README.md#protection-level-and-post-quantum-keys) for an example and for key encapsulation keys, which `kms_keys` does not accept yet, and the [post-quantum software key exception](../fast/assets/org-policy-packs/README.md#cloud-kms-post-quantum-software-key-exception) if the `compute-data-managed` policy pack restricts the key project to `HSM`.
  - Optionally configure a VPC Service Controls perimeter in `vpc_sc`. The default perimeter restricts the services in `data/vpc-sc/restricted-services.yaml`, `perimeter_default.dry_run = true` trials the whole perimeter without enforcement, and `perimeter_default.dry_run_spec` keeps the perimeter enforced while trialing overridden or additional attributes (the two options are mutually exclusive). See [VPC Service Controls configuration](../fast/stages-aw/3-security/README.md#vpc-service-controls-configuration) in the Stage 3 README for access levels, `access_policy` reuse, resource discovery, and `project_id_search_scope`.
- Run `terraform init`
- Run `terraform apply`
  - Type `yes` when prompted
  - **Note:** Any issues with Service Accounts can be resolved by rerunning
    `terraform apply`
- Run `./sa_lockdown.sh` to disable the Stage 0 through Stage 3 automation service accounts listed under `service_accounts` in the `*.tfvars.json` files of the current directory (`0-bootstrap.auto.tfvars.json` and `1-resman.auto.tfvars.json`): the apply accounts, the read-only `-r` plan accounts, the Stage 1 branch accounts (including `envs`, `sandbox`, and `teams`), every `team-<name>` account, and every `tenant-core-<env>-<tenant>` account (`<prefix>-tn-<env>-<tenant>-prod-0@<prefix>-prod-iac-core-0.iam.gserviceaccount.com`) that Stage 1 exports. The `*-cicd-1` and `*-cicd-1r` CI/CD accounts (such as `prod-bootstrap-cicd-1@<prefix>-prod-iac-core-0.iam.gserviceaccount.com` and `prod-resman-net-cicd-1@...`) and the per-tenant `<prefix>-<env>-<tenant>-iac-0` accounts are outside script scope. Pass `--sa <comma-separated names>` to target specific accounts.
  - You may be unable to deploy certain blueprints until the service accounts are re-enabled. If you are deploying additional services or blueprints into the Stellar Engine environment, do not run this script until deployments are complete.
- Run `./validation.sh --prefix "${FAST_PREFIX}"` to confirm that those Stage 0 through Stage 3 automation service accounts (apply, read-only `-r` plan, Stage 1 branch, `team-<name>`, and `tenant-core-*` accounts) are disabled
  - `--prefix` matches the `<prefix>-prod-iac-core-0` project. For a non-`prod` `env`, pass `--project <prefix>-<env>-iac-core-0` instead.

- Optionally delete the temporary initial bootstrap project after Stage 3 lockdown (and any validation checks) succeeds (do not delete `<prefix>-prod-iac-core-0`):
  - `./delete_gcp_project.sh --project-id=<bootstrap-project-id>`
  - Generated Stage 0 through Stage 3 `*-providers.tf` files use `<prefix>-prod-iac-core-0` as the Terraform billing and quota project, so deleting the temporary bootstrap project does not affect Day-2 runs.
- Optionally try the new, read-only `stellar audit` command to gather supplementary Day-2 posture evidence (such as Assured Workloads violations, effective `gcp.restrictServiceUsage` gaps, IAM Deny rules, VPC Service Controls drift, and CI/CD identity findings), as [Audit Day-2 posture](../cli/README.md#64-audit-day-2-posture) describes. Because this command is a new feature, its checks are not exhaustive and may not report all configuration or compliance issues; treat its output as supplemental to manual review and existing compliance checks rather than a complete audit:
  - `uv run --project cli stellar audit --org <organization_id> --folder <assured_workloads_folder_id> --project ${FAST_PREFIX}-prod-iac-core-0 --aw-location <region> --output ~/audit-evidence`
  - Use the numeric folder ID from the Stage 0 `assured_workload` output (`folders/<id>`). The command exits with status `0` when its implemented checks find no issues, `1` when it reports findings, and `2` when a read fails.

**Congratulations, you have successfully deployed Stellar Engine\! For further
securing of the environment, please see the** [**Stellar Engine Security Best
Practices
Guide**](security-best-practices.md).

## Stage 4 - Tenant Factory (Optional)

### Description

The optional [`4-tenant-factory`](../fast/stages-aw/4-tenant-factory/README.md)
stage provisions environment-scoped tenant folders, multi-project tenant
workloads, per-tenant automation service accounts and state buckets, and Shared
VPC attachments from YAML manifests, with plan-time IAM and network isolation
guardrails. It keeps tenant onboarding out of `1-resman` state, so use it for
multi-project tenants instead of (or alongside) the lightweight Stage 1
`tenants` map described in [Modifying Tenant Projects](#modifying-tenant-projects).
The [Tenant engineering and onboarding guide](tenant-guide.md) covers the
end-to-end onboarding checklist.

### Steps

- Stage 0 and Stage 1 do not generate a provider file for Stage 4. Create your
  own provider and `gcs` backend configuration that impersonates a dedicated
  Stage 4 service account holding the permissions listed in
  [Stage runner permissions](../fast/stages-aw/4-tenant-factory/README.md#11-stage-runner-permissions).
  If you run Stage 4 as a Stage 1 automation service account that
  `sa_lockdown.sh` disabled, re-enable it first with
  `./sa_lockdown.sh --enable --sa <name>` from `fast/stages-aw/3-security`.
- Change directory into **fast/stages-aw/4-tenant-factory**
- Copy the upstream stage outputs described in
  [Curated stage outputs](../fast/stages-aw/4-tenant-factory/README.md#4-curated-stage-outputs)
  using service account impersonation (or copy them from local
  `outputs_location`; if `resman-0` is disabled after Stage 3 lockdown, pass
  `--impersonate-service-account` as an enabled service account with outputs
  bucket read access). `0-globals.auto.tfvars.json` supplies the required
  `prefix` and the `billing_account` that the default
  `billing_linkage_mode = "managed"` requires:
```bash
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/0-globals.auto.tfvars.json ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/0-bootstrap.auto.tfvars.json ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/1-resman.auto.tfvars.json ./ && \
gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/2-networking.auto.tfvars.json ./
```
  - Setting `read_stage_outputs_from_gcs = true` with `automation.outputs_bucket`
    replaces only the `1-resman.auto.tfvars.json` copy; Stage 4 still needs the
    other files (or explicit `prefix`, `billing_account`, `regions`, and
    `shared_vpc_host_projects` values in `terraform.tfvars`).
  - Copy `0-bootstrap.auto.tfvars.json` (or set `regions` or `storage_location`)
    so tenant state buckets and logging resources default to `regions.primary`;
    without either, Stage 4 falls back to `us-east4`.
- Copy [`data/tenants/example-tenant.yaml.sample`](../fast/stages-aw/4-tenant-factory/data/tenants/example-tenant.yaml.sample) to `data/tenants/<tenant>.yaml`, edit it, and validate it against [`schemas/tenant.schema.json`](../fast/stages-aw/4-tenant-factory/schemas/tenant.schema.json)
  - Set `environment` to a lowercase Stage 1 `envs_folders` key (`prod`, `int`, or `test` with the Stage 1 sample above), because the sample uses `dev`.
  - The sample `kms_services` entries reference the `us-east4-tenant` alias. Define each alias in the Stage 4 `kms_keys` variable (alias to full CryptoKey ID) in `terraform.tfvars`, or use full `projects/<project>/locations/<location>/keyRings/<ring>/cryptoKeys/<key>` IDs in the manifest.
- Run `terraform init`
- Run `terraform apply`
  - Type `yes` when prompted
- To offboard a tenant, follow
  [Lifecycle and safe offboarding](../fast/stages-aw/4-tenant-factory/README.md#6-lifecycle-and-safe-offboarding).
  Never run `terraform destroy` to offboard a single tenant.

## Appendices

### Creating a new Google Cloud Org

1.  Create Basic Cloud Identity Account
    - <https://workspace.google.com/gcpidentity/signup?sku=identitybasic>
        - You must first log into the Google Admin console, and then cloud
            console, and wait approximately 2 minutes to provision the org
2.  Complete Domain Name verification
    -  This depends on your DNS provider
3.  Enable the account in GCP
    -  <https://console.cloud.google.com/>

### Billing Accounts

1.  Create a billing account
    - <https://console.cloud.google.com/billing/>

### Modifying Tenant Projects

Perform the following steps when adding or removing lightweight Stage 1 tenants for an existing Stellar Engine deployment. Onboard multi-project tenants through the optional [Stage 4 tenant factory](#stage-4---tenant-factory-optional) instead.

#### Authenticate and Set Active Project
- `gcloud auth login`
- `gcloud config set project ${FAST_PREFIX}-prod-iac-core-0`
- `gcloud auth application-default login`

#### Enable FAST Stages Service Accounts
- Change directory into fast/stages-aw/3-security
- `./sa_lockdown.sh --enable`

#### Apply FAST Stage: 1-resman
- Change directory into fast/stages-aw/1-resman
- Update information in terraform.tfvars to your new requirements
- Run terraform init
- Run terraform apply
  - Type yes when prompted

#### Apply FAST Stage: 2-networking
- Change directory into appropriate network folder for your Stellar Engine deployment:
  - fast/stages-aw/2-networking-a-fedramp
  - fast/stages-aw/2-networking-b-il5-ngfw
- Copy the `1-resman` tfvars file from the GCS bucket (or local `outputs_location`):
  - `gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-prod-resman-net-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/1-resman.auto.tfvars.json ./`
- Update `subnets.<env>[*].tenant` (and add or remove spoke subnets as needed) in Stage 2 `terraform.tfvars` so `tenant` matches the Stage 1 `tenants` keys and `allow_admin_principals` grants `roles/compute.networkUser` to each tenant's `admin_principal` on its spoke subnet(s)
- Run terraform init
- Run terraform apply
  - Type yes when prompted

#### Disable FAST Stages Service Accounts
- Change directory into fast/stages-aw/3-security
- Copy the refreshed `1-resman` tfvars file from the GCS bucket (or local `outputs_location`) so the script
  sees the `tenant-core-*` accounts of any new tenants:
  - `gcloud storage cp --impersonate-service-account=${FAST_PREFIX}-security-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com gs://${FAST_PREFIX}-prod-iac-core-outputs-0/tfvars/1-resman.auto.tfvars.json ./`
- If Stage 3 manages a VPC Service Controls perimeter with resource discovery,
  run `terraform apply` in this stage to refresh the perimeter membership with
  the new tenant projects
- `./sa_lockdown.sh`


### Cross-Stage IAM Impersonation and Troubleshooting 403 Errors

Each FAST deployment stage uses a dedicated least-privilege automation service account configured in its generated `*-providers.tf` file, plus a read-only plan account used by `*-r-providers.tf` files and CI/CD plan jobs:

| Stage | Expected Service Account Pattern | Read-only Plan Account | Primary Scope |
| :--- | :--- | :--- | :--- |
| `0-bootstrap` | `${FAST_PREFIX}-prod-bootstrap-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com` | `${FAST_PREFIX}-prod-bootstrap-0r@...` | Organization IAM, Assured Workloads, Stage 0 projects |
| `1-resman` | `${FAST_PREFIX}-prod-resman-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com` | `${FAST_PREFIX}-prod-resman-0r@...` | Stage folders, automation service accounts, CI/CD repositories |
| `2-networking` | `${FAST_PREFIX}-prod-resman-net-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com` | `${FAST_PREFIX}-prod-resman-net-0r@...` | Shared VPCs, firewall policies, interconnect/VPN, DNS |
| `3-security` | `${FAST_PREFIX}-security-0@${FAST_PREFIX}-prod-iac-core-0.iam.gserviceaccount.com` | `${FAST_PREFIX}-prod-resman-sec-0r@...` | KMS keys, VPC Service Controls, security projects |

Stage 4 does not receive a generated provider file and runs as the service account that you configure for it.

If you encounter `403 Forbidden` or `Permission 'iam.serviceAccounts.getAccessToken' denied` errors when transitioning between stages:

1. Clear any stale shell impersonation variables. If `GOOGLE_IMPERSONATE_SERVICE_ACCOUNT` or `CLOUDSDK_AUTH_IMPERSONATE_SERVICE_ACCOUNT` was exported while debugging a previous stage, it overrides the provider block in the current stage. From the stage directory, run `../../stage-links.sh gs://${FAST_PREFIX}-prod-iac-core-outputs-0` (or pass your local `outputs_location` folder, such as `~/fast-config`). The script prints the copy commands for the stage files and warns when an exported impersonation variable does not match the stage service account. Then run `unset GOOGLE_IMPERSONATE_SERVICE_ACCOUNT CLOUDSDK_AUTH_IMPERSONATE_SERVICE_ACCOUNT` so Terraform uses the stage's `*-providers.tf` configuration.
2. Verify that `./sa_lockdown.sh --enable` has been executed in `fast/stages-aw/3-security` if the deployment service accounts were previously disabled.
3. Confirm that your active `gcloud auth list` identity is a member of the organization admins or devops group granted `roles/iam.serviceAccountTokenCreator` on the target stage service account.
4. For `HTTP 403` (`storage.objects.get` denied) on `gcloud storage cp` against `gs://${FAST_PREFIX}-prod-iac-core-outputs-0`, note that Stage 0 Pass 2 drops `bootstrap_user_admin`, legacy object ACLs are closed, and `roles/owner` grants no `storage.objects.*` permissions. Pass `--impersonate-service-account=<stage-sa>` (using the stage automation service account above, including on commands printed by `stage-links.sh`) or copy directly from local `outputs_location`.

### Known Issues in v8.0.0

The following open Stage issue is verified on the v8.0.0 code:

- [#767](https://github.com/google/stellar-engine/issues/767): the Stage 2b
  PAN-OS bootstrap template binds no loopback interfaces for the
  `ilb-nva-dmz` and `ilb-nva-vdss` internal load balancer VIPs, so those load
  balancer health checks fail while traffic still flows across all backends.
  Until a fix lands:
  - Reserve static load balancer VIPs with `ngfw_ilb_config.trusted_static_ips`
    and `ngfw_ilb_config.untrusted_static_ips` (both default to ephemeral
    addresses) before you configure them in PAN-OS. On an existing deployment,
    this replaces the ephemeral forwarding rules.
  - In PAN-OS, add loopback interfaces for both VIPs in a dedicated zone with an
    interface management profile limited to `cidrs.healthchecks`, enable
    virtual router ECMP with symmetric return, add per-interface return routes,
    and allow the health check probes to the loopback zone with a scoped
    security rule.
  - Merge the changes back into `templates/bootstrap.xml.tpl` as the
    [Stage 2b README](../fast/stages-aw/2-networking-b-il5-ngfw/README.md)
    describes for console changes.

### Additional Notes

- When modifying synced `modules/` directories is necessary, prefer upstream-first fixes where possible, maintain local changes in-place across three-way merges via `tools/sync-from-cff.sh`, and record them in the [Upstream Sync Guide](upstream-sync.md) (instead of creating duplicate `modules/<module>-se` copies).
- Before applying a stage or blueprint, you can check the APIs that a Terraform plan enables against your `gcp.restrictServiceUsage` allowlist with `tools/check_plan_services.py`, as [Service allowlist verification](security-best-practices.md#9-service-allowlist-verification) describes.
- If you receive KMS key errors during build, you may have to manually turn
  the keys back on in [KMS
  Management](https://console.cloud.google.com/security/kms/keyrings). If you
  receive these additional errors, please wait \~1 minute and rerun
  `terraform apply`
- On Windows workstations, clone the repository and run all commands inside a WSL2 Linux filesystem (for example, `~/stellar-engine`) as documented in [Prerequisites](prerequisites.md#local-workstation) so POSIX scripts and the shared blueprint symlinks under `blueprints/fedramp-high/` targeting `blueprints/il5/` work properly.
- If you run into billing/quota issues, make sure your quota project is set. You can set it by running `gcloud auth application-default set-quota-project ${FAST_PREFIX}-prod-iac-core-0`, or change it to a project of your choice.
