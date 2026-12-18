# Cryptography inventory runbook

Use this runbook to list the cryptography a Stellar Engine deployment uses with one read-only command, and to decide what to do about each post-quantum or classical algorithm it reports.

| Attribute | Detail |
| :--- | :--- |
| Runbook ID | OPS-CRYPTO-001 |
| Last updated | 2026-12-07 |
| Owner | Security Operations / Cloud Platform Team |

## 1. Runbook objective

The `tools/crypto_inventory.py` script reads Cloud Asset Inventory and reports four kinds of resources with their algorithms and protocol settings:

- Cloud KMS crypto keys with purpose, algorithm, protection level, and rotation period.
- Global and regional SSL policies with profile, minimum TLS version, and post-quantum key exchange setting.
- Cloud VPN tunnels with IKE version and the configured phase 1 and phase 2 cipher suite.
- Certificate Authority Service certificate authorities with their signing key algorithm.

Each row carries a flag that marks post-quantum algorithms, classical asymmetric algorithms, classical key exchange, and SSL policies that defer post-quantum key exchange. Use the output as the starting inventory for the [CNSA 2.0 mapping](../pqc-cnsa2-mapping.md).

## 2. Audience and prerequisites

### 2.1 Target audience

- Security engineers preparing a post-quantum migration plan or an ATO cryptography inventory.
- Cloud platform engineers who own Cloud KMS, load balancer, Cloud VPN, or CA Service configuration.

### 2.2 Operator prerequisites

- The Cloud Asset Viewer role `roles/cloudasset.viewer` on the organization, folder, or project you inventory. The role includes `cloudasset.assets.listResource`, which lists resources with the `RESOURCE` content type ([Cloud Asset Inventory access control](https://docs.cloud.google.com/asset-inventory/docs/access-control#roles)).
- The `serviceusage.services.use` permission, for example through `roles/serviceusage.serviceUsageConsumer`, because every Cloud Asset Inventory call requires it ([Cloud Asset Inventory permissions](https://docs.cloud.google.com/asset-inventory/docs/access-control#permissions)). gcloud bills and charges quota for the call to the `billing/quota_project` property, which defaults to the current project, and `--billing-project` overrides it ([gcloud config set](https://docs.cloud.google.com/sdk/gcloud/reference/config/set), [gcloud asset list](https://docs.cloud.google.com/sdk/gcloud/reference/asset/list)).
- The gcloud CLI authenticated as the operator, and `python3`. The script uses only the Python standard library.

## 3. Operational scope

The script runs exactly one command, `gcloud asset list --content-type=resource --format=json`, filtered to the asset types below ([gcloud asset list](https://docs.cloud.google.com/sdk/gcloud/reference/asset/list)). It never creates, updates, or deletes a resource.

| Asset type | Covers |
| :--- | :--- |
| `cloudkms.googleapis.com/CryptoKey` | Cloud KMS keys |
| `compute.googleapis.com/SslPolicy` | Global and regional SSL policies |
| `compute.googleapis.com/VpnTunnel` | Cloud VPN tunnels |
| `privateca.googleapis.com/CertificateAuthority` | CA Service certificate authorities |

Cloud Asset Inventory has no separate regional SSL policy asset type. The `compute.googleapis.com/SslPolicy` type uses both the `global/sslPolicies` and the `regions/REGION/sslPolicies` name formats ([asset types](https://docs.cloud.google.com/asset-inventory/docs/asset-types), [resource name format](https://docs.cloud.google.com/asset-inventory/docs/resource-name-format)).

The inventory does not cover keys held outside Cloud KMS, TLS on endpoints without an SSL policy, individual certificates, or application-level cryptography inside workloads.

## 4. Run the inventory

Run the script from the repository root with exactly one scope:

```bash
python3 tools/crypto_inventory.py --organization 123456789012
python3 tools/crypto_inventory.py --folder 123456789012
python3 tools/crypto_inventory.py --project my-project
```

Add `--billing-project my-project` to bill the Cloud Asset API call to a specific project, and `--format json` for machine-readable output:

```bash
python3 tools/crypto_inventory.py --organization 123456789012 \
  --billing-project my-project --format json > crypto-inventory.json
```

The script exits with `0` when it prints the inventory, whatever the flags. It exits with `2` on a usage error, a gcloud failure such as `PERMISSION_DENIED`, or gcloud output it cannot parse, and prints the gcloud error to standard error.

## 5. Read the output

### 5.1 Output layout

The default table output has one section per resource kind, then a `Flags:` line that counts each flag. A `-` cell means the field is absent from the resource. The JSON output has the keys `scope`, `crypto_keys`, `ssl_policies`, `vpn_tunnels`, and `certificate_authorities`, each holding a list of records.

Names drop the `//SERVICE.googleapis.com/` prefix of the Cloud Asset Inventory name, for example `projects/my-project/locations/us-east4/keyRings/my-keyring/cryptoKeys/my-key`.

### 5.2 Field sources

JSON field names match the resource fields in the official REST references, which Cloud Asset Inventory returns under `resource.data`.

| Section | Output field | Resource field | Reference |
| :--- | :--- | :--- | :--- |
| Cloud KMS | `purpose` | `purpose` | [CryptoKey](https://docs.cloud.google.com/kms/docs/reference/rest/v1/projects.locations.keyRings.cryptoKeys) |
| Cloud KMS | `algorithm` | `versionTemplate.algorithm` | [CryptoKeyVersionAlgorithm](https://docs.cloud.google.com/kms/docs/reference/rest/v1/CryptoKeyVersionAlgorithm) |
| Cloud KMS | `protectionLevel` | `versionTemplate.protectionLevel` | [CryptoKey](https://docs.cloud.google.com/kms/docs/reference/rest/v1/projects.locations.keyRings.cryptoKeys) |
| Cloud KMS | `rotationPeriod` | `rotationPeriod` | [CryptoKey](https://docs.cloud.google.com/kms/docs/reference/rest/v1/projects.locations.keyRings.cryptoKeys) |
| SSL policy | `profile`, `minTlsVersion`, `postQuantumKeyExchange` | same names | [sslPolicies](https://docs.cloud.google.com/compute/docs/reference/rest/v1/sslPolicies), [regionSslPolicies](https://docs.cloud.google.com/compute/docs/reference/rest/v1/regionSslPolicies) |
| SSL policy | `region` | last segment of `region` | [regionSslPolicies](https://docs.cloud.google.com/compute/docs/reference/rest/v1/regionSslPolicies) |
| VPN tunnel | `ikeVersion` | `ikeVersion` | [vpnTunnels](https://docs.cloud.google.com/compute/docs/reference/rest/v1/vpnTunnels) |
| VPN tunnel | `phase1`, `phase2` | `cipherSuite.phase1`, `cipherSuite.phase2` | [vpnTunnels](https://docs.cloud.google.com/compute/docs/reference/rest/v1/vpnTunnels) |
| CA Service | `type`, `tier`, `state` | same names | [CertificateAuthority](https://docs.cloud.google.com/certificate-authority-service/docs/reference/rest/v1/projects.locations.caPools.certificateAuthorities) |
| CA Service | `algorithm`, `cloudKmsKeyVersion` | `keySpec.algorithm`, `keySpec.cloudKmsKeyVersion` | [CertificateAuthority](https://docs.cloud.google.com/certificate-authority-service/docs/reference/rest/v1/projects.locations.caPools.certificateAuthorities) |

The Cloud KMS `algorithm` comes from the version template, which controls new key versions. Older versions of the same key can use a different algorithm; list them with `gcloud kms keys versions list` when that matters.

A CA created with `keySpec.cloudKmsKeyVersion` has no algorithm in its own resource. The script fills `algorithm` from the matching Cloud KMS key when that key is inside the same scope, and leaves it as `-` otherwise.

### 5.3 Flag values

| Flag | Raised for |
| :--- | :--- |
| `POST_QUANTUM` | Cloud KMS algorithms `ML_KEM_*`, `KEM_XWING`, and `PQ_SIGN_*` |
| `CLASSICAL_ASYMMETRIC` | Cloud KMS algorithms `RSA_*`, `EC_SIGN_*`, and `KEM_ECDH_*`, and CA Service algorithms `RSA_*` and `EC_*` |
| `PQ_KEX_DEFERRED` | SSL policies with `postQuantumKeyExchange` set to `DEFERRED` |
| `CLASSICAL_KEX` | Every Cloud VPN tunnel |

Symmetric and MAC keys such as `GOOGLE_SYMMETRIC_ENCRYPTION`, `AES_*`, and `HMAC_*` carry no flag. The Cloud KMS algorithms page marks them quantum-safe except `HMAC_SHA1` ([Cloud KMS algorithms](https://docs.cloud.google.com/kms/docs/algorithms)).

## 6. Act on each flag

### 6.1 POST_QUANTUM keys

- Record the key in the CNSA 2.0 mapping as an existing post-quantum capability.
- Check the protection level against the regime. The Cloud KMS algorithms page lists the key encapsulation and post-quantum signing algorithms for the `SOFTWARE` protection level only ([key encapsulation algorithms](https://docs.cloud.google.com/kms/docs/algorithms#key_encapsulation_algorithms), [PQC signing algorithms](https://docs.cloud.google.com/kms/docs/algorithms#pqc_signing_algorithms)), while Stellar Engine uses HSM protection for FedRAMP High, IL4, and IL5 keys ([CMEK compromise runbook](./customer-managed-encryption-keys-compromise.md)). Document a `SOFTWARE` post-quantum key in those regimes as a risk acceptance or replace it when HSM support exists.
- `KEM_XWING` is a hybrid of ML-KEM-768 and X25519 ([Cloud KMS algorithms](https://docs.cloud.google.com/kms/docs/algorithms#key_encapsulation_algorithms)). Check the mapping doc for whether the regime accepts hybrid or requires pure ML-KEM.

### 6.2 CLASSICAL_ASYMMETRIC keys and CAs

- The Cloud KMS algorithms page marks RSA and elliptic curve algorithms as not quantum-safe ([Cloud KMS algorithms](https://docs.cloud.google.com/kms/docs/algorithms#asymmetric_signing_algorithms)). Add each flagged key or CA to the migration plan with its owner and the data or signatures it protects.
- A Cloud KMS key purpose is immutable ([CryptoKey](https://docs.cloud.google.com/kms/docs/reference/rest/v1/projects.locations.keyRings.cryptoKeys)). Plan a new `KEY_ENCAPSULATION` key to replace an `ASYMMETRIC_DECRYPT` key, then move consumers to it through Terraform.
- A CA `keySpec` is immutable ([CertificateAuthority](https://docs.cloud.google.com/certificate-authority-service/docs/reference/rest/v1/projects.locations.caPools.certificateAuthorities)), so a CA keeps its algorithm for its lifetime. The CA Service `SignHashAlgorithm` enum lists only RSA and elliptic curve values. Track flagged CAs against the CNSA 2.0 timeline rather than editing them.
- When a CA shows `-` for `algorithm` with a `cloudKmsKeyVersion`, rerun the inventory at a scope that includes the key project, or read the version with `gcloud kms keys versions describe`.

### 6.3 PQ_KEX_DEFERRED SSL policies

- The Compute Engine API documents that `DEFERRED` disallows the `X25519MLKEM768` key exchange until October 2027, `ENABLED` allows it, and `DEFAULT` allows it from October 2026 ([sslPolicies](https://docs.cloud.google.com/compute/docs/reference/rest/v1/sslPolicies)).
- Confirm the policy owner has a recorded reason, such as a client that fails the hybrid key exchange. Without one, change the value to `ENABLED` or `DEFAULT` in the Terraform configuration that owns the policy, through the `post_quantum_key_exchange` argument of `google_compute_ssl_policy` or `google_compute_region_ssl_policy` ([Terraform `google_compute_ssl_policy`](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_ssl_policy)).
- A `-` in the `PQ_KEX` column means the resource data omits the field. Read the policy with `gcloud compute ssl-policies describe` before changing it.

### 6.4 CLASSICAL_KEX VPN tunnels

- Every Diffie-Hellman group that Cloud VPN supports for IKE phase 1 and phase 2 PFS is a classical MODP, ECP, or Curve25519 group ([supported IKE ciphers](https://docs.cloud.google.com/network-connectivity/docs/vpn/concepts/supported-ike-ciphers)). No tunnel setting removes the flag.
- Record each tunnel and its peer as a classical key exchange dependency in the CNSA 2.0 mapping.
- A `-` in `PHASE1` and `PHASE2` means the tunnel sets no `cipherSuite`, so Cloud VPN proposes the algorithms in the order of the supported cipher tables. Review the configured groups against the regime and pin them on both sides where the regime requires specific ciphers.

## 7. Related documentation

- [CNSA 2.0 mapping](../pqc-cnsa2-mapping.md)
- [CMEK compromise response runbook](./customer-managed-encryption-keys-compromise.md)
- [Cloud Asset Inventory asset types](https://docs.cloud.google.com/asset-inventory/docs/asset-types)
- [Cloud KMS key encapsulation mechanisms](https://docs.cloud.google.com/kms/docs/key-encapsulation-mechanisms)
