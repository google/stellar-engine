# Stellar Engine Deployment Prerequisites

This checklist centralizes the setup items required before running the Stellar
Engine deployment guide. The detailed deployment flow remains in the
[DDG](ddg.md); use this file as the prerequisite checklist before starting
Stage 0.

Run the `stellar preflight` command to verify most of this checklist
automatically. The [CLI README](../cli/README.md) lists its flags and every
check it performs.

## Local Workstation

- Use a POSIX-compliant shell environment: Linux, macOS, WSL2 on Windows workstations, or Google Cloud Shell for non-IL deployments only. Google Cloud Shell must be disabled in IL2, IL4, and IL5 organizations per [Cloud Shell restrictions](security-best-practices.md#4-cloud-shell-restrictions); use a local workstation or approved bastion host instead.
  - Native Windows terminals (PowerShell, `cmd.exe`, Git Bash/`MINGW64`, or Cygwin) are not supported because stage linking (`fast/stage-links.sh`) and automation scripts (`scripts/*.sh`) rely on POSIX path resolution, `ln -s` symbolic links, and standard Unix utilities. Clone the repository and run all commands inside a WSL2 Linux filesystem (for example, `~/stellar-engine`) rather than a mounted Windows drive (`/mnt/c/...`) to avoid CRLF line-ending and symlink permission issues.
- Clone the Stellar Engine repository.
- Install the [Google Cloud SDK](https://cloud.google.com/sdk/docs/install).
- Install the Terraform version that the `required_version` constraints in
  the `modules/*/versions.tf` files require.
- Install [uv](https://docs.astral.sh/uv/getting-started/installation/) to
  run the `stellar` command from the `cli/` project.
- Install [jq](https://jqlang.github.io/jq/download/).
- Authenticate with Google Cloud:
  - `gcloud auth login`
  - `gcloud config set project <bootstrap_project_id>`
  - `gcloud auth application-default login`
- Verify the checklist with the following `stellar preflight` command, and
  fix every failed check before Stage 0.

  ```bash
  uv run --project cli stellar preflight --org <organization_id> \
    --billing-account <billing_account_id> --project <bootstrap_project_id> \
    --prefix <prefix> --regime <compliance_regime> --region <region>
  ```

## Google Cloud Organization

- Have a Google Cloud Organization available.
- If this is a new organization, sign in to `admin.google.com` at least once.
- Complete domain verification for the organization.
- Capture the organization values needed by
  `fast/stages-aw/0-bootstrap/terraform.tfvars`:
  - `organization.domain`
  - `organization.id`
  - `organization.customer_id`
- Ensure the deploying user is a Google Workspace Super Admin when required for
  the initial setup.

## Bootstrap Project

- Create a bootstrap Google Cloud project if one does not already exist.
- Enable billing on the bootstrap project.
- Set the active gcloud project to the bootstrap project before Stage 0.
- Capture the bootstrap variables used by
  `fast/stages-aw/0-bootstrap/terraform.tfvars`:
  - `billing_account.id`
  - `bootstrap_project`
  - `regions.primary`
  - `prefix`
  - `alert_email`
  - `assured_workloads.regime`
  - `assured_workloads.location`

## Required APIs

Enable the Stage 0 prerequisite APIs in the bootstrap project before running
Terraform.

> [!TIP]
> Run [`./fast/stages-aw/0-bootstrap/enableServices.sh`](../fast/stages-aw/0-bootstrap/enableServices.sh)
> from the repository root after setting the active `gcloud` project to enable
> the 12 core Stage 0 APIs automatically. Alternatively, enable each service
> listed below manually in the console or with the `gcloud services enable`
> command.

The `enableServices.sh` script enables these services:

- `iam.googleapis.com`
- `cloudkms.googleapis.com`
- `pubsub.googleapis.com`
- `serviceusage.googleapis.com`
- `cloudresourcemanager.googleapis.com`
- `bigquery.googleapis.com`
- `assuredworkloads.googleapis.com`
- `cloudbilling.googleapis.com`
- `logging.googleapis.com`
- `monitoring.googleapis.com`
- `iamcredentials.googleapis.com`
- `orgpolicy.googleapis.com`

## Initial IAM Grants

Grant the deploying user the organization-level roles required for the initial
bootstrap.

> [!TIP]
> Run [`./fast/stages-aw/0-bootstrap/setIAM.sh`](../fast/stages-aw/0-bootstrap/setIAM.sh)
> `<user_email> <organization_id>` from the repository root, such as
> `./fast/stages-aw/0-bootstrap/setIAM.sh admin@example.com 123456789012`, to
> grant the required organization-level roles from the
> [`setIAM.yaml.sample`](../fast/stages-aw/0-bootstrap/setIAM.yaml.sample)
> template automatically while preserving existing IAM bindings. That template
> also grants the `roles/resourcemanager.projectDeleter` role, so review it
> before applying the policy in production. If your billing account belongs to
> another organization, grant the `roles/billing.admin` role directly on the
> billing account as well. Alternatively, grant each role below manually at the
> organization level.

The bootstrap checklist includes these roles:

- `roles/axt.admin`
- `roles/assuredworkloads.admin`
- `roles/billing.admin`
- `roles/logging.admin`
- `roles/resourcemanager.organizationAdmin`
- `roles/orgpolicy.policyAdmin`
- `roles/iam.organizationRoleAdmin`
- `roles/owner`
- `roles/resourcemanager.projectCreator`
- `roles/iam.serviceAccountAdmin`
- `roles/iam.serviceAccountTokenCreator`
- `roles/resourcemanager.tagAdmin`
- `roles/resourcemanager.tagUser`

A shared billing account whose IAM you cannot change still works with Stage 0.

- Set `no_iam = true` in the Stage 0 `billing_account` variable, so Stage 0
  skips every billing IAM binding.
- Grant `roles/billing.user` on the billing account instead of
  `roles/billing.admin`, because Stage 0 then only links new projects to it.
- Pass the `--billing-no-iam` flag to `stellar preflight` to test that
  permission.

When `deploy_org_resources.iam` is set to `false` in Stage 0 (folder-scoped
deployments where Terraform does not manage organization-level IAM), grant the
following roles manually to the Stage 0 automation service accounts created in
`<prefix>-prod-iac-core-0` after the initial bootstrap apply so subsequent
runs and CI/CD triggers succeed (see
[Stage 0 Organization IAM](../fast/stages-aw/0-bootstrap/README.md#organization-iam)):

- On the organization (`organizations/<organization_id>`):
  - `roles/assuredworkloads.admin` to `<prefix>-prod-bootstrap-0` (covers both
    `google_assured_workloads_workload.primary` and folder-level organization
    policies; add `roles/orgpolicy.policyAdmin` as well if managing custom
    constraints).
  - `roles/assuredworkloads.reader` (or `roles/assuredworkloads.viewer`) to
    `<prefix>-prod-bootstrap-0r` so read-only CI/CD `terraform plan` runs can
    read the organization-scoped Assured Workloads workload.
  - Grant the matching roles to `<prefix>-prod-resman-0` and
    `<prefix>-prod-resman-0r` if Stage 1 manages organization policies or
    Assured Workloads resources.
  - For Stage 2 (`module.firewall-policy-default`), grant either the custom
    role `organizations/<organization_id>/roles/tenantNetworkAdmin` (from
    `fast/stages-aw/0-bootstrap/data/custom-roles/tenant_network_admin.yaml`,
    granting only `compute.globalOperations.get`) or the predefined role
    `roles/compute.orgFirewallPolicyUser` to `<prefix>-prod-resman-net-0` so
    Terraform can poll organization-scoped hierarchical firewall policy LROs.
  - For Stage 3 when `vpc_sc.resource_discovery.enabled = true`, grant
    `roles/cloudasset.viewer` to `<prefix>-security-0` (or disable
    `vpc_sc.resource_discovery.enabled` when `vpc_sc.perimeter_default` is
    unset).
  - If enabling `iam_deny_guardrails` with shared organization-parented tags,
    grant `roles/resourcemanager.tagUser` on the organization (or directly on
    the shared `tagValues/<id>` resources) plus `roles/iam.denyAdmin` at the
    organization scope to `<prefix>-prod-bootstrap-0` (and
    `roles/iam.denyReviewer` to `<prefix>-prod-bootstrap-0r`), because
    folder-scoped `roles/resourcemanager.tagUser` cannot bind an
    organization-parented tag value.
- On the Assured Workloads root folder (`folders/<folder_id>`) when
  `deploy_org_resources.custom_roles` is also `false`:
  - `roles/iam.securityReviewer` to `<prefix>-prod-bootstrap-0r` (and
    `<prefix>-prod-resman-0r` for Stage 1 read-only plans) to supply the
    `getIamPolicy` permissions normally provided by the custom
    `organizationAdminViewer` and `storageViewer` roles.

## Administrative Groups

Create or confirm the required Stage 0 Google Cloud administrative groups
(`0-bootstrap/variables.tf`; `gcp-support` aliases to `gcp-devops` by default):

- `gcp-billing-admins@<domain>`
- `gcp-devops@<domain>`
- `gcp-organization-admins@<domain>`
- `gcp-vpc-network-admins@<domain>`
- `gcp-security-admins@<domain>`

## Organization Features And Quotas

- Enable Access Transparency for the organization.
- Confirm project quota before deployment. Budget at least
  `10 + 6 * <tenants>` new projects (`22` projects for the default
  3-environment, 2-tenant deployment).
- If an Assured Workloads deployment blocks `bigquery.googleapis.com`, review
  the available services in the Assured Workloads folder, allow the BigQuery
  family of APIs, wait for propagation, and rerun the failed Terraform step.

## Stage 0 Configuration Files

Before running Stage 0:

- Copy `fast/stages-aw/0-bootstrap/terraform.tfvars.sample` to
  `fast/stages-aw/0-bootstrap/terraform.tfvars`.
- Copy `fast/stages-aw/0-bootstrap/providers.tf.tmp` to
  `fast/stages-aw/0-bootstrap/0-bootstrap-providers.tf`.
- If deploying without organization-level policy administration permissions, set
  `deploy_org_resources = { org_policies = false }` in Stage 0 `terraform.tfvars`
  to attach baseline policies to the Assured Workloads folder instead (skipping
  organization-only `custom.*` constraints).
- Fill in the values listed in this checklist and in the DDG Variables table.
- Export `FAST_PREFIX` from the Stage 0 `terraform.tfvars` if you want to reuse
  the DDG copy-and-paste commands.

## Corporate proxy and custom CA

Workstations and private CI/CD runners behind a TLS-inspecting proxy must trust the corporate root and intermediate certificate authority chain across the operating system, Terraform, `gcloud`, and the Stellar Engine CLI.

1. Install the corporate PEM bundle in the Linux or WSL2 system trust store so Go and Terraform clients verify TLS certificates:

   ```bash
   sudo cp /path/to/corporate-ca.pem /usr/local/share/ca-certificates/corporate-ca.crt
   sudo update-ca-certificates
   ```

2. Export certificate bundle and proxy variables in your shell profile, keeping loopback and instance metadata hosts in `NO_PROXY`:

   ```bash
   export SSL_CERT_FILE="/etc/ssl/certs/ca-certificates.crt"
   export REQUESTS_CA_BUNDLE="/etc/ssl/certs/ca-certificates.crt"
   export CLOUDSDK_CORE_CUSTOM_CA_CERTS_FILE="/etc/ssl/certs/ca-certificates.crt"
   export HTTPS_PROXY="http://proxy.example.com:8080"
   export HTTP_PROXY="http://proxy.example.com:8080"
   export NO_PROXY="127.0.0.1,localhost,169.254.169.254,metadata.google.internal"
   ```

3. Set persistent `gcloud` properties when needed and verify certificate validation:

   ```bash
   gcloud config set core/custom_ca_certs_file /etc/ssl/certs/ca-certificates.crt
   gcloud config set proxy/type http
   gcloud config set proxy/address proxy.example.com
   gcloud config set proxy/port 8080
   gcloud info --run-diagnostics --check-certs=compute.googleapis.com
   ```

- The Stellar Engine CLI resolves custom CA settings in precedence order: `REQUESTS_CA_BUNDLE`, `CURL_CA_BUNDLE`, and `SSL_CERT_FILE` override `CLOUDSDK_CORE_CUSTOM_CA_CERTS_FILE`, which overrides `gcloud` `core/custom_ca_certs_file`; `HTTPS_PROXY` and `HTTP_PROXY` override `gcloud` `proxy/*` properties.
- Set `STELLAR_GCP_TRANSPORT=rest` or pass `--transport rest` to `stellar preflight` when a TLS-inspecting proxy interrupts HTTP/2 gRPC streams.
- Modern Python TLS defaults enforce `ssl.VERIFY_X509_STRICT` and reject proxy root or intermediate CAs that omit an Authority Key Identifier extension. Reissue the proxy CA certificate with an Authority Key Identifier extension, or temporarily pin `CLOUDSDK_PYTHON` to the Cloud SDK bundled interpreter rather than weakening strict verification globally.

> [!CAUTION]
> Never set `gcloud config set auth/disable_ssl_validation true`, `GIT_SSL_NO_VERIFY=true`, or global `ssl.VERIFY_X509_STRICT = 0` overrides. Disabling TLS validation violates NIST SP 800-53 SC-8 and SC-23 and exposes OAuth tokens and API traffic to interception.

## Related References

- [Detailed Deployment Guide](ddg.md)
- [Stage 0 bootstrap sample tfvars](../fast/stages-aw/0-bootstrap/terraform.tfvars.sample)
- [Stage 0 generated IAM reference](../fast/stages-aw/0-bootstrap/IAM.md)
- [FAST architecture notes](../fast/docs/README.md)
- [Tenant guide proxy configuration](tenant-guide.md#3-corporate-tls-inspecting-proxy-and-custom-ca-configuration)
