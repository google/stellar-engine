# Tenant engineering and onboarding guide

Use this guide to onboard workload teams onto a Stellar Engine landing zone. It covers keyless developer and CI/CD auth, corporate TLS proxies, tenant guardrails, SIEM log exports, and IPv6 dual-stack design.

Platform teams maintain the core landing zone stages. Tenant teams consume curated stage outputs inside isolated folders, projects, and subnets. Review [Naming convention](./naming-convention.md) and [CUI and sensitive-data metadata hygiene](#cui-and-sensitive-data-metadata-hygiene) before naming projects, buckets, labels, or groups so sensitive data never enters control-plane logs.

## 1. Tenant onboarding checklist

Complete governance checks before platform teams provision tenant resources across Stages 1, 2, and 4.

### Governance and access prerequisites

Tenant IAM groups grant access to engineering and operations staff only, never application end users.

1. Complete required security awareness training and sign rules of behavior and privileged access agreements.
2. Name the mission owner, security contact, target compliance regime, and target environments (`dev`, `test`, `prod`).
3. Request membership in per-environment groups backed by phishing-resistant MFA. Map groups to least-privilege roles or Stage 0 separation-of-duties roles (`tenant_project_admin`, `tenant_key_manager`, `tenant_readonly`, `tag_editor`).
4. Confirm environment promotion gates with the Authorizing Official so testing precedes production approval per [Path to authorization](./path-to-authorization.md).

### Ordered platform provisioning path

Run each landing zone stage in dependency order so folders, networks, projects, keys, and logs stay aligned.

| Stage | Platform action | Verification artifact |
| :--- | :--- | :--- |
| Stage 0 | Enable optional SoD roles (`enable_tenant_sod_roles = true`) and register OIDC providers in [0-bootstrap](../fast/stages-aw/0-bootstrap/README.md) | `0-bootstrap.auto.tfvars.json` (`custom_roles`, `automation`) |
| Stage 1 | Create environment folders and top-level hierarchy in [1-resman](../fast/stages-aw/1-resman/README.md) | `1-resman.auto.tfvars.json` (`folder_ids.envs`) |
| Stage 2 | Allocate tenant subnets on Shared VPC hosts (or NCC spokes) in [2-networking-a-fedramp](../fast/stages-aw/2-networking-a-fedramp/README.md) or [2-networking-b-il5-ngfw](../fast/stages-aw/2-networking-b-il5-ngfw/README.md) | `2-networking.auto.tfvars.json` (`host_project_ids`) and `shared_vpc_subnet_allowlist` |
| Stage 4 | Copy [example-tenant.yaml.sample](../fast/stages-aw/4-tenant-factory/data/tenants/example-tenant.yaml.sample), validate with [tenant.schema.json](../fast/stages-aw/4-tenant-factory/schemas/tenant.schema.json), and apply [4-tenant-factory](../fast/stages-aw/4-tenant-factory/README.md) | `tenant_folders`, `tenant_projects`, `tenant_service_accounts`, `tenant_state_buckets` |
| Verification | Check `kms_services` CMEK grants, `vpc_sc_perimeter` membership, and log delivery to central buckets and SIEM topics | Clean `terraform plan` and `cloudaudit.googleapis.com` logs |

### Billing linkage and API enablement rules

Stage 4 enforces strict project creation and API controls so tenant manifests cannot weaken Assured Workloads guardrails.

* Confirm whether the platform uses `billing_linkage_mode = "managed"` (Terraform links `billing_account.id` directly) or `external_gate` (an external workflow links billing before API activation).
* Request needed APIs in the tenant YAML `services` list. Stage 4 denylists `roles/serviceusage.serviceUsageAdmin`, and tenant SoD roles omit `serviceusage.services.enable`.
* Check every API against the Assured Workloads supported products list for your regime. Complete the [Service security review template](./service-security-review-template.md) before requesting a new API on workload allowlists.
* Note that standalone Cloud Functions APIs sit outside strict IL5 baselines. Deploy serverless container workloads on Cloud Run when required by regime scope.
* Never request per-tenant `gcp.restrictServiceUsage` overrides. Stage 4 blocks per-tenant `org_policies` to stop `inherit_from_parent = false` drift and Assured Workloads violations.

### CUI and sensitive-data metadata hygiene

Never embed Controlled Unclassified Information (CUI), Personally Identifiable Information (PII), classification markings, or mission-sensitive operational identifiers in Google Cloud resource metadata. Cloud control planes replicate metadata outside customer-managed encryption (CMEK) boundaries and emit resource identifiers into global billing, routing, support, and audit telemetry.

Apply this restriction across every metadata surface in the landing zone:

* Google Cloud resource names, project IDs, project display names, and folder display names
* Globally unique Cloud Storage bucket names, Pub/Sub topic names, BigQuery dataset names, and KMS key names
* Resource labels, Resource Manager tag keys and values, and network tags
* IAM group email addresses, service account names, and custom error or description strings

Follow the formatting rules in [Naming convention](./naming-convention.md) and use opaque, non-sensitive organizational prefixes, cost-center codes, and generic application slugs (such as `acme-il5-prod-app-0`) so resource names remain deterministic without disclosing sensitive mission or personal information.

## 2. Keyless local development and CI/CD authentication

Stellar Engine enforces `iam.disableServiceAccountKeyCreation` and `iam.disableServiceAccountKeyUpload`. Never create, download, or store JSON service account keys. Use short-lived service account impersonation locally and Workload Identity Federation in CI/CD.

### Local developer workflow

Use Application Default Credentials (ADC) with service account impersonation for local `gcloud` checks and read-only `terraform plan` runs.

1. Clear stale auth or impersonation variables whenever you switch environments or stages:
   ```bash
   unset GOOGLE_APPLICATION_CREDENTIALS
   unset GOOGLE_IMPERSONATE_SERVICE_ACCOUNT
   unset CLOUDSDK_AUTH_IMPERSONATE_SERVICE_ACCOUNT
   ```
2. Sign in and refresh ADC with your org identity (add `--no-launch-browser` in remote terminals or VDI):
   ```bash
   gcloud auth login --update-adc
   ```
3. Set up impersonated ADC for the tenant deployer service account, or export `GOOGLE_IMPERSONATE_SERVICE_ACCOUNT` for one shell session:
   ```bash
   DEPLOYER_SA="sa-deployer@acme-dev-app-0.iam.gserviceaccount.com"
   gcloud auth application-default login \
     --impersonate-service-account="$DEPLOYER_SA"
   gcloud auth application-default set-quota-project acme-dev-app-0
   ```
4. Check your active account and quota project with `gcloud auth list` and `gcloud config list` before running Terraform.

Set `impersonate_service_account` on both the Terraform providers and the GCS backend. Pass partial backend settings with `-backend-config` and give each root module a unique state prefix so separate stacks never overwrite one state file.

```hcl
terraform {
  backend "gcs" {}
}

provider "google" {
  impersonate_service_account = var.deployer_service_account
  billing_project             = var.quota_project_id
  user_project_override       = true
}

provider "google-beta" {
  impersonate_service_account = var.deployer_service_account
  billing_project             = var.quota_project_id
  user_project_override       = true
}
```

Initialize the backend using Stage 4 outputs (`tenant_state_buckets` and `tenant_service_accounts`):

```bash
terraform init \
  -backend-config="bucket=acme-dev-tfstate-0" \
  -backend-config="prefix=workloads/app-0/network" \
  -backend-config="impersonate_service_account=${DEPLOYER_SA}"
```

Confirm the platform team granted `roles/iam.serviceAccountTokenCreator` (for human groups) or `roles/iam.workloadIdentityUser` (for CI/CD) on the target service account before impersonating it. Exclude `.terraform/`, `*.tfstate*`, `*.tfplan`, and temp credential files in `.gitignore`.

### Tenant CI/CD Workload Identity Federation

Stage 4 denylists `roles/iam.workloadIdentityPoolAdmin` on tenant folders and projects. Platform admins manage Workload Identity Federation pools and OIDC providers in Stage 0 (`federated_identity_providers`). For private GitLab or GitHub Enterprise servers that cannot serve a public JWKS URL to Google Cloud, operators upload keys via `custom_settings.jwks_json` and rotate them on a set schedule.

Bind `roles/iam.workloadIdentityUser` on a tenant workload service account under `projects.<project>.service_accounts.<sa>.iam` in your Stage 4 manifest. Use the numeric **project number** of the pool host project in the `principalSet` URI, not the project ID. Always scope the provider `attribute_condition` to protected branches or tags (such as `assertion.ref_protected == 'true'` on GitLab or an explicit `ref` on GitHub) rather than repo path alone.

```yaml
# Excerpt under projects.<project>.service_accounts in a Stage 4 tenant manifest
service_accounts:
  ci-deployer:
    display_name: Tenant CI/CD deployer service account
    iam:
      roles/iam.workloadIdentityUser:
        - principalSet://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/ci-pool/attribute.project_path/org-group/app-repo
```

In a private GitLab CI job, swap the OIDC `id_tokens` JWT for a short-lived Google Cloud credential file using `umask 077`. Delete temporary token files in `after_script`.

```yaml
deploy-plan:
  id_tokens:
    GITLAB_OIDC_TOKEN:
      aud: https://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/ci-pool/providers/gitlab-private
  script:
    - umask 077
    - printf '%s' "$GITLAB_OIDC_TOKEN" > "${CI_PROJECT_DIR}/.oidc_token"
    - gcloud iam workload-identity-pools create-cred-config
        "projects/123456789012/locations/global/workloadIdentityPools/ci-pool/providers/gitlab-private"
        --service-account="ci-deployer@acme-dev-app-0.iam.gserviceaccount.com"
        --credential-source-file="${CI_PROJECT_DIR}/.oidc_token"
        --output-file="${CI_PROJECT_DIR}/.gcp_cred.json"
    - export GOOGLE_APPLICATION_CREDENTIALS="${CI_PROJECT_DIR}/.gcp_cred.json"
    - terraform init -input=false -no-color
    - terraform plan -input=false -no-color -lock=false
  after_script:
    - rm -f "${CI_PROJECT_DIR}/.oidc_token" "${CI_PROJECT_DIR}/.gcp_cred.json"
```

## 3. Corporate TLS-inspecting proxy and custom CA configuration

Workstations, virtual desktops, and private CI/CD runners behind TLS-inspecting proxies must trust the corporate root and intermediate CA chain across the OS, Terraform, `gcloud`, and the Stellar Engine CLI.

### Trust store and environment variable precedence

Export the corporate CA bundle as PEM and add it to the OS trust store so Terraform and Go clients verify TLS cleanly. Then set env vars for Python tools and `gcloud`.

1. Install the corporate PEM file in the Linux or WSL2 trust store:
   ```bash
   sudo cp /path/to/corporate-root-ca.pem /usr/local/share/ca-certificates/corporate-root-ca.crt
   sudo update-ca-certificates
   ```
2. Export CA bundle and proxy variables in your shell profile, keeping local and metadata hosts in `NO_PROXY`:
   ```bash
   export SSL_CERT_FILE="/etc/ssl/certs/ca-certificates.crt"
   export REQUESTS_CA_BUNDLE="/etc/ssl/certs/ca-certificates.crt"
   export CLOUDSDK_CORE_CUSTOM_CA_CERTS_FILE="/etc/ssl/certs/ca-certificates.crt"
   export HTTPS_PROXY="http://proxy.example.com:8080"
   export HTTP_PROXY="http://proxy.example.com:8080"
   export NO_PROXY="127.0.0.1,localhost,169.254.169.254,metadata.google.internal"
   ```
3. Set matching `gcloud` properties if you want persistent SDK defaults:
   ```bash
   gcloud config set core/custom_ca_certs_file /etc/ssl/certs/ca-certificates.crt
   gcloud config set proxy/type http
   gcloud config set proxy/address proxy.example.com
   gcloud config set proxy/port 8080
   ```
4. Test the TLS chain and proxy path before running deploys:
   ```bash
   gcloud info --run-diagnostics --check-certs=compute.googleapis.com
   ```

The Stellar Engine CLI detects custom CA and proxy settings in strict order. `REQUESTS_CA_BUNDLE`, `CURL_CA_BUNDLE`, and `SSL_CERT_FILE` override `CLOUDSDK_CORE_CUSTOM_CA_CERTS_FILE`, which overrides `gcloud` `core/custom_ca_certs_file` and `proxy/*` properties.

### REST transport and Python strict X.509 checks

Some corporate VPNs and TLS proxies break HTTP/2 gRPC streams even when CA trust works. Switch the Stellar Engine CLI to HTTPS REST mode when gRPC calls hang or fail:

```bash
stellar preflight --transport rest
```

Run `export STELLAR_GCP_TRANSPORT=rest` to keep REST transport active for the shell session.

Python 3.13 and newer enforce strict X.509 checks (`VERIFY_X509_STRICT`) and reject proxy root CAs that lack an Authority Key Identifier extension. Reissue the proxy CA with an Authority Key Identifier extension, or pin `CLOUDSDK_PYTHON` to the Cloud SDK bundled Python binary as a short-term workaround.

> [!CAUTION]
> NEVER set `gcloud config set auth/disable_ssl_validation true` (or `disable_ssl_validation`), `GIT_SSL_NO_VERIFY=true`, or global Python `ssl.VERIFY_X509_STRICT = 0` overrides via `sitecustomize.py`. Disabling TLS checks violates NIST SP 800-53 SC-8 and SC-23 and exposes tokens to interception.

## 4. Tenant guardrail quick reference and network topology

Tenant projects inherit controls across four planes: Cloud HSM CMEK, VPC Service Controls, Organization Policies (baseline plus opt-in packs in [org-policy-packs](../fast/assets/org-policy-packs/README.md)), and IAM Deny or Stage 4 RBAC bounds.

### Compliant tenant Terraform configurations

Match workload Terraform settings to enforced landing zone policies so applies pass on the first run.

| Service | Enforced or opt-in guardrail | Required tenant Terraform setting |
| :--- | :--- | :--- |
| Cloud Run | `run.allowedIngress` (`is:internal-and-cloud-load-balancing`) | Set `ingress = "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"`. Exact match rejects `INGRESS_TRAFFIC_INTERNAL_ONLY` (`internal`). |
| Cloud SQL | `sql.restrictPublicIp` and `sql.restrictAuthorizedNetworks` | Set `ip_configuration.ipv4_enabled = false`, use private VPC or PSC, and omit `authorized_networks`. |
| Compute Engine | `compute.vmExternalIpAccess` and `compute.requireShieldedVm` | Omit `access_config` on NICs and turn on Secure Boot, vTPM, and Integrity Monitoring. |
| Load Balancing | `compute.restrictLoadBalancerCreationForTypes` (`in:INTERNAL`), `compute.disableGlobalLoadBalancing` | Use regional internal load balancers and regional TLS certs only. |
| Cloud Storage | `storage.publicAccessPrevention`, `uniformBucketLevelAccess`, `secureHttpTransport`, `restrictNonCmekServices` | Set `public_access_prevention = "enforced"`, `uniform_bucket_level_access = true`, and a regional HSM CMEK key. |
| Dataflow | `dataflow.managed.disableUsePublicIps`, `gcp.restrictNonCmekServices` | Set `ip_configuration = "WORKER_IP_PRIVATE"` and grant CMEK decrypt to Dataflow and Compute agents. |
| Cloud Build | `custom.cloudBuildWorkerPoolNoPublicEgress` | Use a private worker pool with `worker_config.no_external_ip = true` (`--no-public-egress`). |
| GKE | `container.managed.*` pack, `custom.gkeRequirePrivateControlPlane` | Use private nodes, private endpoint, WIF, Secrets encryption, Dataplane V2, and a custom node SA. |
| Cloud KMS | `cloudkms.allowedProtectionLevels` (`is:HSM`), `gcp.restrictCmekCryptoKeyProjects` | Use `HSM` keys in approved key projects listed by project ID, never project number. Post-quantum keys exist only at `SOFTWARE`, so create them in a project tagged `pqc-kms/software-keys` under the [pack exception](../fast/assets/org-policy-packs/README.md#cloud-kms-post-quantum-software-key-exception) as [Post-quantum key projects](#post-quantum-key-projects) describes. |
| DNS, AR, BigQuery, Pub/Sub | Dry-run custom constraint pack (`custom.*`) | Use private DNS zones, standard or virtual AR repos, native BigQuery datasets, and pull subscriptions. |

### IAM Deny and Stage 4 RBAC boundaries

Even when an IAM allow binding exists, platform IAM Deny policies and Stage 4 manifest denylists block privileged actions across tenant folders:

* Stage 4 rejects broad administrative roles on tenant folders and projects, including `roles/owner`, `roles/editor`, `roles/resourcemanager.projectIamAdmin`, `roles/serviceusage.serviceUsageAdmin`, `roles/iam.workloadIdentityPoolAdmin`, `roles/cloudkms.admin`, and `roles/logging.admin`.
* Bind `roles/iam.serviceAccountUser`, `roles/iam.serviceAccountTokenCreator`, and `roles/iam.workloadIdentityUser` strictly on individual workload service accounts under `projects.<project>.service_accounts.<sa>.iam`, never at the project level.
* Platform IAM Deny policies protect shared KMS key management, central logging sinks, Pub/Sub SIEM topics, and Secret Manager assets regardless of inherited project roles.

### Self-service dry-run inspection and exceptions

Org Policy and VPC Service Controls dry-run checks log to each project's `cloudaudit.googleapis.com/policy` stream, not the org `_Default` bucket. Query your workload project by project ID (never project number) to catch denials before enforcement:

```bash
gcloud logging read \
  'protoPayload.metadata.dryRunResult="DENIED" AND protoPayload.metadata.liveResult="ALLOWED"' \
  --project=acme-dev-app-0 \
  --freshness=14d \
  --limit=50 \
  --format='table(timestamp,protoPayload.metadata.constraint,protoPayload.metadata.checkedValue,protoPayload.methodName)'
```

For VPC Service Controls dry-run logs, filter on `protoPayload.metadata.dryRun=true`. See [Guardrails review rubric and test plan](./guardrails-rubric-and-test-plan.md) for block/allow tests and Policy Simulator commands. For a narrow, time-bounded exception, write an ADR with [template.md](./adr/template.md) and follow [Assured Workloads Day-2 operations](./assured-workloads-operations.md).

### Post-quantum key projects

Cloud KMS offers post-quantum key encapsulation and signing keys at the `SOFTWARE` protection level only, so an `is:HSM`-only `cloudkms.allowedProtectionLevels` policy blocks them in ordinary key projects. Request a dedicated post-quantum key project through the exception process above, and name the workload, the algorithms, and the principals that encapsulate, decapsulate, or sign. The platform security team binds the `pqc-kms/software-keys` tag to that one project and never to a folder, and controls who can bind it, as the [post-quantum software key exception](../fast/assets/org-policy-packs/README.md#cloud-kms-post-quantum-software-key-exception) describes. Define keys in that project with `protection_level = "SOFTWARE"` as [Protection level and post-quantum keys](../fast/stages-aw/3-security/README.md#protection-level-and-post-quantum-keys) shows, or deploy the [post-quantum envelope encryption blueprint](../blueprints/stand-alone/pqc-kem-envelope/README.md) there, and keep CMEK keys in `HSM` key projects.

### Shared VPC subnets versus per-tenant VPC spokes

Stage 4 attaches tenant projects as Shared VPC service projects by default. Stage 2b also supports Network Connectivity Center (NCC) hub transit (`transit_mode = "ncc"`). Compare both models before choosing a tenant network layout.

| Dimension | Shared VPC per environment (Stage 4 default) | Dedicated per-tenant VPC spoke on NCC hub |
| :--- | :--- | :--- |
| East-west isolation | Subnets in one VPC route directly unless VPC or folder firewalls block them | Inter-tenant traffic traverses the central VDSS NGFW for L7 inspection |
| Incident containment | Quarantine individual VMs or subnets with firewall rules | Hard-disconnect an entire tenant by detaching one NCC spoke |
| Service-agent blast radius | Opt-in host presets (like GKE `roles/compute.securityAdmin`) span all tenants on that host | Host network IAM stays scoped to a single tenant VPC |
| Quota and capacity math | Low VPC and route usage; scales across hundreds of tenants | NCC allows 250 active spokes per hub (1,000 total); roughly 80 tenants at 3 env spokes each |
| Operational effort | Central subnet allocation checked by `shared_vpc_subnet_allowlist` | Needs per-tenant routing, DNS peering, PSC endpoints, and non-overlapping IPAM |

When using dedicated per-tenant spokes on NCC, reserve hub and shared-services spokes first and plan a multi-hub topology before approaching the 250 active VPC spokes per hub limit.

## 5. SIEM Pub/Sub keyless consumer onboarding and log routing

Stage 0 provides multi-tier, multi-region Pub/Sub SIEM export via `siem_export` in [0-bootstrap](../fast/stages-aw/0-bootstrap/README.md). Align log retention, tier routing, and subscriber auth before wiring up an external SIEM.

### Cloud Logging retention and OMB M-21-31 alignment

Balance Cloud Logging retention against external SIEM storage to satisfy NIST SP 800-53 AU-11 and OMB M-21-31 without paying twice for long-term logs.

* The `_Required` Cloud Logging bucket keeps Admin Activity, System Event, and Access Transparency logs for 400 days and cannot be modified.
* The `_Default` bucket retains logs for 30 days. Stage 0 org log buckets default to 365 days and support bucket locks for immutability.
* Pub/Sub topics hold unacknowledged messages for up to 7 days by default. An active pull consumer MUST run continuously to prevent log loss.
* Decide up front whether long-term OMB M-21-31 retention (12 months active plus 18 months cold) lives in locked cloud buckets or in the external SIEM. Document that boundary in the System Security Plan.

### Three-tier SIEM log routing catalog

Split Cloud Logging sinks into three tiers so high-priority security logs get dedicated throughput and alerting.

| Tier | Telemetry category | Example log sources and filters |
| :--- | :--- | :--- |
| Tier 1 | Audit, identity, and core flow logs | Cloud Audit Logs (`activity`, `data_access`, `system_event`, `policy`), VPC Flow Logs, Access Transparency |
| Tier 2 | Perimeter, firewall, and edge logs | VPC/folder firewalls, NGFW mTLS syslog ([syslog-collector](../blueprints/il5/syslog-collector/README.md)), Cloud Armor, regional LB, Cloud DNS, Secure Web Proxy |
| Tier 3 | Host, workload, and app logs | Guest OS and bastion syslog, directory auth logs, GKE container and Kubernetes audit logs, app logs |

### Keyless SIEM consumer setup and verification

Authenticate external SIEM ingestors via Workload Identity Federation (or an attached GCE/GKE service account for in-cloud collectors). Never mint static JSON keys or relax `iam.disableServiceAccountKeyCreation` for a SIEM connector.

1. Exchange the SIEM workload token at `https://sts.googleapis.com/v1/token` over Private Service Connect (`restricted.googleapis.com` TCP 443) or approved private transit.
2. Impersonate the SIEM subscriber service account via `https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/<SIEM_SA>:generateAccessToken`.
3. Pull messages from each regional subscription using `roles/pubsub.subscriber` bound strictly at the **subscription** level.

> [!IMPORTANT]
> Do NOT grant the SIEM subscriber principal any Cloud KMS decrypt role (`roles/cloudkms.cryptoKeyDecrypter` or `roles/cloudkms.cryptoKeyEncrypterDecrypter`) on the topic CMEK key. Pub/Sub's Google-managed service agent (`service-<PROJECT_NUMBER>@gcp-sa-pubsub.iam.gserviceaccount.com`) decrypts CMEK messages transparently before delivery.

Run these checks to verify topic CMEK, regional storage pinning, subscription health, and least-privilege IAM before cutover:

```bash
LOG_PROJECT="acme-prod-audit-logs-0"
TOPIC="siem-tier-1-us-east4"
SUB="siem-tier-1-us-east4-pull"

# Confirm regional CMEK key and single-region message storage policy
gcloud pubsub topics describe "$TOPIC" \
  --project="$LOG_PROJECT" \
  --format='yaml(kmsKeyName,messageStoragePolicy)'

# Confirm ACTIVE state, 60-second ack deadline, and non-expiring policy
gcloud pubsub subscriptions describe "$SUB" \
  --project="$LOG_PROJECT" \
  --format='yaml(state,ackDeadlineSeconds,messageRetentionDuration,expirationPolicy)'

# Confirm roles/pubsub.subscriber is bound only to the dedicated SIEM principal
gcloud pubsub subscriptions get-iam-policy "$SUB" \
  --project="$LOG_PROJECT"
```

## 6. IPv6 dual-stack and NGFW bypass considerations

Verify your IPv6 organization policy posture whenever a landing zone inspects traffic through an IPv4-only Next-Generation Firewall.

### Preventing unintended IPv6 NGFW bypass

Stage 0's default [networking_policy.yaml](../fast/stages-aw/0-bootstrap/data/org-policies/networking_policy.yaml) leaves `compute.disableAllIpv6`, `compute.disableVpcExternalIpv6`, `compute.disableVpcInternalIpv6`, and `compute.disableHybridCloudIpv6` set to `enforce: false`. Meanwhile, Stage 2b's Palo Alto VM-Series [bootstrap.xml.tpl](../fast/stages-aw/2-networking-b-il5-ngfw/templates/bootstrap.xml.tpl) disables IPv6 on dataplane NICs (`<ipv6-enable>no</ipv6-enable>`), and Stage 2b NCC spokes install an IPv4-only `0.0.0.0/0` `next_hop_ilb` route.

Google Cloud routes IPv6 separately from IPv4 static routes. Enabling dual-stack (`IPV4_IPV6`) subnets with `ipv6_access_type = EXTERNAL` or uninspected IPv6 routes inside an IPv4-only NGFW landing zone can bypass Layer 7 inspection.

* Enforce `compute.disableVpcExternalIpv6` (or `compute.disableAllIpv6`) at the Assured Workloads or workload folder while operating an IPv4-only NGFW tier.
* Audit existing subnets and firewall rules for `::/0` or IPv6 prefixes before enabling IPv6 constraints or dual-stack workloads.

### Dual-stack IPv6 design checklist

When enabling dual-stack IPv6 for federal transition mandates, verify each control below before allowing dual-stack tenant subnets:

1. Use custom-mode VPCs. Separate `INTERNAL` IPv6 subnets (ULA `/64`) from `EXTERNAL` IPv6 subnets (GUA `/64`), keeping `EXTERNAL` ranges inside inspected DMZ zones only.
2. Enable IPv6 dataplane interfaces, `::/0` next-hop routes, and symmetric IPv6 firewall policies on central NGFW appliances before attaching dual-stack spokes.
3. Account for the implied IPv6 ingress deny rule. Allow required RFC 4890 ICMPv6 types (such as Packet Too Big and Neighbor Discovery) and drop deprecated routing headers.
4. Route Private Google Access IPv6 ranges: `2600:2d00:0002:1000::/56` (or `/64` for hybrid links) for `restricted.googleapis.com` and `2600:2d00:0002:2000::/56` for `private.googleapis.com`.
5. Use VPC-native alias IPs and Dataplane V2 on dual-stack GKE clusters, and pair IPv4 and IPv6 forwarding rules on regional internal load balancers.
6. Configure `IPV4_IPV6` stacks with MP-BGP or parallel sessions on HA VPN and Interconnect, and expose managed services such as Cloud SQL over private IPv6 via PSC.

## 7. Related documentation

Review these linked guides for stage details, recovery steps, and compliance controls:

* Read [4-tenant-factory](../fast/stages-aw/4-tenant-factory/README.md) for tenant YAML schema fields, IAM denylists, and safe offboarding.
* Follow [Terraform pipeline recovery runbook](./runbooks/terraform-pipeline-recovery.md) when CI/CD plans, applies, or state locks fail.
* Use [Service security review template](./service-security-review-template.md) and [Guardrails review rubric and test plan](./guardrails-rubric-and-test-plan.md) when authorizing new Google Cloud APIs.
* Review [Naming convention](./naming-convention.md) alongside [CUI and sensitive-data metadata hygiene](#cui-and-sensitive-data-metadata-hygiene) before choosing resource prefixes, labels, or group names.
