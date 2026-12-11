# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

"""The two algorithm profiles: cnsa2 (the default) and xwing.

A profile fixes the Cloud KMS algorithm, the sealed-object magic, the hash
of every derivation and the domain strings. A vault records its profile, and
a sealed object names it with its magic, so a reader never has to guess.

- cnsa2: ML-KEM-1024 (Cloud KMS ML_KEM_1024), HKDF-SHA384, a SHA-384 vault
  fingerprint, AES-256-GCM and the magic PCV2.
- xwing: X-Wing (Cloud KMS KEM_XWING), HKDF-SHA256, a SHA-256 vault
  fingerprint, AES-256-GCM and the magic PCV1. Its byte strings are the
  original PCV1 ones and do not change.
"""

import dataclasses

from cryptography.hazmat.primitives import hashes

from pqc_kem_envelope import mlkem1024
from pqc_kem_envelope import xwing

_HKDF_HASHES: dict[str, type[hashes.HashAlgorithm]] = {
    "sha256": hashes.SHA256,
    "sha384": hashes.SHA384,
}


@dataclasses.dataclass(frozen=True, repr=False)
class Profile:
    """The algorithms and domain strings of one profile."""

    name: str
    magic: bytes
    kms_algorithm: str
    kms_public_key_format: str
    public_key_size: int
    ciphertext_size: int
    # hashlib name of the hash that HKDF and the vault fingerprint use.
    hash_name: str
    fingerprint_domain: bytes
    master_key_salt: bytes
    object_key_salt: bytes
    object_key_info: bytes
    default_label: str
    # True when the master key info and the vault fingerprint name the
    # profile and the algorithm explicitly. The xwing profile predates
    # profiles and binds them through its own salt and fingerprint domain,
    # which no other profile uses, so its byte strings stay unchanged.
    binds_suite: bool

    def __repr__(self) -> str:
        """Returns the profile name, which identifies the profile."""
        return f"Profile({self.name})"

    def hkdf_hash(self) -> hashes.HashAlgorithm:
        """Returns the HKDF hash: SHA-384 for cnsa2, SHA-256 for xwing."""
        return _HKDF_HASHES[self.hash_name]()

    def suite_id(self) -> bytes:
        """Returns name || 0x00 || kms_algorithm in ASCII."""
        return (
            self.name.encode("ascii")
            + b"\x00"
            + self.kms_algorithm.encode("ascii")
        )


CNSA2 = Profile(
    name="cnsa2",
    magic=b"PCV2",
    kms_algorithm="ML_KEM_1024",
    kms_public_key_format="NIST_PQC",
    public_key_size=mlkem1024.PUBLIC_KEY_SIZE,
    ciphertext_size=mlkem1024.CIPHERTEXT_SIZE,
    hash_name="sha384",
    fingerprint_domain=b"pqc-kem-envelope cnsa2 vault fingerprint v1",
    master_key_salt=b"pqc-kem-envelope cnsa2 master key salt v1",
    object_key_salt=b"pqc-kem-envelope cnsa2 object key salt v1",
    object_key_info=b"pqc-kem-envelope cnsa2 object key v1",
    default_label="pqc-kem-envelope cnsa2 master key v1",
    binds_suite=True,
)

XWING = Profile(
    name="xwing",
    magic=b"PCV1",
    kms_algorithm="KEM_XWING",
    kms_public_key_format="XWING_RAW_BYTES",
    public_key_size=xwing.PUBLIC_KEY_SIZE,
    ciphertext_size=xwing.CIPHERTEXT_SIZE,
    hash_name="sha256",
    fingerprint_domain=b"pqc-xwing-envelope vault fingerprint v1",
    master_key_salt=b"pqc-xwing-envelope master key salt v1",
    object_key_salt=b"pqc-xwing-envelope object key salt v1",
    object_key_info=b"pqc-xwing-envelope object key v1",
    default_label="pqc-xwing-envelope master key v1",
    binds_suite=False,
)

DEFAULT = CNSA2
BY_NAME = {profile.name: profile for profile in (CNSA2, XWING)}
BY_MAGIC = {profile.magic: profile for profile in (CNSA2, XWING)}
MAGIC_SIZE = 4
SHARED_SECRET_SIZE = 32


def by_name(name: str) -> Profile:
    """Returns the profile with this name.

    Raises:
      ValueError: No profile has this name.
    """
    profile = BY_NAME.get(name)
    if profile is None:
        raise ValueError(
            f"unknown profile {name!r}; expected one of {sorted(BY_NAME)}"
        )
    return profile
