# Post-quantum envelope encryption blueprint

This standalone blueprint deploys a Cloud KMS post-quantum key encapsulation key, a private data bucket and a separate private vault bucket in an existing project, so a tenant can store objects under post-quantum envelope encryption. The key uses ML-KEM-1024, the CNSA 2.0 key establishment algorithm, by default, and X-Wing as an option. Clients recover a per-epoch master key with Cloud KMS decapsulate and derive a key for each object from it. Every client that encrypts also decapsulates, so the blueprint grants one client role set that covers both directions.

<!-- BEGIN TOC -->
- [1 What it demonstrates](#1-what-it-demonstrates)
- [2 Key encapsulation algorithm](#2-key-encapsulation-algorithm)
- [3 Envelope format](#3-envelope-format)
- [4 Protection level](#4-protection-level)
- [5 Required roles](#5-required-roles)
- [6 Threat model](#6-threat-model)
- [7 Bucket hardening](#7-bucket-hardening)
- [8 Audit logging](#8-audit-logging)
- [9 Deployment steps](#9-deployment-steps)
- [10 Destroy and cleanup](#10-destroy-and-cleanup)
- [Variables](#variables)
- [Outputs](#outputs)
<!-- END TOC -->

## 1 What it demonstrates

- A Cloud KMS key with purpose `KEY_ENCAPSULATION`, created with the `google_kms_crypto_key` resource in a key ring from `modules/kms`, with algorithm `ML_KEM_1024` by default or `KEM_XWING` when `kem_algorithm` selects it, as [section 2](#2-key-encapsulation-algorithm) describes.
- Client-side encapsulation with the public key once per epoch, and Cloud KMS [decapsulation](https://docs.cloud.google.com/kms/docs/encapsulate-decapsulate) with the private key, which never leaves Cloud KMS.
- A data bucket and a vault bucket created through `modules/gcs`, both with uniform bucket-level access, public access prevention set to `enforced`, and object versioning.
- A vault bucket that clients can read but not write, so a principal that can write data cannot replace a vault, with an event-based hold on every new vault by default.
- A lifecycle rule that deletes noncurrent data object versions after `noncurrent_version_retention_days`.
- Two principal sets, clients and vault administrators, each with the smallest predefined roles that cover their part of the flow.

The blueprint creates these resources in `project_id`:

- The key ring `<prefix>-<environment>-<name>` in `location`.
- The crypto key `kem-0` in that key ring, with one `SOFTWARE` key version of `kem_algorithm` and no rotation period, because Cloud KMS [does not rotate asymmetric keys automatically](https://docs.cloud.google.com/kms/docs/key-rotation).
- The data bucket `<prefix>-<environment>-<name>-0` and the vault bucket `<prefix>-<environment>-<name>-vault-0` in `location`, following the bucket pattern in [docs/naming-convention.md](../../../docs/naming-convention.md#gcs-buckets).
- The `cloudkms.googleapis.com` and `storage.googleapis.com` APIs, which stay enabled on destroy.

## 2 Key encapsulation algorithm

`kem_algorithm` selects the algorithm of the key. The blueprint is meant for US federal workloads, including National Security Systems (NSS), so the default follows the Commercial National Security Algorithm Suite 2.0 (CNSA 2.0).

| `kem_algorithm` | Algorithm | CNSA 2.0 | Client profile |
|---|---|:---:|---|
| `ML_KEM_1024` (default) | ML-KEM-1024 from [FIPS 203](https://csrc.nist.gov/pubs/fips/203/final) | Yes | `cnsa2`: HKDF-SHA384 and AES-256-GCM |
| `KEM_XWING` | [X-Wing](https://datatracker.ietf.org/doc/draft-connolly-cfrg-xwing-kem/), a hybrid of ML-KEM-768 and X25519 | No | `xwing`: HKDF-SHA256 and AES-256-GCM |

- The [CNSA 2.0 FAQ](https://media.defense.gov/2022/Sep/07/2003071836/-1/-1/0/CSI_CNSA_2.0_FAQ_.PDF) lists ML-KEM-1024 for key establishment at all classification levels, SHA-384 or SHA-512 for hashing and AES with 256-bit keys.
- X-Wing is not a CNSA 2.0 algorithm. It uses the ML-KEM-768 parameter set, and it is specified in an individual Internet-Draft that has no formal IETF standing. The same FAQ says not to use a hybrid or other non-standardized quantum-resistant solution on NSS mission systems, except where NSA recommends one. Choose `KEM_XWING` only for workloads outside NSS that want a classical X25519 component alongside ML-KEM.
- Cloud KMS lists `KEM_XWING`, `ML_KEM_768` and `ML_KEM_1024` as [key encapsulation algorithms](https://docs.cloud.google.com/kms/docs/algorithms#key_encapsulation_algorithms). The blueprint does not offer `ML_KEM_768`, because it is neither the CNSA 2.0 parameter set nor a hybrid.
- Choose the algorithm before the first apply. A key version keeps the algorithm it was created with, and the client records the profile and algorithm in each vault and refuses a key version whose algorithm does not match.

## 3 Envelope format

One Cloud KMS decapsulation per epoch protects every object of that epoch, and each object still gets its own AES-256-GCM key. The steps are the same for both algorithms; the sizes and the hash differ.

1. A vault administrator runs `vault-init` for a new epoch with the client profile that matches `kem_algorithm`. It downloads the public key of the key version, encapsulates locally to get a ciphertext and a 32-byte shared secret, checks that Cloud KMS decapsulates the ciphertext to the same secret, and writes the ciphertext, the profile and the algorithm to a vault object in the vault bucket. An ML-KEM-1024 public key and ciphertext are 1568 bytes each; an X-Wing public key is 1216 bytes and its ciphertext 1120 bytes.
2. `vault-init` prints a pin, the epoch with the key version and a fingerprint of the vault. The fingerprint is a SHA-384 digest of 96 hexadecimal digits for `cnsa2` and a SHA-256 digest of 64 hexadecimal digits for `xwing`. The administrator hands the pin to clients through a channel that vault writers do not control, such as deployment configuration.
3. A client reads the vault, checks it against its pin, checks that the key version has the algorithm the vault records, sends the ciphertext to Cloud KMS decapsulate, and derives the epoch master key with [HKDF](https://www.rfc-editor.org/rfc/rfc5869), SHA-384 for `cnsa2` and SHA-256 for `xwing`.
4. The client derives each object key from the master key, the epoch and the object's `gs://` location, and seals the object with [AES-256-GCM](https://csrc.nist.gov/pubs/sp/800/38/d/final) behind an 18-byte header that starts with a magic that names the profile and the epoch byte.
5. To decrypt, the client reads the profile and epoch from the header, loads that epoch's vault the same way, derives the same object key, and opens the object.

The reference client lives in the `client/` directory, and [client/README.md](./client/README.md) documents the exact byte layout of each profile, the HKDF inputs, the fingerprint, the nonce handling and the epoch semantics.

## 4 Protection level

The key is software-protected with either algorithm, because Cloud KMS offers no HSM option for post-quantum key encapsulation today. The [algorithms reference](https://docs.cloud.google.com/kms/docs/algorithms#key_encapsulation_algorithms) lists `KEM_XWING`, `ML_KEM_768` and `ML_KEM_1024` under software and no key encapsulation algorithm under HSM. A test on 2026-12-07 confirmed this: `ML_KEM_1024` and `KEM_XWING` keys were created at `SOFTWARE` protection, and creating `KEM_XWING` and `ML_KEM_768` keys at `HSM` protection failed with `ALGORITHM_NOT_SUPPORTED_FOR_PROTECTION_LEVEL`.

- The [compute-data-managed](../../../fast/assets/org-policy-packs/compute-data-managed/managed_policy.yaml) policy pack sets the [`cloudkms.allowedProtectionLevels`](https://docs.cloud.google.com/kms/docs/org-policy-constraints) constraint to `HSM` only, so key creation fails in any project under that pack.
- Deploy this blueprint only in a project with an approved exception to that constraint that also allows `SOFTWARE`, scoped to the project rather than the folder. The pack provides such an exception for projects tagged `pqc-kms/software-keys`, as [Cloud KMS post-quantum software key exception](../../../fast/assets/org-policy-packs/README.md#cloud-kms-post-quantum-software-key-exception) describes.
- Revisit the exception when Cloud KMS lists key encapsulation algorithms at HSM protection, and move to a new HSM key at that point.

## 5 Required roles

Grant the deploying identity these roles on `project_id`:

- `roles/cloudkms.admin` to create the key ring and key and set their IAM policies.
- `roles/storage.admin` to create the buckets and set their IAM policies.
- `roles/serviceusage.serviceUsageAdmin` to enable the Cloud KMS and Cloud Storage APIs.

With `storage_encryption_key` set, the deploying identity also needs `roles/browser` on `project_id` to read the project number, and `roles/cloudkms.admin` on that key or its project to grant the Cloud Storage service agent access.

The blueprint grants these roles to the principals in `client_principals` and `vault_admin_principals`. The bindings are authoritative for each role on the key and the buckets that the blueprint creates.

| Principal | Resource | Role | Purpose |
|---|---|---|---|
| Client | Key | `roles/cloudkms.decapsulator` | Decapsulate the vault of an epoch to encrypt or decrypt. |
| Client | Data bucket | `roles/storage.objectCreator` | Upload sealed objects, without permission to delete or overwrite objects. |
| Client | Data bucket | `roles/storage.objectViewer` | List and download sealed objects. |
| Client | Vault bucket | `roles/storage.objectViewer` | Read vaults, without permission to create them. |
| Vault administrator | Key | `roles/cloudkms.publicKeyViewer` | Read the public key for `vault-init` encapsulation. |
| Vault administrator | Key | `roles/cloudkms.decapsulator` | Verify a new vault before `vault-init` writes it. |
| Vault administrator | Vault bucket | `roles/storage.objectCreator` | Create vaults, without permission to delete or overwrite them. |
| Vault administrator | Vault bucket | `roles/storage.objectViewer` | List and read vaults. |

- `roles/cloudkms.decapsulator` is the least-privileged predefined role that carries `cloudkms.cryptoKeyVersions.useToDecapsulate`, per the [Cloud KMS permissions and roles](https://docs.cloud.google.com/kms/docs/reference/permissions-and-roles) list, which marks it Beta. The only other predefined role with that permission, `roles/cloudkms.cryptoOperator`, also grants encrypt, decrypt and sign.
- The [Cloud Storage IAM roles](https://docs.cloud.google.com/storage/docs/access-control/iam-roles) reference states that `roles/storage.objectCreator` does not give permission to view, delete or overwrite objects. Clients therefore write each object name once. Sealing a new version at an existing name needs a role that can delete objects, such as `roles/storage.objectUser`, which you grant outside this blueprint if you need it.

## 6 Threat model

The envelope protects data at rest from anyone who copies the buckets, and IAM decides who can open it.

- Anyone who can encrypt in an epoch can decrypt every object in that epoch. Sealing needs the epoch master key, which only Cloud KMS decapsulate returns, so a client role that could encrypt without being able to decrypt does not exist in this design. Split readers from writers with separate keys or epochs, not with roles on one key.
- Every principal with `roles/cloudkms.decapsulator` on the key, including vault administrators, can decrypt every object sealed under it.
- A party that can write a vault could store one encapsulated to a secret it knows, and every object sealed after that would be readable to it. Clients have read-only access to the vault bucket, and the client refuses a vault that does not match the key version and fingerprint pinned out of band.
- Principals with `storage.objects.update` or broader storage administration on the vault bucket can still release holds and replace vaults. Pins detect a replaced vault.
- Clients can add objects to the data bucket but cannot delete or overwrite existing ones. Noncurrent versions stay restorable until the lifecycle rule deletes them, so an older sealed version that someone restores still opens. See the client threat model for rollback.

## 7 Bucket hardening

The buckets keep enough history to recover from mistakes without keeping it forever.

- The data bucket deletes object versions `noncurrent_version_retention_days` days after they become noncurrent, 30 by default, with the [`daysSinceNoncurrentTime` lifecycle condition](https://docs.cloud.google.com/storage/docs/lifecycle). Set it to `null` to keep every version. A kept version opens only while the vault and the Cloud KMS key version of its epoch still exist, so keep both for as long as you keep the version.
- The vault bucket has versioning and no lifecycle rule, because losing a vault makes every object of its epoch unreadable.
- With `vault_protection.event_based_hold` set to `true`, the default, every new vault gets an event-based hold. Per [object holds](https://docs.cloud.google.com/storage/docs/object-holds), an object under a hold cannot be deleted or replaced. Releasing a hold needs `storage.objects.update`, as [Use object holds](https://docs.cloud.google.com/storage/docs/holding-objects) lists, which no role in this blueprint grants.
- `storage_encryption_key` sets a default customer-managed encryption key (CMEK) on both buckets. Set it where the [`gcp.restrictNonCmekServices`](https://docs.cloud.google.com/kms/docs/cmek-org-policy) constraint covers `storage.googleapis.com`, as on IL5 Assured Workloads folders, because bucket creation fails there with `Error 412` until the bucket has a default CMEK. Give it the ID of an existing symmetric `ENCRYPT_DECRYPT` key in `location`, at the protection level your regime requires. The key encapsulation key `kem-0` cannot serve, because Cloud Storage accepts only a symmetric key as a bucket CMEK. The blueprint grants the Cloud Storage service agent of `project_id` `roles/cloudkms.cryptoKeyEncrypterDecrypter` on that key. The CMEK protects the stored bytes at rest, and the envelope still seals every object before upload.
- `vault_protection.retention_period` adds a bucket [retention policy](https://docs.cloud.google.com/storage/docs/bucket-lock) in seconds, which prevents deleting any vault version until it reaches that age. The blueprint leaves the policy unlocked, because locking is permanent.

## 8 Audit logging

Cloud KMS records each `Decapsulate` call as a Data Access audit log entry of type `DATA_READ`, per [Cloud KMS audit logging](https://docs.cloud.google.com/kms/docs/logging). Data Access audit logs are disabled by default for most services, per [Enable Data Access audit logs](https://docs.cloud.google.com/logging/docs/audit/configure-data-access), so turn on `DATA_READ` for `cloudkms.googleapis.com` in `project_id` to record who decapsulated which vault and when.

- The blueprint does not change the project audit configuration, because the project owner manages it, usually in the landing zone.
- In a project that `modules/project` or `modules/project-factory` manages, add `cloudkms.googleapis.com` with `DATA_READ` to its `logging_data_access` setting.
- Data Access audit logs can be large and can add logging charges, per the same page. Each client decapsulates once per epoch and process, not once per object.

## 9 Deployment steps

1. Confirm the protection level exception in [section 4](#4-protection-level) is in place for `project_id`.
2. Copy the sample variables file and set `project_id`, `prefix`, `environment`, `location` and the principal lists. Leave `kem_algorithm` at its `ML_KEM_1024` default for CNSA 2.0, or set it to `KEM_XWING`. Where an organization policy requires CMEK for Cloud Storage, as on IL5, also set `storage_encryption_key` as [section 7](#7-bucket-hardening) describes:

```bash
cp terraform.tfvars.sample terraform.tfvars
```

3. Initialize, review, and apply the configuration:

```bash
terraform init
terraform plan
terraform apply
```

4. Read the outputs that `vault-init` and the clients need:

```bash
terraform output key_id
terraform output key_version_name_pattern
terraform output bucket_name
terraform output vault_bucket_name
```

5. As a vault administrator, run `vault-init` for epoch 1 with a vault object in the vault bucket and the client profile that matches `kem_algorithm`, and distribute the pin it prints to the clients, as `client/README.md` describes.

## 10 Destroy and cleanup

- Delete every object version in both buckets first, or set `bucket_force_destroy` to `true` in short-lived test projects, because `terraform destroy` cannot delete a bucket that still holds objects.
- Release the event-based holds on vaults first, as a principal with `storage.objects.update`, because held objects cannot be deleted even with `bucket_force_destroy`. A retention policy blocks deletion until every vault reaches the retention period.
- Run `terraform destroy`:

```bash
terraform destroy
```

- Terraform schedules every key version for destruction, after 30 days by default, and removes the key and the key ring from state without deleting them from the project, as the provider documentation for [google_kms_crypto_key](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/kms_crypto_key) and [google_kms_key_ring](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/kms_key_ring) describes.
- Every object sealed under the key becomes unreadable once its key version is destroyed, so copy out any data you need before you destroy.
- Change `name` or `environment` before you deploy again in the same project and location, because the old key ring and key names stay taken.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [environment](variables.tf#L38) | Environment token in resource names, such as `dev` or `prod`. | <code>string</code> | ✓ |  |
| [location](variables.tf#L58) | Cloud KMS key ring and Cloud Storage bucket location, such as `us-east4`. | <code>string</code> | ✓ |  |
| [prefix](variables.tf#L91) | Organization or landing zone prefix of 7 characters or fewer, as in docs/naming-convention.md. | <code>string</code> | ✓ |  |
| [project_id](variables.tf#L100) | Existing project ID that hosts the key ring and the buckets. | <code>string</code> | ✓ |  |
| [bucket_force_destroy](variables.tf#L15) | Delete every object version in both buckets on terraform destroy. Objects under an event-based hold or retention policy still block deletion. Keep false outside short-lived test projects. | <code>bool</code> |  | <code>false</code> |
| [client_principals](variables.tf#L22) | IAM principals that encrypt and decrypt objects. Encrypting also needs Cloud KMS decapsulate, so each gets `roles/cloudkms.decapsulator` on the key, `roles/storage.objectCreator` and `roles/storage.objectViewer` on the data bucket, and `roles/storage.objectViewer` on the vault bucket. Any client can decrypt every object of an epoch it can encrypt in. Use `user:`, `group:`, `serviceAccount:`, `domain:`, `principal://` or `principalSet://` identifiers. | <code>list&#40;string&#41;</code> |  | <code>&#91;&#93;</code> |
| [kem_algorithm](variables.tf#L47) | Cloud KMS key encapsulation algorithm of the key. `ML_KEM_1024`, the default, is the CNSA 2.0 key establishment algorithm. `KEM_XWING` is the X-Wing hybrid of ML-KEM-768 and X25519, which is not a CNSA 2.0 algorithm. Choose it before the first apply: a key version keeps the algorithm it was created with, so changing it later does not convert existing versions. | <code>string</code> |  | <code>&#34;ML_KEM_1024&#34;</code> |
| [name](variables.tf#L67) | Purpose token in resource names. The key ring is `<prefix>-<environment>-<name>`, the data bucket is `<prefix>-<environment>-<name>-0` and the vault bucket is `<prefix>-<environment>-<name>-vault-0`. | <code>string</code> |  | <code>&#34;pqc-envelope&#34;</code> |
| [noncurrent_version_retention_days](variables.tf#L78) | Days after which the data bucket deletes noncurrent object versions. Set null to keep them. A kept version opens only while its epoch vault and key version exist. | <code>number</code> |  | <code>30</code> |
| [storage_encryption_key](variables.tf#L109) | Cloud KMS key ID of an existing symmetric `ENCRYPT_DECRYPT` key that becomes the default customer-managed encryption key (CMEK) of both buckets, such as `projects/my-kms-project/locations/us-east4/keyRings/my-ring/cryptoKeys/my-key`. Set it where `gcp.restrictNonCmekServices` covers `storage.googleapis.com`, as on IL5 Assured Workloads folders. The key must be in the bucket location, and the blueprint grants the Cloud Storage service agent `roles/cloudkms.cryptoKeyEncrypterDecrypter` on it. The key encapsulation key cannot serve, because Cloud Storage CMEK needs a symmetric key. | <code>string</code> |  | <code>null</code> |
| [vault_admin_principals](variables.tf#L125) | IAM principals that create epoch vaults with vault-init. Each gets `roles/cloudkms.publicKeyViewer` and `roles/cloudkms.decapsulator` on the key, and `roles/storage.objectCreator` and `roles/storage.objectViewer` on the vault bucket. Use `user:`, `group:`, `serviceAccount:`, `domain:`, `principal://` or `principalSet://` identifiers. | <code>list&#40;string&#41;</code> |  | <code>&#91;&#93;</code> |
| [vault_protection](variables.tf#L141) | Protection of the vault bucket against deleting or replacing vaults. `event_based_hold` places an event-based hold on every new vault, which only a principal with `storage.objects.update` can release. `retention_period` adds an unlocked bucket retention policy in seconds. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [bucket_name](outputs.tf#L15) | Name of the data bucket that stores the sealed objects. |  |
| [key_id](outputs.tf#L20) | Fully qualified ID of the key encapsulation key. |  |
| [key_version_name_pattern](outputs.tf#L26) | Key version resource name with a `{version}` placeholder. Replace it with the version number, which is 1 for the version created at deploy. |  |
| [vault_bucket_name](outputs.tf#L32) | Name of the vault bucket that stores one vault per epoch. |  |
<!-- END TFDOC -->
