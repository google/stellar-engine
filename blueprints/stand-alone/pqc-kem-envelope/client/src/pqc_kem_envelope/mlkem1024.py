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

"""ML-KEM-1024 encapsulation as Cloud KMS ML_KEM_1024 uses it.

The public key is the 1568-byte FIPS 203 encapsulation key, which Cloud KMS
returns in the NIST_PQC format. Cloud KMS holds the decapsulation key, so
production code only encapsulates. The seed-based helpers at the end exist
for known-answer tests and for an in-memory stand-in of Cloud KMS in tests.
"""

from collections.abc import Callable
from typing import NamedTuple

from cryptography.hazmat.primitives.asymmetric import mlkem

PUBLIC_KEY_SIZE = 1568
CIPHERTEXT_SIZE = 1568
SHARED_SECRET_SIZE = 32
# FIPS 203 seed d || z, as cryptography's from_seed_bytes takes it.
SEED_SIZE = 64

# Takes the public key, returns (shared_secret, ciphertext) in the order
# that cryptography's MLKEM1024PublicKey.encapsulate uses.
MlKemEncapsulate = Callable[[bytes], tuple[bytes, bytes]]


class Encapsulation(NamedTuple):
    """The result of an ML-KEM-1024 encapsulation."""

    ciphertext: bytes
    shared_secret: bytes


def _encapsulate(public_key: bytes) -> tuple[bytes, bytes]:
    key = mlkem.MLKEM1024PublicKey.from_public_bytes(public_key)
    return key.encapsulate()


def encapsulate(
    public_key: bytes,
    *,
    mlkem_encapsulate: MlKemEncapsulate | None = None,
) -> Encapsulation:
    """Encapsulates a fresh shared secret to an ML-KEM-1024 public key.

    Args:
      public_key: The 1568-byte ML-KEM-1024 encapsulation key.
      mlkem_encapsulate: Test hook that replaces the randomized
        encapsulation.

    Returns:
      The 1568-byte ciphertext and the 32-byte shared secret.

    Raises:
      ValueError: The public key has the wrong length, fails the FIPS 203
        encapsulation key check, or the result has the wrong size.
    """
    if len(public_key) != PUBLIC_KEY_SIZE:
        raise ValueError(
            f"ML-KEM-1024 public key must be {PUBLIC_KEY_SIZE} bytes, "
            f"got {len(public_key)}"
        )
    shared_secret, ciphertext = (mlkem_encapsulate or _encapsulate)(public_key)
    if len(ciphertext) != CIPHERTEXT_SIZE:
        raise ValueError("ML-KEM-1024 ciphertext has the wrong length")
    if len(shared_secret) != SHARED_SECRET_SIZE:
        raise ValueError("ML-KEM-1024 shared secret has the wrong length")
    return Encapsulation(ciphertext=ciphertext, shared_secret=shared_secret)


def _private_key(seed: bytes) -> mlkem.MLKEM1024PrivateKey:
    if len(seed) != SEED_SIZE:
        raise ValueError(f"ML-KEM-1024 seed must be {SEED_SIZE} bytes")
    return mlkem.MLKEM1024PrivateKey.from_seed_bytes(seed)


def public_key_from_seed(seed: bytes) -> bytes:
    """Returns the ML-KEM-1024 public key for a 64-byte seed d || z."""
    return _private_key(seed).public_key().public_bytes_raw()


def decapsulate_with_seed(seed: bytes, ciphertext: bytes) -> bytes:
    """Decapsulates locally with a 64-byte seed. For tests only.

    In production the decapsulation key never leaves Cloud KMS; see the kms
    module.
    """
    if len(ciphertext) != CIPHERTEXT_SIZE:
        raise ValueError(
            f"ML-KEM-1024 ciphertext must be {CIPHERTEXT_SIZE} bytes"
        )
    return _private_key(seed).decapsulate(ciphertext)
