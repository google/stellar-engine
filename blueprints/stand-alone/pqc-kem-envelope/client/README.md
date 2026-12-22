# PQC KEM envelope client

This reference client seals objects with AES-256-GCM under keys that a Cloud
KMS post-quantum key encapsulation key protects. It has two profiles: `cnsa2`,
the default, uses an `ML_KEM_1024` key with HKDF-SHA384, and `xwing` uses a
`KEM_XWING` key with HKDF-SHA256 in the original `PCV1` format. Both make one
decapsulation per key epoch, derive one key per object, and add exactly 34
bytes of overhead per sealed object. The blueprint in the parent directory
creates the Cloud KMS key that this client uses.

- [1 How the layers fit](#1-how-the-layers-fit)
- [2 Profiles and CNSA 2.0](#2-profiles-and-cnsa-20)
- [3 Sealed object format](#3-sealed-object-format)
- [4 Threat model](#4-threat-model)
- [5 Run the client](#5-run-the-client)
- [6 Rotate with epochs](#6-rotate-with-epochs)
- [7 Interoperability facts](#7-interoperability-facts)
- [8 Limits](#8-limits)

## 1 How the layers fit

| Layer | What it is | Where it lives |
| --- | --- | --- |
| Cloud KMS key | A `KEY_ENCAPSULATION` key with algorithm `ML_KEM_1024` (`cnsa2`) or `KEM_XWING` (`xwing`) | Cloud KMS, which uses the private key only to decapsulate |
| Vault | The KEM ciphertext of a random 32-byte secret, plus the profile, algorithm, key version and derivation label | A small JSON file or object, one per epoch, in a location that data writers cannot write |
| Pin | The epoch, the expected key version and the vault fingerprint | Given to every client out of band, never read from the vault location |
| Master key | HKDF of the decapsulated secret, bound to the label, epoch and key version, and for `cnsa2` also to the profile and algorithm | Process memory only, one per epoch |
| Object key | HKDF of the master key, the epoch and the object identity | Derived on every read and write, never stored |
| Sealed object | A header whose magic names the profile, the AES-256-GCM ciphertext and the tag | Cloud Storage or a local file |

The KEM ciphertext lives in the vault, once per epoch, and not in each object.
Per-object keys are derived from the epoch master key rather than wrapped and
stored, so a sealed object carries only its 18-byte header and 16-byte tag. A
process calls Cloud KMS `decapsulate` once per epoch that it needs and keeps
the master key in memory; writes never call Cloud KMS after that. Cloud KMS
offers no encapsulate call, so the client encapsulates locally with the public
key, as the
[Cloud KMS key encapsulation documentation](https://cloud.google.com/kms/docs/key-encapsulation-mechanisms)
describes.

The profile is chosen once, when `vault-init` creates the vault of an epoch.
After that `encrypt` reads the profile from the vault, and `decrypt` reads it
from the sealed object and requires the vault of that epoch to have the same
profile.

Creating a vault is the one step that cannot be repaired later, so
`vault-init` verifies before it writes. It fetches the public key, which also
checks that Cloud KMS reports the profile's algorithm for the key version,
encapsulates locally, asks Cloud KMS to decapsulate the ciphertext, and
compares the two shared secrets in constant time with `hmac.compare_digest`.
If anything differs, it writes nothing. It also refuses to replace an existing
vault. It prints the vault fingerprint and a pin line,
`EPOCH,KMS_KEY_VERSION,FINGERPRINT`, that every client needs.

Every `encrypt` and `decrypt` checks each vault against its pin before it
calls Cloud KMS. The key version must equal the pinned one exactly and the
vault fingerprint must match, otherwise the client stops without calling
`decapsulate`. A party that can write the vault location could otherwise put
a vault there that encapsulates a secret it knows, and every object sealed
afterwards would be readable to it. The client then calls Cloud KMS
`GetPublicKey` for the key version and stops, again before `decapsulate`, when
the algorithm it reports is not the vault profile's. The
[Cloud KMS roles reference](https://docs.cloud.google.com/kms/docs/reference/permissions-and-roles)
lists `cloudkms.cryptoKeyVersions.viewPublicKey` in
`roles/cloudkms.decapsulator`, so clients need no other role for this check.

## 2 Profiles and CNSA 2.0

| Profile | Cloud KMS algorithm | KEM | Hash in HKDF and fingerprint | AEAD | Magic | CNSA 2.0 |
| --- | --- | --- | --- | --- | --- | :---: |
| `cnsa2` (default) | `ML_KEM_1024` | ML-KEM-1024, [FIPS 203](https://csrc.nist.gov/pubs/fips/203/final) | SHA-384 | AES-256-GCM | `PCV2` | Yes |
| `xwing` | `KEM_XWING` | [X-Wing](https://datatracker.ietf.org/doc/draft-connolly-cfrg-xwing-kem/), ML-KEM-768 with X25519 | SHA-256 | AES-256-GCM | `PCV1` | No |

The [CNSA 2.0 FAQ](https://media.defense.gov/2022/Sep/07/2003071836/-1/-1/0/CSI_CNSA_2.0_FAQ_.PDF)
lists ML-KEM-1024 for key establishment, SHA-384 or SHA-512 for hashing, and
AES with 256-bit keys, all for every classification level. The `cnsa2` profile
uses only those algorithms: ML-KEM-1024 to establish the epoch secret,
HKDF with SHA-384 for every derivation, SHA-384 for the vault fingerprint, and
AES-256-GCM for the data.

The `xwing` profile is not a CNSA 2.0 profile. X-Wing uses the ML-KEM-768
parameter set together with X25519, and it is specified in an individual
Internet-Draft that has no formal IETF standing. The same FAQ says not to use a
hybrid or other non-standardized quantum-resistant solution on National
Security Systems (NSS) mission systems, except where NSA recommends one. Use
`xwing` only outside NSS, where a classical X25519 component alongside ML-KEM
is wanted; its byte strings are those of the original `PCV1` format and do not
change.

Both profiles depend on software-protected Cloud KMS keys, because Cloud KMS
offers no post-quantum key encapsulation at HSM protection today; the
blueprint README in the parent directory gives the details. The profile fixes
the algorithms only; this client makes no claim about the certification of
the libraries that run them.

## 3 Sealed object format

Both profiles use the same 18-byte header and 16-byte tag. Only the magic
differs.

| Offset | Size (bytes) | Field | `cnsa2` | `xwing` |
| --- | --- | --- | --- | --- |
| 0 | 4 | Magic | ASCII `PCV2` (`50 43 56 32`) | ASCII `PCV1` (`50 43 56 31`) |
| 4 | 1 | Epoch | 1 to 255; 0 is reserved and rejected | Same |
| 5 | 1 | Flags | `0x00`; readers reject any other value | Same |
| 6 | 12 | Nonce | Random for every seal | Same |
| 18 | n | Ciphertext | AES-256-GCM, same length as the plaintext | Same |
| 18 + n | 16 | Tag | GCM authentication tag | Same |

The magic, not a flags bit, names the profile:

- A reader maps the four magic bytes to exactly one profile and rejects any
  other value, so it can never read a `cnsa2` object as `xwing` or the
  reverse. Readers that know only `PCV1` already reject `PCV2`.
- The associated data starts with the magic, so the tag binds the profile
  without a new field, and the `xwing` header, associated data and vectors
  stay byte-for-byte those of `PCV1`.
- The header keeps one fixed length, 18 bytes, for both profiles, and the
  flags byte stays reserved for future flags instead of gaining a second
  meaning.

`PCV2` names the `cnsa2` profile; it is not a newer version of `PCV1`, which
stays the `xwing` profile.

The derivations use these exact byte strings. `||` is concatenation, the epoch
is one byte, the object identity is UTF-8, and the label, key version, profile
name and algorithm are ASCII.

| Value | `cnsa2` | `xwing` |
| --- | --- | --- |
| Master key | HKDF-SHA384(IKM = ML-KEM-1024 shared secret, salt = `pqc-kem-envelope cnsa2 master key salt v1`, info = `derivation_label` \|\| `0x00` \|\| epoch \|\| `kms_key_version` \|\| `0x00` \|\| `cnsa2` \|\| `0x00` \|\| `ML_KEM_1024`, L = 32) | HKDF-SHA256(IKM = X-Wing shared secret, salt = `pqc-xwing-envelope master key salt v1`, info = `derivation_label` \|\| `0x00` \|\| epoch \|\| `kms_key_version`, L = 32) |
| Object key | HKDF-SHA384(IKM = master key, salt = `pqc-kem-envelope cnsa2 object key salt v1`, info = `pqc-kem-envelope cnsa2 object key v1` \|\| `0x00` \|\| epoch \|\| object identity, L = 32) | HKDF-SHA256(IKM = master key, salt = `pqc-xwing-envelope object key salt v1`, info = `pqc-xwing-envelope object key v1` \|\| `0x00` \|\| epoch \|\| object identity, L = 32) |
| Associated data | `PCV2` \|\| epoch \|\| flags \|\| object identity | `PCV1` \|\| epoch \|\| flags \|\| object identity |
| Vault fingerprint | SHA-384(`pqc-kem-envelope cnsa2 vault fingerprint v1` \|\| `0x00` \|\| `cnsa2` \|\| `0x00` \|\| `ML_KEM_1024` \|\| `0x00` \|\| epoch \|\| `kms_key_version` \|\| `0x00` \|\| `derivation_label` \|\| `0x00` \|\| ML-KEM-1024 ciphertext), as 96 lowercase hex digits | SHA-256(`pqc-xwing-envelope vault fingerprint v1` \|\| `0x00` \|\| epoch \|\| `kms_key_version` \|\| `0x00` \|\| `derivation_label` \|\| `0x00` \|\| X-Wing ciphertext), as 64 lowercase hex digits |
| Default label | `pqc-kem-envelope cnsa2 master key v1` | `pqc-xwing-envelope master key v1` |

HKDF follows [RFC 5869](https://www.rfc-editor.org/rfc/rfc5869) and AES-GCM
follows [NIST SP 800-38D](https://csrc.nist.gov/pubs/sp/800/38/d/final). A
label is 1 to 128 printable ASCII characters, and a key version matches
`projects/P/locations/L/keyRings/R/cryptoKeys/K/cryptoKeyVersions/N` in full.
Neither contains `0x00`, so the encodings above are unambiguous.

- The `cnsa2` master key info and vault fingerprint name the profile and the
  algorithm explicitly.
- The `xwing` strings are the original `PCV1` ones and do not change, so its
  vectors, fingerprints and pins stay valid. They bind the profile and
  `KEM_XWING` through the `xwing` salt and fingerprint domain, which no other
  profile uses, and through the vault parser, which accepts only `KEM_XWING`
  for the `xwing` profile.
- Because the master key info names the epoch and key version, editing either
  field of a vault changes the master key, and the fingerprint covers every
  field. Changing the profile field changes the domain, the hash and the
  required ciphertext size.

The object identity is the full storage location of the sealed object. For
Cloud Storage the CLI uses the `gs://BUCKET/OBJECT` URI. For local files you
pass `--object-id` explicitly, because a local path is rarely stable.

- Two objects sealed with the same `--object-id` in one epoch share one
  object key, so give every object its own identity.
- A bucket-to-bucket or rename copy keeps the identity it was sealed with.
  Open the copy with `--object-id` set to the original `gs://` URI, or
  decrypt and seal it again at the new location.

A vault looks like this; the ciphertext is canonical base64. The parser
accepts exactly these eight fields: it rejects unknown and duplicate fields,
numbers that are not plain integers, booleans, unknown profiles, and an
`algorithm` that is not the profile's (`ML_KEM_1024` for `cnsa2`, `KEM_XWING`
for `xwing`). The ciphertext must be 1568 bytes for `cnsa2` and 1120 bytes for
`xwing`.

```json
{
  "format": "pqc-kem-envelope-vault",
  "format_version": 1,
  "profile": "cnsa2",
  "epoch": 2,
  "algorithm": "ML_KEM_1024",
  "kms_key_version": "projects/my-project/locations/us-central1/keyRings/my-ring/cryptoKeys/my-key/cryptoKeyVersions/1",
  "derivation_label": "pqc-kem-envelope cnsa2 master key v1",
  "ciphertext": "..."
}
```

`tests/test_envelope.py` pins sealed-object and master key vectors for both
profiles, and `tests/test_vault.py` pins a vault fingerprint for each profile
and a `cnsa2` vault built from a fixed ML-KEM-1024 shared secret and
ciphertext injected through the encapsulation test hook. The tests rebuild
these values from the byte strings above with independent code, so a change
to either format fails them.

## 4 Threat model

The design protects stored data against these attackers:

- Someone who copies the sealed objects and the vaults today and keeps them.
  Opening them needs a Cloud KMS decapsulation, which IAM controls. With
  `cnsa2` the epoch secret rests on ML-KEM-1024 alone. With `xwing` it is
  designed to stay secure while either ML-KEM-768 or X25519 holds, per the
  [X-Wing specification](https://datatracker.ietf.org/doc/draft-connolly-cfrg-xwing-kem/).
- Someone who can replace a vault. A substituted vault, even one encapsulated
  to the right public key, has another fingerprint, so clients refuse it
  before they call Cloud KMS. A vault of the other profile never matches a
  pin either, because the fingerprint domain, hash and length differ. The
  protection holds only while pins reach clients through a channel that vault
  writers do not control, such as deployment configuration.
- A key version whose algorithm is not the vault's profile, for example
  after a key was replaced. The client checks the algorithm that Cloud KMS
  reports and stops before `decapsulate`.
- Someone with write access to the bucket. Changing any bit, truncating,
  extending, changing the epoch, flags or magic, or copying a sealed object to
  another location makes it fail to open, because the tag covers the header
  fields and the object identity. A sealed object never opens under the other
  profile: the reader refuses a magic that differs from the profile of the
  epoch's vault before it calls Cloud KMS, and a rewritten magic fails
  authentication because the associated data and the key derivation differ.
- An auditor without keys. Every sealed object starts with `PCV2` or `PCV1`
  and is exactly 34 bytes longer than its plaintext, so `inspect` checks that
  data at rest is sealed without any key.

The design does not protect against these:

- A principal that holds `cloudkms.cryptoKeyVersions.useToDecapsulate` on the
  key. IAM, not encryption, decides who can read.
- Separation between writers and readers. Sealing needs the epoch master key,
  which only Cloud KMS `decapsulate` recovers, so every client that encrypts
  also decapsulates. Anyone who can encrypt in an epoch can decrypt every
  object in that epoch.
- A party that controls both a vault and the pins that clients receive, which
  includes choosing the profile of a new epoch.
- Anyone who can read the memory of a running process. The master key stays in
  memory while the process runs, and Python cannot reliably erase it.
- Rollback. The tag binds the location, not the version, so someone with write
  access can put back an older sealed version of the same object and it opens.
  Record expected object generations elsewhere if that matters.
- Metadata. Object names, sizes and timing stay visible; the plaintext length
  is exactly the sealed length minus 34, and the magic shows the profile.
- Very frequent rewrites of one object. Every version of one object identity in
  one epoch uses the same object key with a random 96-bit nonce.
  [NIST SP 800-38D](https://csrc.nist.gov/pubs/sp/800/38/d/final) limits
  random nonces to 2^32 encryptions per key, so do not rewrite one object
  identity that often within an epoch.

The client never prints or logs shared secrets, master keys or object keys,
and its error messages name only locations, profiles, epochs, key versions and
fingerprints. The generated `google.cloud.kms_v1` transports log request and
response payloads at DEBUG level, and a decapsulate response carries the
shared secret. The
[client library logging documentation](https://docs.cloud.google.com/python/docs/reference/cloudkms/latest)
describes the `GOOGLE_SDK_PYTHON_LOGGING_SCOPE` variable that turns this on
and warns that logs may contain sensitive information. The client therefore
refuses to start when that variable names `google`, `google.cloud`,
`google.cloud.kms_v1` or a logger below it, and holds the `google.cloud.kms_v1`
loggers at WARNING with a filter that drops quieter records.

## 5 Run the client

The `client/` project uses [uv](https://docs.astral.sh/uv/) and its own
`pyproject.toml` and `uv.lock`, like the repository `cli/` project. It needs
Python 3.11 or later and Application Default Credentials.

Grant the vault administrator `roles/cloudkms.publicKeyViewer` and
`roles/cloudkms.decapsulator`, and every client that encrypts or decrypts
`roles/cloudkms.decapsulator`, as
[Encapsulate and decapsulate using KEMs](https://cloud.google.com/kms/docs/encapsulate-decapsulate)
describes, plus the Cloud Storage roles for the buckets you read and write.
The blueprint in the parent directory grants these roles and keeps the
vaults in their own bucket, which clients can read but not write.

```bash
cd blueprints/stand-alone/pqc-kem-envelope/client
KEY=projects/my-project/locations/us-central1/keyRings/my-ring/cryptoKeys/my-key/cryptoKeyVersions/1

# Create and verify the vault of epoch 1 with the default cnsa2 profile,
# which needs an ML_KEM_1024 key. Pass --profile xwing for a KEM_XWING key.
# It refuses to overwrite and prints a line "pin: 1,projects/...,<fingerprint>".
# Distribute that pin to clients through deployment configuration, not
# through the vault bucket.
uv run --locked pqc-kem-envelope vault-init \
  --kms-key-version "$KEY" --epoch 1 --vault gs://test-vault-bucket/epoch-1.json

# Every encrypt and decrypt needs the pin of each vault it loads, from
# --pin, from a local --pins-file with one pin per line, or from the
# PQC_KEM_ENVELOPE_PINS variable with pins separated by spaces.
export PQC_KEM_ENVELOPE_PINS="1,$KEY,<fingerprint from vault-init>"

# Seal a local file into Cloud Storage. The object identity is the gs:// URI,
# and the profile comes from the vault.
uv run --locked pqc-kem-envelope encrypt \
  --vault gs://test-vault-bucket/epoch-1.json \
  --input report.pdf --output gs://test-bucket/data/report.pdf

# Open it again. Writing plaintext to a gs:// URI needs
# --allow-plaintext-gcs-output.
uv run --locked pqc-kem-envelope decrypt \
  --vault gs://test-vault-bucket/epoch-1.json \
  --input gs://test-bucket/data/report.pdf --output report-copy.pdf

# Check without a key that objects look sealed. Exits 1 if any does not.
uv run --locked pqc-kem-envelope inspect gs://test-bucket/data/report.pdf
```

`inspect` is a heuristic. It checks the `PCV2` or `PCV1` magic and reports the
profile, the epoch and flags bytes and the minimum size, and for `gs://`
objects it compares the sealed size with the `pcv1-plaintext-length` custom
metadata that `encrypt` records for both profiles: a mismatch exits 1 and
absent metadata is reported. Plaintext that happens to start with a magic
passes, and only `decrypt` proves that an object authenticates.

Run the offline tests and checks from the same directory. The repository root
`uv run --locked pytest` does not collect them, because the root `pytest.ini`
only reads `tests/`.

```bash
uv sync --locked
uv run --locked pytest
uv run --locked pyright
uv run --locked ruff check . && uv run --locked ruff format --check .
```

The tests need no network. They use an in-memory Cloud KMS fake that holds a
key of one profile, decapsulates with a fixed ML-KEM-1024 or X-Wing seed and
refuses requests for the other profile's algorithm, and an in-memory Cloud
Storage fake.

## 6 Rotate with epochs

Every sealed object records the epoch whose master key sealed it, and a reader
always takes the master key from the object's own epoch.

1. Create a new `ML_KEM_1024` or `KEM_XWING` key version or key.
2. Run `vault-init` with the next epoch number, the new key version and the
   matching `--profile`, and add the pin that it prints to the client
   configuration.
3. Pass every vault to `encrypt` and `decrypt` with repeated `--vault`, and
   a pin for each one.
   `encrypt` seals under the highest epoch unless you pass `--epoch`.
   `decrypt` decapsulates only the vault of the object's own epoch.
4. Re-seal old objects gradually with `decrypt` and `encrypt`, or leave them
   until they are next written. There is no flag day.
5. Keep the old vault and key version enabled until `inspect` shows no object
   at the old epoch.

Epochs can use different profiles, so moving from `xwing` to `cnsa2` is a
rotation: create an `ML_KEM_1024` key, run `vault-init` for the next epoch
with the default profile, and re-seal old objects as above.

When an object names an epoch whose vault is not loaded, the reader fails with
`no master key loaded for epoch N` and never tries another epoch. Back up every
vault: losing one makes every object of its epoch unreadable.

## 7 Interoperability facts

These values were measured against Cloud KMS on 2026-12-07 and match the
[Cloud KMS key encapsulation documentation](https://cloud.google.com/kms/docs/key-encapsulation-mechanisms)
for sizes.

| Item | `ML_KEM_1024` (`cnsa2`) | `KEM_XWING` (`xwing`) |
| --- | --- | --- |
| Public key | 1568 bytes, the FIPS 203 encapsulation key, requested with `public_key_format = NIST_PQC` | 1216 bytes: ML-KEM-768 public key (1184) \|\| X25519 public key (32), requested with `public_key_format = XWING_RAW_BYTES` |
| Ciphertext | 1568 bytes | 1120 bytes: ML-KEM-768 ciphertext (1088) \|\| X25519 ephemeral public key (32) |
| Shared secret | 32 bytes | 32 bytes: SHA3-256(ss_M \|\| ss_X \|\| ct_X \|\| pk_X \|\| `5c2e2f2f5e5c`), label last |
| Round trip | A local `cryptography` `MLKEM1024PublicKey.encapsulate()` and Cloud KMS decapsulation give the same shared secret | A local X-Wing encapsulation and Cloud KMS decapsulation give the same shared secret |
| Protection level | Created at `SOFTWARE` | Created at `SOFTWARE`; `HSM` is refused with `ALGORITHM_NOT_SUPPORTED_FOR_PROTECTION_LEVEL` |

`tests/test_mlkem1024.py` checks ML-KEM-1024 against NIST
[ACVP](https://github.com/usnistgov/ACVP-Server/tree/master/gen-val/json-files)
FIPS 203 vectors kept in `tests/mlkem1024_acvp_vectors.json`, which records
the source files and their SHA-256 digests: key generation from the seed
`d || z` reproduces the published encapsulation key byte for byte, and the
encapsulation key check accepts the valid keys and refuses the keys with
unreduced coefficients. The `cryptography` API takes no encapsulation
randomness, so the ACVP encapsulation and decapsulation vectors are not
replayed; the tests use round trips and injected fixed secrets instead.

`tests/test_xwing.py` reproduces the three test vectors of
[draft-connolly-cfrg-xwing-kem-11](https://datatracker.ietf.org/doc/draft-connolly-cfrg-xwing-kem/11/),
Appendix C: key derivation from the seed, decapsulation, and encapsulation with
the published X25519 ephemeral key. It also pins the combiner on fixed inputs
and checks that the label comes last.

The client calls Cloud KMS with CRC32C checksums on every request and
response, following the
[Cloud KMS data integrity guidelines](https://cloud.google.com/kms/docs/data-integrity-guidelines).

The dependency floors come from testing each release. The `cryptography`
wheels encapsulate and decapsulate ML-KEM-768 and ML-KEM-1024 from release
48; see the
[cryptography ML-KEM documentation](https://cryptography.io/en/latest/hazmat/primitives/asymmetric/mlkem/).
`google-cloud-kms` exposes `decapsulate`, `ML_KEM_1024`, `NIST_PQC` and
`XWING_RAW_BYTES` from release 3.6.

## 8 Limits

- The CLI reads each object into memory and seals it in one AES-GCM call, so it
  suits objects that fit in memory.
- Cloud Storage reports the sealed size. `encrypt` records the plaintext length
  in the `pcv1-plaintext-length` custom metadata key, for both profiles, for
  tools that compare sizes.
- The CLI seals whatever input you give it, including empty files. A storage
  integration that uses zero-byte placeholder objects should skip them rather
  than seal them, because sealing changes their size.
- The client handles sealed data as bytes end to end. Do not pass it through
  text decoding.
- Loading a vault makes one Cloud KMS `GetPublicKey` call before
  `decapsulate`, per epoch and process.
