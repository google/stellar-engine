# Upgrade to v8.0.0

Use this guide to deploy Stellar Engine v8.0.0 from scratch or upgrade an existing v7.0.0 deployment while preserving stateful Google Cloud resources. Review [CHANGELOG.md](../../CHANGELOG.md) and release pull request [#584](https://github.com/google/stellar-engine/pull/584) alongside these steps before running Terraform.

<!-- BEGIN TOC -->
- [1 Deploy from scratch](#1-deploy-from-scratch)
  - [1.1 Required tooling](#11-required-tooling)
  - [1.2 Deployment workflow changes](#12-deployment-workflow-changes)
  - [1.3 Retired v7.0.0 workarounds](#13-retired-v700-workarounds)
  - [1.4 Known open issues](#14-known-open-issues)
- [2 Upgrade from v7.0.0](#2-upgrade-from-v700)
  - [2.1 AI-assisted upgrade workflow](#21-ai-assisted-upgrade-workflow)
  - [2.2 Manual state migrations](#22-manual-state-migrations)
  - [2.3 Outages and maintenance windows](#23-outages-and-maintenance-windows)
  - [2.4 Multi-pass Terraform applies](#24-multi-pass-terraform-applies)
<!-- END TOC -->

## 1 Deploy from scratch

Follow the [Detailed Deployment Guide](../ddg.md) and [Prerequisites](../prerequisites.md) while applying the tooling updates, workflow changes, retired v7.0.0 workarounds, and open issue mitigations below.

### 1.1 Required tooling

Verify that your workstation and offline provider mirrors meet [docs/prerequisites.md](../prerequisites.md), [default-versions.tf](../../default-versions.tf), and each stage or blueprint `versions.tf` / `provider.tf` before starting Stage 0.

- A POSIX shell on Linux, macOS, a native WSL2 Linux filesystem (required on Windows for POSIX scripts and the `blueprints/fedramp-high/` -> `blueprints/il5/` symlinks), or Google Cloud Shell for FedRAMP Moderate and FedRAMP High deployments only; Cloud Shell must be disabled in IL2, IL4, and IL5 per [Cloud Shell restrictions](../security-best-practices.md#4-cloud-shell-restrictions).
- `git`, Google Cloud SDK (`gcloud`), `jq`, and `python3` with `PyYAML` (or `uv run python tools/check_plan_services.py`) for plan service allowlist checks.
- `terraform >= 1.12.2` (CI validates with `1.13.3`). Root [default-versions.tf](../../default-versions.tf) keeps `hashicorp/google` and `hashicorp/google-beta >= 8.6.0, < 9.0.0`, while all checked-in Stage 0 through Stage 4 `versions.tf` files, `modules/private-service-connect`, vendored CFF `modules/*/versions.tf` (such as `dns`, `kms`, `gcs`, `project`, and `compute-mig`), and updated blueprints now require **`hashicorp/google` and `hashicorp/google-beta >= 8.10.0, < 9.0.0`** (pulling blueprints whose root `provider.tf` lists `>= 8.6.0`, such as `cnap`, `cloud-functions`, `cloud-run`, and `vertex-mlops`, onto `>= 8.10.0` as well).
- Air-gapped provider mirrors updated to `hashicorp/google` and `hashicorp/google-beta >= 8.10.0, < 9.0.0` (caches holding only `8.6.x`–`8.9.x` now fail `terraform init`), plus `hashicorp/local >= 2.0.0`, `hashicorp/time` (`>= 0.9.0` for Stages 0–3, `>= 0.9.1` across 18 blueprints and `< 1.0.0` for Stage 4, `>= 0.12.0` for `gemini-stage-0`, `>= 0.14.0, < 0.15.0` for `fedramp-high/cloud-functions`), `hashicorp/external >= 2.0.0`, `hashicorp/random` (`>= 3.0.0`; `>= 3.6.0` in `gemini-stage-0`), `hashicorp/tls` (`>= 4.0.0`, plus exact `4.0.6` pinned in both `fedramp-high/cnap` and `gemini-stage-0`), `hashicorp/archive >= 2.4.0`, and `hashicorp/null` (permanently required for fresh deployments because `modules/project/main.tf` declares `null_resource.delete_default_network`, as well as during `datastore` and `cloud-functions` state migrations).

### 1.2 Deployment workflow changes

Review these fresh-deployment updates to [docs/ddg.md](../ddg.md) across Stages 0 through 4, operational tooling, and blueprints.

- **Prerequisites and Stage 0 (`0-bootstrap`):** `enableServices.sh` enables all 12 core APIs including `monitoring.googleapis.com`; `setIAM.sh` validates email and numeric organization ID strictly via `jq` and `setIAM.yaml.sample` adds `roles/resourcemanager.tagUser`; `import.sh <organization_id>` runs on Bash 3.2 (macOS) and auto-detects folder mode (`deploy_org_resources.org_policies = false`) targeting `module.root-folder-config[0]`. Request project quota of at least `10 + 6 * <tenants>` (`22` for default 3 environments / 2 tenants; `+1` if `monitoring_project` is enabled) and keep `prefix` to 7 characters or fewer (enforced in Stages 0–3; Stage 4 allows up to 10).
- **Stage 0 CI/CD and core updates:**
  - Secure Source Manager (`type = "ssm"`, configured via `ssm_config`) replaces Cloud Source Repositories (`sourcerepo` is rejected; `ssm` is rejected for `IL4` and `IL5`, which must use `github` or `gitlab`). CI/CD templates split read-only PR/MR `plan` jobs (`*-cicd-1r`) from protected-branch `apply` jobs (`*-cicd-1`).
  - Stage 0 now encrypts organization billing export datasets with CMEK (`billing_kms_key`, defaulting to `module.logging-kms.key_ids["log-sink"]`), defaults `assured_workloads.location` to lowercase `"us"`, and points generated stage provider quota projects at `<prefix>-<env>-iac-core-0` (so deleting the temporary bootstrap project no longer breaks Day-2 runs).
  - Folder logging mode skips the org-only `workspace-audit-logs` sink; by default, org-level deployments add `custom.kmsRotationRequired` and retire `scripts/allow_bq.sh`.
  - `deploy_org_resources.org_policy_custom_constraints` defaults to `deploy_org_resources.org_policies` when unset, decoupling organization-level custom constraint definitions (`custom.kmsRotation`, `custom.kmsRotationRequired`, and `custom.restrictFirewallRanges`) from organization-wide policy enforcement (`0-bootstrap.auto.tfvars.json` retains its 7-key `deploy_org_resources` schema). In folder mode (`deploy_org_resources.org_policies = false`), set `deploy_org_resources.org_policy_custom_constraints = true` to define those custom constraints on `module.organization` (requiring organization-level policy admin permissions) and enforce them on `module.root-folder-config[0]`, or set `org_policies_config.enforce_custom_constraints_on_folder = true` to enforce pre-existing organization custom constraints on `module.root-folder-config[0]` without managing their definitions; setting `deploy_org_resources.org_policies = true` with `org_policy_custom_constraints = false` skips creating those custom constraint definitions on `module.organization`.
  - Folder-mode `local.aw_managed_policies` loads per-regime exclusions from `fast/stages-aw/0-bootstrap/data/assured-workloads/<regime>.yaml` (stripping any `DATA_BOUNDARY_FOR_` prefix and validating `assured_workloads.regime` against `^[A-Z][A-Z0-9_]*$`, with a `_default.yaml` fallback for unlisted regimes and empty exclusions for `COMPLIANCE_REGIME_UNSPECIFIED`). This prevents `409 POLICY_ALREADY_EXISTS` collisions on `compute.requireOsLogin` for `FEDRAMP_MODERATE`, `FEDRAMP_HIGH`, and `IL2` while enforcing previously over-excluded non-AW constraints on non-`IL5` regimes.
- **Stage 0 opt-in guardrails and extensions (all off by default):**
  - Includes `env` ([docs/multi-enclave.md](../multi-enclave.md)), `assured_workloads.existing_folder_id`, `monitoring_project`, `siem_export`, `enable_tenant_sod_roles`, seven org-policy guardrail packs in [fast/assets/org-policy-packs](../../fast/assets/org-policy-packs/README.md), and `iam_deny_guardrails`.
  - Setting `assured_workloads.existing_folder_id` (`folders/<id>` format, mutually exclusive with `assured_workloads.provisioned_resources_parent`) adopts a pre-created Assured Workloads or non-compliance enclave folder without requiring organization-level `roles/assuredworkloads.admin` or recreating the folder (`budgets.tf` falls back `local.folder_name` to `local.enclave_display_name`, and `0-bootstrap.auto.tfvars.json` preserves the three-key `assured_workloads` contract `{ regime, location, folder }`).
  - When enabling `iam_deny_guardrails`, set `provision_org_iam_roles = true` (or pre-grant org-level `roles/iam.denyAdmin`/`roles/iam.denyReviewer`), grant `roles/resourcemanager.tagUser` on the org or shared `tagValues/<id>` in multi-enclave `deploy_org_resources.iam = false` mode, and add Stage 2–4 automation SAs plus operators/groups copying from the outputs bucket to `state_bucket_exception_principals` or `exception_principals` (using IAM v2 `principal://` or `principalSet://` identifiers, not `serviceAccount:` or `group:`) because default `tfstate_bucket_lockdown = true` denies object reads on Stage 0/1 state and outputs buckets to everyone else.
- **Stage 1 (`1-resman`):** `envs_folders[*].admin` is optional; state and output GCS buckets evict legacy convenience ACLs (`roles/storage.legacyObjectOwner`/`Reader`); `outputs.tf` exports `tenant-core-<env>-<tenant>` accounts so Stage 3 `sa_lockdown.sh` disables them by default. Opt-in folder org-policy factories (`factories_config.folder_org_policies`, `tenants[*].org_policies`) and `iam_deny_guardrails` (including `platform_boundary_lockdown`) stay off by default.
- **Stage 2 (`2-networking-a-fedramp` and `2-networking-b-il5-ngfw`):**
  - Both stages replace fatal `one(...)` tenant-subnet lookups with `check "tenant_subnet_mapping"` warnings and add opt-in `enable_psa_vpc_sc = true` for VPC-SC on spoke PSA peerings (covering both automatic `/22` `default-peering` connections and custom `psa_ranges` peerings on Stage 2b). Stage 2a defaults PSC Service Directory registration regions to `var.regions.primary`.
  - Stage 2b honors `var.kms_protection_level` on `vdss-keyring` (fallback `"HSM"`), accepts `map(list(object(...)))` for `var.psa_ranges` across all environments (falling back to `"dev"` if defined), splits NGFW image lookup into `vmseries_image` (`"vmseries-112"`) and `vmseries_image_name` (`"vmseries-flex-byol-1120"`), hardens NGFW Trust `ethernet1/2` to `ping-only`, exposes `ngfw_mig_update_policy`, and adds opt-in `transit_mode = "ncc"`, per-VPC `psc_google_apis`, `dns_forwarding_zones`, `ngfw_stig_config`, `ngfw_syslog_config`, `ngfw_byol_license`, and `iam_deny_guardrails`.
  - DoD IL5 operators copying `2-networking-b-il5-ngfw/terraform.tfvars.sample` must remove the sample `allow-iap-ssh*` (`35.235.240.0/20`) firewall rules and drop `"iap"` from remaining `source_ranges` (such as `allow-hc-nva-ssh-mgmt`) per [Administrative access boundaries](../assured-workloads-operations.md#administrative-access-boundaries).
- **Stage 3 (`3-security`) and optional Stage 4 (`4-tenant-factory`):**
  - Copy `3-security/terraform.tfvars.sample` to `terraform.tfvars` (omitting `kms_keys` deploys zero keys); keys omitting `locations` now create only in `[var.regions.primary]` and inherit `kms_protection_level` when `version_template` is omitted. `data/vpc-sc/restricted-services.yaml` adds 6 IL5 services (`alloydb`, `bigquerydatapolicy`, `bigquerymigration`, `cloudtasks`, `datalineage`, `dataplex`); `vpc_sc` adds `access_policy` reuse, `project_id_search_scope`, `resource_discovery.parent`, `vpc_accessible_services`, `dry_run_spec.additional_restricted_services`, and opt-in `iam_deny_guardrails`.
  - Re-copy `1-resman.auto.tfvars.json` into `3-security` before `./sa_lockdown.sh` after tenant edits, and pass `--project <prefix>-<env>-iac-core-0` to `./validation.sh` for non-`prod` enclaves.
  - Optional [Stage 4](../ddg.md#stage-4---tenant-factory-optional) ([4-tenant-factory](../../fast/stages-aw/4-tenant-factory/README.md)) provisions YAML-driven multi-project tenants (deriving `storage_location` from `regions.primary`, fallback `us-east4`) with a caller-configured provider/backend; copy `tfvars/{0-globals,0-bootstrap,1-resman,2-networking}.auto.tfvars.json` (`read_stage_outputs_from_gcs = true` replaces only `1-resman.auto.tfvars.json`), set each manifest's `environment` to a lowercase Stage 1 `envs_folders` key (the sample uses `dev`), and define `kms_keys` aliases (such as `us-east4-tenant`) or full CryptoKey IDs; see [docs/tenant-guide.md](../tenant-guide.md).
- **Pre-apply verification and operations docs:** Use `tools/check_plan_services.py` ([Service allowlist verification](../security-best-practices.md#9-service-allowlist-verification)) to gate Terraform JSON plans against `gcp.restrictServiceUsage`. Review the new operations docs: [docs/assured-workloads-operations.md](../assured-workloads-operations.md), [docs/guardrails-rubric-and-test-plan.md](../guardrails-rubric-and-test-plan.md), [docs/service-security-review-template.md](../service-security-review-template.md), and [docs/runbooks/terraform-pipeline-recovery.md](../runbooks/terraform-pipeline-recovery.md).
- **Blueprints:**
  - Four new shared IL5/FedRAMP High blueprints (under `blueprints/il5/` with `blueprints/fedramp-high/` symlinks, plus a new `fedramp-high/bigquery` symlink) ship in v8.0.0: `gitlab-runner`, `syslog-collector`, `image-factory`, and `ha-vpn-multicloud`.
  - Updated fresh-deploy defaults include: `il5/bastion-pattern` `access_mode = "bcap"` (FedRAMP Moderate/High IAP users must set `access_mode = "iap"`); `il5/artifact-registry` and `il5/image-factory` `enable_container_scanning = false`; `il5/artifact-registry` required non-empty `vpc_network_name`; `il5/gcs-project` `autoclass = true`; `il5/gke-hardened` `"default"` KMS key and `cos-stable` bastion; `il5/shielded-vm-project` `n2d-standard-2`; and `il5/bcap` existing-VPC / 4-region / candidate BGP IP support (rejecting `vlan_id` on Partner attachments).
  - Additional blueprint updates: `gemini-enterprise` enforces Cloud Armor WAF rules and 8 KB body limit, drops US geo-allow when `allowed_ip_ranges` is set, prefixes ACM levels, makes bucket `gcs_lifecycle_delete_age_days` opt-in, defaults `enable_agent_sharing_without_approval = false`, and disables Knowledge Graph via `deploy.sh`/`gem4gov`; `fedramp-high/gitlab` uses HTTPS ALB (`https://` `gitlab_uri`) plus required `proxy_subnetwork_cidrs` and `gke_authorized_ranges`; `third-party-solutions/gitlab` defaults bucket location to `var.region`; `fedramp-high/cnap` and `cloud-ids` default `create_service_networking_connection = false`; `fedramp-high/document-ai` splits `processor_kms_key_name`/`regional_kms_key_name`; `fedramp-high/cloud-functions` uses `modules/cloud-function-v2`; and `fedramp-high/datastore` uses `modules/firestore`.

### 1.3 Retired v7.0.0 workarounds

Stop applying the v7.0.0 workarounds from [upgrade-v7.md](upgrade-v7.md#14-known-open-issues) below because v8.0.0 resolves them in code or documentation.

| Component | Workaround no longer needed |
| --- | --- |
| `0-bootstrap`, `docs/ddg.md`, `docs/prerequisites.md` | Setting `kms_protection_level` explicitly for `-input=false` ([#515](https://github.com/google/stellar-engine/issues/515)), stripping DDG backticks ([#516](https://github.com/google/stellar-engine/issues/516)), skipping `import.sh` on macOS Bash 3.2 or folder mode ([#519](https://github.com/google/stellar-engine/issues/519)), manually enabling `monitoring.googleapis.com` ([#522](https://github.com/google/stellar-engine/issues/522)), or correcting stale quota/group lists |
| `0-bootstrap`, `1-resman`, `2-networking-*`, `3-security` | Merging `workload_identity_providers_defs`, bumping workflow `TF_VERSION: 1.7.4`, replacing `gcloud alpha storage cp`, splitting PR trigger apply SAs ([#521](https://github.com/google/stellar-engine/issues/521), [#433](https://github.com/google/stellar-engine/issues/433)), disabling `tenant-core-*` SAs manually, patching provider `billing_project` before deleting the bootstrap project ([#508](https://github.com/google/stellar-engine/issues/508), [#520](https://github.com/google/stellar-engine/issues/520)), working around Stage 2 `one(...)` custom-tenant crashes or unread `envs_folders[*].admin` ([#518](https://github.com/google/stellar-engine/issues/518), [#523](https://github.com/google/stellar-engine/issues/523)), patching Stage 2b `psa_ranges` / hardcoded `HSM` or avoiding `scripts/restore.sh` ([#524](https://github.com/google/stellar-engine/issues/524)), and stripping `HSM` from Stage 3 sample tfvars ([#517](https://github.com/google/stellar-engine/issues/517)) |
| `cnap`, `cloud-armor`, `gitlab` (both), `cloud-scheduler-job` | Replacing `cnap` plural ACM levels, `network_project_id` provider pinning, 2025 timestamp, or missing `sqli-v33-stable`; re-scoping `cloud-armor` catch-all throttles ([#535](https://github.com/google/stellar-engine/issues/535), [#434](https://github.com/google/stellar-engine/issues/434)); patching `fedramp-high/gitlab` HTTP frontend / hardcoded CIDRs or `third-party-solutions/gitlab` `EU` default; working around `cloud-scheduler-job` double-encoding or missing publisher IAM ([#477](https://github.com/google/stellar-engine/issues/477), [#541](https://github.com/google/stellar-engine/issues/541)) |
| `gemini-enterprise`, `gem4gov` | Flipping `preview = false` in WAF YAML/`cloudarmor.tf`, tightening rule `2000`, stripping bucket 30-day `Delete` rules, keeping `enable_analytics = false`, forcing `lenient_device`/`moderate_device`, patching `deploy.sh` `IMPORT_GCS=N` or `sed` bugs ([#434](https://github.com/google/stellar-engine/issues/434), [#435](https://github.com/google/stellar-engine/issues/435), [#543](https://github.com/google/stellar-engine/issues/543), [#401](https://github.com/google/stellar-engine/issues/401), [#544](https://github.com/google/stellar-engine/issues/544), [#548](https://github.com/google/stellar-engine/issues/548)), passing full `licenseConfigs` paths to `gem4gov license assign`, flipping `disable-agent-sharing`, or manually disabling Knowledge Graph when deploying via `deploy.sh` or `gem4gov` ([#445](https://github.com/google/stellar-engine/issues/445), [#402](https://github.com/google/stellar-engine/issues/402)) |
| `shielded-vm-project`, `gke-hardened`, `private-service-connect`, short-name inputs | Overriding `e2-micro`, duplicating `kms_key_names["default"]`, pre-enabling GKE/Fleet APIs ([#536](https://github.com/google/stellar-engine/issues/536)), mirroring Google `6.x` for `private-service-connect` ([#545](https://github.com/google/stellar-engine/issues/545)), or correcting short-name vs self-link input descriptions ([#534](https://github.com/google/stellar-engine/issues/534)) |
| `document-ai`, `vertex-mlops`, `access-context-manager`, `beyondcorp`, `cloud-workstations`, `firestore`, `cloud-functions`, `datafusion` (output/PSA) | Splitting `document-ai` keys, working around `vertex-mlops` duplicate project or `us-central` sample, fixing `access-context-manager` HCL, pre-enabling Compute API in `beyondcorp` ([#538](https://github.com/google/stellar-engine/issues/538), [#539](https://github.com/google/stellar-engine/issues/539)), pre-granting `compute-system`/`gcp-sa-firestore` KMS IAM, editing `cloud-functions/main.tf` or deleting leaked functions manually, and reading `datafusion` `service_endpoint` via `output "resource"` ([#540](https://github.com/google/stellar-engine/issues/540)) |
| Runbooks, `docs/tdd.md`, `docs/naming-convention.md` | Replacing `ir-quarantine` tags for `BEFORE_CLASSIC_FIREWALL`, `gcloud storage rewrite`, plural `VpcServiceControlsAuditMetadata` ([#530](https://github.com/google/stellar-engine/issues/530), [#529](https://github.com/google/stellar-engine/issues/529), [#528](https://github.com/google/stellar-engine/issues/528)), reconciling 365-day log retention in TDD ([#532](https://github.com/google/stellar-engine/issues/532), [#533](https://github.com/google/stellar-engine/issues/533)), or correcting hyphenated custom IAM role IDs ([#527](https://github.com/google/stellar-engine/issues/527)) |

### 1.4 Known open issues

Apply the active workarounds below when verified unfixed issues on v8.0.0 affect fresh deployments or Day-2 operations.

| Issue | Component | Symptom and workaround |
| --- | --- | --- |
| [#767](https://github.com/google/stellar-engine/issues/767) | `2-networking-b-il5-ngfw` | `templates/bootstrap.xml.tpl` declares no `<loopback>` interfaces for `ilb-nva-dmz`/`ilb-nva-vdss` VIPs and leaves ECMP `enable`/`symmetric-return` off, so ILB VIP health probes fail silently (GCP falls back to all-unhealthy distribution, defeating failover draining). Reserve static VIPs via `ngfw_ilb_config.{trusted,untrusted}_static_ips` (forces ILB forwarding rule replacement on brownfield) and add loopback interfaces, health-check management profile/routes/policy, and ECMP `enable`/`symmetric-return` in PAN-OS and `templates/bootstrap.xml.tpl`. |
| [#442](https://github.com/google/stellar-engine/issues/442) | `2-networking-a-fedramp` | By design, `var.firewall_policy_rules` applies only to VPC global network firewall policies; `module.firewall-policy-default` (folder hierarchical policy) reads only `data/hierarchical-ingress-rules.yaml` and `data/cidrs.yaml`. Place folder rules in those YAML files. |
| [#659](https://github.com/google/stellar-engine/issues/659) | `modules/firestore` | `modules/firestore/main.tf` omits `api_scope` and `query_scope` on `google_firestore_index`, breaking `DATASTORE_MODE` composite indexes created through the module. Pass `indexes = {}` to `module "firestore"` and declare `resource "google_firestore_index"` directly in the caller root (as `blueprints/fedramp-high/datastore/main.tf` does). |
| [#660](https://github.com/google/stellar-engine/issues/660) | `modules/artifact-registry/README.md` | Upstream CFF `variables.tf` spacing breaks the `cleanup_policies` TFDOC row (`tools/check_documentation.py` exempts it via `STALE_TFDOC_EXEMPT_DOCS`). No Terraform runtime impact. |
| [#402](https://github.com/google/stellar-engine/issues/402) | `gemini-enterprise` | `gemini-stage-0/discovery-engine.tf` omits `knowledge_graph_config` (due to `google-beta` `IsEmptyValue` drift), so plain `terraform apply` without `deploy.sh` or `gem4gov` leaves Private Knowledge Graph at the API default. Run `gem4gov app update-compliance --project-id <p> --engine-id <e> --compliance-regime <FEDRAMP_HIGH\|IL4\|IL5>` (note this also turns agent sharing off) or REST `PATCH ...?updateMask=knowledgeGraphConfig` with both flags `false`. Also note `access_end_hour` is inclusive (subtract 1 from target closing hour), IL4/IL5 require regional self-managed Compute Engine SSL certs, destroy `gemini-stage-1` before `gemini-stage-0`, and ignore `IL2` references in `blueprints/gemini-enterprise/README.md` Stage 2a topology text. |
| [#477](https://github.com/google/stellar-engine/issues/477) | `fedramp-high/gitlab` | Default self-signed certificate (`tls_self_signed_cert.default[0]`) sets `validity_period_hours = 720` (30 days) with no `early_renewal_hours` renewal path. Supply a managed or CA certificate via `var.ssl_certificate`, or re-apply before expiry. |
| [#534](https://github.com/google/stellar-engine/issues/534) | `fedramp-high/datafusion` | `var.kms_key_name` still defaults to `null`, causing `data.google_kms_crypto_key` to fail when omitted. Always set `kms_key_name` explicitly to the key short name. |
| None | `il5/gke-hardened`, `third-party-solutions/gitlab` | `il5/gke-hardened` unconditionally creates `google_compute_firewall.allow_iap` (`35.235.240.0/20`); IL5 operators must remove or block it per the blueprint README. `third-party-solutions/gitlab` uses Google-managed encryption keys and cannot deploy under `gcp.restrictNonCmekServices` without local edits. |

Also note verified documentation and lint caveats on v8.0.0: `tools/check_links.py` does not yet validate `#fragment` anchors or `[text] (url)` spacing ([#546](https://github.com/google/stellar-engine/issues/546)); [docs/runbooks/terraform-pipeline-recovery.md](../runbooks/terraform-pipeline-recovery.md) checks `gs://<bucket>/terraform/state/default.tflock`, whereas generated core stage backends set no `prefix` so locks and state live at `gs://<bucket>/default.tflock` and `default.tfstate`; [docs/scc-deployment-guide.md](../scc-deployment-guide.md) still cites deleted `scripts/allow_bq.sh` (follow its console **Replace** append steps directly); [docs/runbooks/compute-resource-compromise.md](../runbooks/compute-resource-compromise.md) prescribes a temporary IAP allow rule for memory capture with no IL5 carve-out (in IL5, capture via BCAP/VPN bastions per [docs/assured-workloads-operations.md](../assured-workloads-operations.md)); [docs/tdd.md](../tdd.md) still mentions Cloud Source Repositories, 3 of 7 org-policy packs, and `location = "US"`; and [docs/naming-convention.md](../naming-convention.md) retains `{compliance regime}`/`il2` examples in its Networks section ([#527](https://github.com/google/stellar-engine/issues/527)).

## 2 Upgrade from v7.0.0

Upgrade existing v7.0.0 deployments sequentially from `0-bootstrap` through workload blueprints using saved Terraform plans so stateful Assured Workloads resources remain intact.

### 2.1 AI-assisted upgrade workflow

Hand this section and your `terraform.tfvars` files to an AI coding assistant so it prepares plans safely and pauses for operator approval before mutating cloud infrastructure.

- Never execute `scripts/deploy.sh`, `scripts/destroy.sh`, `scripts/clean.sh`, `scripts/restore.sh`, `fast/stages-aw/0-bootstrap/import.sh`, `terraform destroy`, or `terraform apply -auto-approve`.
- Prefer declarative `moved`, `removed` with `lifecycle { destroy = false }`, and `import` blocks in a temporary untracked `migrations.tf` file while leaving committed `.tf` `moved` and `removed` blocks untouched. Never run imperative `terraform state mv`, `terraform state rm`, or `terraform import` without explicit operator approval (Section 2.2 notes the specific cases where Terraform rejects `removed` because the resource stays declared in config).
- Verify Cloud Storage object versioning is enabled on `<prefix>-prod-iac-core-bootstrap-0`, `<prefix>-prod-iac-core-resman-0`, `<prefix>-prod-resman-net-0`, and `<prefix>-prod-resman-sec-0` (for non-`prod` `var.env` enclaves, replace `prod` with `var.env` on the two Stage 0 `*-iac-core-*` buckets; the Stage 1 `*-prod-resman-*` buckets keep literal `prod`) before upgrading.
- Unset `GOOGLE_IMPERSONATE_SERVICE_ACCOUNT` and `CLOUDSDK_AUTH_IMPERSONATE_SERVICE_ACCOUNT` before switching stages so `<stage>-providers.tf` governs impersonation, and set your active and quota project to `<prefix>-prod-iac-core-0`.
- Save every plan with `terraform plan -out=upgrade.tfplan`, inspect `terraform show -no-color upgrade.tfplan`, optionally check planned APIs with `uv run python tools/check_plan_services.py` (or `python3` with `PyYAML`) against `terraform show -json upgrade.tfplan`, and require explicit human approval whenever `destroy` or `forces replacement` appears on stateful resources.

```bash
unset GOOGLE_IMPERSONATE_SERVICE_ACCOUNT CLOUDSDK_AUTH_IMPERSONATE_SERVICE_ACCOUNT
gcloud config set project acme-prod-iac-core-0
gcloud auth application-default set-quota-project acme-prod-iac-core-0
```

Execute each stage in strict dependency order:

1. Verify a clean `terraform plan` on v7.0.0, unlock stage accounts from `fast/stages-aw/3-security` with `./sa_lockdown.sh --enable`, and check out `v8.0.0`.
2. Upgrade `0-bootstrap`, `1-resman`, `2-networking-a-fedramp` or `2-networking-b-il5-ngfw`, `3-security`, optional Stage 3 branches or `4-tenant-factory`, and `blueprints/` in order (`gemini-stage-0` strictly before `gemini-stage-1`).
3. In each downstream Stage 1 through Stage 3 directory (and Stage 3 branches), run `bash ../../stage-links.sh gs://<prefix>-prod-iac-core-outputs-0` (or pass an absolute `var.outputs_location` path) and run **`terraform init -upgrade`** (required for the `google`/`google-beta >= 8.10.0` bump). After Stage 0 Pass 2 drops `bootstrap_user_admin` and PR `#725` evicts legacy object ACLs (while `roles/owner` grants no `storage.objects.*` permissions), plain `gcloud storage cp` against `gs://<prefix>-<env>-iac-core-outputs-0` returns HTTP 403 (`storage.objects.get` denied); pass `--impersonate-service-account=<stage-sa>` (using the target stage's automation SA, such as `<prefix>-prod-resman-0@...`, `<prefix>-prod-resman-net-0@...`, or `<prefix>-security-0@...`) on every post-Pass-2 `gcloud storage cp` command (including commands printed by `fast/stage-links.sh`), or copy directly from local `outputs_location` (such as `~/fast-config`). For optional `4-tenant-factory` (not handled by `stage-links.sh`), use your own provider/backend and copy `tfvars/{0-globals,0-bootstrap,1-resman,2-networking}.auto.tfvars.json` via `--impersonate-service-account=<prefix>-prod-resman-0@...` or local `outputs_location` (`read_stage_outputs_from_gcs = true` replaces only `1-resman.auto.tfvars.json`).
4. Add required `terraform.tfvars` pins and temporary `migrations.tf` blocks from Section 2.2, review `upgrade.tfplan` with the operator, run `terraform apply upgrade.tfplan` after approval, remove `upgrade.tfplan` and temporary `migrations.tf`, and re-run `terraform plan` to confirm zero drift.
5. Re-copy refreshed `1-resman.auto.tfvars.json` into `fast/stages-aw/3-security` (using `--impersonate-service-account=<prefix>-security-0@...` or local `outputs_location`, so `sa_lockdown.sh` discovers `tenant-core-*` SAs), run `./sa_lockdown.sh`, and verify with `./validation.sh --prefix acme` (or `--project <prefix>-<env>-iac-core-0` for non-`prod` enclaves).

### 2.2 Manual state migrations

No new top-level `moved` or `removed` blocks were added in `fast/stages-aw/` or `modules/` during v8.0.0; under `blueprints/`, only 6 built-in `moved` blocks were added (`il5/bcap` `vpc_network[0]`, `cnap` `host[0]`, `dataproc-cluster` `dataproc_apis`, `datastore` `apis`, and `fedramp-high/gitlab` `tls_*[0]`). Apply the manual migrations and `terraform.tfvars` pins below before running `terraform apply`.

**Stages 0–4**

- **`0-bootstrap` and `1-resman` CI/CD (`#227`: CSR removal and ALL CI/CD SA renames):**
  - `cicd_repositories[*].type = "sourcerepo"` is rejected (`modules/source-repository` deleted) and `"ssm"` is rejected on `IL4`/`IL5`. Mirror any CSR Git history to `ssm` (FedRAMP only; verify `ssm_config.location`, default `"us-central1"`, is permitted by `gcp.resourceLocations` because US SSM supports only `us-central1` and `us-east1`), `github`, or `gitlab` before upgrading.
  - **Unmarked impact on all CI/CD deployments (including GitHub and GitLab):** Every CI/CD service account in `0-bootstrap/cicd.tf` and all seven `1-resman/cicd-*.tf` files changed `prefix` (`var.env` / `"prod"` / `"dev"`) and `name` (`*-cicd-1{,r}`), forcing `account_id` replacement (for example `<prefix>-prod-bootstrap-1` -> `prod-bootstrap-cicd-1`, `<prefix>-prod-resman-net-1` -> `prod-resman-net-cicd-1`, `<prefix>-prod-teams-<t>-1` -> `prod-teams-<t>-cicd-1`). Push regenerated workflow files from the outputs bucket to every Git repository immediately after apply (for `type = "ssm"`, also commit `.cloudbuild/triggers.yaml` from `workflows/<stage>-triggers.yaml`).
  - If detaching legacy CSR repos without destroying them, note that `module.automation-tf-cicd-repo` (Stage 0) and `module.branch-*-cicd-repo` (Stage 1) remain declared with new source `modules/secure-source-manager-instance`, so `removed { from = module.<repo_module> }` fails (`Removed module still exists`); instead detach the three removed inner resource types in `migrations.tf`:

  ```hcl
  # fast/stages-aw/0-bootstrap/migrations.tf
  # Repeat with module.branch-{network,security,dp-dev,dp-prod,gcve-dev,gcve-prod,gke-dev,gke-prod,pf-dev,pf-prod,teams-team}-cicd-repo in 1-resman as needed.
  removed {
    from = module.automation-tf-cicd-repo.google_sourcerepo_repository.default
    lifecycle {
      destroy = false
    }
  }

  removed {
    from = module.automation-tf-cicd-repo.google_sourcerepo_repository_iam_binding.authoritative
    lifecycle {
      destroy = false
    }
  }

  removed {
    from = module.automation-tf-cicd-repo.google_cloudbuild_trigger.default
    lifecycle {
      destroy = false
    }
  }
  ```

- **`0-bootstrap` folder-mode org policies (`#565`, `#800`) and state-affecting updates (`#727`, `#741`, `#568`, `#725`, `#661`, `#698`, `#566`, `#703`, `#787`, `#705`, `#743`, `#799`):**
  - When `deploy_org_resources.org_policies = false`, `module.root-folder-config[0]` excludes regime-specific `local.aw_managed_policies` loaded from `fast/stages-aw/0-bootstrap/data/assured-workloads/<regime>.yaml` (stripping any `DATA_BOUNDARY_FOR_` prefix; org-scoped `deploy_org_resources.org_policies = true` and `IL5` deployments are unchanged, and `COMPLIANCE_REGIME_UNSPECIFIED` excludes `[]`):
    - `il5.yaml` (12 constraints): `compute.disableGlobalCloudArmorPolicy`, `compute.disableGlobalLoadBalancing`, `compute.setNewProjectDefaultToZonalDNSOnly`, `compute.skipDefaultNetworkCreation`, `gcp.resourceLocations`, `gcp.restrictCmekCryptoKeyProjects`, `gcp.restrictNonCmekServices`, `gcp.restrictServiceUsage`, `gcp.restrictTLSVersion`, `iam.automaticIamGrantsForDefaultServiceAccounts`, `iam.disableServiceAccountKeyCreation`, `storage.publicAccessPrevention`.
    - `il4.yaml` (5 constraints): `compute.disableGlobalCloudArmorPolicy`, `compute.disableGlobalLoadBalancing`, `gcp.resourceLocations`, `gcp.restrictServiceUsage`, `gcp.restrictTLSVersion`.
    - `fedramp_high.yaml` and `il2.yaml` (6 constraints): the 5 `il4.yaml` constraints plus `compute.requireOsLogin`.
    - `fedramp_moderate.yaml` (4 constraints): `compute.requireOsLogin`, `gcp.resourceLocations`, `gcp.restrictServiceUsage`, `gcp.restrictTLSVersion`.
    - `_default.yaml` (3 fallback constraints for unlisted regimes): `gcp.resourceLocations`, `gcp.restrictServiceUsage`, `gcp.restrictTLSVersion` (inspect `gcloud org-policies list --folder=<id>` and add a matching `<regime>.yaml` before applying if Assured Workloads pre-creates additional constraints).
  - Before running `terraform apply` or `./import.sh` (which runs `terraform apply -auto-approve`) on folder-scoped non-`IL5` upgrades, create `fast/stages-aw/0-bootstrap/migrations.tf`:
    1. Check `terraform state list | grep root-folder-config` and release any previously imported constraint excluded for your regime (notably `compute.requireOsLogin` on `FEDRAMP_MODERATE`, `FEDRAMP_HIGH`, and `IL2`, or any v7-imported `il5.yaml` baseline policy) via a `moved` + `removed` pair with `lifecycle { destroy = false }` so Terraform does not try to destroy Assured Workloads-managed policies.
    2. Review `upgrade.tfplan` for the 6 newly managed folder policies on `FEDRAMP_MODERATE`, `FEDRAMP_HIGH`, `IL2`, and `IL4` (`compute.setNewProjectDefaultToZonalDNSOnly`, `compute.skipDefaultNetworkCreation`, `gcp.restrictNonCmekServices`, `iam.automaticIamGrantsForDefaultServiceAccounts`, `iam.disableServiceAccountKeyCreation`, `storage.publicAccessPrevention`, plus `compute.disableGlobalCloudArmorPolicy` and `compute.disableGlobalLoadBalancing` on `_default.yaml` fallback regimes, and `gcp.restrictCmekCryptoKeyProjects` if uncommented in `cloudkms_policy.yaml`), and add `import` blocks for any that already exist on the enclave folder:

    ```hcl
    # fast/stages-aw/0-bootstrap/migrations.tf (create before terraform apply or ./import.sh)
    # Repeat moved{} for each imported constraint excluded by your regime YAML (for example compute.requireOsLogin on FEDRAMP_MODERATE, FEDRAMP_HIGH, or IL2).
    moved {
      from = module.root-folder-config[0].google_org_policy_policy.default["compute.requireOsLogin"]
      to   = google_org_policy_policy.aw_managed_released["compute.requireOsLogin"]
    }

    removed {
      from = google_org_policy_policy.aw_managed_released
      lifecycle {
        destroy = false
      }
    }

    # Add import{} for any newly managed folder policy that already exists on the enclave folder.
    # import {
    #   to = module.root-folder-config[0].google_org_policy_policy.default["storage.publicAccessPrevention"]
    #   id = "folders/<folder_id>/policies/storage.publicAccessPrevention"
    # }
    ```

  - `#727`: Org billing export (`module.billing-export-dataset[0]`) adds `encryption_key = local.billing_kms_key` (in-place; encrypts new tables only) plus a 60 s `time_sleep.billing_export_bq_sa[0]` and `google_kms_crypto_key_iam_member.billing_export_bq[0]`. `assured_workloads.location` defaults to `"us"` and applies `lower(...)`: inspect `upgrade.tfplan` to confirm `google_assured_workloads_workload.primary[0]` does not plan `ForceNew` replacement if state held uppercase `"US"`.
  - `#741`: Do not set `assured_workloads.existing_folder_id` on an existing Stage 0 deployment whose state already manages `google_assured_workloads_workload.primary[0]` or `module.no-compliance-folder[0].google_folder.folder[0]` without first releasing that resource via `moved` and `removed` blocks with `lifecycle { destroy = false }` (otherwise `count` drops to `0` and Terraform plans destruction of the live workload or folder). Match `assured_workloads.regime` to the adopted folder's actual compliance posture when `deploy_org_resources.org_policies = false`, and note that `deploy_org_resources.iam = false` and `deploy_org_resources.audit_config = false` still apply authoritative folder IAM bindings (`module.root-folder-config[0]`) and authoritative `allServices` audit configs (`google_folder_iam_audit_config.folder[0]`) on the adopted folder.
  - `#568`: WIF pools/providers update `display_name`, add `attribute.fast_sub`/`attribute.sub`, and switch to `principalSet://`; leaving `cicd_repositories[*].branch = null` now fails closed (`roles/iam.workloadIdentityUser = []`) on apply SAs until `branch` is set.
  - `#725`: State, output, and checklist GCS buckets evict `roles/storage.legacyObjectOwner`/`Reader` (`[]`) and narrow `resman-sa` project `roles/storage.admin`. Project-level `projectOwner` (`roles/owner`), `projectEditor`, and `projectViewer` principals lose direct GCS object reads (Pass 2 also drops `bootstrap_user_admin`, so un-impersonated `gcloud storage cp` against `iac-core-outputs-0` returns HTTP 403 unless using `--impersonate-service-account` or local `outputs_location`).
  - `#743` and `#799`: Folder logging mode (`deploy_org_resources.logging_sinks = false`) destroys any existing `workspace-audit-logs` log buckets, sinks, and writer IAM bindings; `#799` updates `roles/resourcemanager.tagUser` in place on `module.organization` (org mode) or `module.root-folder-config[0]` (folder mode) to include `bootstrap-0`.
  - `#661`, `#698`, `#566`, `#703`/`#787`, `#705`: Generated `*-providers.tf` switch `billing_project` to `<prefix>-<env>-iac-core-0`; `monitoring.googleapis.com` is unconditionally enabled on `automation-project`; `bigquerydatatransfer.googleapis.com` is disabled on `billing-export-project[0]` in IL4/IL5; folder-mode `org_only_roles` prunes `roles/accesscontextmanager.policyAdmin` and `roles/orgpolicy.policyViewer` from delegated folder grants; `custom.kmsRotationRequired` blocks new symmetric KMS keys without `rotationPeriod`.
- **`1-resman` (`#725`, `#667`, `#703`, `#787`):** Branch and tenant state/output buckets evict `roles/storage.legacyObjectOwner`/`Reader`, and `resman-r` swaps `storage_viewer` for `roles/iam.securityReviewer` on both `tenant-self-iac-projects` and `tenant-self-main-projects`. In folder-scoped IAM mode (`deploy_org_resources.iam = false`), Stage 1 drops `sa_sec_vpcsc_admin` (`roles/accesscontextmanager.policyAdmin` on `branch-security-sa`). `1-resman/outputs.tf` exports `tenant-core-<env>-<tenant>` (`<prefix>-tn-<env>-<tenant>-prod-0`), which `3-security/sa_lockdown.sh` disables by default; re-enable selectively via `./sa_lockdown.sh --enable --sa tenant-core-<env>-<tenant>` when running tenant-core automation.
- **`2-networking-a-fedramp` (`#781`, `#227`, `#655`, `#721`):** `local._psc_service_directory_registration` defaults `region` to `var.regions.primary`, forcing one-time replacement of `module.hub-psc-addresses[0].google_compute_global_forwarding_rule.psc_consumer["pschub0"]`, `module.env-psc-addresses["<Env>"].google_compute_global_forwarding_rule.psc_consumer["psc<env>0"]`, and `module.egress-psc-addresses[0].google_compute_global_forwarding_rule.psc_consumer["pscegress0"]` if previously created without a Service Directory region (no `migrations.tf` can prevent replacement; static PSC IPs stay reserved). Stage 2a destroys `google_dns_response_policy_rule.default["source"]` (`source.developers.google.com.`, retired alongside CSR removal in `#227`). `var.prefix` validation tightens to `< 8` (max 7 chars), rejecting 8–9 char prefixes. Opting into `enable_psa_vpc_sc = true` removes default `0.0.0.0/0` routes on PSA producer VPCs (`gcloud services vpc-peerings disable-vpc-service-controls` is required to revert).
- **`2-networking-b-il5-ngfw` (`#650`, `#558`, `#591`, `#604`, `#709`, `#781`, `#655`):**
  - `#650`: `module.kms` (`vdss-keyring`) honors `coalesce(var.kms_protection_level, "HSM")`. Existing FedRAMP Moderate or `kms_protection_level = "SOFTWARE"` deployments whose `vdss-keyring` key was created as `"HSM"` in v7 **must pin `kms_protection_level = "HSM"`** in `2-networking-b-il5-ngfw/terraform.tfvars` to prevent a `ForceNew` CryptoKey destroy failure. Convert `var.psa_ranges` to `map(list(object(...)))` with non-empty lists (supports all env keys).
  - `#558`: Rewrite any string-valued `subnets[*][*].secondary_ip_ranges` entries in `terraform.tfvars` to `{ ip_cidr_range = "<cidr>" }` objects; expect a one-time replacement of `module.ngfw-ssh-secrets.google_secret_manager_secret_version.default["ngfw-ssh-{private,public}-key/latest"]` for write-only `wo_version` (same SSH key material).
  - `#591`/`#604`/`#709`/`#781`: Updates to `templates/bootstrap.xml.tpl` (PAN-OS `11.2.0`, GlobalProtect CBC/SHA-1 profile removed, Trust `ethernet1/2` hardened to `ping-only`) and new `vmseries_image_name = "vmseries-flex-byol-1120"` default trigger PROACTIVE rolling MIG replacement across `module.ngfw-mig[*]`. Pin `vmseries_image_name` to stay on another image, and also set `vmseries_image = null` or the matching family whenever pinning a pre-11.2 or other non-`vmseries-112` image (because `ngfw.tf` AND-joins both filters and `vmseries_image` defaults to `"vmseries-112"`). Opting into `psc_google_apis.enabled = true` replaces `module.env-dns-peer-landing-root` `.` zone with `${organization.domain}.` (ForceNew), drops `create_googleapis_routes`, and validates that any explicit `factories_config.dns_policy_rules_file` exists. `var.prefix` validation tightens to `< 8` (`#655`).
- **`3-security` (`#779`, `#721`, `#669`) and `4-tenant-factory` (`#779`):**
  - `#779` (Stage 3): `kms_keys[*].locations` default changed from `["us", "us-east4", "us-central1"]` to `null` (`[var.regions.primary]`). Every existing `3-security/terraform.tfvars` that omitted `locations` under `kms_keys` **must pin `locations = ["us", "us-east4", "us-central1"]`** (matching existing state) before planning to avoid destroying two keyrings' CryptoKeys (`module.{dev,prod}-sec-kms["<loc>"].google_kms_crypto_key.default["<key>"]`).
  - `#721`/`#669` (Stage 3): Six restricted services (`alloydb`, `bigquerydatapolicy`, `bigquerymigration`, `cloudtasks`, `datalineage`, `dataplex`) are added to `data/vpc-sc/restricted-services.yaml` and enforced immediately on active perimeters. Stage 3 also runs `module.vpc-sc-discovery[0]` against `organizations/<org_id>` by default (`vpc_sc.resource_discovery.enabled` defaults to `true`) even when no perimeter is configured; under folder-scoped IAM, set `vpc_sc.resource_discovery.parent = "folders/<folder_id>"` or `vpc_sc.resource_discovery.enabled = false`. `var.prefix` validation tightens to `< 8`.
  - `#779` (Stage 4 early `main` adopters): `var.storage_location` default changed from `"us-east4"` to `null` (deriving from `var.regions.primary`, fallback `"us-east4"`); pin `storage_location = "us-east4"` if passing `regions.primary != "us-east4"` to avoid replacing existing tenant GCS state buckets, log buckets, and SIEM topics.

**Reusable modules**

- **`modules/private-service-connect` (`#653`, including `blueprints/il5/private-service-connect`):** Replaces `terraform-google-modules/cloud-dns/google ~> 5.0` with `../dns` (`google`/`google-beta >= 8.10.0`). Without migration, Terraform destroys and recreates all 3 private DNS zones and 6 record sets. Check zone state providers first with `terraform state pull | jq -r '.resources[] | select(.type=="google_dns_managed_zone") | "\(.module) \(.provider)"'`. All 6 record sets always support `moved`. Because `modules/dns` declares `google_dns_managed_zone.dns_managed_zone[0]` on `provider = google-beta`, `moved` blocks for the 3 zones **fail** (`Move Resource State Not Supported`) whenever prior state recorded them under `hashicorp/google`; use `removed` (unindexed `.private`) + `import` (shown below) or approved `terraform state mv 'module.psc.module.<m>.google_dns_managed_zone.private[0]' 'module.psc.module.<m>.google_dns_managed_zone.dns_managed_zone[0]'` for `googleapis`, `gcr`, and `pkg-dev`. Use `moved` on the zones **only** when state already uses `hashicorp/google-beta`, and include `[0]` on `.private[0]` (omitting `[0]` passes `validate` silently but fails to match state and destroys the zones):

  ```hcl
  # blueprints/il5/private-service-connect/migrations.tf (adjust module.psc prefix for custom callers)
  moved {
    from = module.psc.module.googleapis.google_dns_record_set.cloud-static-records["*/CNAME"]
    to   = module.psc.module.googleapis.google_dns_record_set.dns_record_set["CNAME *"]
  }
  moved {
    # Use "private/A" -> "A private" when service / forwarding_rule_target = "all-apis".
    from = module.psc.module.googleapis.google_dns_record_set.cloud-static-records["restricted/A"]
    to   = module.psc.module.googleapis.google_dns_record_set.dns_record_set["A restricted"]
  }
  moved {
    from = module.psc.module.gcr.google_dns_record_set.cloud-static-records["*/CNAME"]
    to   = module.psc.module.gcr.google_dns_record_set.dns_record_set["CNAME *"]
  }
  moved {
    from = module.psc.module.gcr.google_dns_record_set.cloud-static-records["/A"]
    to   = module.psc.module.gcr.google_dns_record_set.dns_record_set["A "]
  }
  moved {
    from = module.psc.module.pkg-dev.google_dns_record_set.cloud-static-records["*/CNAME"]
    to   = module.psc.module.pkg-dev.google_dns_record_set.dns_record_set["CNAME *"]
  }
  moved {
    from = module.psc.module.pkg-dev.google_dns_record_set.cloud-static-records["/A"]
    to   = module.psc.module.pkg-dev.google_dns_record_set.dns_record_set["A "]
  }

  # Option A (state provider is hashicorp/google): repeat removed (no [0]) + import for gcr (dz-gcr) and pkg-dev (dz-pkg-dev);
  # omit the "dz-" prefix if dns_code = "".
  removed {
    from = module.psc.module.googleapis.google_dns_managed_zone.private
    lifecycle {
      destroy = false
    }
  }
  import {
    to = module.psc.module.googleapis.google_dns_managed_zone.dns_managed_zone[0]
    id = "projects/<main_project_id>/managedZones/dz-apis"
  }

  # Option B (ONLY if state provider is already hashicorp/google-beta; include [0] and repeat for gcr and pkg-dev):
  # moved {
  #   from = module.psc.module.googleapis.google_dns_managed_zone.private[0]
  #   to   = module.psc.module.googleapis.google_dns_managed_zone.dns_managed_zone[0]
  # }
  ```

- **`modules/cloud-run-v2-se` (`#564`), `modules/gke-cluster-standard-se` (`#663`), `modules/intrusion-detection-system` (`#631`), `modules/source-repository` (`#227`):** Update custom callers of deleted `modules/cloud-run-v2-se` to `modules/cloud-run-v2` (identical trees, zero state moves). Custom callers of `modules/gke-cluster-standard-se` setting `access_config.ip_access` without `disable_public_endpoint` must explicitly set `disable_public_endpoint = false` to retain public control plane endpoints (`true` is now the default). `modules/intrusion-detection-system` now merges `subnet` and `subnet_list` additively, returns `null` in `output.ids_private_ip_range_name` when `create_service_networking_connection = false`, and adds `output.mirrored_subnetworks`. Direct callers of deleted `modules/source-repository` must migrate to `modules/secure-source-manager-instance` or external Git hosting.

**Blueprints**

Apply the required `migrations.tf` blocks for `fedramp-high/cnap`, `fedramp-high/datastore`, and `fedramp-high/cloud-functions`, then apply the per-blueprint pins and state actions in the summary table below (shared `blueprints/il5/*` entries apply equally via `blueprints/fedramp-high/*` symlinks).

```hcl
# blueprints/fedramp-high/cnap/migrations.tf (#647: prevents plural destroy from emptying Stage 3 ACM levels)
removed {
  from = google_access_context_manager_access_levels.access_levels
  lifecycle {
    destroy = false
  }
}
import {
  to = google_access_context_manager_access_level.us
  id = "accessPolicies/<POLICY_NUM>/accessLevels/us"
}
import {
  to = google_access_context_manager_access_level.time
  id = "accessPolicies/<POLICY_NUM>/accessLevels/time"
}
import {
  to = google_access_context_manager_access_level.lenient_device
  id = "accessPolicies/<POLICY_NUM>/accessLevels/lenient_device"
}
import {
  to = google_access_context_manager_access_level.moderate_device
  id = "accessPolicies/<POLICY_NUM>/accessLevels/moderate_device"
}
import {
  to = google_access_context_manager_access_level.strict_device
  id = "accessPolicies/<POLICY_NUM>/accessLevels/strict_device"
}
# Optional: also import google_access_context_manager_access_level.expire[0] if setting access_expiry_timestamp.
```

```hcl
# blueprints/fedramp-high/datastore/migrations.tf (#644: requires terraform init -upgrade for google >= 8.10.0)
removed {
  from = module.datastore
  lifecycle {
    destroy = false
  }
}
removed {
  from = time_sleep.wait_for_datastore_db_ready
  lifecycle {
    destroy = false
  }
}
# Either set database_create = false, or import the existing database (matching location_id and app_engine_integration_mode):
import {
  to = module.firestore.google_firestore_database.firestore_database[0]
  id = "projects/<PROJECT>/databases/(default)"
}
# Import each composite index (list IDs via: gcloud firestore indexes composite list --database='(default)' --project=<PROJECT>):
import {
  to = google_firestore_index.firestore_indexes["Task-noanc-done-asc-priority-desc"]
  id = "projects/<PROJECT>/databases/(default)/collectionGroups/Task/indexes/<INDEX_ID>"
}
```

```hcl
# blueprints/fedramp-high/cloud-functions/migrations.tf (#675: run after the Section 2.4 -target pass)
removed {
  from = null_resource.cloud_function_deploy
  lifecycle {
    destroy = false
  }
}
import {
  to = module.cloud-function.google_cloudfunctions2_function.function
  id = "projects/<PROJECT>/locations/<REGION>/functions/<FUNCTION>"
}
moved {
  from = google_kms_crypto_key_iam_member.cloud_storage["serviceAccount:service-<NUM>@gs-project-accounts.iam.gserviceaccount.com"]
  to   = google_kms_crypto_key_iam_member.cloud_storage["storage"]
}
moved {
  from = google_kms_crypto_key_iam_member.cloud_storage["serviceAccount:service-<NUM>@compute-system.iam.gserviceaccount.com"]
  to   = google_kms_crypto_key_iam_member.cloud_storage["compute"]
}
moved {
  from = google_kms_crypto_key_iam_member.cloud_storage["serviceAccount:service-<NUM>@gcf-admin-robot.iam.gserviceaccount.com"]
  to   = google_kms_crypto_key_iam_member.cloud_storage["cloudfunctions"]
}
moved {
  from = google_kms_crypto_key_iam_member.cloud_storage["serviceAccount:service-<NUM>@gcp-sa-artifactregistry.iam.gserviceaccount.com"]
  to   = google_kms_crypto_key_iam_member.cloud_storage["artifactregistry"]
}
moved {
  from = google_kms_crypto_key_iam_member.cloud_storage["serviceAccount:service-<NUM>@serverless-robot-prod.iam.gserviceaccount.com"]
  to   = google_kms_crypto_key_iam_member.cloud_storage["run"]
}
```

| Blueprint | PRs | Required `terraform.tfvars` pins, state actions, and behavior shifts |
| --- | --- | --- |
| `fedramp-high/cnap` | `#647`, `#620` | Add `migrations.tf` above. Pin `enable_shared_vpc_host = true` and `create_service_networking_connection = true` (or run approved `terraform state rm` on `'google_compute_shared_vpc_host_project.host'` before planning and on `'module.cloud-ids.google_service_networking_connection.private_vpc_connection[0]'` and `'module.cloud-ids.google_compute_global_address.ids_private_ip[0]'` to hand over to Stage 2), and pin `subnetwork_name = "default-us-east4"` if relying on the old default. When `network_project_id != main_project_id`, `cnap_ext_ip`, `allow_external_lb`, and `module.cnap-0-redirect` move to `main_project_id` (unavoidable replacement). Adds `sqli` WAF rule at priority `1011` (keeping 1000–1010) and Cloud Run CMEK in place. |
| `fedramp-high/cloud-ids` | `#631` | Pin `create_service_networking_connection = true` (or run approved `terraform state rm` on `'module.cloud-ids.google_service_networking_connection.private_vpc_connection[0]'` and `'module.cloud-ids.google_compute_global_address.ids_private_ip[0]'` to hand over to Stage 2). `subnetwork_name` default shifts `"default-us-east4"` -> `"prod-tenant-1-subnet"` and `subnetwork_list` is now merged. |
| `fedramp-high/cloud-armor` | `#609` | Rule priority indexing is now per-policy (`1000 + i`), replacing later policies' rules (`policy-two-1009..1012` -> `1000..1003`) unless old `priority:` values are pinned in `rules.yaml`. New preconditions reject catch-all `allow`/`throttle`/`rate_based_ban` rules preceding lower-priority rules or omitting `src_ip_ranges`. Replace shipped placeholder CIDRs (`10.0.0.0/8`, `10.0.0.0/16`) before applying to avoid default `deny(403)` blocking traffic. |
| `fedramp-high/gitlab` | `#622`, `#648` | Update `gitlab_uri` to `https://...` and set required `proxy_subnetwork_cidrs` (`["10.1.3.0/24"]` for v7 parity) and `gke_authorized_ranges` (`{ internal-vms = "10.203.0.0/16" }` for v7 parity). Target proxy and forwarding rule replace unavoidably (HTTP:80 -> HTTPS:443, new ephemeral IP -> update DNS). Existing VMs skip startup `gitlab.rb` writes; manually set `external_url 'https://...'`, `letsencrypt['enable'] = false`, `nginx['listen_port'] = 80`, `nginx['listen_https'] = false`, `nginx['proxy_set_headers'] = { 'X-Forwarded-Proto' => 'https', 'X-Forwarded-Ssl' => 'on' }` and run `gitlab-ctl reconfigure`. |
| `third-party-solutions/gitlab` | `#642`, `#665` | Pin `gcs_config = { location = "EU" }` to prevent replacing all 8 `module.gitlab-object-storage[*]` buckets (`EU` -> `var.region`). Remove or change any explicit old-default `gitlab_instance_config.data_disk.type = "pd-ssd"` to `"pd-balanced"` to prevent replacing the GitLab data disk. Deployer needs `resourcemanager.projects.setIamPolicy` on `network_config.host_project` for newly wired `compute`/`cloudservices` `roles/compute.networkUser` bindings. |
| `fedramp-high/datastore` | `#644` | Run `terraform init -upgrade` (`google`/`google-beta >= 8.10.0`; keep `hashicorp/null` in mirrors until `removed` clears legacy state) and apply `migrations.tf` above. Either set `database_create = false` or import `(default)` ensuring `region` matches `location_id` and `app_engine_integration_mode` matches (`"ENABLED"` on App Engine-backed v7 databases), plus import every composite index (`Task-noanc-done-asc-priority-desc`, `Task-noanc-collaborators-asc-created-desc`, and any custom indexes). |
| `fedramp-high/cloud-functions` | `#675` | Run `migrations.tf` above after the Section 2.4 `-target` pass; `bundle_config` now uses a typed object and the 6 previously ignored inputs (`bundle_config`, `description`, `environment_variables`, `function_cpu`, `labels`, `secrets`) now take effect. |
| `fedramp-high/vertex-mlops` | `#640`, `#737` | Project IAM moves from authoritative bindings to additive members (`removed` is disallowed because the binding stays declared in `modules/project`): run approved `terraform state rm 'module.project.google_project_iam_binding.authoritative'` first (or apply twice). Set `service_agents_config = { skip_lazy_vertex_agents = false }` to keep up to 18 lazy Vertex service-agent IAM bindings. Inspect `upgrade.tfplan` for `google_workbench_instance.playground[*]` replacement from the Artifact Registry container image update. |
| `fedramp-high/document-ai`, `cloud-translation` | `#618`, `#617` | In `document-ai`, replace removed `kms_key_name` with required `processor_kms_key_name` (`locations/us-central1` or `us`) and `regional_kms_key_name` (`locations/<var.region>`); setting both to the old `us-central1` key avoids replacing `google_document_ai_processor.processor`. In `cloud-translation`, pin `region = "us-central1"` to keep the v7 workflow `parent` location; optional `kms_key_self_link` must match `var.region`. |
| `gemini-enterprise` | `#674`, `#673`, `#664`, `#670` | Run `terraform init -upgrade` in both stages (`#670` bumps to `google >= 8.10.0`; `deploy.sh` omits `-upgrade`). All 7 `google_access_context_manager_access_level.*` resources gain `<acm_prefix>_` on immutable `name` (no HCL avoids replacement; see Section 2.4 for the zero-lockout `state rm` path). `legacy_acm_leaf_map` auto-maps unprefixed tfvars references; in `deploy.sh`, answer `Y` to "Reuse existing configuration" (`n` drops unprefixed v7 levels, and when all device levels are absent `gemini-stage-1` omits the IAP condition, leaving IAP group access unrestricted). Pin `cloud_armor_waf_preview = true` (and `cloud_armor_request_body_limit = null` if needed) to stage WAF/8 KB enforcement. Pin `gcs_lifecycle_delete_age_days = 30` and `enable_agent_sharing_without_approval = true` to retain v7 defaults. Omit `analytics_kms_key_id` unless replacing `analytics_repo[0]` is acceptable; `enable_analytics = true` moves IAM off the default Compute Engine SA to `analytics_build_sa`. |
| `gem4gov` | `#646`, `#652`, `#619` | `license distribute\|retract --location` defaults to `us` (pass `--location global` if needed). `app update-compliance` disables agent sharing and Knowledge Graph on FedRAMP High/IL4/IL5. `validate_kms_key` requires `locations/us`, and `license assign` needs Resource Manager read. |
| `il5/gcs-project` | `#678` | Wires `var.autoclass` (default `true`), enabling Autoclass in place on `STANDARD` buckets and failing plan validation on non-`STANDARD` buckets; pin `autoclass = null` (exact v7 behavior) or `autoclass = false` to opt out. |
| `il5/artifact-registry` | `#636`, `#773` | Ensure non-empty `vpc_network_name` is set. `enable_container_scanning` defaults to `false`, dropping `google_project_service.api["containerscanning.googleapis.com"]` from state with `disable_on_destroy = false` (API stays active on existing projects; set `enable_container_scanning = true` to keep tracking it, or run `gcloud services disable` out of band on IL5). |
| `il5/gke-hardened` | `#633` | Ensure `var.kms_key_names` contains key `"default"` and run `terraform init -upgrade` (`google-beta >= 8.10.0`). `module.compute-vm.google_compute_instance.default[0]` (bastion VM) is unavoidably replaced by the `cos-stable` image change. |
| `il5/bastion-pattern` | `#719`, `#596` | `access_mode` defaults to `"bcap"` (validation-only; rejects `allowed_source_ranges` overlapping `35.235.240.0/20`): FedRAMP Moderate/High IAP users must set `access_mode = "iap"`. Non-empty CIDRs `>= /8` and `zone` inside `region` are enforced; `serial-port-enable = "false"` updates metadata in place; `enable_observability_iam = true` adds 2 project IAM members (set `false` for v7 parity). |
| `fedramp-high/datafusion`, `secret-manager`, `cloud-scheduler-job`, `vpc-peering-project`, `cloud-spanner`, `il5/bcap` | `#676`, `#679`, `#641`, `#585`, `#569` | Update external consumers of `datafusion` `output.service_endpoint` (now returns endpoint URL, not SA email). `secret-manager` makes `core_project_id` optional. `cloud-scheduler-job` validates non-empty `data`/`attributes` and `topic_id`, adds `data_is_base64` (set `true` if previously passing pre-encoded payloads), adds publisher IAM, and targets KMS IAM at the topic project. `vpc-peering-project` fixes object-typed `secondary_ip_ranges` (no state change). `cloud-spanner` still omits `deletion_protection` (defaults `true` in `modules/spanner-instance-se`). In `il5/bcap`, remove any non-null `vlan_id` on Partner attachments; adding candidate BGP IPs replaces attachments (new DISA pairing key). |

### 2.3 Outages and maintenance windows

Schedule maintenance windows for the upgrades below because each causes instance or forwarding-rule replacement, traffic blocking, or brief authorization gaps.

- **Stage 0 and Stage 1 CI/CD, IAM, and folder policies (`#227`, `#568`, `#667`, `#725`, `#800`):** Replacing CI/CD SAs halts GitHub/GitLab/Cloud Build pipelines until regenerated workflows referencing `prod-*-cicd-1{,r}` are pushed; `branch = null` removes WIF apply authorization immediately; `sa_lockdown.sh` disables `tenant-core-*` SAs by default; GCS legacy ACL eviction removes bucket access from project-level owner, editor, and viewer principals (`projectOwner`/`roles/owner`, `projectEditor`, `projectViewer`). On folder-scoped non-`IL5` upgrades, newly managed folder policies applied by `module.root-folder-config[0]` take effect immediately, including `storage.publicAccessPrevention` revoking public Cloud Storage bucket access.
- **Stage 2a PSC and Stage 2a/2b PSA (`#781`, `#721`):** Replacing `google_compute_global_forwarding_rule.psc_consumer` in Stage 2a interrupts Private Service Connect Google APIs traffic briefly per VPC (static PSC IPs remain unchanged); enabling `enable_psa_vpc_sc = true` in Stage 2a or Stage 2b removes default `0.0.0.0/0` internet routes from Google-managed PSA producer VPCs.
- **Stage 2b NGFW rolling replacement (`#591`, `#604`, `#709`, `#781`):** Proactive MIG replacement (`min_ready_sec = 300`) resets active firewall sessions, overwrites uncommitted PAN-OS console changes not saved in `templates/bootstrap.xml.tpl`, and removes SSH/HTTPS on Trust `ethernet1/2` (`ping-only`). Opting into `psc_google_apis.enabled = true` replaces `module.env-dns-peer-landing-root` `.` peering zones; reserving static ILB VIPs for `#767` replaces ILB forwarding rules.
- **Stage 3 VPC-SC and KMS (`#721`, `#779`):** Enforced perimeters (`dry_run = false`) immediately restrict the 6 newly added services (block cross-perimeter calls unless allowed by ingress/egress rules); omitting explicit `locations` on existing `kms_keys` risks irreversible KMS key destruction if not pinned before apply.
- **`gemini-enterprise` (`#674`, `#673`):** Replacing Stage 0 ACM access levels locks out IAP admins and users until Stage 1 applies (shrink to the brief Stage 1 IAP member swap via the Section 2.4 `state rm` path). Flipping WAF rules 100–110 and 8 KB body rule 90 out of preview returns `403` on matching or oversized requests, and dropping rule `2000` blocks non-allowlisted US clients when `allowed_ip_ranges` is set; setting `analytics_kms_key_id` replaces `analytics_repo[0]` (rebuild dashboard image).
- **Network, perimeter, and data blueprints:** `fedramp-high/gitlab` replaces the external ALB frontend with a new ephemeral IP on port 443 and requires manual `/etc/gitlab/gitlab.rb` updates on existing VMs. `cnap` replaces external IP, org policy, and redirect LB when network and main projects differ, rotates certs, and deploys new CMEK Cloud Run revisions. `cloud-armor` recreates re-indexed rules and returns `403` outside configured CIDRs. `cloud-ids` and `cnap` destroy PSA peering if `create_service_networking_connection` stays `false`. `il5/private-service-connect` interrupts private Google APIs DNS if unmigrated, and `network-connectivity-center` enables `auto_accept_projects` in place (`#632`).
- **Compute, AI, and storage blueprints:** `il5/gke-hardened` replaces the bastion VM, `third-party-solutions/gitlab` replaces buckets and data disk if unpinned, and `vertex-mlops` revokes lazy service-agent grants unless `skip_lazy_vertex_agents = false` (and may replace Workbench instances on image change). Switching an IL5 `bastion-pattern` away from IAP cuts IAP SSH immediately, and opting an existing `cloud-spanner` database into CMEK requires temporarily setting `deletion_protection = false` in `main.tf`.

### 2.4 Multi-pass Terraform applies

Plan for sequential applies or `-target` pre-passes across these v8.0.0 upgrade scenarios.

1. **Sequential stage order and provider/output refresh:** Upgrade `0-bootstrap` -> `1-resman` -> `2-networking-*` -> `3-security` -> optional Stage 3 branches or `4-tenant-factory` -> blueprints. Run `fast/stage-links.sh` and copy updated `*-providers.tf` and `*.auto.tfvars.json` in Stages 1–3 (and Stage 3 branches) using `gcloud storage cp --impersonate-service-account=<stage-sa>` or local `outputs_location`. Copy `tfvars/{0-globals,0-bootstrap,1-resman,2-networking}.auto.tfvars.json` into `4-tenant-factory` using `--impersonate-service-account=<prefix>-prod-resman-0@...` or local `outputs_location` (not handled by `stage-links.sh`; `read_stage_outputs_from_gcs = true` replaces only `1-resman.auto.tfvars.json`). Run `terraform init -upgrade` at every stage, push updated CI/CD workflows after Stage 0 and Stage 1 (`#227`), and re-copy `1-resman.auto.tfvars.json` into `3-security` (impersonating `<prefix>-security-0@...` or from local `outputs_location`) before `./sa_lockdown.sh` (`#667`).
2. **`gemini-enterprise` zero-lockout Stage 0 -> Stage 1 sequence (`#674`):** Stage 1 fails planning against a v7 Stage 0 state (`iap_admin_access_level` output missing). To avoid IAP lockout during ACM prefixing:
   - Run approved `terraform state rm` in `gemini-stage-0` for each present level (`google_access_context_manager_access_level.{us,ip_based_access,time,expire,lenient_device,moderate_device,strict_device}`).
   - Apply `gemini-stage-0` (creates prefixed levels while leaving legacy levels active), then immediately apply `gemini-stage-1` (switches IAP bindings to prefixed outputs).
   - Delete orphaned unprefixed levels (wrappers first: `strict_device`, `moderate_device`, `lenient_device`, then `expire`, `time`, `ip_based_access`, `us`) via `gcloud access-context-manager levels delete <leaf> --policy=<N>`, skipping any level shared with another deployment.
3. **`fedramp-high/cloud-functions` targeted pre-apply (`#675`):** Run pass 1 before applying `migrations.tf` so service-agent emails are known and the 5 moved KMS IAM bindings stay in place without a ~60 s CMEK grant gap:

   ```bash
   terraform apply \
     -target=google_project_service.cloud_functions_apis \
     -target=google_project_service_identity.cloudfunctions \
     -target=google_project_service_identity.artifactregistry \
     -target=google_project_service_identity.run \
     -target=time_sleep.kms_iam_propagation
   ```

4. **`fedramp-high/vertex-mlops` (`#640`) and `fedramp-high/datafusion` (`#676`):** On `vertex-mlops`, either run approved `terraform state rm 'module.project.google_project_iam_binding.authoritative'` before the first apply or run `terraform apply` twice so unordered authoritative destroys do not strip newly added additive members. On `datafusion`, optionally run `terraform apply -target=google_project_service.datafusion_apis` before full apply to avoid a one-time KMS IAM replacement.
5. **Migration cleanup, propagation waits, and Spanner CMEK:** For `0-bootstrap`, `1-resman`, `modules/private-service-connect`, `cnap`, `datastore`, and `cloud-functions`, apply with `migrations.tf` (verifying zero unintended destroys), delete `migrations.tf`, and re-plan cleanly. Expect 60 s `time_sleep` propagation waits on the first apply of `0-bootstrap` billing export (`#727`) and CMEK-updated blueprints (`bigtable`, `cloud-functions`, `cloud-run`, `cloud-translation`, `cloud-workstations`, `dataproc-cluster`, `document-ai`, `firestore`, `secret-manager`), one-time `(known after apply)` keyring IAM plan noise on `il5/bq-project` and `il5/gke-hardened` (clean on the second plan), and a two-pass `deletion_protection = false` apply in `blueprints/fedramp-high/cloud-spanner/main.tf` when enabling CMEK on an existing Spanner database.
