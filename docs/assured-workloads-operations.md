# Assured Workloads Day-2 operations guide

Use this runbook to triage Assured Workloads violations, reconcile Google Cloud compliance updates with Terraform without drift, and grant read-only Authorizing Official visibility. It also covers Exception to Policy governance and DoD IL5 administrative access and service-scope boundaries after initial deployment.

## 1. Violation inventory and triage

Query unresolved violations regularly so policy drift and resource compliance alerts are remediated before continuous monitoring audits.

Match the `--location` flag to the location where the Assured Workloads environment was created, such as `us` for multi-region U.S. workloads. Passing a Compute Engine region such as `us-east4` for a `us` workload returns an empty result set.

```bash
ORG_ID="123456789012"
AW_LOCATION="us"
WORKLOAD_ID="00-example-workload-id"

gcloud assured workloads violations list \
  --organization="$ORG_ID" \
  --location="$AW_LOCATION" \
  --workload="$WORKLOAD_ID" \
  --filter='state=UNRESOLVED' \
  --limit=200 \
  --format='table(name,category,orgPolicyConstraint,nonCompliantOrgPolicy,resourceName,beginTime)'
```

Inspect an individual violation with the full resource name returned by the list command to view its `associatedOrgPolicyViolationId` field, remediation guidance, and non-compliant policy values.

```bash
gcloud assured workloads violations describe \
  "organizations/${ORG_ID}/locations/${AW_LOCATION}/workloads/${WORKLOAD_ID}/violations/VIOLATION_ID"
```

Classify every violation before taking action.

- Organization policy violations arise when a folder or project policy adds a service outside the Assured Workloads allowlist or weakens a baseline control such as `gcp.restrictNonCmekServices`. Fix the governing Terraform configuration first so automated applies do not reintroduce the violation.
- Active resource violations arise when a workload creates a resource that violates an active compliance control. Remediate the resource configuration in Terraform before acknowledging or waiting for rescan resolution.
- Historical child resource violations carry an `associatedOrgPolicyViolationId` pointing to a parent organization policy violation that may already be resolved. Verify live resource compliance before acknowledging these records.

## 2. Regional updates API reconciliation

Assured Workloads publishes compliance baseline updates, such as changes to allowed services or CMEK-governed services, on the regional `/updates` REST endpoint. Always reconcile `AVAILABLE` updates with your Terraform repository before applying them so your next `terraform apply` does not revert the update.

The `gcloud assured workloads` command group does not expose a subcommand for listing or applying workload updates. Call the regional endpoint matching your workload location and pass the `X-Goog-User-Project` header set to a project with `assuredworkloads.googleapis.com` enabled. Omitting `X-Goog-User-Project` causes user-credential REST calls to fail with `403 SERVICE_DISABLED` against the default Cloud SDK quota project.

```bash
ORG_ID="123456789012"
AW_LOCATION="us"
WORKLOAD_ID="00-example-workload-id"
QUOTA_PROJECT="acme-platform-iac"

printf 'Authorization: Bearer %s\n' "$(gcloud auth print-access-token)" | \
  curl -sS -H @- -H "X-Goog-User-Project: ${QUOTA_PROJECT}" \
  "https://${AW_LOCATION}-assuredworkloads.googleapis.com/v1/organizations/${ORG_ID}/locations/${AW_LOCATION}/workloads/${WORKLOAD_ID}/updates"
```

Passing the bearer token to `curl` through standard input with `-H @-` keeps the token out of local process arguments.

Follow this reconciliation sequence for every `AVAILABLE` update.

1. Inspect `details.orgPolicyUpdate.suggestedPolicy` and `details.orgPolicyUpdate.appliedPolicy` in the JSON response to see the exact additions or removals Assured Workloads expects.
2. Mirror the update in your Terraform organization policy definitions first, then run `terraform plan` and `terraform apply`.
3. For allowed-services updates that call `restrictAllowedResources`, mirror the updated service list in Terraform before triggering the update because applying it resets the folder `gcp.restrictServiceUsage` policy to the regime list.
4. Apply the Assured Workloads update record via the regional `updates/{updateId}:apply` endpoint with body `{"action":"APPLY"}` or through the Google Cloud console, then run `terraform plan` again to verify zero drift.

## 3. Historical child violation triage

Assured Workloads Resource Monitoring attaches `associatedOrgPolicyViolationId` to resource violations recorded while a parent organization policy violation was open. After the parent organization policy violation resolves, historical child resource violations do not auto-resolve and must be verified and acknowledged.

### Verifying regional Secret Manager CMEK

Before rotating or replacing any Secret Manager secret flagged as a historical child violation of `gcp.restrictNonCmekServices`, inspect the live `ENABLED` secret versions to confirm whether they already use Cloud KMS encryption.

Regional `gcloud secrets` commands fail with `INVALID_ARGUMENT` unless you point the Secret Manager API override at the regional endpoint.

```bash
SECRET_REGION="us-east4"
SECRET_PROJECT="acme-shared-services"
SECRET_NAME="example-tls-cert"

CLOUDSDK_API_ENDPOINT_OVERRIDES_SECRETMANAGER="https://secretmanager.${SECRET_REGION}.rep.googleapis.com/" \
  gcloud secrets versions list "$SECRET_NAME" \
  --project="$SECRET_PROJECT" \
  --location="$SECRET_REGION" \
  --filter='state=ENABLED' \
  --format='table(name,state,customerManagedEncryption.kmsKeyVersionName)'
```

Updating a secret's CMEK key applies only to newly added versions and never re-encrypts older versions. If every `ENABLED` version already reports a valid `kmsKeyVersionName`, do not rotate or destroy working credentials; acknowledge the historical violation with the verified key version evidence.

### Handling maintenance child violations

Resource Monitoring can record `maintenance.googleapis.com/ResourceMaintenance` child violations whenever a parent folder holds an unresolved `gcp.restrictServiceUsage` violation, even if `maintenance.googleapis.com` is already disabled in the affected projects.

1. Confirm the parent organization policy violation referenced by `associatedOrgPolicyViolationId` is in the `RESOLVED` state after applying the corrected folder allowlist in Terraform.
2. Verify with `gcloud services list --enabled --project=acme-workload-prod` that no disallowed API remains active in the affected project.
3. Acknowledge the remaining historical child violations with a concise audit justification referencing the resolved parent violation ID and verification date.

### Acknowledging verified violations

Use `gcloud assured workloads violations acknowledge` after confirming that live compliance holds or after recording an approved Exception to Policy. Pass `--acknowledge-type=SINGLE_VIOLATION` for individual historical resource records, or `--acknowledge-type=EXISTING_CHILD_RESOURCE_VIOLATIONS` when acknowledging an organization policy violation together with its existing child records.

```bash
gcloud assured workloads violations acknowledge \
  "organizations/${ORG_ID}/locations/${AW_LOCATION}/workloads/${WORKLOAD_ID}/violations/VIOLATION_ID" \
  --acknowledge-type=SINGLE_VIOLATION \
  --comment="Verified live CMEK kmsKeyVersionName on all ENABLED versions after parent org policy violation resolved on 2026-11-24."
```

Assured Workloads rescans asynchronously after Terraform policy changes, so newly remediated organization policy violations can take several minutes to transition to `RESOLVED`.

## 4. Authorizing Official read-only access

Grant Authorizing Officials, Security Control Assessors, and compliance auditors dedicated read-only visibility across Assured Workloads, Organization Policy, Security Command Center, VPC Service Controls, Cloud Asset Inventory, and Cloud Audit Logs without granting write permissions.

Bind the following predefined roles to a dedicated auditor group such as `gcp-ao-reviewers@example.com` at the organization or Assured Workloads folder level depending on authorization boundary scope.

| Role | Scope | Audit capability |
| :--- | :--- | :--- |
| `roles/assuredworkloads.reader` | Organization or Assured Workloads folder | Inspect Assured Workloads environments, compliance controls, and violation records |
| `roles/orgpolicy.policyViewer` | Organization or Assured Workloads folder | Inspect active and dry-run organization policies and custom constraints |
| `roles/securitycenter.adminViewer` | Organization or folder | Inspect Security Command Center posture, sources, and security findings |
| `roles/accesscontextmanager.policyReader` | Organization | Inspect Access Context Manager access levels and VPC Service Controls perimeters |
| `roles/cloudasset.viewer` | Organization or folder | Query Cloud Asset Inventory resource and IAM policy snapshots |
| `roles/logging.viewer` | Logging project or folder | Inspect Cloud Audit Logs, policy dry-run entries, and Access Transparency logs |
| `roles/resourcemanager.folderViewer` | Assured Workloads folder | Traverse the folder hierarchy inside the authorization boundary |
| `roles/browser` | Organization or folder | Browse resource hierarchy metadata in the Google Cloud console |

Follow strict separation of duties when provisioning auditor access.

- Assign auditor permissions exclusively to a managed identity group backed by phishing-resistant multi-factor authentication rather than individual accounts.
- Substitute `roles/securitycenter.findingsViewer` for `roles/securitycenter.adminViewer` when reviewers need findings access without Security Command Center configuration metadata.
- Omit `roles/assuredworkloads.editor`, `roles/assuredworkloads.admin`, `roles/orgpolicy.policyAdmin`, and `roles/secretmanager.secretAccessor` from reviewer bundles so auditors cannot modify policies, acknowledge violations unilaterally, or read workload secret payloads.

## 5. Exception to Policy workflow

When a mission workload cannot satisfy a landing zone guardrail immediately, govern the temporary deviation through a documented Exception to Policy workflow rather than relaxing organization-wide defaults.

1. Scope the request to the narrowest possible folder, project, or tagged resource rather than widening the organization or top-level Assured Workloads folder.
2. Document the architectural context, risk analysis, compensating controls, and expiration date using the [Architecture Decision Record template](./adr/template.md) and submit the package to the Authorizing Official for a risk acceptance decision.
3. Implement list-policy exceptions by merging the approved values into an explicit allowlist rule conditioned on an organization-scoped Resource Manager tag key rather than granting conditional `allow_all`, which disables the entire constraint on tagged resources.
4. Implement IAM Deny exceptions using explicit least-privilege service accounts or admin groups rather than broad wildcard or raw federation pool principals.
5. Record the approved Exception to Policy identifier, Authorizing Official approval date, and expiration date in the Terraform change description, the Plan of Action and Milestones, and any required Assured Workloads violation acknowledgement comment.
6. Review active exceptions on a recurring continuous monitoring cadence, renewing only with fresh Authorizing Official sign-off and removing expired exceptions through Terraform once the workload adopts the compliant pattern.

## 6. IL5 administrative access and service scope

DoD IL5 Assured Workloads enclaves enforce stricter service and feature boundaries than FedRAMP Moderate or FedRAMP High environments. Always verify current service and sub-feature authorization against the [Assured Workloads supported products list](https://cloud.google.com/assured-workloads/docs/supported-products) and [Assured Workloads Data Boundary for IL5](https://cloud.google.com/assured-workloads/docs/control-packages/il5) before enabling new APIs or operator workflows.

### Administrative access boundaries

- Identity-Aware Proxy for TCP forwarding is not compliant with Assured Workloads Data Boundary for IL5 (even where IAP for HTTP and HTTPS is in scope). Do not open `--tunnel-through-iap` SSH sessions or allow `35.235.240.0/20` ingress in DoD IL5 landing zones.
- Google Cloud Shell is not an approved service for DoD IL2, IL4, or IL5 and must be disabled in the Google Admin console (see [Security best practices](./security-best-practices.md)).
- Use CI/CD pipelines authenticating through Workload Identity Federation as the primary deployment path for DoD IL5 environments.
- Perform interactive administration and break-glass incident response from approved private workstations over Boundary Cloud Access Point (BCAP), HA VPN, or Interconnect. Route traffic through the Stage 2b VDSS NGFW and a hardened bastion host ([Bastion pattern blueprint](../blueprints/il5/bastion-pattern/README.md) with default `access_mode = "bcap"`).
- Reserve `access_mode = "iap"` for FedRAMP Moderate and FedRAMP High deployments where IAP TCP forwarding is permitted by the authorization boundary.

### Out-of-scope network inspection and analytics services

- Cloud IDS and Network Intelligence Center Firewall Insights are outside DoD IL5 service scope and are not deployed by Stage 2b (`fast/stages-aw/2-networking-b-il5-ngfw`).
- Security Command Center Premium and Enterprise tiers are not IL5-authorized (see the [Security Command Center deployment guide](./scc-deployment-guide.md)).
- In DoD IL5 enclaves, rely on Stage 2b in-path VM-Series NGFW Threat Prevention logs forwarded over mutual TLS syslog ([Syslog collector blueprint](../blueprints/il5/syslog-collector/README.md)). Pair NGFW alerts with VPC Flow Logs, Firewall Rules Logging, Cloud Audit Logs, and centralized SIEM correlation (see [IR-NET-001](./runbooks/network-intrusion-detected.md)).
- Route any temporary workload request for a non-authorized service or feature through the Exception to Policy workflow in section 5 rather than relaxing top-level Assured Workloads folder policies.

### Vertex AI default metadata store CMEK pre-creation

Enabling `aiplatform.googleapis.com` and using Vertex AI Pipelines, Vertex AI Experiments, or Vertex ML Metadata can cause Vertex AI to lazily auto-create an unencrypted `metadataStores/default` store in `us-central1` when no default metadata store exists. Inside an Assured Workloads IL5 enclave enforcing `gcp.restrictNonCmekServices` and `gcp.resourceLocations`, that auto-created store triggers active CMEK and location compliance violations. Vertex AI does not allow applying a Cloud KMS key retroactively to an existing unencrypted `metadataStores/default` store.

Pre-create `metadataStores/default` with CMEK in an approved single US region before running Vertex AI Pipelines or Experiments:

1. Grant `roles/cloudkms.cryptoKeyEncrypterDecrypter` on a single-region Cloud KMS key in the target approved region (Vertex AI rejects multi-region keys) to the project Vertex AI service agent (`service-<PROJECT_NUMBER>@gcp-sa-aiplatform.iam.gserviceaccount.com`).
2. Pre-create the `default` metadata store with `encryption_spec.kms_key_name` using either Terraform (`google_vertex_ai_metadata_store` with `provider = google-beta`, `name = "default"`, and `region` set to your approved region) or the regional Vertex AI v1 REST API:

```bash
PROJECT_ID="acme-workload-prod"
REGION="us-east4"
KMS_KEY="projects/acme-sec-prod/locations/${REGION}/keyRings/acme-kr/cryptoKeys/vertex-cmek"

printf 'Authorization: Bearer %s\n' "$(gcloud auth print-access-token)" | \
  curl -sS -X POST -H @- \
  -H "Content-Type: application/json" \
  -H "X-Goog-User-Project: ${PROJECT_ID}" \
  -d "{\"description\":\"CMEK-encrypted default Vertex ML Metadata store\",\"encryptionSpec\":{\"kmsKeyName\":\"${KMS_KEY}\"}}" \
  "https://${REGION}-aiplatform.googleapis.com/v1/projects/${PROJECT_ID}/locations/${REGION}/metadataStores?metadata_store_id=default"
```

3. If an unencrypted `metadataStores/default` store already exists in `us-central1` (or another region) and holds no metadata to retain, delete it and recreate it with CMEK in an approved region. Confirm that the Assured Workloads violation transitions to `RESOLVED` after rescan.

### Service and sub-feature caveats

Confirm current service and feature eligibility against the [Assured Workloads supported products list](https://cloud.google.com/assured-workloads/docs/supported-products), the [Assured Workloads Data Boundary for IL5](https://cloud.google.com/assured-workloads/docs/control-packages/il5), and the [Google Cloud FedRAMP and DoD compliance scope](https://cloud.google.com/security/compliance/fedramp) before enabling an API in Terraform. Many IL5-authorized services restrict specific sub-features, tiers, or regional endpoints compared to FedRAMP High deployments.

| Service | IL5 scope constraint or excluded sub-feature | Recommended Stellar Engine pattern |
| :--- | :--- | :--- |
| BigQuery | Excludes US multi-region datasets, remote data sources, BigLake, BigQuery sharing, Gemini in BigQuery, externally trained BigQuery ML models, policy-tag data masking, Google Drive export, remote functions, saved queries, workflow scheduling, and BigQuery Studio notebooks | Pin datasets to an approved single US region, keep cross-project queries inside IL5 projects, and use column-level data policies instead of policy tags |
| Cloud Load Balancing and Cloud Armor | Global load balancing, Cloud CDN, global Cloud Armor policies, and global self-managed TLS certificates are disabled | Use regional internal load balancers and regional Cloud Armor policies enforced by Stage 0 `data/custom-org-policies/lb_policy.yaml` and Assured Workloads folder controls |
| Cloud Run | Excludes Cloud Trace integration, Eventarc triggers, and the standalone `cloudfunctions.googleapis.com` API | Use Direct VPC egress instead of deprecated Serverless VPC Access and verify current Cloud Run functions scope in `control-packages/il5` |
| Secret Manager | Global secret replication is outside IL5 residency scope | Create regional secrets in approved US regions encrypted with Cloud HSM CMEK keys |
| Service Directory | Standalone customer usage is restricted; permitted as a dependency for Google-managed integrations | Scope `servicedirectory.googleapis.com` to Private Service Connect endpoint registration in Stage 2 |
| Storage, data, and AI sub-features | Filestore restricts tiers to Basic HDD and Basic SSD; Firestore excludes MongoDB compatibility; Managed Service for Apache Kafka excludes Kafka Connect and Schema Registry; Memorystore excludes Memcached and Redis Cluster ACLs; Cloud Vision uses the regional `us-vision.googleapis.com` endpoint; Speech-to-Text excludes custom models | Deploy supported base tiers with single-region Cloud HSM CMEK keys and confirm sub-feature eligibility before rollout |
| Backup, scanning, and workflow wrappers | `backupdr.googleapis.com`, `gkebackup.googleapis.com`, `containerscanning.googleapis.com`, `cloudscheduler.googleapis.com`, and `workflows.googleapis.com` may be absent from the default IL5 folder `gcp.restrictServiceUsage` allowlist | Check the live folder allowlist before enabling; use native compute and storage backups below or follow the section 5 Exception to Policy workflow |

### Native backup alternatives

When `backupdr.googleapis.com` or `gkebackup.googleapis.com` is absent from the live Assured Workloads folder `gcp.restrictServiceUsage` allowlist, satisfy NIST SP 800-53 CP-9 and CP-10 contingency requirements using IL5-authorized native compute, storage, and database backup primitives encrypted with Cloud HSM CMEK keys.

- Configure `google_compute_resource_policy` snapshot schedules attached through `google_compute_disk_resource_policy_attachment` to capture incremental, CMEK-encrypted Persistent Disk snapshots on an hourly, daily, or weekly schedule with explicit `retention_policy` and regional `storage_locations`. Scheduled Persistent Disk snapshots inherit the Cloud HSM CMEK key configured on the source disk because `google_compute_resource_policy` does not accept a `kms_key_name` attribute. Use Compute Engine machine images when full VM recovery images are needed.
- Enable Object Versioning, lifecycle archival rules, and Retention Policies with Bucket Lock on Cloud Storage backup vaults in your approved US region so backups remain immutable until retention expires. Store Terraform state and database exports in versioned, CMEK-encrypted buckets.
- Enable automated daily backups and point-in-time recovery on Cloud SQL, Cloud Spanner, and AlloyDB for PostgreSQL, and configure native snapshots for Filestore shares.
- Rebuild stateless GKE workloads declaratively from GitOps manifests and CMEK-encrypted Artifact Registry images while backing up stateful persistent volumes with regional Persistent Disk snapshot schedules.

```hcl
resource "google_compute_resource_policy" "daily_snapshot" {
  name   = "acme-daily-pd-snapshot"
  region = "us-east4"

  snapshot_schedule_policy {
    schedule {
      daily_schedule {
        days_in_cycle = 1
        start_time    = "04:00"
      }
    }

    retention_policy {
      max_retention_days    = 30
      on_source_disk_delete = "KEEP_AUTO_SNAPSHOTS"
    }

    snapshot_properties {
      storage_locations = ["us-east4"]
    }
  }
}
```

## 7. Related documentation

- Follow the [Path to authorization](./path-to-authorization.md) for Risk Management Framework phases and authorization package artifacts.
- Use the [Guardrails review rubric and test plan](./guardrails-rubric-and-test-plan.md) to test preventative controls before enforcement.
- Record exception decisions and architecture deltas with the [Architecture Decision Record template](./adr/template.md).
- Follow [IR-NET-001](./runbooks/network-intrusion-detected.md) and [IR-COMP-001](./runbooks/compute-resource-compromise.md) for network and compute incident response procedures.
