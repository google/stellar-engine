# Terraform pipeline failure triage and recovery runbook

Use this runbook to triage failed Terraform CI/CD plans and applies, execute safe roll-forward or Git revert recoveries, and unlock remote state safely in Stellar Engine landing zones.

| Attribute | Detail |
| :--- | :--- |
| Runbook ID | OPS-TF-001 |
| Last updated | 2026-11-30 |
| Owner | Cloud Platform Team / Infrastructure SRE |
| Target SLA | Triage: 15m \| Stabilization: 60m \| Resolution: 4h |

## 1. Runbook objective

This runbook helps platform engineers and CI/CD operators diagnose failed Terraform jobs, restore GitOps state without manual drift, and clear stale GCS state locks without risking state corruption.

## 2. Audience and prerequisites

### 2.1 Target audience

This runbook is intended for teams operating core stages and tenant factories:

* Cloud platform and landing zone engineers
* Infrastructure SRE and DevSecOps pipeline maintainers
* Tenant factory operators

### 2.2 Operator prerequisites

Confirm you have these permissions before running diagnostic or unlock steps:

* Read access to CI/CD pipeline logs, merge or pull request plans, and saved `tfplan.binary` artifacts.
* `roles/storage.objectViewer` (or stage `-0` impersonation via `gcp-devops` or `organization-admins`) on stage state buckets to inspect `default.tflock` and object versions.
* Change-approved break-glass access to stage `-0` accounts and `fast/stages-aw/3-security/sa_lockdown.sh` when re-enabling locked accounts.

## 3. Operational scope

This runbook covers all Stellar Engine FAST stages (`0-bootstrap`, `1-resman`, `2-networking-a-fedramp`, `2-networking-b-il5-ngfw`, `3-security`, `4-tenant-factory`) and workload blueprints run through GitLab CI, GitHub Actions, or Cloud Build against CMEK-encrypted GCS remote state buckets.

## 4. Pipeline failure triage workflow

Classify every failure from the job log before retrying or touching remote state. Blind retries can worsen partial applies, hide compliance blocks, or cause lock contention.

### 4.1 Ordered triage checklist

Follow these steps in order to isolate the failing job and failure class:

1. Record the stage name, pipeline URL, Git commit SHA, Terraform exit code, and exact error line from CI logs.
2. Check whether another `apply` job for the same stage is running or queued (`resource_group: fast-<stage>-apply` on GitLab or `concurrency.group: fast-<stage>-apply` on GitHub).
3. Identify whether failure occurred in `setup` (WIF auth and file copy), `plan` (read-only `-0r` with `-lock=false`), or `apply` (`-0` using saved `tfplan.binary`).
4. Match the error to the failure matrix in Section 4.2 before retrying, reverting, or unlocking state.

### 4.2 Failure mode matrix

Use this matrix to distinguish transient errors from auth, compliance, or state-lock failures.

| Failure class | Common symptoms | Root causes | Safe remediation |
| :--- | :--- | :--- | :--- |
| State lock contention | `Error acquiring the state lock`, `Lock Info: ID: <LOCK_ID>` | Concurrent apply active, or prior runner crashed leaving `default.tflock` | Wait for active jobs; if zero active runs exist, follow Section 6 (`terraform force-unlock`) |
| Transient API or network timeout | `404` on new SA or sink writer, KMS delay, proxy TCP reset | IAM, KMS, or logging propagation lag, or runner network drop | Wait 60s and re-run from a fresh plan; check proxy and CA settings if TLS fails |
| Org Policy or AW denial | `412 FAILED_PRECONDITION`, `Constraint <CONSTRAINT> violated`, CMEK or API block | Disallowed API, missing HSM CMEK, public IP, or non-compliant resource | Fix IaC or manifest; never edit AW policies out of band ([AW Day-2 ops](../assured-workloads-operations.md)) |
| IAM 403 or WIF auth error | `iam.serviceAccounts.getAccessToken` denied, `403`, `400 invalid_grant` | `-0`/`-0r` SA disabled, branch unprotected in WIF, or stale env var | Run `sa_lockdown.sh --enable --sa <name>`, check WIF branch condition, and check outputs bucket IAM |
| Missing outputs or expired plan | `gs://<OUTPUTS_BUCKET>/tfvars/` missing, expired `tfplan.binary`, YAML error | Upstream outputs stale, 2h plan TTL expired, or [tenant.schema.json](../../fast/stages-aw/4-tenant-factory/schemas/tenant.schema.json) failed | Sync upstream outputs (`stage-links.sh`), fix YAML, and run a fresh `plan-apply` job |

### 4.3 Isolating IAM and WIF failures

When `gcp-setup-plan`, `gcp-setup-apply`, or `fast-apply` fails with HTTP 400 or 403 errors, verify three common causes:

* Run `./validation.sh` in [3-security](../../fast/stages-aw/3-security/README.md) to check if stage accounts are locked down. CI/CD `-1` and `-1r` accounts impersonate `-0` and `-0r` accounts, so disabling `-0` accounts halts all downstream runs.
* Verify the branch is protected (`CI_COMMIT_REF_PROTECTED == 'true'` on GitLab or `refs/heads/main` on GitHub) and matches Stage 0 `cicd_repositories.<stage>.branch`. Leaving `branch = null` fails closed with no apply impersonation.
* Unset `GOOGLE_IMPERSONATE_SERVICE_ACCOUNT` and `CLOUDSDK_AUTH_IMPERSONATE_SERVICE_ACCOUNT` locally so the stage's `*-providers.tf` file controls impersonation.

## 5. Safe roll-forward and Git revert procedure

Keep Git as the single source of truth for all landing zone state. Prefer a small forward fix or a clean `git revert` PR over manual console edits or imperative state surgery.

### 5.1 Standard roll-forward or Git revert workflow

Execute these steps to converge infrastructure cleanly through CI/CD:

1. Pause further merges to the affected stage repo until the pipeline passes.
2. Verify GCS object versioning is enabled on the stage state bucket before applying changes:
   ```bash
   gcloud storage buckets describe "gs://${STATE_BUCKET}" \
     --format='value(versioning.enabled)'
   ```
3. Pick the safest Git recovery path:
   * Open a forward-fix branch when a partial apply only needs a missing IAM grant, KMS binding, or field update to converge without recreating live assets.
   * Run `git revert <BAD_COMMIT_SHA>` on a new branch when a bad commit added unwanted changes and did not destroy stateful assets. Never force-push `main`.
4. Open a pull or merge request and read the full CI plan. Stop and request change approval if the plan shows `destroy` or `forces replacement` on stateful assets (projects, folders, KMS keys, VPCs, NGFWs, databases, or buckets).
5. Merge after peer review and run the pipeline's saved-plan apply (`tfplan.binary`) behind the manual gate.
6. Confirm a follow-up `terraform plan` exits `0` with zero drift.

### 5.2 State surgery guardrails

Follow the state hygiene rules in [UPGRADING-7.md](../../UPGRADING-7.md) during every recovery:

* Never run imperative `terraform state mv`, `terraform state rm`, `terraform import`, or `terraform destroy` on production state without peer approval and a logged state-bucket generation.
* Prefer declarative `moved`, `removed` (with `lifecycle { destroy = false }`), and `import` blocks in Git so CI reviews and logs every state move.
* Never run `terraform destroy` in `4-tenant-factory` to recover one tenant. Use `lifecycle_state: archived` per [4-tenant-factory](../../fast/stages-aw/4-tenant-factory/README.md).

## 6. Safe operator force-unlock protocol

A crashed runner or canceled `apply` job can leave a `default.tflock` object in the stage GCS bucket and block later applies with `Error acquiring the state lock`.

> [!CAUTION]
> NEVER automate lock removal in CI (such as running `gcloud storage rm gs://<bucket>/<prefix>/default.tflock` in `after_script` or gating removal on runner hostname grep). Automated lock deletion creates a TOCTOU race condition that can remove an active lock and let two concurrent applies corrupt state.

Follow this operator-verified sequence whenever a stale lock blocks a stage pipeline:

1. Confirm zero active CI jobs or local runs target that stage and state prefix across GitLab CI, GitHub Actions, Cloud Build, and operator shells.
2. Inspect `default.tflock` in GCS without deleting it. Verify `ID`, `Operation`, `Who`, `Created`, and `Path` match the dead job in CI logs:
   ```bash
   STATE_BUCKET="acme-prod-iac-core-resman-0"
   STATE_PREFIX="terraform/state"

   gcloud storage ls -L "gs://${STATE_BUCKET}/${STATE_PREFIX}/default.tflock"
   gcloud storage cat "gs://${STATE_BUCKET}/${STATE_PREFIX}/default.tflock"
   ```
3. Record the latest versioned generation of `default.tfstate` in the incident ticket before unlocking:
   ```bash
   gcloud storage ls -a "gs://${STATE_BUCKET}/${STATE_PREFIX}/default.tfstate"
   ```
4. Initialize the stage read-only from an authorized workstation and run `terraform force-unlock` with the exact lock ID from `default.tflock` (omit `-force` so Terraform asks you to confirm):
   ```bash
   terraform init -input=false
   terraform force-unlock "<LOCK_ID>"
   ```
5. Run a read-only `terraform plan -lock=false` (never apply production changes locally) to check for partial drift left by the interrupted job.
6. Submit a reviewed forward-fix or revert PR per Section 5 if drift exists, then resume normal CI/CD `plan-apply` and manual `apply` runs.

## 7. Post-incident verification and lessons learned

Complete these checks before closing the recovery ticket:

1. Confirm the latest protected-branch pipeline finishes with zero drift (`HAS_CHANGES=false` on a follow-up plan).
2. Run `./sa_lockdown.sh` and `./validation.sh` in `fast/stages-aw/3-security` if any locked stage accounts were re-enabled during recovery.
3. Delete temporary credential files, local `tfplan.binary` artifacts, and scratch logs from operator workstations.
4. Hold a post-incident review within 5 business days to add preventive checks (YAML validation, dry-run Org Policy tests, or propagation waits) and update this runbook.

## 8. Related documentation

Use these guides for adjacent auth, compliance, and incident workflows:

* Follow [Tenant engineering and onboarding guide](../tenant-guide.md) for keyless auth, proxy CA setup, and Stage 4 onboarding.
* Follow [Assured Workloads Day-2 operations](../assured-workloads-operations.md) for compliance violation triage and regional updates API checks.
* Review [UPGRADING-7.md](../../UPGRADING-7.md) for declarative state migration rules and stage order.
* Run [IR-IAM-001](compromised-iam-credentials.md) or [IR-VPC-001](vpc-service-controls-violation.md) if an auth or perimeter block points to unauthorized activity.
