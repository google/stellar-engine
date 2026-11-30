# Service security and compliance review template

Use this template to review a Google Cloud API before adding it to workload allowlists in a regulated Stellar Engine landing zone. One completed record per service verifies compliance scope, CMEK, VPC-SC, organization policies, audit logs, and IAM bounds before tenants enable the API.

Pair this checklist with the five-layer model in [Guardrails review rubric and test plan](./guardrails-rubric-and-test-plan.md). Record risk acceptances or time-bounded exceptions with the [Architecture Decision Record template](./adr/template.md).

## Service review metadata

Fill in every field before submitting the review to security engineering and the Authorizing Official.

| Field | Value |
| :--- | :--- |
| Service name | `<Human-readable Google Cloud service name>` |
| API identifier | `<service>.googleapis.com` |
| Bundled or dependent APIs | `<None, or comma-separated dependent APIs>` |
| Reviewer | `<Name and role>` |
| Review date | `YYYY-MM-DD` |
| Target compliance regimes | `IL5` \| `IL4` \| `FedRAMP High` \| `FedRAMP Moderate` |
| Risk category and level | `Data` \| `Compute` \| `Network` \| `AI/ML` \| `Control Plane` (`Low` \| `Medium` \| `High`) |
| Recommended disposition | `ALLOW` \| `ALLOW WITH GUARDRAILS` \| `CONDITIONAL / ETP` \| `DENY / DEFER` |
| Priority and effort | `P1` \| `P2` \| `P3` (`S` \| `M` \| `L`) |
| Related issue or ADR | `<ISSUE-0000 / ADR-0000>` |
| Tenant guide update required | `Yes` \| `No` |

## 1. Compliance authorization scope check

Check the API and every required sub-feature against Google Cloud compliance scope docs for your Assured Workloads regime.

* [ ] Confirm the service appears on the [Google Cloud FedRAMP and DoD Compliance Scope](https://cloud.google.com/security/compliance/fedramp) and Assured Workloads supported products list for every target regime.
* [ ] Confirm the API sits in the live Assured Workloads `gcp.restrictServiceUsage` allowlist, or check for a pending regional `/updates` record per [Assured Workloads Day-2 operations](./assured-workloads-operations.md).
* [ ] List excluded sub-features, tiers, or endpoints outside regime scope (such as global load balancers, multi-region datasets, Preview features, non-locational endpoints, or external grounding).
* [ ] Verify whether `gcp.restrictServiceUsage` governs the API. Core APIs (`iam`, `sts`, `logging`, `serviceusage`, `cloudasset`, `servicenetworking`) are ungoverned and MUST NEVER appear in child allowlists ([Guardrails rubric](./guardrails-rubric-and-test-plan.md)).

Record compliance scope findings and sub-feature exclusions in this block:

```text
Regime authorization notes:
- Official compliance scope URL and verification date:
- Excluded sub-features or tiers:
- Governed by gcp.restrictServiceUsage (Yes/No):
```

## 2. Encryption at rest and Cloud KMS support

Check that the service meets CMEK and Cloud HSM mandates without creating unencrypted default resources.

* [ ] Confirm whether `gcp.restrictNonCmekServices` enforces CMEK for this service in the target regime.
* [ ] Verify Cloud HSM support under `cloudkms.allowedProtectionLevels` (`is:HSM`) and `gcp.restrictCmekCryptoKeyProjects` (using project IDs, never project numbers).
* [ ] Record key location limits: note if single-region keys are required (Vertex AI, AlloyDB, and Filestore reject multi-region keys; Filestore Basic tiers lack CMEK).
* [ ] List every Google-managed service agent that needs `roles/cloudkms.cryptoKeyEncrypterDecrypter`, including Compute Engine agents for Dataflow and Dataproc workers.
* [ ] Check for auto-created unencrypted default resources (such as default metadata stores or staging buckets) that must be pre-created with CMEK in an approved region.

Record CMEK findings and required service-agent grants in this block:

```text
Encryption and KMS notes:
- Required key protection level and location scope:
- Required service-agent CMEK bindings (Stage 4 kms_services keys):
- Known unencrypted default-resource caveats:
```

## 3. Network isolation and VPC Service Controls support

Check that enabling the API does not open an uninspected internet path or cross-perimeter data leak.

* [ ] Confirm VPC Service Controls support and check if the API is in [restricted-services.yaml](../fast/stages-aw/3-security/data/vpc-sc/restricted-services.yaml) or bundled under a parent API (like `bigqueryconnection` under `bigquery`).
* [ ] Check service-specific perimeter limits (for example, Pub/Sub push targets limited to Cloud Run default URLs or Workflows, and Cloud Tasks HTTP targets limited to authenticated in-perimeter Cloud Run).
* [ ] Confirm private reachability over Private Service Connect (`restricted.googleapis.com` / `vpc-sc` bundle) or Private Google Access without public IPs.
* [ ] Check Private Services Access (PSA) peering needs against `compute.restrictVpcPeering` (allowing Google's Service Networking producer folder) and PSA VPC-SC egress controls.
* [ ] Check whether `gcp.restrictEndpointUsage` is needed to force regional or US-only endpoints (such as `us-vision.googleapis.com`).

Record perimeter and network findings in this block:

```text
VPC-SC and networking notes:
- VPC-SC supported (Yes/No/Bundled) and dry_run_spec trial required (Yes/No):
- Private networking pattern (Shared VPC / PSA / PSC / Direct VPC egress):
- Required locational endpoint or egress firewall rules:
```

## 4. Organization Policy and custom constraint governance

Choose the simplest preventative rules that block unsafe settings at `CREATE` and `UPDATE` time.

* [ ] Keep child folder `gcp.restrictServiceUsage` lists a strict subset of the parent Assured Workloads allowlist, with zero per-tenant `org_policies` overrides in [4-tenant-factory](../fast/stages-aw/4-tenant-factory/README.md).
* [ ] Check Stage 0 baseline policies and managed constraints (`*.managed.*`) in [org-policy-packs](../fast/assets/org-policy-packs/README.md) before authoring custom CEL rules (20 custom constraints max per REST resource type).
* [ ] Check if omitting an optional field defaults to an unsafe state (public IP, public egress, `NO_ROOT_SQUASH`), which requires a fail-closed `ALLOW` custom rule.
* [ ] Check if the service updates one block per RPC, requiring split rules or `CREATE`-only scope so compliant updates still work.
* [ ] Confirm dry-run support (`custom.*`, `*.managed.*`, or eligible legacy constraints) and Policy Simulator support.

List every required policy control in this table:

| Control name | Type | Attachment scope | Supports dry-run | Status |
| :--- | :--- | :--- | :---: | :--- |
| `<constraint or deny rule>` | `<Baseline / Managed / Custom / IAM Deny>` | `<Workload folder>` | `Yes` | `<Existing / New>` |

## 5. Audit logging, monitoring, and data residency

Verify audit telemetry and data residency before production approval.

* [ ] Confirm Cloud Audit Logs cover Admin Activity, Data Access (`ADMIN_READ`, `DATA_READ`, `DATA_WRITE`), System Event, and Policy Denied streams.
* [ ] Confirm persisted data and control-plane processing stay inside `gcp.resourceLocations` for the target regime.
* [ ] Confirm resource names, labels, tags, and error strings follow [CUI and sensitive-data metadata hygiene](./tenant-guide.md#cui-and-sensitive-data-metadata-hygiene) and [Naming convention](./naming-convention.md).
* [ ] Map security and ops logs to Tier 1, Tier 2, or Tier 3 in the [Tenant engineering and onboarding guide](./tenant-guide.md).

## 6. IAM, service agents, and privilege-boundary impact

Check how enabling the API affects tenant folders, Shared VPC host projects, and separation of duties.

* [ ] List all Google-managed service agents created on API enablement. Flag lazy JIT agents that need `service_agents_config.skip_iam` so Terraform does not fail with HTTP 400.
* [ ] Check if Shared VPC presets in [4-tenant-factory](../fast/stages-aw/4-tenant-factory/README.md) grant broad host roles (such as GKE `roles/compute.securityAdmin` or Datastream `roles/compute.networkAdmin`) and assess blast radius.
* [ ] Check fit with Stage 0 SoD roles (`tenant_project_admin`, `tenant_key_manager`, `tenant_readonly`, `tag_editor`) and the Stage 4 IAM denylist.
* [ ] Decide whether tenant folders or platform-tagged assets need new IAM Deny rules for actions Org Policy cannot block.

## 7. Dry-run rollout, testing, and promotion criteria

Pass each gate below before moving the service and its guardrails to live enforcement.

1. Run pre-flight resource inventories for legacy constraints and IAM Deny rules that lack dry-run mode.
2. Stage VPC-SC updates in `dry_run_spec` ([3-security](../fast/stages-aw/3-security/README.md)) and new org policies with the `dry_run:` YAML prefix.
3. Run Policy Simulator (`gcloud policy-intelligence simulate orgpolicy`) on non-prod and prod folders, and run Policy Troubleshooter (`gcloud policy-intelligence troubleshoot-policy iam`) for IAM Deny rules.
4. Run a block test and an allow test in a non-prod workload project with a non-exempt identity, then archive the `cloudaudit.googleapis.com/policy` logs.
5. Watch dry-run logs for at least 14 days covering at least one deploy cycle per active workload team.
6. Promote one service or guardrail per pull request, document clean rollback steps, and update the [Tenant engineering and onboarding guide](./tenant-guide.md) when tenant Terraform settings change.

## 8. Disposition summary and sign-off

Record the final decision, blocking controls, and any residual risk needing Authorizing Official sign-off.

| Decision field | Value |
| :--- | :--- |
| Final disposition | `ALLOW` \| `ALLOW WITH GUARDRAILS` \| `CONDITIONAL / ETP` \| `DENY / DEFER` |
| Blocking controls before enablement | `<Required policies, VPC-SC entries, and IAM bounds>` |
| Residual risks and mitigations | `<Summary or link to ADR-XXXX>` |
| Approver role and date | `<Security Lead / Authorizing Official> (YYYY-MM-DD)` |
| Next review or expiry date | `YYYY-MM-DD` |

### Reference disposition patterns

Use these example archetypes to keep dispositions consistent across service reviews.

| Example service archetype | Typical disposition | Core guardrail pattern |
| :--- | :--- | :--- |
| Regional data or storage API in scope (Cloud Storage, BigQuery, AlloyDB) | `ALLOW WITH GUARDRAILS` | Require HSM CMEK, enroll in VPC-SC (`dry_run_spec` first), block public IPs, and bind agent CMEK roles |
| Managed compute API (GKE, Cloud Run, Cloud Build, Dataflow) | `ALLOW WITH GUARDRAILS` | Require private nodes and endpoints, `run.allowedIngress`, private worker pools, custom SAs, and dual-agent CMEK |
| Ungoverned control-plane API (IAM, Cloud Logging, Service Usage) | `ALLOW WITH GUARDRAILS` | Omit from child `restrictServiceUsage` lists; enforce Stage 4 denylist, SoD roles, and tag-scoped IAM Deny |
| API outside target regime scope (global CDN or unauthorized preview API) | `DENY / DEFER` | Exclude from allowlists, point tenants to compliant options (like Cloud Run), or require an AO ADR |
